// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

/// @notice Stands in for `FrameOps.yul`, whose EIP-8141 instructions Foundry cannot execute. It answers the same
///         two operations from configured state instead of from a frame transaction.
contract MockFrameOps {
    /// @notice Emitted in place of `APPROVE`. Under `DELEGATECALL` the calling account emits it.
    event Approved(address account);

    /// @dev Whether the approve operation reverts, as `APPROVE` does when the protocol refuses it.
    bool private immutable APPROVE_REVERTS;

    /// @dev Claims over the signature hash that the mocked transaction proves.
    mapping(address verifier => mapping(bytes32 key => bool proven)) private _provenClaims;

    constructor(bool approveReverts) {
        APPROVE_REVERTS = approveReverts;
    }

    /// @notice Marks the claim `(verifier, key, signature hash)` as proven by the mocked transaction.
    function proveClaim(address verifier, bytes32 key) external {
        _provenClaims[verifier][key] = true;
    }

    fallback(bytes calldata input) external returns (bytes memory) {
        uint256 operation = abi.decode(input[:32], (uint256));

        if (operation == 1) {
            (, address verifier, bytes32 key) = abi.decode(input, (uint256, address, bytes32));
            return abi.encode(_provenClaims[verifier][key]);
        }

        if (operation == 2 && !APPROVE_REVERTS) {
            emit Approved(address(this));
            return "";
        }

        revert();
    }
}
