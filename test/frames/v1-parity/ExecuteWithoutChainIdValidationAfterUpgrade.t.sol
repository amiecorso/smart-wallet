// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {
    TestExecuteWithoutChainIdValidation as V1ExecuteWithoutChainIdValidationTest
} from "../../CoinbaseSmartWallet/ExecuteWithoutChainIdValidation.t.sol";
import {UpgradedAccount} from "../lib/UpgradedAccount.sol";

/// @notice Runs the v1 `ExecuteWithoutChainIdValidation` tests against a v1 account that was upgraded to the frames
/// implementation.
contract ExecuteWithoutChainIdValidationAfterUpgradeTest is V1ExecuteWithoutChainIdValidationTest {
    function setUp() public override {
        super.setUp();
        account = UpgradedAccount.create(owners);
    }
}
