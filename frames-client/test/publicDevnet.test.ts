// Re-encodes a frame transaction that hegota-devnet-0 mined and checks that this encoder derives the hash the
// network reported. The fixture is the transaction as `eth_getTransactionByHash` returned it.
import { expect, test } from 'bun:test'
import { size } from 'viem'
import { computeTxHash, encodeFrameTx, intrinsicGas, maxGas, type FrameTx } from '../src/frameTx'
import fixture from '../fixtures/hegota-devnet-0-frame-tx.json'

type RpcFrame = { mode: string; flags: string; target?: `0x${string}`; executionGas: string; stateGas: string; value: string; data: `0x${string}` }

const tx: FrameTx = {
  chainId: BigInt(fixture.chainId),
  nonce: BigInt(fixture.nonce),
  sender: fixture.from as `0x${string}`,
  frames: (fixture.frames as RpcFrame[]).map((frame) => ({
    mode: Number(frame.mode),
    flags: Number(frame.flags),
    target: frame.target ?? null,
    limits: { execution: BigInt(frame.executionGas), state: BigInt(frame.stateGas) },
    value: BigInt(frame.value),
    data: frame.data,
  })),
  fees: { maxFee: BigInt(fixture.maxFee), maxPriorityFeePerGas: BigInt(fixture.maxPriorityFeePerGas) },
  blobVersionedHashes: [],
}

test('a transaction mined on hegota-devnet-0 hashes to the hash the network reported', () => {
  expect(computeTxHash(tx)).toBe(fixture.hash as `0x${string}`)
})

test('the gas arithmetic reproduces the gas the network charged it', () => {
  // The node reports `gas` as the transaction's maximum gas, and charged all of it: the calldata floor bound.
  expect(maxGas(tx)).toBe(BigInt(fixture.gas))
  expect(intrinsicGas(tx)).toBeLessThan(maxGas(tx))
  expect(size(encodeFrameTx(tx))).toBeGreaterThan(5_746)
})
