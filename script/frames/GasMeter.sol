// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

/// @title Gas Meter
///
/// @notice Measures the gas of a static call, for use through `eth_call`. Experimental devnet tooling.
///
/// @author Coinbase (https://github.com/coinbase/smart-wallet)
contract GasMeter {
    /// @notice Static-calls `target` with `data` and reports whether it succeeded and the gas it took.
    ///
    /// @param target The contract to call.
    /// @param data   The calldata to pass.
    ///
    /// @return success Whether the call succeeded.
    /// @return gasUsed Gas consumed by the call, including the cold access of `target` when it is the first.
    function measure(address target, bytes calldata data) external view returns (bool success, uint256 gasUsed) {
        uint256 gasBefore = gasleft();
        (success,) = target.staticcall(data);
        gasUsed = gasBefore - gasleft();
    }
}
