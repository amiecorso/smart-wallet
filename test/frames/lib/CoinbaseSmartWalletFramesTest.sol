// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {IEntryPoint} from "account-abstraction/interfaces/IEntryPoint.sol";
import {UserOperation} from "account-abstraction/interfaces/UserOperation.sol";
import {Test} from "forge-std/Test.sol";
import {Utils, WebAuthnInfo} from "webauthn-sol/../test/Utils.sol";
import {WebAuthn} from "webauthn-sol/WebAuthn.sol";

import {CoinbaseSmartWallet} from "../../../src/CoinbaseSmartWallet.sol";
import {CoinbaseSmartWalletFactory} from "../../../src/CoinbaseSmartWalletFactory.sol";
import {CoinbaseSmartWalletFrames} from "../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {WebAuthnProofVerifier} from "../../../src/frames/WebAuthnProofVerifier.sol";
import {Static} from "../../CoinbaseSmartWallet/Static.sol";
import {MockFrameOps} from "./mocks/MockFrameOps.sol";
import {MockLeanSphincsVerifier} from "./mocks/MockLeanSphincsVerifier.sol";

/// @notice Shared setup for the frames prototype: a v1 factory, the frames implementation over a mocked EIP-8141
///         helper, and helpers to create v1 accounts, upgrade them and sign for them.
contract CoinbaseSmartWalletFramesTest is Test {
    /// @dev Caller of `VERIFY` frames (EIP-8141 `ENTRY_POINT`).
    address internal constant FRAME_ENTRY_POINT = address(0xaa);

    /// @dev ERC-1967 implementation slot.
    bytes32 internal constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    IEntryPoint internal constant ENTRY_POINT = IEntryPoint(0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789);

    uint256 internal constant PASSKEY_PRIVATE_KEY = 0x03d99692017473e2d631945a812607b23269d85721e0f370b8d3e7d29a874fd2;
    bytes internal passkeyOwner =
        hex"1c05286fe694493eae33312f2d2e0d0abeda8db76238b7a204be1fb87f54ce4228fef61ef4ac300f631657635c28e59bfb2fe71bce1634c81c65642042f6dc4d";

    CoinbaseSmartWalletFactory internal factory;
    MockFrameOps internal frameOps;
    WebAuthnProofVerifier internal passkeyProofVerifier;
    MockLeanSphincsVerifier internal leanSphincsVerifier;
    CoinbaseSmartWalletFrames internal framesImplementation;

    address internal bundler = makeAddr("bundler");

    function setUp() public virtual {
        vm.etch(address(ENTRY_POINT), Static.ENTRY_POINT_BYTES);
        factory = new CoinbaseSmartWalletFactory(address(new CoinbaseSmartWallet()));
        frameOps = new MockFrameOps({approveReverts: false});
        passkeyProofVerifier = new WebAuthnProofVerifier();
        leanSphincsVerifier = new MockLeanSphincsVerifier();
        framesImplementation = new CoinbaseSmartWalletFrames(
            address(frameOps), address(passkeyProofVerifier), address(leanSphincsVerifier)
        );
    }

    /// @dev Deploys the vendored `LeanSphincs` verifier from its committed creation bytecode.
    function _deployRealLeanSphincsVerifier() internal returns (address verifier) {
        bytes memory creationCode = vm.parseBytes(vm.trim(vm.readFile("vendor/lean-sphincs/LeanSphincs.creation.hex")));
        // Solidity cannot deploy bytecode held in memory.
        assembly ("memory-safe") {
            verifier := create(0, add(creationCode, 32), mload(creationCode))
        }
        assertGt(verifier.code.length, 0);
    }

    /// @dev Bounds a fuzzed value to a valid secp256k1 private key.
    function _boundPrivateKey(uint256 key) internal pure returns (uint256) {
        return bound(key, 1, SECP256K1_ORDER - 1);
    }

    /// @dev Owner set of one address owner (index 0) and the fixed passkey (index 1).
    function _addressAndPasskeyOwners(address addressOwner) internal view returns (bytes[] memory owners) {
        owners = new bytes[](2);
        owners[0] = abi.encode(addressOwner);
        owners[1] = passkeyOwner;
    }

    /// @dev Owner set of the fixed passkey alone (index 0).
    function _passkeyOnlyOwners() internal view returns (bytes[] memory owners) {
        owners = new bytes[](1);
        owners[0] = passkeyOwner;
    }

    function _createV1Account(bytes[] memory owners) internal returns (CoinbaseSmartWallet) {
        return factory.createAccount(owners, 0);
    }

    /// @dev Upgrades `v1Account` the way a `SENDER` frame or a UserOperation would: as a call from the account.
    function _upgradeToFrames(CoinbaseSmartWallet v1Account) internal returns (CoinbaseSmartWalletFrames) {
        vm.prank(address(v1Account));
        v1Account.upgradeToAndCall(address(framesImplementation), "");
        return CoinbaseSmartWalletFrames(payable(address(v1Account)));
    }

    function _createUpgradedAccount(bytes[] memory owners) internal returns (CoinbaseSmartWalletFrames) {
        return _upgradeToFrames(_createV1Account(owners));
    }

    /// @dev A WebAuthn assertion by the fixed passkey over `challenge`, in the shape v1 expects.
    function _passkeyAssertion(bytes32 challenge) internal pure returns (WebAuthn.WebAuthnAuth memory) {
        WebAuthnInfo memory info = Utils.getWebAuthnStruct(challenge);
        (bytes32 r, bytes32 s) = vm.signP256(PASSKEY_PRIVATE_KEY, info.messageHash);
        return WebAuthn.WebAuthnAuth({
            authenticatorData: info.authenticatorData,
            clientDataJSON: info.clientDataJSON,
            challengeIndex: 23,
            typeIndex: 1,
            r: uint256(r),
            s: Utils.normalizeS(uint256(s))
        });
    }

    /// @dev A v1 signature by the address owner at `ownerIndex` over `hash`.
    function _addressOwnerSignature(uint256 ownerIndex, uint256 privateKey, bytes32 hash)
        internal
        pure
        returns (bytes memory)
    {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(privateKey, hash);
        return abi.encode(
            CoinbaseSmartWallet.SignatureWrapper({ownerIndex: ownerIndex, signatureData: abi.encodePacked(r, s, v)})
        );
    }

    /// @dev A v1 signature by the passkey owner at `ownerIndex` over `hash`.
    function _passkeyOwnerSignature(uint256 ownerIndex, bytes32 hash) internal pure returns (bytes memory) {
        return abi.encode(
            CoinbaseSmartWallet.SignatureWrapper({
                ownerIndex: ownerIndex, signatureData: abi.encode(_passkeyAssertion(hash))
            })
        );
    }

    /// @dev A wallet signature by the leanSPHINCS owner at `ownerIndex`: the raw leanSPHINCS signature, wrapped.
    function _leanSphincsOwnerSignature(uint256 ownerIndex, bytes memory signature)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encode(CoinbaseSmartWallet.SignatureWrapper({ownerIndex: ownerIndex, signatureData: signature}));
    }

    /// @dev An unsigned v0.6 UserOperation from `sender` with zero fees, so the account needs no deposit.
    function _userOp(address sender, bytes memory callData) internal view returns (UserOperation memory) {
        return UserOperation({
            sender: sender,
            nonce: ENTRY_POINT.getNonce(sender, 0),
            initCode: "",
            callData: callData,
            callGasLimit: 2_000_000,
            verificationGasLimit: 2_000_000,
            preVerificationGas: 0,
            maxFeePerGas: 0,
            maxPriorityFeePerGas: 0,
            paymasterAndData: "",
            signature: ""
        });
    }

    function _handleOp(UserOperation memory userOp) internal {
        UserOperation[] memory ops = new UserOperation[](1);
        ops[0] = userOp;
        ENTRY_POINT.handleOps(ops, payable(bundler));
    }

    /// @dev The indexed owner set and counters of `wallet`, hashed, for before/after comparison.
    function _ownerSnapshot(CoinbaseSmartWallet wallet) internal view returns (bytes32 snapshot) {
        uint256 nextIndex = wallet.nextOwnerIndex();
        snapshot = keccak256(abi.encode(nextIndex, wallet.removedOwnersCount(), wallet.ownerCount()));
        for (uint256 i; i < nextIndex; i++) {
            bytes memory owner = wallet.ownerAtIndex(i);
            snapshot = keccak256(abi.encode(snapshot, owner, wallet.isOwnerBytes(owner)));
        }
    }
}
