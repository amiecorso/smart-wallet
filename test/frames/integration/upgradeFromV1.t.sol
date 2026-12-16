// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {UserOperation} from "account-abstraction/interfaces/UserOperation.sol";
import {UUPSUpgradeable} from "solady/utils/UUPSUpgradeable.sol";

import {CoinbaseSmartWallet} from "../../../src/CoinbaseSmartWallet.sol";
import {CoinbaseSmartWalletFrames} from "../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {MockTarget} from "../../mocks/MockTarget.sol";
import {CoinbaseSmartWalletFramesTest} from "../lib/CoinbaseSmartWalletFramesTest.sol";

/// @notice A v1 account created by the v1 factory moves to the frames implementation and keeps working.
contract UpgradeFromV1Test is CoinbaseSmartWalletFramesTest {
    /// @notice A v1 implementation refuses an upgrade target with no code.
    /// @dev v1 runs this upgrade, so this is the check that protects the first step.
    function test_upgradeFromV1_revert_implementationHasNoCode(uint256 ownerKey, address target) public {
        vm.assume(target.code.length == 0);
        assumeNotPrecompile(target);
        address addressOwner = vm.addr(_boundPrivateKey(ownerKey));
        CoinbaseSmartWallet account = _createV1Account(_addressAndPasskeyOwners(addressOwner));

        vm.prank(addressOwner);
        vm.expectRevert(UUPSUpgradeable.UpgradeFailed.selector);
        account.upgradeToAndCall(target, "");
    }

    /// @notice The upgrade writes one storage slot: the ERC-1967 implementation slot.
    /// @dev Owners stay where v1 put them, so there is no migration step and no half-finished state.
    function test_upgradeFromV1_success_writesOnlyImplementationSlot(uint256 ownerKey) public {
        address addressOwner = vm.addr(_boundPrivateKey(ownerKey));
        CoinbaseSmartWallet account = _createV1Account(_addressAndPasskeyOwners(addressOwner));

        vm.record();
        vm.prank(addressOwner);
        account.upgradeToAndCall(address(framesImplementation), "");
        (, bytes32[] memory writes) = vm.accesses(address(account));

        assertEq(writes.length, 1);
        assertEq(writes[0], IMPLEMENTATION_SLOT);
        assertEq(account.implementation(), address(framesImplementation));
    }

    /// @notice Every owner, index and counter reads the same after the upgrade as before it.
    /// @dev The frames implementation reads v1's owner storage at the same location with the same layout.
    function test_upgradeFromV1_success_preservesOwners(uint256 ownerKey, address[] memory extraOwners) public {
        address addressOwner = vm.addr(_boundPrivateKey(ownerKey));
        CoinbaseSmartWallet account = _createV1Account(_addressAndPasskeyOwners(addressOwner));
        vm.startPrank(addressOwner);
        for (uint256 i; i < extraOwners.length && i < 8; i++) {
            if (!account.isOwnerAddress(extraOwners[i])) account.addOwnerAddress(extraOwners[i]);
        }
        account.removeOwnerAtIndex(1, passkeyOwner);
        vm.stopPrank();
        bytes32 ownersBefore = _ownerSnapshot(account);

        CoinbaseSmartWalletFrames upgraded = _upgradeToFrames(account);

        assertEq(_ownerSnapshot(upgraded), ownersBefore);
        assertEq(upgraded.ownerStorageLocation(), 0x97e2c6aad4ce5d562ebfaa00db6b9e0fb66ea5d8162ed5b243f51a2e03086f00);
    }

    /// @notice An ERC-1271 signature made before the upgrade is still valid after it.
    /// @dev The EIP-712 domain and `replaySafeHash` are unchanged, so integrators see the same account.
    function test_upgradeFromV1_success_erc1271SignatureStaysValid(uint256 ownerKey, bytes32 hash) public {
        ownerKey = _boundPrivateKey(ownerKey);
        CoinbaseSmartWallet account = _createV1Account(_addressAndPasskeyOwners(vm.addr(ownerKey)));
        bytes32 replaySafeHash = account.replaySafeHash(hash);
        bytes memory signature = _addressOwnerSignature({ownerIndex: 0, privateKey: ownerKey, hash: replaySafeHash});
        assertEq(account.isValidSignature(hash, signature), bytes4(0x1626ba7e));

        CoinbaseSmartWalletFrames upgraded = _upgradeToFrames(account);

        assertEq(upgraded.replaySafeHash(hash), replaySafeHash);
        assertEq(upgraded.isValidSignature(hash, signature), bytes4(0x1626ba7e));
    }

    /// @notice After the upgrade, an address owner still drives the account through an ERC-4337 UserOperation.
    /// @dev Goes through the real EntryPoint v0.6 bytecode: validation, then execution.
    function test_upgradeFromV1_success_userOperationStillExecutes(uint256 ownerKey, bytes32 payload) public {
        ownerKey = _boundPrivateKey(ownerKey);
        CoinbaseSmartWalletFrames account = _createUpgradedAccount(_addressAndPasskeyOwners(vm.addr(ownerKey)));
        MockTarget target = new MockTarget();
        UserOperation memory userOp = _userOp(
            address(account),
            abi.encodeCall(
                CoinbaseSmartWallet.execute, (address(target), 0, abi.encodeCall(target.setData, (abi.encode(payload))))
            )
        );
        userOp.signature =
            _addressOwnerSignature({ownerIndex: 0, privateKey: ownerKey, hash: ENTRY_POINT.getUserOpHash(userOp)});

        _handleOp(userOp);

        assertEq(target.datahash(), keccak256(abi.encode(payload)));
    }

    /// @notice One passkey signature that names no chain upgrades the account and adds a leanSPHINCS owner.
    /// @dev v1's replayable path allows `upgradeToAndCall`, so the same signed UserOperation can be submitted on
    ///      every chain where the account and the implementation have the same addresses.
    function test_upgradeFromV1_success_replayableUserOpAddsLeanSphincsOwner(
        bytes32 keyHead,
        bytes4 keyTail,
        uint64 otherChainId
    ) public {
        vm.assume(otherChainId != block.chainid && otherChainId != 0);
        bytes memory leanSphincsKey = abi.encodePacked(keyHead, keyTail);
        CoinbaseSmartWallet account = _createV1Account(_passkeyOnlyOwners());
        bytes[] memory selfCalls = new bytes[](1);
        selfCalls[0] = abi.encodeCall(
            UUPSUpgradeable.upgradeToAndCall,
            (
                address(framesImplementation),
                abi.encodeCall(CoinbaseSmartWalletFrames.addOwnerLeanSphincs, (leanSphincsKey))
            )
        );
        UserOperation memory userOp =
            _userOp(address(account), abi.encodeCall(CoinbaseSmartWallet.executeWithoutChainIdValidation, (selfCalls)));
        userOp.nonce = ENTRY_POINT.getNonce(address(account), uint192(account.REPLAYABLE_NONCE_KEY()));
        userOp.signature = _passkeyOwnerSignature({ownerIndex: 0, hash: account.getUserOpHashWithoutChainId(userOp)});

        vm.chainId(otherChainId);
        _handleOp(userOp);

        CoinbaseSmartWalletFrames upgraded = CoinbaseSmartWalletFrames(payable(address(account)));
        assertEq(upgraded.implementation(), address(framesImplementation));
        assertEq(upgraded.ownerAtIndex(1), leanSphincsKey);
    }

    /// @notice A passkey-only v1 account upgrades and adds a leanSPHINCS owner with one passkey signature.
    /// @dev The only first step open to a passkey-only account: a UserOperation, because v1 code cannot approve a
    ///      frame transaction. The new owner is added by the upgrade's initialization call.
    function test_upgradeFromV1_success_passkeyOnlyAccountAddsLeanSphincsOwner(bytes32 keyHead, bytes4 keyTail) public {
        bytes memory leanSphincsKey = abi.encodePacked(keyHead, keyTail);
        CoinbaseSmartWallet account = _createV1Account(_passkeyOnlyOwners());
        bytes memory upgrade = abi.encodeCall(
            UUPSUpgradeable.upgradeToAndCall,
            (
                address(framesImplementation),
                abi.encodeCall(CoinbaseSmartWalletFrames.addOwnerLeanSphincs, (leanSphincsKey))
            )
        );
        UserOperation memory userOp =
            _userOp(address(account), abi.encodeCall(CoinbaseSmartWallet.execute, (address(account), 0, upgrade)));
        userOp.signature = _passkeyOwnerSignature({ownerIndex: 0, hash: ENTRY_POINT.getUserOpHash(userOp)});

        _handleOp(userOp);

        CoinbaseSmartWalletFrames upgraded = CoinbaseSmartWalletFrames(payable(address(account)));
        assertEq(upgraded.implementation(), address(framesImplementation));
        assertEq(upgraded.ownerAtIndex(0), passkeyOwner);
        assertEq(upgraded.ownerAtIndex(1), leanSphincsKey);
        assertEq(upgraded.ownerCount(), 2);
    }
}
