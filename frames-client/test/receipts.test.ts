// The same frame's gas, as each client on hegota-devnet-0 (and a local ethrex node) reports it.
// Shapes copied from docs/frames-prototype/evidence/hegota-devnet-0/05-receipt-shapes.json.
import { expect, test } from 'bun:test'
import { frameGasUsed, type FrameReceiptEntry } from '../src/devnet'

const shapes: Record<string, FrameReceiptEntry> = {
  'besu and erigon': { status: '0x1', gasUsed: ['0x6f24', '0x2fd00'], logs: [] },
  reth: { status: '0x1', gasUsed: '0x36c24', executionGasUsed: '0x6f24', stateGasUsed: '0x2fd00', logs: [] },
  nimbus: { status: '0x1', gasUsed: '0x6f24', stateGasUsed: '0x2fd00', logs: [] },
  ethrex: { status: '0x1', executionGasUsed: '0x6f24', stateGasUsed: '0x2fd00', logs: [] },
}

for (const [client, entry] of Object.entries(shapes)) {
  test(`frame gas from a ${client} receipt`, () => {
    expect(frameGasUsed(entry)).toEqual({ execution: 28_452n, state: 195_840n })
  })
}

test('frame gas from an unrecognized receipt', () => {
  expect(() => frameGasUsed({ status: '0x1', logs: [] })).toThrow('unrecognized frame receipt')
})
