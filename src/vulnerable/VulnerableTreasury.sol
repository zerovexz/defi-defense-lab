// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { MockERC20 } from "../mocks/MockERC20.sol";

/// @notice A treasury meant to be deployed, then initialized with its
/// owner in a second transaction - the shape every proxy-pattern contract
/// has, and the pattern behind a real, recurring bug class.
/// @dev The bug: `initialize` has no guard against being called twice, and
/// no restriction on who may call it first. Whoever's transaction lands
/// first becomes the owner. If funds reach this address before that
/// transaction confirms - a deposit sent to a known future address, a
/// balance carried over from a prior version - anyone watching the
/// mempool can front-run the real deployer's initialize call, become
/// owner, and sweep everything.
contract VulnerableTreasury {
    address public owner;

    event Initialized(address indexed owner);
    event Swept(address indexed token, address indexed to, uint256 amount);

    function initialize(address _owner) external {
        // BUG: no "already initialized" check, no caller restriction.
        owner = _owner;
        emit Initialized(_owner);
    }

    function sweep(MockERC20 token) external {
        require(msg.sender == owner, "VulnerableTreasury: not owner");
        uint256 balance = token.balanceOf(address(this));
        token.transfer(owner, balance);
        emit Swept(address(token), owner, balance);
    }
}
