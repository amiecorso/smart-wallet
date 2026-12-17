// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {MultiOwnable} from "../../../../src/MultiOwnable.sol";
import {CoinbaseSmartWalletFrames} from "../../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {FrameOps} from "../../../../src/frames/FrameOps.sol";
import {CoinbaseSmartWalletFramesTest} from "../../lib/CoinbaseSmartWalletFramesTest.sol";
import {MockFrameOps} from "../../lib/mocks/MockFrameOps.sol";

/// @notice `approveFrameTransaction`, over a mocked EIP-8141 helper. Real frame transactions run on the devnet.
contract ApproveFrameTransactionTest is CoinbaseSmartWalletFramesTest {
    /// @dev Deploys the compiled `FrameOps.yul`. Its artifact has no ABI, so `deployCode` cannot load it.
    function _deployRealFrameOps() internal returns (address helper) {
        bytes memory creationCode = vm.parseJsonBytes(vm.readFile("out/FrameOps.yul/FrameOps.json"), ".bytecode.object");
        assembly ("memory-safe") {
            helper := create(0, add(creationCode, 0x20), mload(creationCode))
        }
        assertGt(helper.code.length, 0);
    }

    /// @notice Only the EIP-8141 entry point may ask the account to approve.
    /// @dev A `VERIFY` frame's caller is the entry point, so any other caller is not a validation frame.
    function test_approveFrameTransaction_revert_notEntryPoint(address caller, uint256 ownerKey, uint256 ownerIndex)
        public
    {
        vm.assume(caller != FRAME_ENTRY_POINT);
        CoinbaseSmartWalletFrames account =
            _createUpgradedAccount(_addressAndPasskeyOwners(vm.addr(_boundPrivateKey(ownerKey))));

        vm.prank(caller);
        vm.expectRevert(MultiOwnable.Unauthorized.selector);
        account.approveFrameTransaction(ownerIndex);
    }

    /// @notice An index with no owner cannot approve.
    /// @dev Covers indexes past the end and indexes whose owner was removed.
    function test_approveFrameTransaction_revert_noOwnerAtIndex(uint256 ownerKey, uint256 ownerIndex) public {
        CoinbaseSmartWalletFrames account =
            _createUpgradedAccount(_addressAndPasskeyOwners(vm.addr(_boundPrivateKey(ownerKey))));
        ownerIndex = bound(ownerIndex, account.nextOwnerIndex(), type(uint256).max);

        vm.prank(FRAME_ENTRY_POINT);
        vm.expectRevert(abi.encodeWithSelector(MultiOwnable.NoOwnerAtIndex.selector, ownerIndex));
        account.approveFrameTransaction(ownerIndex);
    }

    /// @notice The account does not approve when the transaction proves no claim for the named owner.
    /// @dev This is the signature check: without a proven claim the owner did not sign.
    function test_approveFrameTransaction_revert_ownerClaimNotProven(uint256 ownerKey) public {
        CoinbaseSmartWalletFrames account =
            _createUpgradedAccount(_addressAndPasskeyOwners(vm.addr(_boundPrivateKey(ownerKey))));

        vm.prank(FRAME_ENTRY_POINT);
        vm.expectRevert(abi.encodeWithSelector(CoinbaseSmartWalletFrames.OwnerClaimNotProven.selector, 0));
        account.approveFrameTransaction(0);
    }

    /// @notice A claim proven for one owner does not approve under another owner's index.
    /// @dev The index selects which claim is checked, so it cannot be pointed at a different owner.
    function test_approveFrameTransaction_revert_claimProvenForAnotherOwner(uint256 ownerKey) public {
        address addressOwner = vm.addr(_boundPrivateKey(ownerKey));
        CoinbaseSmartWalletFrames account = _createUpgradedAccount(_addressAndPasskeyOwners(addressOwner));
        frameOps.proveClaim(account.SECP256K1_VERIFIER(), bytes32(uint256(uint160(addressOwner))));

        vm.prank(FRAME_ENTRY_POINT);
        vm.expectRevert(abi.encodeWithSelector(CoinbaseSmartWalletFrames.OwnerClaimNotProven.selector, 1));
        account.approveFrameTransaction(1);
    }

    /// @notice Outside a frame transaction the real helper's instructions halt and the account reverts.
    /// @dev Uses the compiled `FrameOps.yul`, whose opcodes this EVM does not define.
    function test_approveFrameTransaction_revert_notFrameTransaction(uint256 ownerKey) public {
        address realFrameOps = _deployRealFrameOps();
        framesImplementation =
            new CoinbaseSmartWalletFrames(realFrameOps, address(passkeyProofVerifier), address(leanSphincsVerifier));
        CoinbaseSmartWalletFrames account =
            _createUpgradedAccount(_addressAndPasskeyOwners(vm.addr(_boundPrivateKey(ownerKey))));

        vm.prank(FRAME_ENTRY_POINT);
        vm.expectRevert(FrameOps.FrameOpFailed.selector);
        account.approveFrameTransaction(0);
    }

    /// @notice The account reverts when the protocol refuses the approval.
    /// @dev `APPROVE` reverts, for example, when the frame's flags allow no scope.
    function test_approveFrameTransaction_revert_approvalRefused(uint256 ownerKey) public {
        MockFrameOps refusingFrameOps = new MockFrameOps({approveReverts: true});
        framesImplementation = new CoinbaseSmartWalletFrames(
            address(refusingFrameOps), address(passkeyProofVerifier), address(leanSphincsVerifier)
        );
        address addressOwner = vm.addr(_boundPrivateKey(ownerKey));
        CoinbaseSmartWalletFrames account = _createUpgradedAccount(_addressAndPasskeyOwners(addressOwner));
        refusingFrameOps.proveClaim(account.SECP256K1_VERIFIER(), bytes32(uint256(uint160(addressOwner))));

        vm.prank(FRAME_ENTRY_POINT);
        vm.expectRevert(FrameOps.FrameOpFailed.selector);
        account.approveFrameTransaction(0);
    }

    /// @notice An address owner approves through a secp256k1 claim keyed by its address.
    /// @dev Checks that the account asks the protocol's secp256k1 verifier about the left-padded address.
    function test_approveFrameTransaction_success_addressOwner(uint256 ownerKey) public {
        address addressOwner = vm.addr(_boundPrivateKey(ownerKey));
        CoinbaseSmartWalletFrames account = _createUpgradedAccount(_addressAndPasskeyOwners(addressOwner));
        frameOps.proveClaim(address(0x81a1), bytes32(uint256(uint160(addressOwner))));

        vm.expectEmit(address(account));
        emit MockFrameOps.Approved(address(account));
        vm.prank(FRAME_ENTRY_POINT);
        account.approveFrameTransaction(0);
    }

    /// @notice A passkey owner approves through a claim from the passkey proof verifier, keyed by the key's hash.
    /// @dev Checks that the account trusts only the verifier fixed at deployment for passkeys.
    function test_approveFrameTransaction_success_passkeyOwner(uint256 ownerKey) public {
        CoinbaseSmartWalletFrames account =
            _createUpgradedAccount(_addressAndPasskeyOwners(vm.addr(_boundPrivateKey(ownerKey))));
        frameOps.proveClaim(address(passkeyProofVerifier), keccak256(passkeyOwner));

        vm.expectEmit(address(account));
        emit MockFrameOps.Approved(address(account));
        vm.prank(FRAME_ENTRY_POINT);
        account.approveFrameTransaction(1);
    }

    /// @notice A leanSPHINCS owner approves through a claim from the protocol's leanSPHINCS verifier, keyed by the
    ///         hash of its public key.
    /// @dev The quantum-safe path: the account never sees the signature, only the claim.
    function test_approveFrameTransaction_success_leanSphincsOwner(uint256 ownerKey, bytes32 keySeed) public {
        CoinbaseSmartWalletFrames account =
            _createUpgradedAccount(_addressAndPasskeyOwners(vm.addr(_boundPrivateKey(ownerKey))));
        bytes memory leanSphincsKey = abi.encodePacked(keySeed, bytes4(keccak256(abi.encode(keySeed))));
        vm.prank(address(account));
        account.addOwnerLeanSphincs(leanSphincsKey);
        frameOps.proveClaim(address(0x81a3), keccak256(leanSphincsKey));

        vm.expectEmit(address(account));
        emit MockFrameOps.Approved(address(account));
        vm.prank(FRAME_ENTRY_POINT);
        account.approveFrameTransaction(2);
    }
}
