// A software passkey: P-256 keys and WebAuthn assertions in the shape the v1 wallet verifies.

import { p256 } from '@noble/curves/p256'
import { sha256 } from '@noble/hashes/sha256'
import { bytesToHex, concat, encodeAbiParameters, hexToBytes, keccak256, stringToBytes, type Hex } from 'viem'

/** Authenticator data with the user-present and user-verified flags set and a zero signature counter. */
const AUTHENTICATOR_DATA: Hex = '0x49960de5880e8c687434170f6476605b8fe4aeb9a28632c7995cf3ba831d97630500000000'

const CLIENT_DATA_PREFIX = '{"type":"webauthn.get","challenge":"'
const CLIENT_DATA_SUFFIX = '","origin":"https://sign.coinbase.com","crossOrigin":false}'

export const WEBAUTHN_AUTH_ABI = {
  type: 'tuple',
  components: [
    { name: 'authenticatorData', type: 'bytes' },
    { name: 'clientDataJSON', type: 'string' },
    { name: 'challengeIndex', type: 'uint256' },
    { name: 'typeIndex', type: 'uint256' },
    { name: 'r', type: 'uint256' },
    { name: 's', type: 'uint256' },
  ],
} as const

export type Passkey = { privateKey: Hex; x: bigint; y: bigint; ownerBytes: Hex; claimKey: Hex }

export function passkeyFromPrivateKey(privateKey: Hex): Passkey {
  const uncompressed = p256.getPublicKey(hexToBytes(privateKey), false)
  const x = BigInt(bytesToHex(uncompressed.slice(1, 33)))
  const y = BigInt(bytesToHex(uncompressed.slice(33, 65)))
  const ownerBytes = encodeAbiParameters([{ type: 'uint256' }, { type: 'uint256' }], [x, y])
  return { privateKey, x, y, ownerBytes, claimKey: keccak256(ownerBytes) }
}

export function generatePasskey(): Passkey {
  return passkeyFromPrivateKey(bytesToHex(p256.utils.randomPrivateKey()))
}

/** A WebAuthn assertion over a 32-byte challenge, as a `WebAuthn.WebAuthnAuth` struct. */
export function passkeyAssertion(passkey: Passkey, challenge: Hex) {
  const clientDataJSON = CLIENT_DATA_PREFIX + Buffer.from(hexToBytes(challenge)).toString('base64url') + CLIENT_DATA_SUFFIX
  const clientDataHash = bytesToHex(sha256(stringToBytes(clientDataJSON)))
  const signedHash = sha256(hexToBytes(concat([AUTHENTICATOR_DATA, clientDataHash])))
  const signature = p256.sign(signedHash, hexToBytes(passkey.privateKey), { lowS: true })
  return {
    authenticatorData: AUTHENTICATOR_DATA,
    clientDataJSON,
    challengeIndex: BigInt(CLIENT_DATA_PREFIX.indexOf('"challenge"')),
    typeIndex: BigInt(CLIENT_DATA_PREFIX.indexOf('"type"')),
    r: signature.r,
    s: signature.s,
  }
}
