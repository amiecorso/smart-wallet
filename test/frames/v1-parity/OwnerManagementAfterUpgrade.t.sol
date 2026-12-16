// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {MultiOwnable} from "../../../src/MultiOwnable.sol";
import {CoinbaseSmartWalletFrames} from "../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {CoinbaseSmartWalletFramesTest} from "../lib/CoinbaseSmartWalletFramesTest.sol";

/// @notice v1's owner management functions on a v1 account that was upgraded to the frames implementation.
contract OwnerManagementAfterUpgradeTest is CoinbaseSmartWalletFramesTest {
    address internal addressOwner = makeAddr("addressOwner");
    CoinbaseSmartWalletFrames internal account;

    function setUp() public override {
        super.setUp();
        account = _createUpgradedAccount(_addressAndPasskeyOwners(addressOwner));
    }

    /// @notice A caller that is neither an owner nor the account cannot add an owner.
    /// @dev v1's `onlyOwner` rule is unchanged by the upgrade.
    function test_addOwnerAddress_revert_unauthorized(address caller, address newOwner) public {
        vm.assume(caller != addressOwner && caller != address(account));

        vm.prank(caller);
        vm.expectRevert(MultiOwnable.Unauthorized.selector);
        account.addOwnerAddress(newOwner);
    }

    /// @notice The last remaining owner cannot be removed with `removeOwnerAtIndex`.
    /// @dev v1's guard against an account with no owners is unchanged by the upgrade.
    function test_removeOwnerAtIndex_revert_lastOwner() public {
        vm.startPrank(address(account));
        account.removeOwnerAtIndex(1, passkeyOwner);

        vm.expectRevert(MultiOwnable.LastOwner.selector);
        account.removeOwnerAtIndex(0, abi.encode(addressOwner));
    }

    /// @notice The account, calling itself, adds an address owner at the next index.
    /// @dev A `SENDER` frame that targets the account reaches it as this self-call.
    function test_addOwnerAddress_success_selfCall(address newOwner) public {
        vm.assume(newOwner != addressOwner);
        uint256 index = account.nextOwnerIndex();

        vm.expectEmit(address(account));
        emit MultiOwnable.AddOwner(index, abi.encode(newOwner));
        vm.prank(address(account));
        account.addOwnerAddress(newOwner);

        assertTrue(account.isOwnerAddress(newOwner));
        assertEq(account.ownerAtIndex(index), abi.encode(newOwner));
        assertEq(account.ownerCount(), 3);
    }

    /// @notice An address owner, calling directly, adds a passkey owner.
    /// @dev Direct calls by address owners keep working after the upgrade.
    function test_addOwnerPublicKey_success_addressOwner(bytes32 x, bytes32 y) public {
        vm.assume(keccak256(abi.encode(x, y)) != keccak256(passkeyOwner));

        vm.prank(addressOwner);
        account.addOwnerPublicKey(x, y);

        assertTrue(account.isOwnerPublicKey(x, y));
        assertEq(account.ownerCount(), 3);
    }

    /// @notice The account, calling itself, removes an owner and leaves its index empty.
    /// @dev Indexes are never reused, so signatures that name an index cannot move to another owner.
    function test_removeOwnerAtIndex_success_selfCall() public {
        vm.expectEmit(address(account));
        emit MultiOwnable.RemoveOwner(0, abi.encode(addressOwner));
        vm.prank(address(account));
        account.removeOwnerAtIndex(0, abi.encode(addressOwner));

        assertFalse(account.isOwnerAddress(addressOwner));
        assertEq(account.ownerAtIndex(0), "");
        assertEq(account.ownerCount(), 1);
        assertEq(account.nextOwnerIndex(), 2);
    }

    /// @notice The only remaining owner is removed with `removeLastOwner`.
    /// @dev v1's explicit path for emptying an account is unchanged by the upgrade.
    function test_removeLastOwner_success_selfCall() public {
        vm.startPrank(address(account));
        account.removeOwnerAtIndex(0, abi.encode(addressOwner));

        account.removeLastOwner(1, passkeyOwner);

        assertEq(account.ownerCount(), 0);
    }
}
