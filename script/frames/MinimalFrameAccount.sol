// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {FrameOps} from "../../src/frames/FrameOps.sol";

/// @title Minimal Frame Account
///
/// @notice The smallest account that approves an EIP-8141 frame transaction through `FrameOps`: one secp256k1
///         owner, no storage. Used to check the opcode helper on a devnet. Experimental.
///
/// @author Coinbase (https://github.com/coinbase/smart-wallet)
contract MinimalFrameAccount {
    /// @notice EIP-8141 protocol verifier for secp256k1 signatures.
    address public constant SECP256K1_VERIFIER = address(0x81a1);

    /// @notice Helper contract that executes the EIP-8141 instructions (`FrameOps.yul`).
    address public immutable FRAME_OPS;

    /// @notice The address whose signature approves this account's transactions.
    address public immutable OWNER;

    /// @notice Thrown when the transaction has no proof frame proving the owner signed it.
    error OwnerClaimNotProven();

    constructor(address frameOps, address owner) payable {
        FRAME_OPS = frameOps;
        OWNER = owner;
    }

    /// @notice Approves the frame transaction when called by a `VERIFY` frame and the owner signed it. Any other
    ///         call is a plain transfer.
    ///
    /// @dev Reverts with `FrameOpFailed` when the caller is the EIP-8141 entry point but the transaction is not a
    ///      frame transaction, or the protocol refuses the approval.
    /// @dev Reverts with `OwnerClaimNotProven` when no proof frame proves the owner's secp256k1 claim.
    fallback() external payable {
        if (msg.sender != FrameOps.ENTRY_POINT) return;

        bool ownerSigned = FrameOps.hasSigHashClaim({
            helper: FRAME_OPS, verifier: SECP256K1_VERIFIER, key: bytes32(uint256(uint160(OWNER)))
        });
        if (!ownerSigned) revert OwnerClaimNotProven();

        FrameOps.approve(FRAME_OPS);
    }
}
