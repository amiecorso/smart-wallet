// Checks the encoder and both hashes against the test vectors published with EIP-8141.
import { expect, test } from 'bun:test'
import { computeSigHash, computeTxHash, decodeFrameTx, encodeFrameTx } from '../src/frameTx'
import vectors from '../../docs/frames-prototype/spec/transaction-hash-vectors-at-2a8d5a4.json'

for (const vector of vectors as { name: string; rawTransaction: `0x${string}`; sigHash: string; txHash: string }[]) {
  test(`EIP-8141 hash vector: ${vector.name}`, () => {
    const tx = decodeFrameTx(vector.rawTransaction)
    expect(encodeFrameTx(tx)).toBe(vector.rawTransaction)
    expect(computeSigHash(tx)).toBe(vector.sigHash)
    expect(computeTxHash(tx)).toBe(vector.txHash)
  })
}
