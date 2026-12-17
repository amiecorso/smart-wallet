// Proof frames: where signatures go in a frame transaction.
//
// A proof frame's data is `key (32) || msg (32) || proof`. A zero `msg` stands for the transaction's
// canonical signature hash. The signature hash leaves each proof out but commits to its length, so
// a proof frame is built with a placeholder of the final length, and filled in after signing.

import { join } from 'node:path'
import { concat, encodeAbiParameters, keccak256, pad, size, toHex, type Address, type Hex } from 'viem'
import { sign } from 'viem/accounts'
import { computeSigHash, LEANSPHINCS_VERIFIER, Mode, SECP256K1_VERIFIER, type Frame, type FrameTx } from './frameTx'
import { passkeyAssertion, WEBAUTHN_AUTH_ABI, type Passkey } from './webauthn'

const SIG_HASH_MESSAGE = pad('0x', { size: 32 })
const PROTOCOL_VERIFIER_ACCESS_GAS = 100n

const SECP256K1_PROOF_LENGTH = 65
const SECP256K1_VERIFIER_GAS = 3_000n

const LEANSPHINCS_PUBLIC_KEY_LENGTH = 36
const LEANSPHINCS_SIGNATURE_LENGTH = 5_646
const LEANSPHINCS_PROOF_LENGTH = LEANSPHINCS_PUBLIC_KEY_LENGTH + LEANSPHINCS_SIGNATURE_LENGTH
const LEANSPHINCS_VERIFIER_GAS = 21_200n

/**
 * Length every passkey proof is padded to. A WebAuthn assertion varies in length with the client data
 * the browser writes, and the signature hash commits to the proof's length before the assertion exists.
 */
export const PASSKEY_PROOF_LENGTH = 640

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
  return replaceFrame(tx, frameIndex, (frame) => withProof(frame, proof, SECP256K1_PROOF_LENGTH))
}

function replaceFrame(tx: FrameTx, frameIndex: number, replace: (frame: Frame) => Frame): FrameTx {
  return { ...tx, frames: tx.frames.map((frame, i) => (i === frameIndex ? replace(frame) : frame)) }
}

// ---------------------------------------------------------------- leanSPHINCS

/** An unsigned proof frame for the protocol's leanSPHINCS verifier. The claim key is the hash of the public key. */
export function leanSphincsProofFrame(publicKey: Hex): Frame {
  if (size(publicKey) !== LEANSPHINCS_PUBLIC_KEY_LENGTH) throw new Error('a leanSPHINCS public key is 36 bytes')
  return proofFrame(
    LEANSPHINCS_VERIFIER,
    keccak256(publicKey),
    LEANSPHINCS_PROOF_LENGTH,
    PROTOCOL_VERIFIER_ACCESS_GAS + LEANSPHINCS_VERIFIER_GAS,
  )
}

function leanSphincsTool(command: 'pubkey' | 'sign', seed: Hex, message?: Hex): Hex {
  const tool = join(import.meta.dir, '..', 'tools', 'leansphincs.py')
  const result = Bun.spawnSync(['python3', tool, command, seed, ...(message ? [message] : [])], { env: process.env })
  if (result.exitCode !== 0) throw new Error(`leansphincs.py ${command} failed: ${result.stderr.toString()}`)
  return result.stdout.toString().trim() as Hex
}

export function leanSphincsPublicKey(seed: Hex): Hex {
  return leanSphincsTool('pubkey', seed)
}

/**
 * The leanSPHINCS signature of a 32-byte hash. The scheme signs 36-byte messages: the hash followed by
 * four zero bytes, for a frame transaction's signature hash and for a UserOperation hash alike.
 */
export function signLeanSphincs(seed: Hex, hash: Hex): Hex {
  return leanSphincsTool('sign', seed, concat([hash, '0x00000000']))
}

/**
 * Signs the transaction's signature hash with leanSPHINCS and fills the proof frame at `frameIndex` with
 * `publicKey || signature`.
 */
export function signLeanSphincsProof(tx: FrameTx, frameIndex: number, seed: Hex): FrameTx {
  const proof = concat([leanSphincsPublicKey(seed), signLeanSphincs(seed, computeSigHash(tx))])
  return replaceFrame(tx, frameIndex, (frame) => withProof(frame, proof, LEANSPHINCS_PROOF_LENGTH))
}

// ---------------------------------------------------------------- passkeys

/**
 * An unsigned proof frame for a passkey, checked by the `WebAuthnProofVerifier` contract at `verifier`.
 * `executionGas` covers the verifier's cold access and its code. A proof frame is charged its whole budget.
 */
export function passkeyProofFrame(verifier: Address, passkey: Passkey, executionGas: bigint): Frame {
  return proofFrame(verifier, passkey.claimKey, PASSKEY_PROOF_LENGTH, executionGas)
}

/** The passkey proof for `message`: `abi.encode(x, y, assertion)`, padded with zero bytes to the fixed length. */
export function passkeyProof(passkey: Passkey, message: Hex): Hex {
  const encoded = encodeAbiParameters(
    [{ type: 'uint256' }, { type: 'uint256' }, WEBAUTHN_AUTH_ABI],
    [passkey.x, passkey.y, passkeyAssertion(passkey, message)],
  )
  if (size(encoded) > PASSKEY_PROOF_LENGTH) throw new Error(`assertion needs ${size(encoded)} bytes, more than the fixed proof length`)
  return pad(encoded, { dir: 'right', size: PASSKEY_PROOF_LENGTH })
}

/** Has the passkey sign the transaction's signature hash and fills the proof frame at `frameIndex`. */
export function signPasskeyProof(tx: FrameTx, frameIndex: number, passkey: Passkey): FrameTx {
  const proof = passkeyProof(passkey, computeSigHash(tx))
  return replaceFrame(tx, frameIndex, (frame) => withProof(frame, proof, PASSKEY_PROOF_LENGTH))
}
