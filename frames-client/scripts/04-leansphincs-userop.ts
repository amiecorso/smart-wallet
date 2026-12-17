// A leanSPHINCS owner on the ERC-4337 and ERC-1271 paths, where there is no proof frame: the wallet
// checks the signature itself, with the leanSPHINCS EVM verifier.
//
//   1. A passkey-only v1 account upgrades and adds a leanSPHINCS owner, in one UserOperation.
//   2. The leanSPHINCS owner signs UserOperations: a call, then the removal of the passkey, then a call
//      as the account's only owner.
//   3. The leanSPHINCS owner signs an ERC-1271 message.
//   4. The same key signs a frame transaction from the same account.
//
//   RPC_URL=... FUNDER_PRIVATE_KEY=... NETWORK_NAME=... LEANSPHINCS_SEED=0x... LEAN_SPHINCS_EVM_DIR=... \
//     bun run scripts/04-leansphincs-userop.ts

import { encodeFunctionData, keccak256, pad, parseEther, size, slice, toHex, type Hex } from 'viem'
import { connect, deploy, sendFrameTx } from '../src/devnet'
import { frameTxRecord, saveEvidence } from '../src/evidence'
import { leanSphincsProofFrame, leanSphincsPublicKey, signLeanSphincs, signLeanSphincsProof } from '../src/proofs'
import {
  accountState,
  buildUserOp,
  createV1Account,
  deployStack,
  gasMeterAbi,
  handleUserOp,
  leanSphincsOwnerSignature,
  leanSphincsVerifierAbi,
  passkeyOwnerSignature,
  read,
  targetAbi,
  walletAbi,
  walletCall,
  walletFrameTx,
} from '../src/wallet'
import { generatePasskey } from '../src/webauthn'

const seed = process.env.LEANSPHINCS_SEED as Hex
if (!seed || !process.env.LEAN_SPHINCS_EVM_DIR) throw new Error('set LEANSPHINCS_SEED and LEAN_SPHINCS_EVM_DIR')

/** Enough for a few dozen transactions at a 1 gwei tip. */
const ACCOUNT_FUNDING = parseEther('0.05')

/** Index of each owner once the leanSPHINCS key is added to a passkey-only account. */
const PASSKEY_OWNER_INDEX = 0n
const LEANSPHINCS_OWNER_INDEX = 1n

const ERC1271_MAGIC_VALUE = '0x1626ba7e'

const devnet = await connect()
console.log(`${devnet.chain.name} (chain ${devnet.chainId}), ${devnet.clientVersion}`)
const stack = await deployStack(devnet)
// A fresh target for each run, so its storage starts empty and the gas figures are the same every time.
const target = (await deploy(devnet, 'MockTarget.sol')).address
const leanSphincsKey = leanSphincsPublicKey(seed)

// Every text is shorter than 32 bytes, so after the first write each call overwrites the same two storage
// slots and steps 5 and 7 do the same work: one by UserOperation, one by frame transaction.
const setData = (text: string) => encodeFunctionData({ abi: targetAbi, functionName: 'setData', args: [toHex(text)] })
const targetDataHash = () => read<Hex>(devnet, target, targetAbi, 'datahash')

const passkey = generatePasskey()
const account = await createV1Account(devnet, stack, [passkey.ownerBytes], 3n, ACCOUNT_FUNDING)
console.log(`account ${account.address}`)
const steps: object[] = [
  { step: '1. created a v1 account whose only owner is a passkey', transactionHash: account.hash, after: await accountState(devnet, account.address) },
]

/** Sends a UserOperation from the account, signed by the leanSPHINCS owner. */
async function userOpAsLeanSphincsOwner(callData: Hex) {
  const { userOp, hash } = await buildUserOp(devnet, stack, account.address, callData)
  userOp.signature = leanSphincsOwnerSignature(LEANSPHINCS_OWNER_INDEX, seed, hash)
  return { userOpHash: hash, signatureBytes: size(userOp.signature), ...(await handleUserOp(devnet, stack, userOp)) }
}

{
  const upgrade = walletCall('upgradeToAndCall', [stack.framesImplementation, walletCall('addOwnerLeanSphincs', [leanSphincsKey])])
  const { userOp, hash } = await buildUserOp(devnet, stack, account.address, walletCall('execute', [account.address, 0n, upgrade]))
  userOp.signature = passkeyOwnerSignature(PASSKEY_OWNER_INDEX, passkey, hash)
  const result = await handleUserOp(devnet, stack, userOp)
  steps.push({ step: '2. one UserOperation signed by the passkey upgraded the account and added the leanSPHINCS owner', userOpHash: hash, ...result, after: await accountState(devnet, account.address) })
}

{
  const result = await userOpAsLeanSphincsOwner(walletCall('execute', [target, 0n, setData('UserOperation by leanSPHINCS')]))
  steps.push({ step: '3. the leanSPHINCS owner signed a UserOperation that called the target', ...result, after: { targetDataHash: await targetDataHash(), expected: keccak256(toHex('UserOperation by leanSPHINCS')) } })
}

{
  const remove = walletCall('removeOwnerAtIndex', [PASSKEY_OWNER_INDEX, passkey.ownerBytes])
  const result = await userOpAsLeanSphincsOwner(walletCall('execute', [account.address, 0n, remove]))
  steps.push({ step: '4. the leanSPHINCS owner signed a UserOperation that removed the passkey', ...result, after: await accountState(devnet, account.address) })
}

{
  const result = await userOpAsLeanSphincsOwner(walletCall('execute', [target, 0n, setData('the only owner is leanSPHINCS')]))
  steps.push({ step: '5. the leanSPHINCS owner, now the only owner, signed a UserOperation that called the target', ...result, after: { targetDataHash: await targetDataHash(), expected: keccak256(toHex('the only owner is leanSPHINCS')) } })
}

{
  // ERC-1271: the owner signs the account's replay-safe hash of the message hash.
  const messageHash = keccak256(toHex('a message signed with leanSPHINCS'))
  const replaySafeHash = await read<Hex>(devnet, account.address, walletAbi, 'replaySafeHash', [messageHash])
  const signature = leanSphincsOwnerSignature(LEANSPHINCS_OWNER_INDEX, seed, replaySafeHash)
  const isValid = (hash: Hex) => read<Hex>(devnet, account.address, walletAbi, 'isValidSignature', [hash, signature])
  const result = await isValid(messageHash)
  const resultForAnotherMessage = await isValid(keccak256(toHex('another message')))
  if (result !== ERC1271_MAGIC_VALUE || resultForAnotherMessage === ERC1271_MAGIC_VALUE) throw new Error('unexpected ERC-1271 result')
  steps.push({ step: '6. the leanSPHINCS owner signed an ERC-1271 message (eth_call, no transaction)', messageHash, replaySafeHash, isValidSignature: result, isValidSignatureForAnotherMessage: resultForAnotherMessage })
}

{
  const unsigned = await walletFrameTx(devnet, account.address, LEANSPHINCS_OWNER_INDEX, leanSphincsProofFrame(leanSphincsKey), [
    { to: target, data: setData('frame tx by leanSPHINCS'), executionGas: 80_000n, stateGas: 300_000n },
  ])
  const tx = signLeanSphincsProof(unsigned, 0, seed)
  const { hash, receipt } = await sendFrameTx(devnet, tx)
  steps.push({ step: '7. the same key signed a frame transaction from the same account', ...frameTxRecord(tx, hash, receipt), after: { targetDataHash: await targetDataHash(), expected: keccak256(toHex('frame tx by leanSPHINCS')) } })
}

/** Gas of one call to the leanSPHINCS EVM verifier, cold, measured by static-calling it through the gas meter. */
async function evmVerifierGas(): Promise<bigint> {
  const hash = keccak256(toHex('any message'))
  const input = encodeFunctionData({
    abi: leanSphincsVerifierAbi,
    functionName: 'verify',
    args: [
      pad(slice(leanSphincsKey, 0, 18), { dir: 'right', size: 32 }),
      pad(slice(leanSphincsKey, 18, 36), { dir: 'right', size: 32 }),
      hash,
      pad('0x', { size: 32 }),
      signLeanSphincs(seed, hash),
    ],
  })
  const [success, gasUsed] = await read<[boolean, bigint]>(devnet, stack.gasMeter, gasMeterAbi, 'measure', [stack.leanSphincsEvmVerifier, input])
  if (!success) throw new Error('the leanSPHINCS EVM verifier call failed')
  return gasUsed
}

saveEvidence(devnet, '04-leansphincs-userop', {
  what: 'A leanSPHINCS owner signs ERC-4337 UserOperations and an ERC-1271 message, checked by the leanSPHINCS EVM verifier, and a frame transaction from the same account.',
  contracts: { ...stack, target },
  leanSphincsPublicKey: leanSphincsKey,
  leanSphincsEvmVerifierGasMeasured: await evmVerifierGas(),
  account: account.address,
  passkeyOwner: passkey.ownerBytes,
  steps,
})
