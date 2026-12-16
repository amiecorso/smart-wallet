// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {
    TestCanSkipChainIdValidation as V1CanSkipChainIdValidationTest
} from "../../CoinbaseSmartWallet/CanSkipChainIdValidation.t.sol";
import {UpgradedAccount} from "../lib/UpgradedAccount.sol";

/// @notice Runs the v1 `CanSkipChainIdValidation` tests against a v1 account that was upgraded to the frames
/// implementation.
contract CanSkipChainIdValidationAfterUpgradeTest is V1CanSkipChainIdValidationTest {
    function setUp() public override {
        super.setUp();
        account = UpgradedAccount.create(owners);
    }
}
