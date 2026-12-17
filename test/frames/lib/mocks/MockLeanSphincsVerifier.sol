// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

/// @notice Stands in for the `LeanSphincs` verifier. It accepts exactly the call set with `expect` and rejects
///         every other, so a test can check what the account passes without a real signature.
contract MockLeanSphincsVerifier {
    /// @dev Hash of the arguments of the one call this mock accepts.
    bytes32 private _expectedCall;

    /// @notice Sets the one call that `verify` accepts.
    function expect(bytes32 seed, bytes32 root, bytes32 messageHead, bytes32 messageTail, bytes memory signature)
        external
    {
        _expectedCall = keccak256(abi.encode(seed, root, messageHead, messageTail, signature));
    }

    /// @notice Returns whether the arguments are exactly those set with `expect`.
    function verify(bytes32 seed, bytes32 root, bytes32 messageHead, bytes32 messageTail, bytes calldata signature)
        external
        view
        returns (bool)
    {
        return keccak256(abi.encode(seed, root, messageHead, messageTail, signature)) == _expectedCall;
    }
}
