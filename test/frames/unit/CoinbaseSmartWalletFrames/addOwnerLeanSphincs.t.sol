// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {MultiOwnable} from "../../../../src/MultiOwnable.sol";
import {CoinbaseSmartWalletFrames} from "../../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {CoinbaseSmartWalletFramesTest} from "../../lib/CoinbaseSmartWalletFramesTest.sol";

/// @notice `addOwnerLeanSphincs`, and removal of the owner it adds.
contract AddOwnerLeanSphincsTest is CoinbaseSmartWalletFramesTest {
    address internal addressOwner = makeAddr("addressOwner");
    CoinbaseSmartWalletFrames internal account;

    function setUp() public override {
        super.setUp();
        account = _createUpgradedAccount(_addressAndPasskeyOwners(addressOwner));
    }

    /// @notice Only an owner or the account itself may add a leanSPHINCS owner.
    /// @dev Adding an owner hands over full control of the account.
    function test_addOwnerLeanSphincs_revert_unauthorized(address caller, bytes32 keyHead, bytes4 keyTail) public {
        vm.assume(caller != addressOwner && caller != address(account));

        vm.prank(caller);
        vm.expectRevert(MultiOwnable.Unauthorized.selector);
        account.addOwnerLeanSphincs(abi.encodePacked(keyHead, keyTail));
    }

    /// @notice A key that is not 36 bytes long is refused.
    /// @dev The length is how the account tells a leanSPHINCS owner from an address or a passkey.
    function test_addOwnerLeanSphincs_revert_invalidLength(bytes memory publicKey) public {
        vm.assume(publicKey.length != 36);

        vm.prank(address(account));
        vm.expectRevert(
            abi.encodeWithSelector(
                CoinbaseSmartWalletFrames.InvalidLeanSphincsPublicKeyLength.selector, publicKey.length
            )
        );
        account.addOwnerLeanSphincs(publicKey);
    }

    /// @notice The same key cannot be added twice.
    /// @dev Keeps one index per owner, as v1 does for its owner types.
    function test_addOwnerLeanSphincs_revert_alreadyOwner(bytes32 keyHead, bytes4 keyTail) public {
        bytes memory publicKey = abi.encodePacked(keyHead, keyTail);
        vm.startPrank(address(account));
        account.addOwnerLeanSphincs(publicKey);

        vm.expectRevert(abi.encodeWithSelector(MultiOwnable.AlreadyOwner.selector, publicKey));
        account.addOwnerLeanSphincs(publicKey);
    }

    /// @notice The account, calling itself, adds a leanSPHINCS owner at the next index.
    /// @dev A `SENDER` frame or a UserOperation reaches the account as a self-call.
    function test_addOwnerLeanSphincs_success_selfCall(bytes32 keyHead, bytes4 keyTail) public {
        bytes memory publicKey = abi.encodePacked(keyHead, keyTail);
        uint256 index = account.nextOwnerIndex();
        uint256 ownerCount = account.ownerCount();

        vm.expectEmit(address(account));
        emit MultiOwnable.AddOwner(index, publicKey);
        vm.prank(address(account));
        account.addOwnerLeanSphincs(publicKey);

        assertEq(account.ownerAtIndex(index), publicKey);
        assertTrue(account.isOwnerBytes(publicKey));
        assertEq(account.ownerCount(), ownerCount + 1);
        assertEq(account.nextOwnerIndex(), index + 1);
    }

    /// @notice An address owner, calling directly, adds a leanSPHINCS owner.
    /// @dev v1 lets an address owner manage owners without a UserOperation; that is unchanged.
    function test_addOwnerLeanSphincs_success_addressOwner(bytes32 keyHead, bytes4 keyTail) public {
        bytes memory publicKey = abi.encodePacked(keyHead, keyTail);

        vm.prank(addressOwner);
        account.addOwnerLeanSphincs(publicKey);

        assertTrue(account.isOwnerBytes(publicKey));
    }

    /// @notice A leanSPHINCS owner is removed with v1's `removeOwnerAtIndex`.
    /// @dev The new owner type needs no removal function of its own.
    function test_removeOwnerAtIndex_success_leanSphincsOwner(bytes32 keyHead, bytes4 keyTail) public {
        bytes memory publicKey = abi.encodePacked(keyHead, keyTail);
        uint256 index = account.nextOwnerIndex();
        vm.startPrank(address(account));
        account.addOwnerLeanSphincs(publicKey);

        vm.expectEmit(address(account));
        emit MultiOwnable.RemoveOwner(index, publicKey);
        account.removeOwnerAtIndex(index, publicKey);

        assertFalse(account.isOwnerBytes(publicKey));
        assertEq(account.ownerAtIndex(index), "");
        assertEq(account.ownerCount(), 2);
    }
}
