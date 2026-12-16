// One account, start to finish: created as a v1 wallet, upgraded to the frames implementation, then driven by
// frame transactions (a call, adding an owner, removing an owner) and by an ERC-4337 UserOperation.
//
//   RPC_URL=... FUNDER_PRIVATE_KEY=... NETWORK_NAME=... bun run scripts/02-wallet-lifecycle.ts

import { encodeAbiParameters, encodeFunctionData, keccak256, parseEther, toHex, type Hex } from 'viem'
import { generatePrivateKey, privateKeyToAccount } from 'viem/accounts'
import { connect, sendFrameTx, type FrameReceipt } from '../src/devnet'
import { describeFrameTx, saveEvidence } from '../src/evidence'
import { computeSigHash, type FrameTx } from '../src/frameTx'
import { secp256k1ProofFrame, signSecp256k1Proof } from '../src/proofs'
import {
  accountState,
  addressOwnerSignature,
  buildUserOp,
  createV1Account,
  deployStack,
  handleUserOp,
  read,
  targetAbi,
  walletCall,
  walletFrameTx,
} from '../src/wallet'

/** Enough for a few dozen transactions at a 1 gwei tip. */
const ACCOUNT_FUNDING = parseEther('0.05')

const devnet = await connect()
console.log(`${devnet.chain.name} (chain ${devnet.chainId}), ${devnet.clientVersion}`)
const stack = await deployStack(devnet)

const keyA = generatePrivateKey()
const keyB = generatePrivateKey()
const ownerA = privateKeyToAccount(keyA).address
const ownerB = privateKeyToAccount(keyB).address
const ownerABytes = encodeAbiParameters([{ type: 'address' }], [ownerA])

const steps: object[] = []
const setData = (text: string) => encodeFunctionData({ abi: targetAbi, functionName: 'setData', args: [toHex(text)] })
const targetDataHash = () => read<Hex>(devnet, stack.target, targetAbi, 'datahash')

function frameSummary(tx: FrameTx, hash: Hex, receipt: FrameReceipt) {
  const statuses = receipt.frameReceipts.map((frame) => Number(frame.status))
  if (statuses.some((status) => status !== 1)) throw new Error(`frame transaction ${hash}: frame statuses ${statuses}`)
  return { transactionHash: hash, signatureHash: computeSigHash(tx), transaction: describeFrameTx(tx), receipt }
}

/** Sends a frame transaction from the account, signed by the address owner at `ownerIndex`. */
async function frameTxAs(ownerIndex: bigint, key: Hex, calls: Parameters<typeof walletFrameTx>[4]) {
  const unsigned = await walletFrameTx(devnet, account.address, ownerIndex, secp256k1ProofFrame(privateKeyToAccount(key).address), calls)
  const tx = await signSecp256k1Proof(unsigned, 0, key)
  const { hash, receipt } = await sendFrameTx(devnet, tx)
  return frameSummary(tx, hash, receipt)
}

// 1. A v1 account with one address owner, created by the v1 factory.
const account = await createV1Account(devnet, stack, [ownerABytes], 0n, ACCOUNT_FUNDING)
steps.push({ step: '1. created as a v1 account', transactionHash: account.hash, after: await accountState(devnet, account.address) })
console.log(`account ${account.address}`)

// 2. Upgrade, the only way a v1 account can: through ERC-4337, calling its own upgradeToAndCall.
{
  const upgrade = walletCall('upgradeToAndCall', [stack.framesImplementation, '0x'])
  const { userOp, hash } = await buildUserOp(devnet, stack, account.address, walletCall('execute', [account.address, 0n, upgrade]))
  userOp.signature = await addressOwnerSignature(0n, keyA, hash)
  const result = await handleUserOp(devnet, stack, userOp)
  steps.push({ step: '2. upgraded to the frames implementation by a UserOperation', userOpHash: hash, ...result, after: await accountState(devnet, account.address) })
}

// 3. A call through a frame transaction, signed by owner A.
{
  const result = await frameTxAs(0n, keyA, [{ to: stack.target, data: setData('hello from a frame'), executionGas: 80_000n, stateGas: 300_000n }])
  steps.push({ step: '3. called a contract through a frame transaction', ...result, after: { targetDataHash: await targetDataHash(), expected: keccak256(toHex('hello from a frame')) } })
}

// 4. Owner A adds owner B. The SENDER frame targets the account, so the account calls itself.
{
  const result = await frameTxAs(0n, keyA, [{ to: null, data: walletCall('addOwnerAddress', [ownerB]), executionGas: 100_000n, stateGas: 400_000n }])
  steps.push({ step: '4. added owner B through a frame transaction signed by owner A', ...result, after: await accountState(devnet, account.address) })
}

// 5. Owner B removes owner A: the new key now controls the account alone.
{
  const result = await frameTxAs(1n, keyB, [{ to: null, data: walletCall('removeOwnerAtIndex', [0n, ownerABytes]), executionGas: 100_000n, stateGas: 200_000n }])
  steps.push({ step: '5. removed owner A through a frame transaction signed by owner B', ...result, after: await accountState(devnet, account.address) })
}

// 6. ERC-4337 still works after the upgrade, with the owner the frame transactions installed.
{
  const call = walletCall('execute', [stack.target, 0n, setData('hello from a UserOperation')])
  const { userOp, hash } = await buildUserOp(devnet, stack, account.address, call)
  userOp.signature = await addressOwnerSignature(1n, keyB, hash)
  const result = await handleUserOp(devnet, stack, userOp)
  steps.push({ step: '6. called a contract through a UserOperation signed by owner B', userOpHash: hash, ...result, after: { targetDataHash: await targetDataHash(), expected: keccak256(toHex('hello from a UserOperation')) } })
}

saveEvidence(devnet, '02-wallet-lifecycle', {
  what: 'One account address: created as a v1 wallet, upgraded, then driven by frame transactions and by ERC-4337.',
  contracts: stack,
  account: account.address,
  ownerA,
  ownerB,
  steps,
})
