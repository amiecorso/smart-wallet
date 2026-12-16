// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {WebAuthn} from "webauthn-sol/WebAuthn.sol";

/// @title WebAuthn Proof Verifier
///
/// @notice Contract verifier for EIP-8141 proof frames that proves a passkey signed a message. Experimental: not
///         audited and not for production use.
///
/// @dev A proof frame calls the verifier with `key || message || proof` and no selector. The claim
///      `(this verifier, key, message)` holds if and only if the call succeeds.
///
/// @author Coinbase (https://github.com/coinbase/smart-wallet)
contract WebAuthnProofVerifier {
    /// @dev Byte length of the claim that leads the input: `key (32) || message (32)`.
    uint256 private constant CLAIM_LENGTH = 64;

    /// @notice Thrown when the input does not prove the claim.
    error InvalidProof();

    /// @notice Succeeds when `proof` is a WebAuthn assertion over `message` by the passkey that `key` names.
    ///
    /// @dev The input is `key || message || proof`, where `key` is `keccak256(abi.encode(x, y))` for the passkey's
    ///      public key and `proof` is `abi.encode(x, y, WebAuthn.WebAuthnAuth)` followed by any number of zero
    ///      bytes. The padding lets a signer fix the proof's length before the assertion exists.
    /// @dev Reverts with `InvalidProof` when the input is shorter than a claim.
    /// @dev Reverts when `proof` does not ABI-decode.
    /// @dev Reverts with `InvalidProof` when `proof` is not the canonical encoding followed only by zero bytes.
    /// @dev Reverts with `InvalidProof` when `key` does not name the public key in `proof`.
    /// @dev Reverts with `InvalidProof` when the assertion is not valid for `message`.
    fallback() external {
        bytes calldata input = msg.data;
        if (input.length < CLAIM_LENGTH) revert InvalidProof();

        bytes32 key = bytes32(input[:32]);
        bytes32 message = bytes32(input[32:CLAIM_LENGTH]);
        bytes calldata proof = input[CLAIM_LENGTH:];

        (uint256 x, uint256 y, WebAuthn.WebAuthnAuth memory auth) =
            abi.decode(proof, (uint256, uint256, WebAuthn.WebAuthnAuth));

        if (!_isCanonicalWithZeroPadding({proof: proof, canonical: abi.encode(x, y, auth)})) revert InvalidProof();
        if (keccak256(abi.encode(x, y)) != key) revert InvalidProof();

        bool valid = WebAuthn.verify({challenge: abi.encode(message), requireUV: false, webAuthnAuth: auth, x: x, y: y});
        if (!valid) revert InvalidProof();
    }

    /// @notice Returns whether `proof` is exactly `canonical` followed only by zero bytes.
    ///
    /// @param proof     The proof bytes as received.
    /// @param canonical The ABI encoding of the values decoded from `proof`.
    ///
    /// @return `true` if `proof` has no other encoding of those values and no non-zero padding.
    function _isCanonicalWithZeroPadding(bytes calldata proof, bytes memory canonical) private pure returns (bool) {
        if (proof.length < canonical.length) return false;
        if (keccak256(proof[:canonical.length]) != keccak256(canonical)) return false;

        bytes calldata padding = proof[canonical.length:];
        return keccak256(padding) == keccak256(new bytes(padding.length));
    }
}
