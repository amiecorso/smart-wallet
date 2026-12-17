// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {CoinbaseSmartWalletFrames} from "../../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {CoinbaseSmartWalletFramesTest} from "../../lib/CoinbaseSmartWalletFramesTest.sol";

/// @notice ERC-1271 `isValidSignature` for a leanSPHINCS owner. Address and passkey owners are covered by the v1
///         suite run against an upgraded account (`test/frames/v1-parity`).
contract IsValidSignatureTest is CoinbaseSmartWalletFramesTest {
    /// @dev Index of the leanSPHINCS owner: after the address owner (0) and the passkey (1).
    uint256 internal constant LEANSPHINCS_OWNER_INDEX = 2;

    bytes4 internal constant ERC1271_MAGIC_VALUE = 0x1626ba7e;
    bytes4 internal constant ERC1271_FAILURE_VALUE = 0xffffffff;

    function _accountWithLeanSphincsOwner(bytes memory publicKey) internal returns (CoinbaseSmartWalletFrames account) {
        account = _createUpgradedAccount(_addressAndPasskeyOwners(makeAddr("addressOwner")));
        vm.prank(address(account));
        account.addOwnerLeanSphincs(publicKey);
    }

    /// @notice A leanSPHINCS owner's signature of the account's replay-safe hash is a valid ERC-1271 signature.
    /// @dev v1 binds a signed message to one account and chain through `replaySafeHash`; that is unchanged.
    function test_isValidSignature_success_leanSphincsOwner(
        bytes18 seed,
        bytes18 root,
        bytes32 hash,
        bytes memory signature
    ) public {
        CoinbaseSmartWalletFrames account = _accountWithLeanSphincsOwner(abi.encodePacked(seed, root));
        leanSphincsVerifier.expect({
            seed: bytes32(seed),
            root: bytes32(root),
            messageHead: account.replaySafeHash(hash),
            messageTail: bytes32(0),
            signature: signature
        });

        bytes4 result = account.isValidSignature(hash, _leanSphincsOwnerSignature(LEANSPHINCS_OWNER_INDEX, signature));

        assertEq(result, ERC1271_MAGIC_VALUE);
    }

    /// @notice A leanSPHINCS signature of the raw hash, not the replay-safe hash, is not valid.
    /// @dev Otherwise one signature would be valid for every account that holds the same key.
    function test_isValidSignature_returnsFailure_leanSphincsSignatureOverRawHash(
        bytes18 seed,
        bytes18 root,
        bytes32 hash,
        bytes memory signature
    ) public {
        CoinbaseSmartWalletFrames account = _accountWithLeanSphincsOwner(abi.encodePacked(seed, root));
        leanSphincsVerifier.expect({
            seed: bytes32(seed), root: bytes32(root), messageHead: hash, messageTail: bytes32(0), signature: signature
        });

        bytes4 result = account.isValidSignature(hash, _leanSphincsOwnerSignature(LEANSPHINCS_OWNER_INDEX, signature));

        assertEq(result, ERC1271_FAILURE_VALUE);
    }
}
