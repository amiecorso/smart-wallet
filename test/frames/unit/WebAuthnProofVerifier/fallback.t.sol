// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {WebAuthn} from "webauthn-sol/WebAuthn.sol";

import {CoinbaseSmartWalletFramesTest} from "../../lib/CoinbaseSmartWalletFramesTest.sol";

/// @notice The passkey proof verifier, called the way a proof frame calls it: `key || message || proof`.
contract FallbackTest is CoinbaseSmartWalletFramesTest {
    /// @dev The fixed passkey's public key.
    function _publicKey() internal view returns (uint256 x, uint256 y) {
        return abi.decode(passkeyOwner, (uint256, uint256));
    }

    /// @dev A proof for the fixed passkey over `message`, followed by `paddingLength` zero bytes.
    function _proof(bytes32 message, uint256 paddingLength) internal view returns (bytes memory) {
        (uint256 x, uint256 y) = _publicKey();
        return bytes.concat(abi.encode(x, y, _passkeyAssertion(message)), new bytes(paddingLength));
    }

    function _verify(bytes32 key, bytes32 message, bytes memory proof) internal view returns (bool success) {
        (success,) = address(passkeyProofVerifier).staticcall(bytes.concat(key, message, proof));
    }

    /// @notice Input shorter than a claim is refused.
    /// @dev A proof frame always supplies at least the 64-byte claim.
    function test_fallback_revert_inputShorterThanClaim(bytes memory input) public view {
        vm.assume(input.length < 64);

        (bool success,) = address(passkeyProofVerifier).staticcall(input);

        assertFalse(success);
    }

    /// @notice A valid assertion does not prove a claim for a different key.
    /// @dev The key must name the public key the assertion verifies against.
    function test_fallback_revert_keyDoesNotNamePublicKey(bytes32 key, bytes32 message) public view {
        vm.assume(key != keccak256(passkeyOwner));

        assertFalse(_verify(key, message, _proof(message, 0)));
    }

    /// @notice An assertion over one message does not prove a claim over another.
    /// @dev The message is the WebAuthn challenge, so the claim is bound to what was signed.
    function test_fallback_revert_assertionOverAnotherMessage(bytes32 message, bytes32 otherMessage) public view {
        vm.assume(message != otherMessage);

        assertFalse(_verify(keccak256(passkeyOwner), otherMessage, _proof(message, 0)));
    }

    /// @notice Padding that is not all zero bytes is refused.
    /// @dev Otherwise anyone could rewrite the padding and change the transaction's hash.
    function test_fallback_revert_nonZeroPadding(bytes32 message, uint256 paddingLength, uint256 position, uint8 value)
        public
        view
    {
        paddingLength = bound(paddingLength, 1, 256);
        position = bound(position, 0, paddingLength - 1);
        value = uint8(bound(value, 1, type(uint8).max));
        bytes memory proof = _proof(message, paddingLength);
        proof[proof.length - paddingLength + position] = bytes1(value);

        assertFalse(_verify(keccak256(passkeyOwner), message, proof));
    }

    /// @notice A valid assertion proves the claim, with or without zero padding.
    /// @dev Padding lets a signer fix the proof's length before the assertion exists.
    function test_fallback_success_validAssertion(bytes32 message, uint256 paddingLength) public view {
        paddingLength = bound(paddingLength, 0, 512);

        assertTrue(_verify(keccak256(passkeyOwner), message, _proof(message, paddingLength)));
    }
}
