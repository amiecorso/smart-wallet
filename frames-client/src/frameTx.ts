// EIP-8141 frame transactions: types, encoding, the two hashes and the gas arithmetic.
// Follows ethereum/EIPs at 2a8d5a46622e01fe04eb602965c33fdd1cc6d57f (see docs/frames-prototype/SPEC.md).

import { concat, fromRlp, hexToBigInt, keccak256, size, toRlp, type Address, type Hex } from 'viem'

export const FRAME_TX_TYPE = 0x06

/** Caller of DEFAULT, VERIFY and PROOF frames. */
export const FRAME_ENTRY_POINT: Address = '0x00000000000000000000000000000000000000aa'
export const SECP256K1_VERIFIER: Address = '0x00000000000000000000000000000000000081a1'
export const LEANSPHINCS_VERIFIER: Address = '0x00000000000000000000000000000000000081a3'

export const Mode = { DEFAULT: 0, VERIFY: 1, SENDER: 2, PROOF: 3 } as const
export const Scope = { NONE: 0, PAYMENT: 1, EXECUTION: 2, EXECUTION_AND_PAYMENT: 3 } as const
export const ATOMIC_BATCH_FLAG = 0x4

/** A proof frame's data is `key (32) || msg (32) || proof`. The first 64 bytes are the claim. */
export const PROOF_CLAIM_LENGTH = 64

export type Frame = {
  mode: number
  flags: number
  /** `null` means the transaction's sender. */
  target: Address | null
  /** Gas budgets. They are separate: neither can borrow from the other, or from another frame. */
  limits: { execution: bigint; state: bigint }
  value: bigint
  data: Hex
}

export type FrameTx = {
  chainId: bigint
  nonce: bigint
  sender: Address
  frames: Frame[]
  fees: {
    /** Total wei the transaction may spend on execution, state and blob gas. Not a per-gas price. */
    maxFee: bigint
    maxPriorityFeePerGas: bigint
  }
  blobVersionedHashes: Hex[]
}

// ---------------------------------------------------------------- RLP

type Rlp = Hex | Rlp[]

/** An RLP integer: big-endian with no leading zeros, and the empty string for zero. */
function rlpInt(n: bigint): Hex {
  if (n === 0n) return '0x'
  const hex = n.toString(16)
  return `0x${hex.length % 2 ? '0' : ''}${hex}`
}

function fromRlpInt(hex: Hex): bigint {
  return hex === '0x' ? 0n : hexToBigInt(hex)
}

function frameToRlp(frame: Frame, data: Rlp): Rlp {
  return [
    rlpInt(BigInt(frame.mode)),
    rlpInt(BigInt(frame.flags)),
    frame.target ?? '0x',
    [rlpInt(frame.limits.execution), rlpInt(frame.limits.state)],
    rlpInt(frame.value),
    data,
  ]
}

function payload(tx: FrameTx, frames: Rlp[]): Rlp {
  return [
    rlpInt(tx.chainId),
    [], // nonce_keys: reserved, must be empty
    rlpInt(tx.nonce),
    tx.sender,
    frames,
    [rlpInt(tx.fees.maxFee), rlpInt(tx.fees.maxPriorityFeePerGas)],
    tx.blobVersionedHashes,
  ]
}

function typed(rlp: Rlp): Hex {
  return concat([`0x0${FRAME_TX_TYPE}`, toRlp(rlp)])
}

/** The bytes to pass to `eth_sendRawTransaction`. */
export function encodeFrameTx(tx: FrameTx): Hex {
  return typed(payload(tx, tx.frames.map((frame) => frameToRlp(frame, frame.data))))
}

export function decodeFrameTx(raw: Hex): FrameTx {
  if (!raw.startsWith(`0x0${FRAME_TX_TYPE}`)) throw new Error('not a frame transaction')
  const [chainId, nonceKeys, nonce, sender, frames, fees, blobHashes] = fromRlp(`0x${raw.slice(4)}`, 'hex') as [
    Hex,
    Hex[],
    Hex,
    Address,
    [Hex, Hex, Hex, [Hex, Hex], Hex, Hex][],
    [Hex, Hex],
    Hex[],
  ]
  if (nonceKeys.length !== 0) throw new Error('nonce_keys must be empty')
  return {
    chainId: fromRlpInt(chainId),
    nonce: fromRlpInt(nonce),
    sender,
    frames: frames.map(([mode, flags, target, [execution, state], value, data]) => ({
      mode: Number(fromRlpInt(mode)),
      flags: Number(fromRlpInt(flags)),
      target: target === '0x' ? null : (target as Address),
      limits: { execution: fromRlpInt(execution), state: fromRlpInt(state) },
      value: fromRlpInt(value),
      data,
    })),
    fees: { maxFee: fromRlpInt(fees[0]), maxPriorityFeePerGas: fromRlpInt(fees[1]) },
    blobVersionedHashes: blobHashes,
  }
}

// ---------------------------------------------------------------- hashes

function slice(hex: Hex, start: number, end?: number): Hex {
  return `0x${hex.slice(2 + 2 * start, end === undefined ? undefined : 2 + 2 * end)}`
}

/**
 * The canonical signature hash: what every signer signs, and what `TXPARAM(0x08)` returns.
 *
 * A proof frame's proof is left out and replaced by its length, so a signature does not have to
 * cover itself. The signer must therefore know the length of every proof before signing.
 */
export function computeSigHash(tx: FrameTx): Hex {
  const frames = tx.frames.map((frame) => {
    if (frame.mode !== Mode.PROOF) return frameToRlp(frame, frame.data)
    const claim = slice(frame.data, 0, PROOF_CLAIM_LENGTH)
    const proofLength = BigInt(size(frame.data) - PROOF_CLAIM_LENGTH)
    return frameToRlp(frame, [claim, rlpInt(proofLength)])
  })
  return keccak256(typed(payload(tx, frames)))
}

/** The identifying hash JSON-RPC uses. It binds the signature hash to the proofs. */
export function computeTxHash(tx: FrameTx): Hex {
  const proofDigests = tx.frames
    .filter((frame) => frame.mode === Mode.PROOF)
    .map((frame) => keccak256(slice(frame.data, PROOF_CLAIM_LENGTH)))
  const witnessHash = keccak256(concat(proofDigests))
  return keccak256(typed([computeSigHash(tx), witnessHash]))
}

// ---------------------------------------------------------------- gas

const FRAME_TX_INTRINSIC_COST = 12_000n
const FRAME_TX_PER_FRAME_COST = 475n
const TX_VALUE_COST = 6_000n
const STANDARD_TOKEN_COST = 4n
const FLOOR_GAS_PER_BYTE = 64n

function tokensIn(data: Hex): bigint {
  let tokens = 0n
  for (let i = 2; i < data.length; i += 2) tokens += data.slice(i, i + 2) === '00' ? 1n : 4n
  return tokens
}

/** A proof is priced as if every byte were non-zero, so its cost depends on its length alone. */
function frameDataTokens(frame: Frame): bigint {
  if (frame.mode !== Mode.PROOF) return tokensIn(frame.data)
  const proofBytes = BigInt(size(frame.data) - PROOF_CLAIM_LENGTH)
  return tokensIn(slice(frame.data, 0, PROOF_CLAIM_LENGTH)) + proofBytes * 4n
}

function sum(values: bigint[]): bigint {
  return values.reduce((a, b) => a + b, 0n)
}

/** Charged before any frame runs, in execution gas. Derived from the transaction alone. */
export function intrinsicGas(tx: FrameTx): bigint {
  const dataCost = sum(tx.frames.map((frame) => STANDARD_TOKEN_COST * frameDataTokens(frame)))
  const valueCost = sum(
    tx.frames.map((f) => (f.value > 0n && f.target !== null && f.target.toLowerCase() !== tx.sender.toLowerCase() ? TX_VALUE_COST : 0n)),
  )
  return FRAME_TX_INTRINSIC_COST + BigInt(tx.frames.length) * FRAME_TX_PER_FRAME_COST + dataCost + valueCost
}

/** The most gas the transaction can be charged for: what `max_fee` has to cover. */
export function maxGas(tx: FrameTx): bigint {
  const execution = sum(tx.frames.map((f) => f.limits.execution))
  const state = sum(tx.frames.map((f) => f.limits.state))
  const contentBytes = sum(tx.frames.map((f) => BigInt(size(toRlp(frameToRlp(f, f.data))))))
  const calldataFloorGas = FRAME_TX_INTRINSIC_COST + FLOOR_GAS_PER_BYTE * contentBytes
  const standard = intrinsicGas(tx) + execution + state
  const floored = calldataFloorGas + state
  return standard > floored ? standard : floored
}

/** A `max_fee` that covers `maxGas` at up to `baseFeeMultiple` times the current base fee, plus the full tip. */
export function maxFeeFor(tx: FrameTx, baseFeePerGas: bigint, baseFeeMultiple = 2n): bigint {
  return maxGas(tx) * (baseFeePerGas * baseFeeMultiple + tx.fees.maxPriorityFeePerGas)
}
