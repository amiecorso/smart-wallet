// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {Vm} from "forge-std/Vm.sol";

import {CoinbaseSmartWallet} from "../../../src/CoinbaseSmartWallet.sol";
import {CoinbaseSmartWalletFactory} from "../../../src/CoinbaseSmartWalletFactory.sol";
import {CoinbaseSmartWalletFrames} from "../../../src/frames/CoinbaseSmartWalletFrames.sol";
import {WebAuthnProofVerifier} from "../../../src/frames/WebAuthnProofVerifier.sol";
import {MockFrameOps} from "./mocks/MockFrameOps.sol";
import {MockLeanSphincsVerifier} from "./mocks/MockLeanSphincsVerifier.sol";

/// @notice Creates a v1 account through the v1 factory and upgrades it to the frames implementation, so the v1
///         test suite can run against an upgraded account.
library UpgradedAccount {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    function create(bytes[] memory owners) internal returns (CoinbaseSmartWallet account) {
        CoinbaseSmartWalletFactory factory = new CoinbaseSmartWalletFactory(address(new CoinbaseSmartWallet()));
        CoinbaseSmartWalletFrames implementation = new CoinbaseSmartWalletFrames(
            address(new MockFrameOps({approveReverts: false})),
            address(new WebAuthnProofVerifier()),
            address(new MockLeanSphincsVerifier())
        );

        account = factory.createAccount(owners, 0);
        vm.prank(address(account));
        account.upgradeToAndCall(address(implementation), "");
    }
}
