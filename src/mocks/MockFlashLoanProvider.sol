// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { MockERC20 } from "./MockERC20.sol";
import { IFlashLoanReceiver } from "./IFlashLoanReceiver.sol";
import { SafeTransfer } from "../lib/SafeTransfer.sol";

/// @notice A single-asset, zero-fee flash lender. Real providers charge a
/// fee (Aave: 0.09%); this one charges nothing, which matches the free
/// flash loans several real pools offered and makes the attack math in
/// the tests easier to follow without changing what the bug is.
contract MockFlashLoanProvider {
    using SafeTransfer for MockERC20;

    MockERC20 public immutable token;

    error InsufficientRepayment(uint256 expected, uint256 actual);

    constructor(MockERC20 _token) {
        token = _token;
    }

    function flashLoan(uint256 amount, bytes calldata data) external {
        uint256 balanceBefore = token.balanceOf(address(this));
        token.safeTransfer(msg.sender, amount);

        IFlashLoanReceiver(msg.sender).onFlashLoan(address(token), amount, 0, data);

        uint256 balanceAfter = token.balanceOf(address(this));
        if (balanceAfter < balanceBefore) {
            revert InsufficientRepayment(balanceBefore, balanceAfter);
        }
    }
}
