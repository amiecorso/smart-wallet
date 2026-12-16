// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {TestExecuteWithoutChainIdValidation as V1ExecuteTest} from "../../CoinbaseSmartWallet/Execute.t.sol";
import {UpgradedAccount} from "../lib/UpgradedAccount.sol";

/// @notice Runs the v1 `Execute` tests against a v1 account that was upgraded to the frames implementation.
contract ExecuteAfterUpgradeTest is V1ExecuteTest {
    function setUp() public override {
        super.setUp();
        account = UpgradedAccount.create(owners);
    }
}
