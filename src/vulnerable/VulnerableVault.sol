// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice An ETH vault that pays out before it updates its own books.
/// @dev The bug: `withdraw` sends ETH with a low-level call, which hands
/// control to the recipient, and only *afterward* zeroes their balance.
/// A recipient whose `receive()` calls back into `withdraw` sees its old,
/// still-nonzero balance on every re-entry, and gets paid again each time.
contract VulnerableVault {
    mapping(address => uint256) public balanceOf;

    event Deposited(address indexed account, uint256 amount);
    event Withdrawn(address indexed account, uint256 amount);

    function deposit() external payable {
        balanceOf[msg.sender] += msg.value;
        emit Deposited(msg.sender, msg.value);
    }

    function withdraw() external {
        uint256 amount = balanceOf[msg.sender];
        require(amount > 0, "VulnerableVault: nothing to withdraw");

        // BUG: external interaction before the effect (balance zeroing).
        // The recipient's fallback runs here, while balanceOf[msg.sender]
        // still reads `amount`.
        (bool ok,) = msg.sender.call{ value: amount }("");
        require(ok, "VulnerableVault: transfer failed");

        balanceOf[msg.sender] = 0;
        emit Withdrawn(msg.sender, amount);
    }

    receive() external payable { }
}
