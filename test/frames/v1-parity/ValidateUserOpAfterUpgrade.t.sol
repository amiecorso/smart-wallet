// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {TestValidateUserOp as V1ValidateUserOpTest} from "../../CoinbaseSmartWallet/ValidateUserOp.t.sol";
import {UpgradedAccount} from "../lib/UpgradedAccount.sol";

/// @notice Runs the v1 `ValidateUserOp` tests against a v1 account that was upgraded to the frames implementation.
contract ValidateUserOpAfterUpgradeTest is V1ValidateUserOpTest {
    function setUp() public override {
        super.setUp();
        account = UpgradedAccount.create(owners);
    }
}
