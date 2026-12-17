// Talks to a devnet: ordinary transactions through viem, frame transactions as raw bytes.

import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import {
  createPublicClient,
  createWalletClient,
  defineChain,
  encodeDeployData,
  http,
  type Abi,
  type Address,
  type Hex,
  type TransactionReceipt,
} from 'viem'
import { privateKeyToAccount } from 'viem/accounts'
import { computeTxHash, encodeFrameTx, type FrameTx } from './frameTx'

const REPO_ROOT = join(import.meta.dir, '..', '..')

/**
 * One frame's entry in a receipt. Status: 0 failed, 1 succeeded, 2 skipped because its atomic batch failed.
 *
 * Clients on hegota-devnet-0 name the gas fields differently (see evidence/hegota-devnet-0/05-receipt-shapes.json):
 * - erigon: `gasUsed: [execution, state]`, the shape EIP-8141 specifies
 * - reth: `executionGasUsed`, `stateGasUsed`, and `gasUsed` as their sum
 * - nimbus: `gasUsed` for execution, and `stateGasUsed`
 * - ethrex: `executionGasUsed`, `stateGasUsed`
 */
export type FrameReceiptEntry = {
  status: Hex
  gasUsed?: Hex | [Hex, Hex]
  executionGasUsed?: Hex
  stateGasUsed?: Hex
  logs: unknown[]
}

export type FrameReceipt = {
  /** Derived by the client, not part of the receipt payload. Do not rely on it: nimbus reports 0 when every frame succeeded. */
  status: Hex
  payer: Address
  gasUsed: Hex
  blockNumber: Hex
  frameReceipts: FrameReceiptEntry[]
}

/** The gas one frame used, whichever client produced the receipt. */
export function frameGasUsed(entry: FrameReceiptEntry): { execution: bigint; state: bigint } {
  if (Array.isArray(entry.gasUsed)) return { execution: BigInt(entry.gasUsed[0]), state: BigInt(entry.gasUsed[1]) }
  const execution = entry.executionGasUsed ?? entry.gasUsed
  if (execution === undefined || entry.stateGasUsed === undefined) throw new Error(`unrecognized frame receipt: ${JSON.stringify(entry)}`)
  return { execution: BigInt(execution), state: BigInt(entry.stateGasUsed) }
}

export type Devnet = Awaited<ReturnType<typeof connect>>

/** Connects with `RPC_URL` and `FUNDER_PRIVATE_KEY`. The funder pays for deployments and funds accounts. */
export async function connect() {
  const rpcUrl = process.env.RPC_URL ?? 'http://127.0.0.1:8545'
  const funderKey = process.env.FUNDER_PRIVATE_KEY as Hex | undefined
  if (!funderKey) throw new Error('set FUNDER_PRIVATE_KEY to a funded devnet key')

  const transport = http(rpcUrl, { timeout: 60_000 })
  const chainId = await createPublicClient({ transport }).getChainId()
  const chain = defineChain({
    id: chainId,
    name: process.env.NETWORK_NAME ?? `chain-${chainId}`,
    nativeCurrency: { name: 'Ether', symbol: 'ETH', decimals: 18 },
    rpcUrls: { default: { http: [rpcUrl] } },
  })
  const publicClient = createPublicClient({ chain, transport })
  const funder = privateKeyToAccount(funderKey)
  const walletClient = createWalletClient({ chain, transport, account: funder })
  const clientVersion = (await publicClient.request({ method: 'web3_clientVersion' } as never)) as string

  return { rpcUrl, chain, chainId: BigInt(chainId), publicClient, walletClient, funder, clientVersion }
}

/** Where the optimized build is written: `FOUNDRY_PROFILE=deploy forge build --out out-optimized`, the settings v1 ships with. */
const ARTIFACTS_DIRECTORY = 'out-optimized'

/** A compiled contract from the optimized build. `file` is the source file name, e.g. `FrameOps.yul`. */
export function artifact(file: string, contract = file.replace(/\.(sol|yul)$/, '')): { abi: Abi; bytecode: Hex } {
  const json = JSON.parse(readFileSync(join(REPO_ROOT, ARTIFACTS_DIRECTORY, file, `${contract}.json`), 'utf8'))
  return { abi: json.abi ?? [], bytecode: json.bytecode.object as Hex }
}

async function mined(devnet: Devnet, hash: Hex): Promise<TransactionReceipt> {
  const receipt = await devnet.publicClient.waitForTransactionReceipt({ hash, timeout: 180_000 })
  if (receipt.status !== 'success') throw new Error(`transaction ${hash} reverted`)
  return receipt
}

/** Priority fee for every transaction the prototype sends. */
export const PRIORITY_FEE_PER_GAS = 1_000_000_000n

/** EIP-1559 fees for an ordinary transaction: twice the base fee plus the fixed tip. */
async function ordinaryFees(devnet: Devnet) {
  return { maxFeePerGas: (await baseFee(devnet)) * 2n + PRIORITY_FEE_PER_GAS, maxPriorityFeePerGas: PRIORITY_FEE_PER_GAS }
}

/** Deploys a contract with an ordinary transaction from the funder. */
export async function deploy(devnet: Devnet, file: string, args: unknown[] = [], value = 0n) {
  const { abi, bytecode } = artifact(file)
  const data = abi.length ? encodeDeployData({ abi, bytecode, args }) : bytecode
  return { abi, ...(await deployBytecode(devnet, data, value)) }
}

/** Deploys creation bytecode with an ordinary transaction from the funder. */
export async function deployBytecode(devnet: Devnet, data: Hex, value = 0n) {
  const hash = await devnet.walletClient.sendTransaction({ data, value, ...(await ordinaryFees(devnet)) })
  const receipt = await mined(devnet, hash)
  return { address: receipt.contractAddress as Address, hash, gasUsed: receipt.gasUsed }
}

/** Sends an ordinary transaction from the funder. */
export async function send(devnet: Devnet, to: Address, data: Hex = '0x', value = 0n, gas?: bigint) {
  const hash = await devnet.walletClient.sendTransaction({ to, data, value, gas, ...(await ordinaryFees(devnet)) })
  return mined(devnet, hash)
}

/** Submits a frame transaction and waits for its receipt. */
export async function sendFrameTx(devnet: Devnet, tx: FrameTx): Promise<{ hash: Hex; receipt: FrameReceipt }> {
  const request = devnet.publicClient.request as (args: { method: string; params: unknown[] }) => Promise<unknown>
  const hash = (await request({ method: 'eth_sendRawTransaction', params: [encodeFrameTx(tx)] })) as Hex
  if (hash !== computeTxHash(tx)) throw new Error(`node returned ${hash}, expected ${computeTxHash(tx)}`)

  for (let attempt = 0; attempt < 90; attempt++) {
    const receipt = (await request({ method: 'eth_getTransactionReceipt', params: [hash] })) as FrameReceipt | null
    if (receipt) return { hash, receipt }
    await new Promise((resolve) => setTimeout(resolve, 2_000))
  }
  throw new Error(`no receipt for frame transaction ${hash}`)
}

/** The base fee of the latest block. */
export async function baseFee(devnet: Devnet): Promise<bigint> {
  const block = await devnet.publicClient.getBlock()
  return block.baseFeePerGas ?? 0n
}
