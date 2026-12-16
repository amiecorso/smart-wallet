// Passkey-only v1 accounts get a quantum-safe (leanSPHINCS) owner, by two routes:
//
//   Route A: one UserOperation, signed by the passkey, upgrades the account and adds the new owner.
//   Route B: a UserOperation upgrades; then a frame transaction, signed by the passkey through a
//            verifier contract in a proof frame, adds the new owner.
//
// Each account then sends a frame transaction signed by the leanSPHINCS key.
//
//   RPC_URL=... FUNDER_PRIVATE_KEY=... NETWORK_NAME=... LEANSPHINCS_SEED=0x... LEAN_SPHINCS_EVM_DIR=... \
//     bun run scripts/03-passkey-to-quantum-safe.ts

import { concat, encodeFunctionData, keccak256, parseEther, size, toHex, type Address, type Hex } from 'viem'
import { connect, sendFrameTx, type FrameReceipt } from '../src/devnet'
import { describeFrameTx, saveEvidence } from '../src/evidence'
import { computeSigHash, encodeFrameTx, intrinsicGas, type Frame, type FrameTx } from '../src/frameTx'
import {
  leanSphincsProofFrame,
  leanSphincsPublicKey,
  passkeyProof,
  passkeyProofFrame,
  signLeanSphincsProof,
  signPasskeyProof,
} from '../src/proofs'
import {
  accountState,
  buildUserOp,
  createV1Account,
  deployStack,
  gasMeterAbi,
  handleUserOp,
  passkeyOwnerSignature,
  read,
  targetAbi,
  walletCall,
  walletFrameTx,
  type FrameCall,
} from '../src/wallet'
import { generatePasskey, type Passkey } from '../src/webauthn'

const seed = process.env.LEANSPHINCS_SEED as Hex
if (!seed || !process.env.LEAN_SPHINCS_EVM_DIR) throw new Error('set LEANSPHINCS_SEED and LEAN_SPHINCS_EVM_DIR')

/** Enough for a few dozen transactions at a 1 gwei tip. */
const ACCOUNT_FUNDING = parseEther('0.05')

const devnet = await connect()
console.log(`${devnet.chain.name} (chain ${devnet.chainId}), ${devnet.clientVersion}`)
const stack = await deployStack(devnet)
const leanSphincsKey = leanSphincsPublicKey(seed)

const setData = (text: string) => encodeFunctionData({ abi: targetAbi, functionName: 'setData', args: [toHex(text)] })
const targetDataHash = () => read<Hex>(devnet, stack.target, targetAbi, 'datahash')

function frameSummary(tx: FrameTx, hash: Hex, receipt: FrameReceipt) {
  const statuses = receipt.frameReceipts.map((frame) => Number(frame.status))
  if (statuses.some((status) => status !== 1)) throw new Error(`frame transaction ${hash}: frame statuses ${statuses}`)
  return {
    transactionHash: hash,
    signatureHash: computeSigHash(tx),
    encodedBytes: size(encodeFrameTx(tx)),
    intrinsicGas: intrinsicGas(tx),
    transaction: describeFrameTx(tx),
    receipt,
  }
}

async function userOpAs(passkey: Passkey, account: Address, callData: Hex) {
  const { userOp, hash } = await buildUserOp(devnet, stack, account, callData)
  userOp.signature = passkeyOwnerSignature(0n, passkey, hash)
  return { userOpHash: hash, signatureBytes: size(userOp.signature), ...(await handleUserOp(devnet, stack, userOp)) }
}

async function frameTx(account: Address, ownerIndex: bigint, proof: Frame, signWith: (tx: FrameTx) => FrameTx, calls: FrameCall[]) {
  const tx = signWith(await walletFrameTx(devnet, account, ownerIndex, proof, calls))
  const { hash, receipt } = await sendFrameTx(devnet, tx)
  return frameSummary(tx, hash, receipt)
}

const leanSphincsFrameTx = (account: Address, ownerIndex: bigint, calls: FrameCall[]) =>
  frameTx(account, ownerIndex, leanSphincsProofFrame(leanSphincsKey), (tx) => signLeanSphincsProof(tx, 0, seed), calls)

/**
 * Gas a proof frame needs for the passkey verifier contract: its cold access and its code, measured by
 * static-calling it through the gas meter with the input a proof frame would pass.
 */
async function passkeyProofFrameGas(passkey: Passkey): Promise<bigint> {
  const message = keccak256(toHex('any message'))
  const input = concat([passkey.claimKey, message, passkeyProof(passkey, message)])
  const [success, gasUsed] = await read<[boolean, bigint]>(devnet, stack.gasMeter, gasMeterAbi, 'measure', [stack.passkeyProofVerifier, input])
  if (!success) throw new Error('the passkey verifier rejected a valid proof')
  return gasUsed
}

const addLeanSphincsOwner = walletCall('addOwnerLeanSphincs', [leanSphincsKey])

// ---------------------------------------------------------------- Route A

const passkeyA = generatePasskey()
const accountA = await createV1Account(devnet, stack, [passkeyA.ownerBytes], 1n, ACCOUNT_FUNDING)
const routeA: object[] = [{ step: 'A1. created a v1 account whose only owner is a passkey', transactionHash: accountA.hash, after: await accountState(devnet, accountA.address) }]
console.log(`route A account ${accountA.address}`)

// A v1 account cannot send a frame transaction: its code has no APPROVE. The node refuses the transaction.
{
  const proofGas = await passkeyProofFrameGas(passkeyA)
  const unsigned = await walletFrameTx(devnet, accountA.address, 0n, passkeyProofFrame(stack.passkeyProofVerifier, passkeyA, (proofGas * 12n) / 10n), [
    { to: stack.target, data: setData('never runs'), executionGas: 80_000n, stateGas: 300_000n },
  ])
  const rejection = await sendFrameTx(devnet, signPasskeyProof(unsigned, 0, passkeyA)).then(
    () => { throw new Error('a v1 account sent a frame transaction') },
    (error: Error & { details?: string }) => error.details ?? error.message,
  )
  routeA.push({ step: 'A2. a frame transaction from the v1 account is refused', nodeError: rejection })
}

{
  const upgrade = walletCall('upgradeToAndCall', [stack.framesImplementation, addLeanSphincsOwner])
  const result = await userOpAs(passkeyA, accountA.address, walletCall('execute', [accountA.address, 0n, upgrade]))
  routeA.push({ step: 'A3. one UserOperation signed by the passkey upgraded the account and added the leanSPHINCS owner', ...result, after: await accountState(devnet, accountA.address) })
}

{
  const result = await leanSphincsFrameTx(accountA.address, 1n, [{ to: stack.target, data: setData('signed with leanSPHINCS'), executionGas: 80_000n, stateGas: 300_000n }])
  routeA.push({ step: 'A4. the leanSPHINCS owner sent a frame transaction', ...result, after: { targetDataHash: await targetDataHash(), expected: keccak256(toHex('signed with leanSPHINCS')) } })
}

// ---------------------------------------------------------------- Route B

const passkeyB = generatePasskey()
const accountB = await createV1Account(devnet, stack, [passkeyB.ownerBytes], 2n, ACCOUNT_FUNDING)
const routeB: object[] = [{ step: 'B1. created a v1 account whose only owner is a passkey', transactionHash: accountB.hash, after: await accountState(devnet, accountB.address) }]
console.log(`route B account ${accountB.address}`)

{
  const upgrade = walletCall('upgradeToAndCall', [stack.framesImplementation, '0x'])
  const result = await userOpAs(passkeyB, accountB.address, walletCall('execute', [accountB.address, 0n, upgrade]))
  routeB.push({ step: 'B2. a UserOperation signed by the passkey upgraded the account', ...result, after: await accountState(devnet, accountB.address) })
}

{
  const proofGas = await passkeyProofFrameGas(passkeyB)
  const proof = passkeyProofFrame(stack.passkeyProofVerifier, passkeyB, (proofGas * 12n) / 10n)
  const result = await frameTx(accountB.address, 0n, proof, (tx) => signPasskeyProof(tx, 0, passkeyB), [
    { to: null, data: addLeanSphincsOwner, executionGas: 120_000n, stateGas: 500_000n },
  ])
  routeB.push({ step: 'B3. a frame transaction signed by the passkey, through the verifier contract, added the leanSPHINCS owner', passkeyProofFrameGasMeasured: proofGas, ...result, after: await accountState(devnet, accountB.address) })
}

{
  const result = await leanSphincsFrameTx(accountB.address, 1n, [{ to: null, data: walletCall('removeOwnerAtIndex', [0n, passkeyB.ownerBytes]), executionGas: 120_000n, stateGas: 200_000n }])
  routeB.push({ step: 'B4. the leanSPHINCS owner removed the passkey through a frame transaction', ...result, after: await accountState(devnet, accountB.address) })
}

saveEvidence(devnet, '03-passkey-to-quantum-safe', {
  what: 'Passkey-only v1 accounts gain a leanSPHINCS owner, which then sends frame transactions.',
  contracts: stack,
  leanSphincsPublicKey: leanSphincsKey,
  leanSphincsClaimKey: keccak256(leanSphincsKey),
  routeA: { account: accountA.address, passkeyOwner: passkeyA.ownerBytes, steps: routeA },
  routeB: { account: accountB.address, passkeyOwner: passkeyB.ownerBytes, steps: routeB },
})
