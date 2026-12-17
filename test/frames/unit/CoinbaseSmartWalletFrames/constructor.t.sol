// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {CoinbaseSmartWalletFrames} from "../../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {CoinbaseSmartWalletFramesTest} from "../../lib/CoinbaseSmartWalletFramesTest.sol";

/// @notice The frames implementation's constructor.
contract ConstructorTest is CoinbaseSmartWalletFramesTest {
    /// @notice The implementation cannot be deployed over a helper address with no code.
    /// @dev A call to an address without code succeeds, so a missing helper would not fail loudly later.
    function test_constructor_revert_frameOpsNotDeployed(address frameOpsAddress) public {
        vm.assume(frameOpsAddress.code.length == 0);

        vm.expectRevert(abi.encodeWithSelector(CoinbaseSmartWalletFrames.NotDeployed.selector, frameOpsAddress));
        new CoinbaseSmartWalletFrames(frameOpsAddress, address(passkeyProofVerifier), address(leanSphincsVerifier));
    }

    /// @notice The implementation cannot be deployed over a passkey verifier address with no code.
    /// @dev Without the verifier a passkey owner could never approve a frame transaction.
    function test_constructor_revert_passkeyProofVerifierNotDeployed(address verifierAddress) public {
        vm.assume(verifierAddress.code.length == 0);

        vm.expectRevert(abi.encodeWithSelector(CoinbaseSmartWalletFrames.NotDeployed.selector, verifierAddress));
        new CoinbaseSmartWalletFrames(address(frameOps), verifierAddress, address(leanSphincsVerifier));
    }

    /// @notice The implementation cannot be deployed over a leanSPHINCS verifier address with no code.
    /// @dev A call to an address without code returns no data, so every leanSPHINCS UserOperation would revert.
    function test_constructor_revert_leanSphincsEvmVerifierNotDeployed(address verifierAddress) public {
        vm.assume(verifierAddress.code.length == 0);

        vm.expectRevert(abi.encodeWithSelector(CoinbaseSmartWalletFrames.NotDeployed.selector, verifierAddress));
        new CoinbaseSmartWalletFrames(address(frameOps), address(passkeyProofVerifier), verifierAddress);
    }

    /// @notice The constructor records the helper and the two verifiers, and locks the implementation as v1 does.
    /// @dev The implementation itself must not be initializable.
    function test_constructor_success_setsImmutables() public {
        CoinbaseSmartWalletFrames implementation = new CoinbaseSmartWalletFrames(
            address(frameOps), address(passkeyProofVerifier), address(leanSphincsVerifier)
        );

        assertEq(implementation.FRAME_OPS(), address(frameOps));
        assertEq(implementation.PASSKEY_PROOF_VERIFIER(), address(passkeyProofVerifier));
        assertEq(implementation.LEANSPHINCS_EVM_VERIFIER(), address(leanSphincsVerifier));
        assertEq(implementation.nextOwnerIndex(), 1);
    }
}
