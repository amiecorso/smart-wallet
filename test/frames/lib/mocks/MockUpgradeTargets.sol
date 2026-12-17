// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {UUPSUpgradeable} from "solady/utils/UUPSUpgradeable.sol";

import {CoinbaseSmartWalletFrames} from "../../../../src/frames/CoinbaseSmartWalletFrames.sol";

/// @notice A compatible next implementation whose initializers can leave the owner set alone or change it.
contract MockNextImplementation is CoinbaseSmartWalletFrames {
    event InitializerRan(uint256 value);

    constructor(address frameOps, address passkeyProofVerifier, address leanSphincsEvmVerifier)
        CoinbaseSmartWalletFrames(frameOps, passkeyProofVerifier, leanSphincsEvmVerifier)
    {}

    /// @notice An initializer that does not touch owners.
    function initializeWithoutOwnerChange(uint256 value) external {
        emit InitializerRan(value);
    }

    /// @notice An initializer that removes the owner at `index`.
    function initializeRemovingOwner(uint256 index, bytes calldata owner) external {
        _removeOwnerAtIndex(index, owner);
    }

    /// @notice An initializer that adds `owner`.
    function initializeAddingOwner(bytes calldata owner) external {
        _addOwnerAtIndex(owner, _getMultiOwnableStorage().nextOwnerIndex++);
    }
}

/// @notice A UUPS implementation that declares an owner storage location of the deployer's choosing.
contract MockOtherStorageImplementation is UUPSUpgradeable {
    bytes32 public immutable ownerStorageLocation;

    constructor(bytes32 location) {
        ownerStorageLocation = location;
    }

    function _authorizeUpgrade(address) internal override {}
}
