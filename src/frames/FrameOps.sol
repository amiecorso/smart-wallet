// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

/// @title FrameOps
///
/// @notice Solidity access to the EIP-8141 frame-transaction instructions, through the `FrameOps.yul` helper.
///
/// @author Coinbase
library FrameOps {
    /// @notice Caller of `DEFAULT`, `VERIFY` and `PROOF` frames (EIP-8141 `ENTRY_POINT`).
    address internal constant ENTRY_POINT = address(0xaa);

    /// @dev Helper operation: whether a proof frame proves `(verifier, key, canonical signature hash)`.
    uint256 private constant OP_HAS_SIG_HASH_CLAIM = 1;

    /// @dev Helper operation: `APPROVE` with every scope the current frame allows.
    uint256 private constant OP_APPROVE = 2;

    /// @notice A helper call failed.
    error FrameOpFailed();

    /// @notice Returns whether a proof frame of this transaction proves the claim
    ///         `(verifier, key, canonical signature hash)`.
    ///
    /// @dev Reverts with `FrameOpFailed` when the transaction is not a frame transaction.
    ///
    /// @param helper   The deployed `FrameOps.yul` helper.
    /// @param verifier The proof frame's verifier: a protocol verifier or a verifier contract.
    /// @param key      The key the verifier attests for, as the verifier defines it.
    ///
    /// @return `true` if the claim is proven.
    function hasSigHashClaim(address helper, address verifier, bytes32 key) internal view returns (bool) {
        (bool success, bytes memory result) = helper.staticcall(abi.encode(OP_HAS_SIG_HASH_CLAIM, verifier, key));
        if (!success || result.length != 32) revert FrameOpFailed();
        return abi.decode(result, (bool));
    }

    /// @notice Approves the transaction for the calling account, with every scope the current frame allows.
    ///
    /// @dev Reverts with `FrameOpFailed` when the transaction is not a frame transaction, the current frame allows
    ///      no scope, the calling account is not the frame's target, or the protocol refuses the approval.
    ///
    /// @param helper The deployed `FrameOps.yul` helper.
    function approve(address helper) internal {
        (bool success,) = helper.delegatecall(abi.encode(OP_APPROVE));
        if (!success) revert FrameOpFailed();
    }
}
