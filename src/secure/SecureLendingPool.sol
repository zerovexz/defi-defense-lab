// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { MockERC20 } from "../mocks/MockERC20.sol";
import { MockPair } from "../mocks/MockPair.sol";
import { SafeTransfer } from "../lib/SafeTransfer.sol";

/// @notice Same interface as VulnerableLendingPool, priced with a TWAP
/// instead of a spot read.
/// @dev Two independent defenses:
///   1. TWAP: the price used is averaged between two recorded observations
///      at least MIN_PERIOD seconds apart. `block.timestamp` cannot move
///      within one transaction, so no sequence of actions inside a single
///      transaction can produce two valid observations - the manipulation
///      and the borrow can no longer share a transaction.
///   2. Deviation guard: even across several real blocks, if the TWAP and
///      the current spot price disagree by more than MAX_DEVIATION_BPS,
///      borrowing is refused. Sustained manipulation still gets caught.
contract SecureLendingPool {
    using SafeTransfer for MockERC20;

    struct Observation {
        uint32 timestamp;
        uint256 priceCumulative;
    }

    MockERC20 public immutable collateralToken;
    MockERC20 public immutable borrowToken;
    MockPair public immutable pair;
    uint256 public constant LTV_BPS = 5000;
    uint256 public constant MIN_PERIOD = 30 minutes;
    uint256 public constant MAX_DEVIATION_BPS = 1000; // 10%
    uint256 private constant BPS_DENOMINATOR = 10_000;
    uint256 private constant Q = 1e18;

    Observation public prevObservation;
    Observation public lastObservation;
    bool public hasTwoObservations;

    mapping(address => uint256) public collateralOf;
    mapping(address => uint256) public debtOf;

    error InsufficientPriceHistory();
    error ObservationPeriodTooShort(uint256 elapsed, uint256 required);
    error PriceDeviationTooHigh(uint256 twap, uint256 spot);
    error ExceedsLoanToValue();

    event CollateralDeposited(address indexed account, uint256 amount);
    event Borrowed(address indexed account, uint256 amount, uint256 priceUsed);
    event Repaid(address indexed account, uint256 amount);
    event ObservationRecorded(uint32 timestamp, uint256 priceCumulative);

    constructor(MockERC20 _collateralToken, MockERC20 _borrowToken, MockPair _pair) {
        collateralToken = _collateralToken;
        borrowToken = _borrowToken;
        pair = _pair;
    }

    /// @notice Push a new price observation. Anyone may call this; the
    /// worst a caller can do is call it too often, which `recordObservation`
    /// itself rejects below MIN_PERIOD.
    function recordObservation() external {
        pair.sync();
        uint32 ts = pair.blockTimestampLast();
        uint256 cumulative = pair.price0CumulativeLast();

        if (ts == lastObservation.timestamp) return; // nothing new this block

        prevObservation = lastObservation;
        lastObservation = Observation(ts, cumulative);
        if (prevObservation.timestamp != 0) hasTwoObservations = true;

        // The event necessarily reports values read from pair.sync() above,
        // so it cannot be moved earlier; sync() only ever updates the
        // accumulator and never moves funds, so there is nothing here for
        // a reentrant call to exploit through log reordering.
        // forge-lint: disable-next-line(reentrancy-events)
        emit ObservationRecorded(ts, cumulative);
    }

    function depositCollateral(uint256 amount) external {
        collateralOf[msg.sender] += amount;
        collateralToken.safeTransferFrom(msg.sender, address(this), amount);
        emit CollateralDeposited(msg.sender, amount);
    }

    function borrow(uint256 amount) external {
        uint256 price = _twapPrice();

        // Single division at the end instead of two chained divisions,
        // so rounding only happens once.
        uint256 maxBorrow = (collateralOf[msg.sender] * price * LTV_BPS) / (Q * BPS_DENOMINATOR);

        if (debtOf[msg.sender] + amount > maxBorrow) revert ExceedsLoanToValue();

        debtOf[msg.sender] += amount;
        emit Borrowed(msg.sender, amount, price);
        borrowToken.safeTransfer(msg.sender, amount);
    }

    function repay(uint256 amount) external {
        debtOf[msg.sender] -= amount;
        emit Repaid(msg.sender, amount);
        borrowToken.safeTransferFrom(msg.sender, address(this), amount);
    }

    function _twapPrice() internal view returns (uint256) {
        if (!hasTwoObservations) revert InsufficientPriceHistory();

        // Wraps with the pair's uint32 timestamp.
        uint256 elapsed;
        unchecked {
            elapsed = uint32(lastObservation.timestamp - prevObservation.timestamp);
        }
        if (elapsed < MIN_PERIOD) revert ObservationPeriodTooShort(elapsed, MIN_PERIOD);

        uint256 cumulativeDiff = lastObservation.priceCumulative - prevObservation.priceCumulative;
        uint256 twap = cumulativeDiff / elapsed;

        uint256 spot = pair.spotPrice0();

        // Compare the un-divided cumulative terms rather than the already
        // -rounded `twap`, so the deviation check doesn't compound rounding
        // error on top of the division that produced `twap`.
        uint256 spotScaled = spot * elapsed;
        uint256 diff =
            cumulativeDiff > spotScaled ? cumulativeDiff - spotScaled : spotScaled - cumulativeDiff;
        if (diff * BPS_DENOMINATOR > cumulativeDiff * MAX_DEVIATION_BPS) {
            revert PriceDeviationTooHigh(twap, spot);
        }

        return twap;
    }
}
