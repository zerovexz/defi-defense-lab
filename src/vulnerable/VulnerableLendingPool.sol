// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { MockERC20 } from "../mocks/MockERC20.sol";
import { MockPair } from "../mocks/MockPair.sol";

/// @notice Lets users borrow `borrowToken` against `collateralToken`,
/// valuing the collateral with a single live read of an AMM pair.
/// @dev The bug: `pair.spotPrice0()` is whatever the pair's reserves say
/// *right now*. A single swap, inside the same transaction as the borrow,
/// can move that price as far as the attacker is willing to pay in AMM
/// fees and slippage - then move it back after borrowing. The collateral
/// never changed; the price used to value it did, for one transaction.
contract VulnerableLendingPool {
    MockERC20 public immutable collateralToken;
    MockERC20 public immutable borrowToken;
    MockPair public immutable pair;
    uint256 public constant LTV_BPS = 5000; // 50% loan-to-value
    uint256 private constant BPS_DENOMINATOR = 10_000;
    uint256 private constant Q = 1e18;

    mapping(address => uint256) public collateralOf;
    mapping(address => uint256) public debtOf;

    event CollateralDeposited(address indexed account, uint256 amount);
    event Borrowed(address indexed account, uint256 amount, uint256 priceUsed);
    event Repaid(address indexed account, uint256 amount);

    constructor(MockERC20 _collateralToken, MockERC20 _borrowToken, MockPair _pair) {
        collateralToken = _collateralToken;
        borrowToken = _borrowToken;
        pair = _pair;
    }

    function depositCollateral(uint256 amount) external {
        collateralToken.transferFrom(msg.sender, address(this), amount);
        collateralOf[msg.sender] += amount;
        emit CollateralDeposited(msg.sender, amount);
    }

    function borrow(uint256 amount) external {
        // BUG: a single, manipulable spot read values the whole position.
        uint256 price = pair.spotPrice0();
        uint256 maxBorrow = (collateralOf[msg.sender] * price * LTV_BPS) / (Q * BPS_DENOMINATOR);

        require(debtOf[msg.sender] + amount <= maxBorrow, "VulnerableLendingPool: exceeds LTV");

        debtOf[msg.sender] += amount;
        borrowToken.transfer(msg.sender, amount);
        emit Borrowed(msg.sender, amount, price);
    }

    function repay(uint256 amount) external {
        debtOf[msg.sender] -= amount;
        borrowToken.transferFrom(msg.sender, address(this), amount);
        emit Repaid(msg.sender, amount);
    }
}
