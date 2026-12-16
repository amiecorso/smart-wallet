// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {MultiOwnable} from "../../../../src/MultiOwnable.sol";
import {CoinbaseSmartWalletFramesTest} from "../../lib/CoinbaseSmartWalletFramesTest.sol";

/// @notice `frameClaimFor`: which verifier and key prove each owner type.
contract FrameClaimForTest is CoinbaseSmartWalletFramesTest {
    /// @notice Owner bytes of an unknown length have no claim.
    /// @dev Only the three known owner types can approve frame transactions.
    function test_frameClaimFor_revert_unknownOwnerLength(bytes memory owner) public {
        vm.assume(owner.length != 32 && owner.length != 64 && owner.length != 36);

        vm.expectRevert(abi.encodeWithSelector(MultiOwnable.InvalidOwnerBytesLength.selector, owner));
        framesImplementation.frameClaimFor(owner);
    }

    /// @notice An address owner maps to the secp256k1 protocol verifier and its left-padded address.
    /// @dev Matches the key the protocol's secp256k1 verifier attests for.
    function test_frameClaimFor_success_addressOwner(address addressOwner) public view {
        (address verifier, bytes32 key) = framesImplementation.frameClaimFor(abi.encode(addressOwner));

        assertEq(verifier, address(0x81a1));
        assertEq(key, bytes32(uint256(uint160(addressOwner))));
    }

    /// @notice A passkey owner maps to the passkey proof verifier and the hash of its public key.
    /// @dev The key equals `keccak256(abi.encode(x, y))`, which is what the verifier checks.
    function test_frameClaimFor_success_passkeyOwner(uint256 x, uint256 y) public view {
        (address verifier, bytes32 key) = framesImplementation.frameClaimFor(abi.encode(x, y));

        assertEq(verifier, address(passkeyProofVerifier));
        assertEq(key, keccak256(abi.encode(x, y)));
    }

    /// @notice A leanSPHINCS owner maps to the leanSPHINCS protocol verifier and the hash of its public key.
    /// @dev Matches the key the protocol's leanSPHINCS verifier attests for.
    function test_frameClaimFor_success_leanSphincsOwner(bytes32 keyHead, bytes4 keyTail) public view {
        bytes memory leanSphincsKey = abi.encodePacked(keyHead, keyTail);

        (address verifier, bytes32 key) = framesImplementation.frameClaimFor(leanSphincsKey);

        assertEq(verifier, address(0x81a3));
        assertEq(key, keccak256(leanSphincsKey));
    }
}
