// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {CoinbaseSmartWallet} from "../../../../src/CoinbaseSmartWallet.sol";
import {MultiOwnable} from "../../../../src/MultiOwnable.sol";
import {CoinbaseSmartWalletFrames} from "../../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {CoinbaseSmartWalletFramesTest} from "../../lib/CoinbaseSmartWalletFramesTest.sol";
import {MockNextImplementation, MockOtherStorageImplementation} from "../../lib/mocks/MockUpgradeTargets.sol";

/// @notice Upgrades out of the frames implementation: the checks that reject an unsafe target.
contract UpgradeToAndCallTest is CoinbaseSmartWalletFramesTest {
    address internal addressOwner = makeAddr("addressOwner");
    CoinbaseSmartWalletFrames internal account;
    MockNextImplementation internal nextImplementation;

    function setUp() public override {
        super.setUp();
        account = _createUpgradedAccount(_addressAndPasskeyOwners(addressOwner));
        nextImplementation =
            new MockNextImplementation(address(frameOps), address(passkeyProofVerifier), address(leanSphincsVerifier));
    }

    /// @notice Only an owner or the account itself may upgrade.
    /// @dev An upgrade replaces all of the account's code.
    function test_upgradeToAndCall_revert_unauthorized(address caller) public {
        vm.assume(caller != addressOwner && caller != address(account));

        vm.prank(caller);
        vm.expectRevert(MultiOwnable.Unauthorized.selector);
        account.upgradeToAndCall(address(nextImplementation), "");
    }

    /// @notice An address with no code is refused as an upgrade target.
    /// @dev An account pointed at no code would accept every call and do nothing.
    function test_upgradeToAndCall_revert_implementationHasNoCode(address target) public {
        vm.assume(target.code.length == 0);

        vm.prank(address(account));
        vm.expectRevert(abi.encodeWithSelector(CoinbaseSmartWallet.InvalidImplementation.selector, target));
        account.upgradeToAndCall(target, "");
    }

    /// @notice An implementation that does not declare an owner storage location is refused.
    /// @dev The v1 implementation is such a target, so the account cannot be downgraded.
    function test_upgradeToAndCall_revert_implementationDeclaresNoOwnerStorage() public {
        address v1Implementation = factory.implementation();

        vm.prank(address(account));
        vm.expectRevert(
            abi.encodeWithSelector(CoinbaseSmartWalletFrames.IncompatibleOwnerStorage.selector, v1Implementation)
        );
        account.upgradeToAndCall(v1Implementation, "");
    }

    /// @notice An implementation that declares a different owner storage location is refused.
    /// @dev Such an implementation would read an empty owner set and strand the account.
    function test_upgradeToAndCall_revert_implementationDeclaresOtherOwnerStorage(bytes32 location) public {
        vm.assume(location != account.ownerStorageLocation());
        address target = address(new MockOtherStorageImplementation(location));

        vm.prank(address(account));
        vm.expectRevert(abi.encodeWithSelector(CoinbaseSmartWalletFrames.IncompatibleOwnerStorage.selector, target));
        account.upgradeToAndCall(target, "");
    }

    /// @notice An upgrade whose initializer removes an owner is reverted.
    /// @dev The owner set after the initializer must equal the owner set before the upgrade.
    function test_upgradeToAndCall_revert_initializerRemovesOwner() public {
        bytes memory removal =
            abi.encodeCall(MockNextImplementation.initializeRemovingOwner, (0, abi.encode(addressOwner)));

        vm.prank(address(account));
        vm.expectRevert(CoinbaseSmartWalletFrames.OwnersChangedDuringUpgrade.selector);
        account.upgradeToAndCall(address(nextImplementation), removal);

        assertEq(account.implementation(), address(framesImplementation));
        assertTrue(account.isOwnerAddress(addressOwner));
    }

    /// @notice An upgrade whose initializer adds an owner is reverted.
    /// @dev A new owner slipped in by an initializer would have full control of the account.
    function test_upgradeToAndCall_revert_initializerAddsOwner(address newOwner) public {
        vm.assume(newOwner != addressOwner);
        bytes memory addition = abi.encodeCall(MockNextImplementation.initializeAddingOwner, (abi.encode(newOwner)));

        vm.prank(address(account));
        vm.expectRevert(CoinbaseSmartWalletFrames.OwnersChangedDuringUpgrade.selector);
        account.upgradeToAndCall(address(nextImplementation), addition);

        assertFalse(account.isOwnerAddress(newOwner));
    }

    /// @notice An upgrade to a compatible implementation, with no initializer, keeps every owner.
    /// @dev The happy path of the three checks.
    function test_upgradeToAndCall_success_compatibleImplementation() public {
        bytes32 ownersBefore = _ownerSnapshot(account);

        vm.prank(address(account));
        account.upgradeToAndCall(address(nextImplementation), "");

        assertEq(account.implementation(), address(nextImplementation));
        assertEq(_ownerSnapshot(account), ownersBefore);
    }

    /// @notice An upgrade whose initializer leaves owners alone runs the initializer and keeps every owner.
    /// @dev The owner check must not block initializers in general.
    function test_upgradeToAndCall_success_initializerLeavesOwners(uint256 value) public {
        bytes32 ownersBefore = _ownerSnapshot(account);

        vm.expectEmit(address(account));
        emit MockNextImplementation.InitializerRan(value);
        vm.prank(addressOwner);
        account.upgradeToAndCall(
            address(nextImplementation), abi.encodeCall(MockNextImplementation.initializeWithoutOwnerChange, (value))
        );

        assertEq(account.implementation(), address(nextImplementation));
        assertEq(_ownerSnapshot(account), ownersBefore);
    }
}
