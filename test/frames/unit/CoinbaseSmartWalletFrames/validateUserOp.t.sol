// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {UserOperation} from "account-abstraction/interfaces/UserOperation.sol";

import {CoinbaseSmartWalletFrames} from "../../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {CoinbaseSmartWalletFramesTest} from "../../lib/CoinbaseSmartWalletFramesTest.sol";

/// @notice `validateUserOp` for a leanSPHINCS owner. Address and passkey owners are covered by the v1 suite run
///         against an upgraded account (`test/frames/v1-parity`).
contract ValidateUserOpTest is CoinbaseSmartWalletFramesTest {
    /// @dev Index of the leanSPHINCS owner: after the address owner (0) and the passkey (1).
    uint256 internal constant LEANSPHINCS_OWNER_INDEX = 2;

    /// @dev Byte length of a leanSPHINCS signature.
    uint256 internal constant SIGNATURE_LENGTH = 5646;

    /// @dev A leanSPHINCS public key, a hash, and the key's signature of `hash || 0x00000000`, made with the
    ///      reference signer of ethereum/lean-sphincs.
    string internal constant SIGNATURE_FIXTURE = "test/frames/fixtures/leansphincs-signature.json";

    /// @dev A v1 account, upgraded, whose owners are an address, a passkey and the leanSPHINCS `publicKey`.
    function _accountWithLeanSphincsOwner(bytes memory publicKey) internal returns (CoinbaseSmartWalletFrames account) {
        account = _createUpgradedAccount(_addressAndPasskeyOwners(makeAddr("addressOwner")));
        vm.prank(address(account));
        account.addOwnerLeanSphincs(publicKey);
    }

    /// @dev Points the implementation at the real verifier, and returns an account that holds the fixture's key.
    function _accountWithRealVerifier()
        internal
        returns (CoinbaseSmartWalletFrames account, bytes32 signedHash, bytes memory signature)
    {
        framesImplementation = new CoinbaseSmartWalletFrames(
            address(frameOps), address(passkeyProofVerifier), _deployRealLeanSphincsVerifier()
        );
        string memory fixture = vm.readFile(SIGNATURE_FIXTURE);
        account = _accountWithLeanSphincsOwner(vm.parseJsonBytes(fixture, ".publicKey"));
        signedHash = vm.parseJsonBytes32(fixture, ".signedHash");
        signature = vm.parseJsonBytes(fixture, ".signature");
    }

    function _validate(CoinbaseSmartWalletFrames account, bytes32 userOpHash, bytes memory signature)
        internal
        returns (uint256 validationData)
    {
        UserOperation memory userOp = _userOp(address(account), "");
        userOp.signature = _leanSphincsOwnerSignature(LEANSPHINCS_OWNER_INDEX, signature);

        vm.prank(address(ENTRY_POINT));
        return account.validateUserOp(userOp, userOpHash, 0);
    }

    /// @notice The account asks the verifier about the owner's two key halves and the message
    ///         `userOpHash || 0x00000000`, and accepts the UserOperation when the verifier does.
    /// @dev The mock accepts only that exact call, so a wrong key half, hash or signature would fail here.
    function test_validateUserOp_success_leanSphincsOwner(
        bytes18 seed,
        bytes18 root,
        bytes32 userOpHash,
        bytes memory signature
    ) public {
        CoinbaseSmartWalletFrames account = _accountWithLeanSphincsOwner(abi.encodePacked(seed, root));
        leanSphincsVerifier.expect({
            seed: bytes32(seed),
            root: bytes32(root),
            messageHead: userOpHash,
            messageTail: bytes32(0),
            signature: signature
        });

        assertEq(_validate(account, userOpHash, signature), 0);
    }

    /// @notice A signature over another hash does not validate this UserOperation.
    /// @dev Validation returns 1, the ERC-4337 signature-failure value, as v1 does for its owner types.
    function test_validateUserOp_returnsFailure_leanSphincsSignatureOverAnotherHash(
        bytes18 seed,
        bytes18 root,
        bytes32 signedHash,
        bytes32 userOpHash,
        bytes memory signature
    ) public {
        vm.assume(signedHash != userOpHash);
        CoinbaseSmartWalletFrames account = _accountWithLeanSphincsOwner(abi.encodePacked(seed, root));
        leanSphincsVerifier.expect({
            seed: bytes32(seed),
            root: bytes32(root),
            messageHead: signedHash,
            messageTail: bytes32(0),
            signature: signature
        });

        assertEq(_validate(account, userOpHash, signature), 1);
    }

    /// @notice A real leanSPHINCS signature validates a UserOperation, checked by the real verifier.
    /// @dev Not fuzzed: signing takes seconds, so the test uses one signature made ahead of time.
    function test_validateUserOp_success_leanSphincsOwner_realVerifier() public {
        (CoinbaseSmartWalletFrames account, bytes32 signedHash, bytes memory signature) = _accountWithRealVerifier();

        assertEq(_validate(account, signedHash, signature), 0);
    }

    /// @notice The real verifier rejects the signature for any other UserOperation hash.
    /// @dev Without this a signature could be replayed on another UserOperation.
    function test_validateUserOp_returnsFailure_anotherHash_realVerifier(bytes32 userOpHash) public {
        (CoinbaseSmartWalletFrames account, bytes32 signedHash, bytes memory signature) = _accountWithRealVerifier();
        vm.assume(userOpHash != signedHash);

        assertEq(_validate(account, userOpHash, signature), 1);
    }

    /// @notice The real verifier rejects the signature when any one of its bytes is changed.
    /// @dev Every byte of a leanSPHINCS signature takes part in verification.
    function test_validateUserOp_returnsFailure_alteredSignature_realVerifier(uint256 byteIndex, uint8 change) public {
        (CoinbaseSmartWalletFrames account, bytes32 signedHash, bytes memory signature) = _accountWithRealVerifier();
        byteIndex = bound(byteIndex, 0, SIGNATURE_LENGTH - 1);
        change = uint8(bound(change, 1, type(uint8).max));
        signature[byteIndex] = bytes1(uint8(signature[byteIndex]) ^ change);

        assertEq(_validate(account, signedHash, signature), 1);
    }
}
