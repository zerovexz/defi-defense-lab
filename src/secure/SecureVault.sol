// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Same interface as VulnerableVault, fixed two ways on purpose.
/// @dev Fix 1, the real one: checks-effects-interactions. The balance is
/// zeroed *before* the external call, so a re-entrant call reads a balance
/// of zero and its withdraw reverts immediately.
/// Fix 2, defense in depth: a reentrancy guard, so the fix does not depend
/// on every future function remembering to follow CEI correctly.
contract SecureVault {
    mapping(address => uint256) public balanceOf;

    uint256 private constant NOT_ENTERED = 1;
    uint256 private constant ENTERED = 2;
    uint256 private _reentrancyStatus = NOT_ENTERED;

    error ReentrantCall();
    error NothingToWithdraw();
    error TransferFailed();

    event Deposited(address indexed account, uint256 amount);
    event Withdrawn(address indexed account, uint256 amount);

    modifier nonReentrant() {
        if (_reentrancyStatus == ENTERED) revert ReentrantCall();
        _reentrancyStatus = ENTERED;
        _;
        _reentrancyStatus = NOT_ENTERED;
    }

    function deposit() external payable {
        balanceOf[msg.sender] += msg.value;
        emit Deposited(msg.sender, msg.value);
    }

    function withdraw() external nonReentrant {
        uint256 amount = balanceOf[msg.sender];
        if (amount == 0) revert NothingToWithdraw();

        // FIX: effect before interaction. A re-entrant call now sees
        // balanceOf[msg.sender] == 0 and reverts on the line above, even
        // without the guard. The guard below still catches any case this
        // ordering misses in a later edit.
        balanceOf[msg.sender] = 0;
        emit Withdrawn(msg.sender, amount);

        // The linter flags this as an uncapped ETH transfer ahead of the
        // guard variable's own reset - that reset happens in the modifier
        // after `_` returns, by design, on every nonReentrant function.
        // The actual protection already happened above: balanceOf is
        // zero, so a reentrant call reverts on the check above before it
        // can read or move anything.
        // forge-lint: disable-next-line(reentrancy-eth)
        (bool ok,) = msg.sender.call{ value: amount }("");
        if (!ok) revert TransferFailed();
    }

    receive() external payable { }
}
