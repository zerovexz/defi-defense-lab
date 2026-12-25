// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { MockERC20 } from "../mocks/MockERC20.sol";

/// @notice Checks the boolean return value real ERC-20s are not
/// guaranteed to revert on. MockERC20 never returns false, but the
/// defended contracts shouldn't assume every token they ever meet is
/// this well-behaved.
library SafeTransfer {
    error TransferFailed();

    function safeTransfer(MockERC20 token, address to, uint256 amount) internal {
        if (!token.transfer(to, amount)) revert TransferFailed();
    }

    function safeTransferFrom(MockERC20 token, address from, address to, uint256 amount) internal {
        if (!token.transferFrom(from, to, amount)) revert TransferFailed();
    }
}
