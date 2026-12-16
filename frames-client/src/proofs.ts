// Proof frames: where signatures go in a frame transaction.
//
// A proof frame's data is `key (32) || msg (32) || proof`. A zero `msg` stands for the transaction's
// canonical signature hash. The signature hash leaves each proof out but commits to its length, so
// a proof frame is built with a placeholder of the final length, and filled in after signing.

import { concat, pad, size, toHex, type Address, type Hex } from 'viem'
import { sign } from 'viem/accounts'
import { computeSigHash, Mode, SECP256K1_VERIFIER, type Frame, type FrameTx } from './frameTx'

const SIG_HASH_MESSAGE = pad('0x', { size: 32 })
const PROTOCOL_VERIFIER_ACCESS_GAS = 100n

const SECP256K1_PROOF_LENGTH = 65
const SECP256K1_VERIFIER_GAS = 3_000n

function proofFrame(verifier: Address, key: Hex, proofLength: number, executionGas: bigint): Frame {
  return {
    mode: Mode.PROOF,
    flags: 0,
    target: verifier,
    limits: { execution: executionGas, state: 0n },
    value: 0n,
    data: concat([key, SIG_HASH_MESSAGE, toHex(new Uint8Array(proofLength))]),
  }
}

function withProof(frame: Frame, proof: Hex, proofLength: number): Frame {
  if (size(proof) !== proofLength) throw new Error(`proof is ${size(proof)} bytes, the frame committed to ${proofLength}`)
  return { ...frame, data: concat([`0x${frame.data.slice(2, 2 + 128)}`, proof]) }
}

/** An unsigned proof frame for the protocol's secp256k1 verifier. The claim key is the signer's address. */
export function secp256k1ProofFrame(signer: Address): Frame {
  return proofFrame(
    SECP256K1_VERIFIER,
    pad(signer, { size: 32 }),
    SECP256K1_PROOF_LENGTH,
    PROTOCOL_VERIFIER_ACCESS_GAS + SECP256K1_VERIFIER_GAS,
  )
}

/** Signs the transaction's signature hash and fills the secp256k1 proof frame at `frameIndex` with `v || r || s`. */
export async function signSecp256k1Proof(tx: FrameTx, frameIndex: number, privateKey: Hex): Promise<FrameTx> {
  const signature = await sign({ hash: computeSigHash(tx), privateKey })
  const proof = concat([toHex(signature.yParity ?? 0, { size: 1 }), signature.r, signature.s])
  const frames = tx.frames.map((frame, i) => (i === frameIndex ? withProof(frame, proof, SECP256K1_PROOF_LENGTH) : frame))
  return { ...tx, frames }
}
