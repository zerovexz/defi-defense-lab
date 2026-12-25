// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { MockERC20 } from "../mocks/MockERC20.sol";
import { SafeTransfer } from "../lib/SafeTransfer.sol";

/// @notice Same interface as VulnerableTreasury, but the window an
/// attacker could front-run is closed instead of merely guarded.
/// @dev Two independent fixes:
///   1. The constructor initializes ownership immediately, in the same
///      transaction that creates the contract. There is no deployed-but-
///      uninitialized state for anyone to front-run - the real fix, since
///      it removes the window rather than policing it.
///   2. `initialize` is kept, for contracts that really do need a
///      separate init step (proxies, where the constructor of the
///      *implementation* can't set the proxy's storage), but it now
///      checks a flag the constructor already set, so it can only ever
///      run once, and that one run already happened.
contract SecureTreasury {
    using SafeTransfer for MockERC20;

    address public owner;
    bool private _initialized;

    error AlreadyInitialized();
    error NotOwner();
    error ZeroAddress();

    event Initialized(address indexed owner);
    event Swept(address indexed token, address indexed to, uint256 amount);

    constructor(address _owner) {
        _initialize(_owner);
    }

    function initialize(address _owner) external {
        _initialize(_owner);
    }

    function sweep(MockERC20 token) external {
        if (msg.sender != owner) revert NotOwner();
        uint256 balance = token.balanceOf(address(this));
        emit Swept(address(token), owner, balance);
        token.safeTransfer(owner, balance);
    }

    function _initialize(address _owner) internal {
        if (_initialized) revert AlreadyInitialized();
        if (_owner == address(0)) revert ZeroAddress();
        _initialized = true;
        owner = _owner;
        emit Initialized(_owner);
    }
}
