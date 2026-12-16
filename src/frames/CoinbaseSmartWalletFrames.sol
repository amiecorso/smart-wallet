// SPDX-License-Identifier: MIT
pragma solidity 0.8.23;

import {CoinbaseSmartWallet} from "../CoinbaseSmartWallet.sol";
import {MultiOwnableStorage} from "../MultiOwnable.sol";
import {FrameOps} from "./FrameOps.sol";

/// @title Coinbase Smart Wallet, frames prototype
///
/// @notice A Coinbase Smart Wallet implementation that can also send EIP-8141 frame transactions and hold a
///         leanSPHINCS owner. Experimental: not audited and not for production use.
///
/// @author Coinbase (https://github.com/coinbase/smart-wallet)
contract CoinbaseSmartWalletFrames is CoinbaseSmartWallet {
    /// @notice EIP-8141 protocol verifier for secp256k1 signatures. Its claim key is the signer address.
    address public constant SECP256K1_VERIFIER = address(0x81a1);

    /// @notice EIP-8141 protocol verifier for leanSPHINCS signatures. Its claim key is `keccak256(publicKey)`.
    address public constant LEANSPHINCS_VERIFIER = address(0x81a3);

    /// @notice Byte length of an owner that is an ABI-encoded Ethereum address.
    uint256 public constant ADDRESS_OWNER_LENGTH = 32;

    /// @notice Byte length of an owner that is a passkey public key, `x || y`.
    uint256 public constant PASSKEY_OWNER_LENGTH = 64;

    /// @notice Byte length of an owner that is a leanSPHINCS public key.
    uint256 public constant LEANSPHINCS_OWNER_LENGTH = 36;

    /// @notice Helper contract that executes the EIP-8141 instructions (`FrameOps.yul`).
    address public immutable FRAME_OPS;

    /// @notice Verifier contract whose proof-frame claims this account accepts for passkey owners. Its claim key is
    ///         `keccak256(x || y)`.
    address public immutable PASSKEY_PROOF_VERIFIER;

    /// @notice Thrown when a constructor argument has no deployed code.
    error NotDeployed(address account);

    /// @notice Thrown when the transaction has no proof frame proving that the owner at `ownerIndex` signed it.
    error OwnerClaimNotProven(uint256 ownerIndex);

    /// @notice Thrown when a leanSPHINCS public key is not `LEANSPHINCS_OWNER_LENGTH` bytes long.
    error InvalidLeanSphincsPublicKeyLength(uint256 length);

    /// @notice Thrown when an upgrade target does not declare this implementation's owner storage location.
    error IncompatibleOwnerStorage(address implementation);

    /// @notice Thrown when an upgrade's initialization call changed the owner set.
    error OwnersChangedDuringUpgrade();

    /// @notice Sets the EIP-8141 helper and the passkey proof verifier.
    ///
    /// @dev Reverts with `NotDeployed` when either address has no code.
    ///
    /// @param frameOps             The deployed `FrameOps.yul` helper.
    /// @param passkeyProofVerifier The deployed `WebAuthnProofVerifier`.
    constructor(address frameOps, address passkeyProofVerifier) {
        if (frameOps.code.length == 0) revert NotDeployed(frameOps);
        if (passkeyProofVerifier.code.length == 0) revert NotDeployed(passkeyProofVerifier);

        FRAME_OPS = frameOps;
        PASSKEY_PROOF_VERIFIER = passkeyProofVerifier;
    }

    /// @notice Approves the current frame transaction when the owner at `ownerIndex` signed it. Called by a `VERIFY`
    ///         frame that targets this account.
    ///
    /// @dev Reverts with `Unauthorized` when the caller is not the EIP-8141 entry point.
    /// @dev Reverts with `NoOwnerAtIndex` when there is no owner at `ownerIndex`.
    /// @dev Reverts with `InvalidOwnerBytesLength` when the owner is of an unknown type.
    /// @dev Reverts with `FrameOpFailed` when the transaction is not a frame transaction.
    /// @dev Reverts with `OwnerClaimNotProven` when no proof frame proves the owner's claim over the transaction's
    ///      signature hash.
    /// @dev Reverts with `FrameOpFailed` when the protocol refuses the approval.
    ///
    /// @param ownerIndex Index of the owner whose signature the transaction carries in a proof frame.
    function approveFrameTransaction(uint256 ownerIndex) external virtual {
        if (msg.sender != FrameOps.ENTRY_POINT) revert Unauthorized();

        bytes memory owner = ownerAtIndex(ownerIndex);
        if (owner.length == 0) revert NoOwnerAtIndex(ownerIndex);

        (address verifier, bytes32 key) = frameClaimFor(owner);
        if (!FrameOps.hasSigHashClaim({helper: FRAME_OPS, verifier: verifier, key: key})) {
            revert OwnerClaimNotProven(ownerIndex);
        }

        FrameOps.approve(FRAME_OPS);
    }

    /// @notice Adds a leanSPHINCS public key as an owner.
    ///
    /// @dev Reverts with `Unauthorized` when the caller is neither an owner nor this account.
    /// @dev Reverts with `InvalidLeanSphincsPublicKeyLength` when `publicKey` is not `LEANSPHINCS_OWNER_LENGTH`
    ///      bytes long.
    /// @dev Reverts with `AlreadyOwner` when `publicKey` is already an owner.
    ///
    /// @param publicKey The leanSPHINCS public key, `PK.seed || PK.root`.
    function addOwnerLeanSphincs(bytes calldata publicKey) external virtual onlyOwner {
        if (publicKey.length != LEANSPHINCS_OWNER_LENGTH) revert InvalidLeanSphincsPublicKeyLength(publicKey.length);

        _addOwnerAtIndex({owner: publicKey, index: _getMultiOwnableStorage().nextOwnerIndex++});
    }

    /// @notice Upgrades this account to `newImplementation`, then calls it with `data` if `data` is not empty.
    ///
    /// @dev Reverts with `UnauthorizedCallContext` when not called through a proxy.
    /// @dev Reverts with `Unauthorized` when the caller is neither an owner nor this account.
    /// @dev Reverts with `InvalidImplementation` when `newImplementation` has no code.
    /// @dev Reverts with `IncompatibleOwnerStorage` when `newImplementation` does not return this implementation's
    ///      `ownerStorageLocation()`.
    /// @dev Reverts with `UpgradeFailed` when `newImplementation` does not return the ERC-1967 slot from
    ///      `proxiableUUID()`.
    /// @dev Reverts with the bubbled reason when the call with `data` reverts.
    /// @dev Reverts with `OwnersChangedDuringUpgrade` when the call with `data` changed the indexed owner set.
    ///
    /// @param newImplementation The implementation to upgrade to.
    /// @param data              Calldata for the initialization call, or empty for none.
    function upgradeToAndCall(address newImplementation, bytes calldata data) public payable virtual override {
        _checkOwner();
        _checkCompatibleImplementation(newImplementation);

        bytes32 ownersBefore = _ownerSetHash();
        super.upgradeToAndCall(newImplementation, data);
        if (_ownerSetHash() != ownersBefore) revert OwnersChangedDuringUpgrade();
    }

    /// @notice Returns the proof-frame claim that proves `owner` signed a frame transaction: the claim's verifier
    ///         and key. The claim's message is the transaction's signature hash.
    ///
    /// @dev Reverts with `InvalidOwnerBytesLength` when `owner` is not an address, a passkey public key or a
    ///      leanSPHINCS public key.
    ///
    /// @param owner The owner bytes, as returned by `ownerAtIndex`.
    ///
    /// @return verifier The verifier a proof frame must target.
    /// @return key      The claim key.
    function frameClaimFor(bytes memory owner) public view virtual returns (address verifier, bytes32 key) {
        if (owner.length == ADDRESS_OWNER_LENGTH) return (SECP256K1_VERIFIER, bytes32(owner));
        if (owner.length == PASSKEY_OWNER_LENGTH) return (PASSKEY_PROOF_VERIFIER, keccak256(owner));
        if (owner.length == LEANSPHINCS_OWNER_LENGTH) return (LEANSPHINCS_VERIFIER, keccak256(owner));

        revert InvalidOwnerBytesLength(owner);
    }

    /// @notice Returns the storage location of the owner set this implementation reads.
    ///
    /// @return location The ERC-7201 location of the `MultiOwnableStorage` struct.
    function ownerStorageLocation() public pure virtual returns (bytes32 location) {
        MultiOwnableStorage storage $ = _getMultiOwnableStorage();
        // Solidity exposes a storage pointer's slot only in assembly.
        assembly ("memory-safe") {
            location := $.slot
        }
    }

    /// @notice Reverts unless `newImplementation` has code and declares this implementation's owner storage.
    ///
    /// @param newImplementation The upgrade target.
    function _checkCompatibleImplementation(address newImplementation) internal view virtual {
        if (newImplementation.code.length == 0) revert InvalidImplementation(newImplementation);

        (bool success, bytes memory result) =
            newImplementation.staticcall(abi.encodeCall(this.ownerStorageLocation, ()));
        bool declaresSameLocation =
            success && result.length == 32 && abi.decode(result, (bytes32)) == ownerStorageLocation();
        if (!declaresSameLocation) revert IncompatibleOwnerStorage(newImplementation);
    }

    /// @notice Returns a hash of the indexed owner set: the two counters and the owner bytes at every index.
    ///
    /// @return hash The hash, which changes when an owner is added, removed or rewritten.
    function _ownerSetHash() internal view virtual returns (bytes32 hash) {
        uint256 nextIndex = nextOwnerIndex();
        hash = keccak256(abi.encode(nextIndex, removedOwnersCount()));
        for (uint256 i; i < nextIndex; i++) {
            hash = keccak256(abi.encode(hash, ownerAtIndex(i)));
        }
    }
}
