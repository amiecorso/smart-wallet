// The Coinbase Smart Wallet on a devnet: the contracts it needs, v1 accounts, ERC-4337 UserOperations
// and frame transactions.

import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import {
  concat,
  encodeAbiParameters,
  encodeFunctionData,
  keccak256,
  parseEventLogs,
  toHex,
  type Abi,
  type Address,
  type Hex,
} from 'viem'
import { sign } from 'viem/accounts'
import { artifact, baseFee, deploy, deployBytecode, PRIORITY_FEE_PER_GAS, send, type Devnet } from './devnet'
import { maxFeeFor, Mode, Scope, type Frame, type FrameTx } from './frameTx'
import { signLeanSphincs } from './proofs'
import { passkeyAssertion, WEBAUTHN_AUTH_ABI, type Passkey } from './webauthn'

export const ENTRY_POINT_V06: Address = '0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789'
const CREATE2_DEPLOYER: Address = '0x4e59b44847b379578588920cA78FbF26c0B4956C'

/** Calldata of the mainnet transaction that created EntryPoint v0.6 through the CREATE2 deployer: `salt || initCode`. */
const ENTRY_POINT_CREATE2_INPUT = readFileSync(
  join(import.meta.dir, '..', 'fixtures', 'entrypoint-v0.6-create2-input.hex'),
  'utf8',
).trim() as Hex

/**
 * Creation bytecode of the leanSPHINCS EVM verifier, built from `vendor/lean-sphincs` with its own compiler
 * settings. The wallet calls it to check a leanSPHINCS owner's signature on a UserOperation.
 */
const LEANSPHINCS_VERIFIER_CREATION_CODE = readFileSync(
  join(import.meta.dir, '..', '..', 'vendor', 'lean-sphincs', 'LeanSphincs.creation.hex'),
  'utf8',
).trim() as Hex

export const walletAbi = artifact('CoinbaseSmartWalletFrames.sol').abi
export const leanSphincsVerifierAbi = artifact('ILeanSphincsVerifier.sol').abi
const factoryAbi = artifact('CoinbaseSmartWalletFactory.sol').abi
export const entryPointAbi = artifact('IEntryPoint.sol').abi
export const targetAbi = artifact('MockTarget.sol').abi

export const gasMeterAbi = artifact('GasMeter.sol').abi

export type Stack = Awaited<ReturnType<typeof deployContracts>>

/** Identifies the bytecode a stack was deployed from, so a cached stack is not reused after a contract changes. */
const BUILD_ID = keccak256(
  concat([
    artifact('CoinbaseSmartWallet.sol').bytecode,
    artifact('CoinbaseSmartWalletFactory.sol').bytecode,
    artifact('FrameOps.yul').bytecode,
    artifact('WebAuthnProofVerifier.sol').bytecode,
    LEANSPHINCS_VERIFIER_CREATION_CODE,
    artifact('CoinbaseSmartWalletFrames.sol').bytecode,
  ]),
)

/**
 * The wallet's contracts on this chain. Deploys them on first use and remembers the addresses in `.cache/`,
 * because the two wallet implementations cost about 60 million gas to deploy. Deploys them again when the
 * contracts have changed since.
 */
export async function deployStack(devnet: Devnet): Promise<Stack> {
  const cacheDirectory = join(import.meta.dir, '..', '.cache')
  const cachePath = join(cacheDirectory, `stack-${devnet.chainId}.json`)
  if (existsSync(cachePath)) {
    const cached = JSON.parse(readFileSync(cachePath, 'utf8'), (key, value) =>
      typeof value === 'string' && /^\d+n$/.test(value) ? BigInt(value.slice(0, -1)) : value,
    ) as Stack
    const stillDeployed = await devnet.publicClient.getCode({ address: cached.framesImplementation })
    if (stillDeployed && cached.buildId === BUILD_ID) return cached
  }
  const stack = await deployContracts(devnet)
  mkdirSync(cacheDirectory, { recursive: true })
  writeFileSync(cachePath, JSON.stringify(stack, (_, value) => (typeof value === 'bigint' ? `${value}n` : value), 2))
  return stack
}

async function deployContracts(devnet: Devnet) {
  let entryPointDeployment: Hex | null = null
  if (!(await devnet.publicClient.getCode({ address: ENTRY_POINT_V06 }))) {
    entryPointDeployment = (await send(devnet, CREATE2_DEPLOYER, ENTRY_POINT_CREATE2_INPUT)).transactionHash
    if (!(await devnet.publicClient.getCode({ address: ENTRY_POINT_V06 }))) throw new Error('EntryPoint v0.6 did not deploy')
  }

  const v1Implementation = await deploy(devnet, 'CoinbaseSmartWallet.sol')
  const factory = await deploy(devnet, 'CoinbaseSmartWalletFactory.sol', [v1Implementation.address])
  const frameOps = await deploy(devnet, 'FrameOps.yul')
  const passkeyProofVerifier = await deploy(devnet, 'WebAuthnProofVerifier.sol')
  const leanSphincsEvmVerifier = await deployBytecode(devnet, LEANSPHINCS_VERIFIER_CREATION_CODE)
  const framesImplementation = await deploy(devnet, 'CoinbaseSmartWalletFrames.sol', [
    frameOps.address,
    passkeyProofVerifier.address,
    leanSphincsEvmVerifier.address,
  ])
  const gasMeter = await deploy(devnet, 'GasMeter.sol')

  return {
    buildId: BUILD_ID,
    entryPoint: ENTRY_POINT_V06,
    entryPointDeployment,
    v1Implementation: v1Implementation.address,
    factory: factory.address,
    frameOps: frameOps.address,
    passkeyProofVerifier: passkeyProofVerifier.address,
    leanSphincsEvmVerifier: leanSphincsEvmVerifier.address,
    framesImplementation: framesImplementation.address,
    gasMeter: gasMeter.address,
    deploymentGas: {
      v1Implementation: v1Implementation.gasUsed,
      framesImplementation: framesImplementation.gasUsed,
      frameOps: frameOps.gasUsed,
      passkeyProofVerifier: passkeyProofVerifier.gasUsed,
      leanSphincsEvmVerifier: leanSphincsEvmVerifier.gasUsed,
    },
  }
}

/** Creates a v1 account through the v1 factory and funds it. */
export async function createV1Account(devnet: Devnet, stack: Stack, owners: Hex[], salt: bigint, funding: bigint) {
  const address = (await devnet.publicClient.readContract({
    address: stack.factory,
    abi: factoryAbi,
    functionName: 'getAddress',
    args: [owners, salt],
  })) as Address
  const data = encodeFunctionData({ abi: factoryAbi, functionName: 'createAccount', args: [owners, salt] })
  const receipt = await send(devnet, stack.factory, data, funding)
  return { address, hash: receipt.transactionHash }
}

export function read<T>(devnet: Devnet, address: Address, abi: Abi, functionName: string, args: unknown[] = []): Promise<T> {
  return devnet.publicClient.readContract({ address, abi, functionName, args }) as Promise<T>
}

/** The account's implementation and its indexed owner set. */
export async function accountState(devnet: Devnet, account: Address) {
  const nextOwnerIndex = await read<bigint>(devnet, account, walletAbi, 'nextOwnerIndex')
  const owners: Hex[] = []
  for (let i = 0n; i < nextOwnerIndex; i++) owners.push(await read<Hex>(devnet, account, walletAbi, 'ownerAtIndex', [i]))
  return {
    implementation: await read<Address>(devnet, account, walletAbi, 'implementation'),
    ownerCount: await read<bigint>(devnet, account, walletAbi, 'ownerCount'),
    ownersByIndex: owners.map((owner) => (owner === '0x' ? '(removed)' : owner)),
  }
}

export function walletCall(functionName: string, args: unknown[] = []): Hex {
  return encodeFunctionData({ abi: walletAbi, functionName, args })
}

// ---------------------------------------------------------------- ERC-4337

export type UserOperation = {
  sender: Address
  nonce: bigint
  initCode: Hex
  callData: Hex
  callGasLimit: bigint
  verificationGasLimit: bigint
  preVerificationGas: bigint
  maxFeePerGas: bigint
  maxPriorityFeePerGas: bigint
  paymasterAndData: Hex
  signature: Hex
}

/** An unsigned v0.6 UserOperation and the hash its owner signs. The account pays from its own balance. */
export async function buildUserOp(devnet: Devnet, stack: Stack, sender: Address, callData: Hex) {
  const feePerGas = (await baseFee(devnet)) * 2n + PRIORITY_FEE_PER_GAS
  const userOp: UserOperation = {
    sender,
    nonce: await read<bigint>(devnet, stack.entryPoint, entryPointAbi, 'getNonce', [sender, 0n]),
    initCode: '0x',
    callData,
    callGasLimit: 2_000_000n,
    verificationGasLimit: 1_000_000n,
    preVerificationGas: 100_000n,
    maxFeePerGas: feePerGas,
    maxPriorityFeePerGas: feePerGas,
    paymasterAndData: '0x',
    signature: '0x',
  }
  const hash = await read<Hex>(devnet, stack.entryPoint, entryPointAbi, 'getUserOpHash', [userOp])
  return { userOp, hash }
}

const SIGNATURE_WRAPPER_ABI = [
  { type: 'tuple', components: [{ name: 'ownerIndex', type: 'uint256' }, { name: 'signatureData', type: 'bytes' }] },
] as const

function signatureWrapper(ownerIndex: bigint, signatureData: Hex): Hex {
  return encodeAbiParameters(SIGNATURE_WRAPPER_ABI, [{ ownerIndex, signatureData }])
}

/** A v1 wallet signature by an address owner: `r || s || v`. */
export async function addressOwnerSignature(ownerIndex: bigint, privateKey: Hex, hash: Hex): Promise<Hex> {
  const signature = await sign({ hash, privateKey })
  return signatureWrapper(ownerIndex, concat([signature.r, signature.s, toHex(27 + (signature.yParity ?? 0), { size: 1 })]))
}

/** A v1 wallet signature by a passkey owner: an ABI-encoded WebAuthn assertion. */
export function passkeyOwnerSignature(ownerIndex: bigint, passkey: Passkey, hash: Hex): Hex {
  return signatureWrapper(ownerIndex, encodeAbiParameters([WEBAUTHN_AUTH_ABI], [passkeyAssertion(passkey, hash)]))
}

/**
 * A wallet signature by a leanSPHINCS owner: the raw signature of `hash || 0x00000000`. The wallet checks
 * it with the leanSPHINCS EVM verifier, since a UserOperation has no proof frame.
 */
export function leanSphincsOwnerSignature(ownerIndex: bigint, seed: Hex, hash: Hex): Hex {
  return signatureWrapper(ownerIndex, signLeanSphincs(seed, hash))
}

/** Submits one UserOperation through the EntryPoint, with the funder as the bundler. */
export async function handleUserOp(devnet: Devnet, stack: Stack, userOp: UserOperation) {
  const data = encodeFunctionData({ abi: entryPointAbi, functionName: 'handleOps', args: [[userOp], devnet.funder.address] })
  const receipt = await send(devnet, stack.entryPoint, data, 0n, 8_000_000n)
  const [event] = parseEventLogs({ abi: entryPointAbi, eventName: 'UserOperationEvent', logs: receipt.logs }) as unknown as {
    args: { success: boolean; actualGasUsed: bigint }
  }[]
  if (!event?.args.success) throw new Error(`UserOperation in ${receipt.transactionHash} did not execute`)
  return { hash: receipt.transactionHash, transactionGasUsed: receipt.gasUsed, userOpGasUsed: event.args.actualGasUsed }
}

// ---------------------------------------------------------------- frame transactions

export type FrameCall = {
  /** `null` calls the account itself, e.g. to change owners. */
  to: Address | null
  data?: Hex
  value?: bigint
  executionGas: bigint
  /** 97,920 gas for each new storage slot the call fills (64 bytes at 1,530 gas per byte). */
  stateGas: bigint
}

/**
 * Execution gas for the wallet's VERIFY frame: proxy, owner lookup, claim check and APPROVE. It uses about
 * 19,000. The public mempool allows 100,000 across the proof frames and this frame together.
 */
const VERIFY_EXECUTION_GAS = 40_000n

/**
 * An unsigned frame transaction from a wallet: the owner's proof frame, the wallet's VERIFY frame,
 * then one SENDER frame per call. The fee budget is set, so the result is ready to sign.
 */
export async function walletFrameTx(
  devnet: Devnet,
  account: Address,
  ownerIndex: bigint,
  proof: Frame,
  calls: FrameCall[],
): Promise<FrameTx> {
  const unpriced: FrameTx = {
    chainId: devnet.chainId,
    nonce: BigInt(await devnet.publicClient.getTransactionCount({ address: account })),
    sender: account,
    frames: [
      proof,
      {
        mode: Mode.VERIFY,
        flags: Scope.EXECUTION_AND_PAYMENT,
        target: null,
        limits: { execution: VERIFY_EXECUTION_GAS, state: 0n },
        value: 0n,
        data: walletCall('approveFrameTransaction', [ownerIndex]),
      },
      ...calls.map((call) => ({
        mode: Mode.SENDER,
        flags: 0,
        target: call.to,
        limits: { execution: call.executionGas, state: call.stateGas },
        value: call.value ?? 0n,
        data: call.data ?? '0x',
      })),
    ],
    fees: { maxFee: 0n, maxPriorityFeePerGas: PRIORITY_FEE_PER_GAS },
    blobVersionedHashes: [],
  }
  return { ...unpriced, fees: { ...unpriced.fees, maxFee: maxFeeFor(unpriced, await baseFee(devnet)) } }
}
