// Writes what a script did to docs/frames-prototype/evidence/<network>/, so a reader can check it.

import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { size, type Hex } from 'viem'
import type { Devnet, FrameReceipt } from './devnet'
import { computeSigHash, encodeFrameTx, intrinsicGas, maxGas, Mode, type FrameTx } from './frameTx'

const EVIDENCE_ROOT = join(import.meta.dir, '..', '..', 'docs', 'frames-prototype', 'evidence')
const MODE_NAMES = ['DEFAULT', 'VERIFY', 'SENDER', 'PROOF']

/** A frame transaction as JSON, with long proofs cut to their first bytes. */
export function describeFrameTx(tx: FrameTx) {
  return {
    chainId: tx.chainId.toString(),
    sender: tx.sender,
    nonce: tx.nonce.toString(),
    maxFeeWei: tx.fees.maxFee.toString(),
    maxPriorityFeePerGasWei: tx.fees.maxPriorityFeePerGas.toString(),
    frames: tx.frames.map((frame, index) => ({
      index,
      mode: MODE_NAMES[frame.mode],
      flags: frame.flags,
      target: frame.target ?? '(sender)',
      executionGasLimit: frame.limits.execution.toString(),
      stateGasLimit: frame.limits.state.toString(),
      value: frame.value.toString(),
      dataBytes: size(frame.data),
      data: frame.mode === Mode.PROOF && frame.data.length > 400 ? `${frame.data.slice(0, 400)}…` : frame.data,
    })),
  }
}

/** The record of a mined frame transaction. Throws unless every frame succeeded. */
export function frameTxRecord(tx: FrameTx, hash: Hex, receipt: FrameReceipt) {
  const statuses = receipt.frameReceipts.map((frame) => Number(frame.status))
  if (statuses.some((status) => status !== 1)) throw new Error(`frame transaction ${hash}: frame statuses ${statuses}`)
  return {
    transactionHash: hash,
    signatureHash: computeSigHash(tx),
    encodedBytes: size(encodeFrameTx(tx)),
    intrinsicGas: intrinsicGas(tx),
    maxGas: maxGas(tx),
    transaction: describeFrameTx(tx),
    receipt,
  }
}

export function saveEvidence(devnet: Devnet, name: string, content: object) {
  const directory = join(EVIDENCE_ROOT, devnet.chain.name)
  mkdirSync(directory, { recursive: true })
  const record = {
    network: devnet.chain.name,
    chainId: devnet.chainId.toString(),
    client: devnet.clientVersion,
    recordedAt: new Date().toISOString(),
    ...content,
  }
  const path = join(directory, `${name}.json`)
  writeFileSync(path, JSON.stringify(record, (_, value) => (typeof value === 'bigint' ? value.toString() : value), 2) + '\n')
  console.log(`saved ${path}`)
}
