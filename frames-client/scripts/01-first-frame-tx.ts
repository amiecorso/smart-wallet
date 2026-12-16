// Deploys the opcode helper and a minimal account, then sends one frame transaction from that account.
//
//   RPC_URL=... FUNDER_PRIVATE_KEY=... NETWORK_NAME=... bun run scripts/01-first-frame-tx.ts

import { parseEther, type Hex } from 'viem'
import { generatePrivateKey, privateKeyToAccount } from 'viem/accounts'
import { baseFee, connect, deploy, PRIORITY_FEE_PER_GAS, sendFrameTx } from '../src/devnet'
import { describeFrameTx, saveEvidence } from '../src/evidence'
import { computeSigHash, maxFeeFor, maxGas, Mode, Scope, type FrameTx } from '../src/frameTx'
import { secp256k1ProofFrame, signSecp256k1Proof } from '../src/proofs'

const devnet = await connect()
console.log(`${devnet.chain.name} (chain ${devnet.chainId}), ${devnet.clientVersion}`)

const ownerKey = generatePrivateKey()
const owner = privateKeyToAccount(ownerKey)

const frameOps = await deploy(devnet, 'FrameOps.yul')
const account = await deploy(devnet, 'MinimalFrameAccount.sol', [frameOps.address, owner.address], parseEther('0.05'))
const recipient = privateKeyToAccount(generatePrivateKey()).address
console.log(`FrameOps ${frameOps.address}, account ${account.address}`)

// 1. Build the frames. The proof frame holds a placeholder of the signature's final length.
const unsigned: FrameTx = {
  chainId: devnet.chainId,
  nonce: BigInt(await devnet.publicClient.getTransactionCount({ address: account.address })),
  sender: account.address,
  frames: [
    secp256k1ProofFrame(owner.address),
    // VERIFY: the account checks the owner's claim and approves execution and payment.
    { mode: Mode.VERIFY, flags: Scope.EXECUTION_AND_PAYMENT, target: null, limits: { execution: 60_000n, state: 0n }, value: 0n, data: '0x' },
    // SENDER: the account sends 0.01 ETH to a new address. Creating that account costs state gas.
    { mode: Mode.SENDER, flags: 0, target: recipient, limits: { execution: 30_000n, state: 200_000n }, value: parseEther('0.01'), data: '0x' },
  ],
  fees: { maxFee: 0n, maxPriorityFeePerGas: PRIORITY_FEE_PER_GAS },
  blobVersionedHashes: [],
}

// 2. Set the fee budget. It is part of what gets signed.
const priced: FrameTx = { ...unsigned, fees: { ...unsigned.fees, maxFee: maxFeeFor(unsigned, await baseFee(devnet)) } }

// 3. Sign the signature hash and put the signature in the proof frame.
const sigHash: Hex = computeSigHash(priced)
const tx = await signSecp256k1Proof(priced, 0, ownerKey)

// 4. Send it and read the per-frame receipt.
const { hash, receipt } = await sendFrameTx(devnet, tx)
const recipientBalance = await devnet.publicClient.getBalance({ address: recipient })
console.log(`frame transaction ${hash}: frame statuses ${receipt.frameReceipts.map((f) => Number(f.status)).join(', ')}`)

saveEvidence(devnet, '01-first-frame-tx', {
  what: 'A minimal contract account approves a frame transaction through the FrameOps helper (HASCLAIM, TXPARAM, FRAMEPARAM, APPROVE) and sends 0.01 ETH.',
  contracts: { frameOps: frameOps.address, minimalFrameAccount: account.address },
  owner: owner.address,
  signatureHash: sigHash,
  transactionHash: hash,
  maxGas: maxGas(tx),
  transaction: describeFrameTx(tx),
  receipt,
  recipient,
  recipientBalanceWei: recipientBalance,
})
