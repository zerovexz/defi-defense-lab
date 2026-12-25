// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

interface IFlashLoanReceiver {
    /// @dev Called by MockFlashLoanProvider mid-transaction. The receiver
    /// must hold at least `amount + fee` of `token` by the time this
    /// returns, or the provider reverts the whole transaction.
    function onFlashLoan(address token, uint256 amount, uint256 fee, bytes calldata data) external;
}
