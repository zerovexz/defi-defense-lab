// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { Test } from "forge-std/Test.sol";
import { MockERC20 } from "../src/mocks/MockERC20.sol";
import { MockPair } from "../src/mocks/MockPair.sol";
import { MockFlashLoanProvider } from "../src/mocks/MockFlashLoanProvider.sol";
import { SecureLendingPool } from "../src/secure/SecureLendingPool.sol";
import { OracleAttacker, ILendingPool } from "./helpers/OracleAttacker.sol";

/// @dev A token that keeps 1% of every transferFrom.
contract FeeToken {
    mapping(address => uint256) public balanceOf;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        balanceOf[from] -= amount;
        balanceOf[to] += amount - amount / 100;
        return true;
    }
}

/// @notice Evidence for the verdicts in docs/validation.md. Each test states
/// the behaviour the fixed pool should have.
contract ValidationTest is Test {
    MockERC20 internal collateral;
    MockERC20 internal usd;
    MockPair internal pair;
    SecureLendingPool internal pool;

    function setUp() public {
        collateral = new MockERC20("Collateral", "COLL");
        usd = new MockERC20("USD Stable", "USDX");
        pair = new MockPair(collateral, usd);
        collateral.mint(address(this), 100_000e18);
        usd.mint(address(this), 1_000_000e18);
        collateral.approve(address(pair), type(uint256).max);
        usd.approve(address(pair), type(uint256).max);
        pair.addLiquidity(100_000e18, 1_000_000e18); // 10 USDX per COLL
        pool = new SecureLendingPool(collateral, usd, pair);
        usd.mint(address(pool), 5_000_000e18);
    }

    function _recordHistory() internal {
        pool.recordObservation();
        vm.warp(block.timestamp + 31 minutes);
        pool.recordObservation();
    }

    function _deposit(address who, uint256 amount) internal {
        collateral.mint(who, amount);
        vm.startPrank(who);
        collateral.approve(address(pool), amount);
        pool.depositCollateral(amount);
        vm.stopPrank();
    }

    /// The price falls about 90% and nobody records it. A day later, one
    /// transaction pushes the spot price back near the old average, which
    /// satisfies the deviation guard, and borrows at yesterday's price.
    function test_StaleTwap_CannotBorrowAtAnOldPrice() public {
        _recordHistory();
        collateral.mint(address(this), 216_000e18);
        pair.swap(address(collateral), 216_000e18, address(this));
        vm.warp(block.timestamp + 1 days);

        MockFlashLoanProvider lender = new MockFlashLoanProvider(usd);
        usd.mint(address(lender), 2_000_000e18);
        OracleAttacker attacker =
            new OracleAttacker(lender, pair, ILendingPool(address(pool)), collateral, usd);

        vm.expectPartialRevert(SecureLendingPool.StalePrice.selector);
        attacker.launch(655_000e18, 1_000_000e18);
    }

    /// Not fixed. An average that is still fresh also lags a crash, so right
    /// after one the same trick works until MAX_WINDOW has passed.
    function test_OpenLimit_FreshAverageStillLagsACrash() public {
        _recordHistory();
        collateral.mint(address(this), 216_000e18);
        pair.swap(address(collateral), 216_000e18, address(this));

        MockFlashLoanProvider lender = new MockFlashLoanProvider(usd);
        usd.mint(address(lender), 2_000_000e18);
        OracleAttacker attacker =
            new OracleAttacker(lender, pair, ILendingPool(address(pool)), collateral, usd);

        attacker.launch(655_000e18, 1_000_000e18);

        assertGt(attacker.profit(), 0);
    }

    /// Anyone may record an observation. Doing it one block after the last
    /// one must not shrink the window and block everybody's borrowing.
    function test_Griefing_ExtraObservationCannotBlockBorrowing() public {
        _recordHistory();
        vm.warp(block.timestamp + 12);
        vm.prank(makeAddr("griefer"));
        pool.recordObservation();

        address borrower = makeAddr("borrower");
        _deposit(borrower, 100e18);
        vm.prank(borrower);
        pool.borrow(100e18);

        assertEq(pool.debtOf(borrower), 100e18);
    }

    function test_FeeOnTransfer_IsNotCreditedInFull() public {
        FeeToken fee = new FeeToken();
        SecureLendingPool feePool = new SecureLendingPool(MockERC20(address(fee)), usd, pair);
        fee.mint(address(this), 100e18);

        vm.expectRevert(SecureLendingPool.FeeOnTransferUnsupported.selector);
        feePool.depositCollateral(100e18);
    }

    /// Slither reports `arbitrary-send-erc20` on SafeTransfer. Every caller
    /// passes msg.sender, so one user's approval cannot be spent by another.
    function test_ArbitraryFrom_ApprovalCannotBeSpentByOthers() public {
        address victim = makeAddr("victim");
        address other = makeAddr("other");
        collateral.mint(victim, 100e18);
        vm.prank(victim);
        collateral.approve(address(pool), 100e18);

        vm.prank(other);
        vm.expectRevert();
        pool.depositCollateral(100e18);

        assertEq(collateral.balanceOf(victim), 100e18);
    }
}
