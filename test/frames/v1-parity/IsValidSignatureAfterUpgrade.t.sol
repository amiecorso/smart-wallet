// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {TestIsValidSignature as V1IsValidSignatureTest} from "../../CoinbaseSmartWallet/IsValidSignature.t.sol";
import {UpgradedAccount} from "../lib/UpgradedAccount.sol";

/// @notice Runs the v1 `IsValidSignature` tests against a v1 account that was upgraded to the frames implementation.
contract IsValidSignatureAfterUpgradeTest is V1IsValidSignatureTest {
    function setUp() public override {
        super.setUp();
        account = UpgradedAccount.create(owners);
    }
}
