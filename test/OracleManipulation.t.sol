// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { Test } from "forge-std/Test.sol";
import { MockERC20 } from "../src/mocks/MockERC20.sol";
import { MockPair } from "../src/mocks/MockPair.sol";
import { MockFlashLoanProvider } from "../src/mocks/MockFlashLoanProvider.sol";
import { VulnerableLendingPool } from "../src/vulnerable/VulnerableLendingPool.sol";
import { SecureLendingPool } from "../src/secure/SecureLendingPool.sol";
import { OracleAttacker, ILendingPool } from "./helpers/OracleAttacker.sol";

contract OracleManipulationTest is Test {
    MockERC20 internal collateralToken;
    MockERC20 internal borrowToken;
    MockPair internal pair;
    MockFlashLoanProvider internal lender;

    uint256 internal constant INITIAL_COLL_RESERVE = 100_000e18;
    uint256 internal constant INITIAL_USDX_RESERVE = 1_000_000e18;
    uint256 internal constant POOL_LIQUIDITY = 5_000_000e18;
    uint256 internal constant FLASH_AMOUNT = 2_000_000e18;
    uint256 internal constant LTV_BPS = 5000;

    function setUp() public {
        collateralToken = new MockERC20("Collateral", "COLL");
        borrowToken = new MockERC20("USD Stable", "USDX");
        pair = new MockPair(collateralToken, borrowToken);
        lender = new MockFlashLoanProvider(borrowToken);

        collateralToken.mint(address(this), INITIAL_COLL_RESERVE);
        borrowToken.mint(address(this), INITIAL_USDX_RESERVE);
        collateralToken.approve(address(pair), INITIAL_COLL_RESERVE);
        borrowToken.approve(address(pair), INITIAL_USDX_RESERVE);
        pair.addLiquidity(INITIAL_COLL_RESERVE, INITIAL_USDX_RESERVE);

        borrowToken.mint(address(lender), FLASH_AMOUNT);
    }

    /// @dev Mirrors the AMM and pool math to predict, off-chain, how much
    /// collateral the pump in step 1 will buy and what it will then be
    /// valued at - the same simulate-then-submit workflow a real
    /// attacker's bot uses before sending the transaction.
    function _predictAttack(uint256 flashAmount)
        internal
        view
        returns (uint256 predictedCollateral, uint256 predictedMaxBorrow)
    {
        uint256 r0 = pair.reserve0();
        uint256 r1 = pair.reserve1();
        predictedCollateral = pair.getAmountOut(flashAmount, r1, r0);

        uint256 newR0 = r0 - predictedCollateral;
        uint256 newR1 = r1 + flashAmount;
        uint256 pumpedPrice = (newR1 * 1e18) / newR0;

        uint256 collateralValue = (predictedCollateral * pumpedPrice) / 1e18;
        predictedMaxBorrow = (collateralValue * LTV_BPS) / 10_000;
    }

    function test_Vulnerable_SpotPriceManipulationOverBorrows() public {
        VulnerableLendingPool pool = new VulnerableLendingPool(collateralToken, borrowToken, pair);
        borrowToken.mint(address(this), POOL_LIQUIDITY);
        borrowToken.transfer(address(pool), POOL_LIQUIDITY);

        uint256 fairPrice = pair.spotPrice0();

        (, uint256 predictedMaxBorrow) = _predictAttack(FLASH_AMOUNT);
        uint256 borrowAmount = (predictedMaxBorrow * 95) / 100; // margin for rounding

        uint256 poolBalanceBefore = borrowToken.balanceOf(address(pool));

        OracleAttacker attacker = new OracleAttacker(
            lender, pair, ILendingPool(address(pool)), collateralToken, borrowToken
        );
        attacker.launch(FLASH_AMOUNT, borrowAmount);

        // What the exact same collateral would have been worth at the
        // price that stood before this transaction started.
        uint256 fairValueOfPostedCollateral = (attacker.collateralPosted() * fairPrice) / 1e18;
        uint256 fairMaxBorrowForSameCollateral = (fairValueOfPostedCollateral * LTV_BPS) / 10_000;

        assertGt(attacker.profit(), 0, "attacker walks away with a profit, in one transaction");
        assertGt(
            borrowAmount,
            fairMaxBorrowForSameCollateral * 5,
            "borrowed far more than the same collateral was worth before the pump"
        );
        assertEq(
            borrowToken.balanceOf(address(pool)),
            poolBalanceBefore - borrowAmount,
            "the pool actually paid out the inflated amount"
        );
    }

    function test_Secure_TwapRejectsManipulationWithNoPriceHistory() public {
        SecureLendingPool pool = new SecureLendingPool(collateralToken, borrowToken, pair);
        borrowToken.mint(address(this), POOL_LIQUIDITY);
        borrowToken.transfer(address(pool), POOL_LIQUIDITY);

        (, uint256 predictedMaxBorrow) = _predictAttack(FLASH_AMOUNT);
        uint256 borrowAmount = (predictedMaxBorrow * 95) / 100;

        OracleAttacker attacker = new OracleAttacker(
            lender, pair, ILendingPool(address(pool)), collateralToken, borrowToken
        );

        // No observation has ever been recorded: nothing to compute a
        // TWAP from yet, so borrowing is refused outright.
        vm.expectRevert(SecureLendingPool.InsufficientPriceHistory.selector);
        attacker.launch(FLASH_AMOUNT, borrowAmount);
    }

    function test_Secure_TwapRejectsManipulationEvenWithRecentHistory() public {
        SecureLendingPool pool = new SecureLendingPool(collateralToken, borrowToken, pair);
        borrowToken.mint(address(this), POOL_LIQUIDITY);
        borrowToken.transfer(address(pool), POOL_LIQUIDITY);

        pool.recordObservation();
        vm.warp(block.timestamp + 31 minutes);
        pool.recordObservation(); // TWAP now equals the pre-attack fair price

        (, uint256 predictedMaxBorrow) = _predictAttack(FLASH_AMOUNT);
        uint256 borrowAmount = (predictedMaxBorrow * 95) / 100;

        OracleAttacker attacker = new OracleAttacker(
            lender, pair, ILendingPool(address(pool)), collateralToken, borrowToken
        );

        // The TWAP (the stale, pre-attack price) and the spot price the
        // pump just produced now disagree by far more than the pool's
        // tolerance, so the deviation guard refuses the borrow.
        // PriceDeviationTooHigh carries (twap, spot) args, so match on the
        // selector only rather than the full encoded revert data.
        vm.expectPartialRevert(SecureLendingPool.PriceDeviationTooHigh.selector);
        attacker.launch(FLASH_AMOUNT, borrowAmount);
    }

    function test_Secure_LegitimateBorrowStillWorksAfterRealTimePasses() public {
        SecureLendingPool pool = new SecureLendingPool(collateralToken, borrowToken, pair);
        borrowToken.mint(address(this), POOL_LIQUIDITY);
        borrowToken.transfer(address(pool), POOL_LIQUIDITY);

        pool.recordObservation();
        vm.warp(block.timestamp + 31 minutes);
        pool.recordObservation();

        address borrower = makeAddr("borrower");
        uint256 collateralAmount = 100e18;
        collateralToken.mint(borrower, collateralAmount);

        vm.startPrank(borrower);
        collateralToken.approve(address(pool), collateralAmount);
        pool.depositCollateral(collateralAmount);

        uint256 fairMaxBorrow = ((collateralAmount * pair.spotPrice0()) / 1e18 * LTV_BPS) / 10_000;
        pool.borrow(fairMaxBorrow / 2); // comfortably within limits
        vm.stopPrank();

        assertEq(pool.debtOf(borrower), fairMaxBorrow / 2);
        assertEq(borrowToken.balanceOf(borrower), fairMaxBorrow / 2);
    }
}
