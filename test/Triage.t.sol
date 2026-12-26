// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { Test } from "forge-std/Test.sol";
import { MockERC20 } from "../src/mocks/MockERC20.sol";
import { MockPair } from "../src/mocks/MockPair.sol";
import { VulnerableLendingPool } from "../src/vulnerable/VulnerableLendingPool.sol";
import { SecureLendingPool } from "../src/secure/SecureLendingPool.sol";
import { VulnerableTreasury } from "../src/vulnerable/VulnerableTreasury.sol";
import { SecureTreasury } from "../src/secure/SecureTreasury.sol";
import { SafeTransfer } from "../src/lib/SafeTransfer.sol";

/// @dev A token that reports failure by returning false instead of reverting.
contract FalseToken {
    function balanceOf(address) external pure returns (uint256) {
        return 0;
    }

    function transfer(address, uint256) external pure returns (bool) {
        return false;
    }

    function transferFrom(address, address, uint256) external pure returns (bool) {
        return false;
    }
}

/// @notice Evidence for the verdicts in docs/triage.md.
contract TriageTest is Test {
    MockERC20 internal collateral;
    MockERC20 internal usd;

    event Borrowed(address indexed account, uint256 amount, uint256 priceUsed);

    function setUp() public {
        collateral = new MockERC20("Collateral", "COLL");
        usd = new MockERC20("USD Stable", "USDX");
    }

    function _newPair() internal returns (MockPair pair) {
        pair = new MockPair(collateral, usd);
        collateral.mint(address(this), 1000e18);
        usd.mint(address(this), 10_000e18);
        collateral.approve(address(pair), 1000e18);
        usd.approve(address(pair), 10_000e18);
        pair.addLiquidity(1000e18, 10_000e18);
    }

    function test_UncheckedTransfer_CreditsCollateralThatNeverArrived() public {
        MockERC20 bad = MockERC20(address(new FalseToken()));
        VulnerableLendingPool pool = new VulnerableLendingPool(bad, usd, _newPair());

        pool.depositCollateral(100e18);

        assertEq(pool.collateralOf(address(this)), 100e18);
    }

    function test_UncheckedTransfer_SecurePoolRejectsIt() public {
        MockERC20 bad = MockERC20(address(new FalseToken()));
        SecureLendingPool pool = new SecureLendingPool(bad, usd, _newPair());

        vm.expectRevert(SafeTransfer.TransferFailed.selector);
        pool.depositCollateral(100e18);
    }

    function test_MissingZeroCheck_CanBeUndoneByAnyone() public {
        VulnerableTreasury treasury = new VulnerableTreasury();
        treasury.initialize(address(0));
        assertEq(treasury.owner(), address(0));

        address anyone = makeAddr("anyone");
        vm.prank(anyone);
        treasury.initialize(anyone);
        assertEq(treasury.owner(), anyone);
    }

    function test_MissingZeroCheck_SecureTreasuryRejectsZero() public {
        vm.expectRevert(SecureTreasury.ZeroAddress.selector);
        new SecureTreasury(address(0));
    }

    function test_MissingEvent_DebtChangeIsActuallyLogged() public {
        VulnerableLendingPool pool = new VulnerableLendingPool(collateral, usd, _newPair());
        usd.mint(address(pool), 1000e18);
        collateral.mint(address(this), 100e18);
        collateral.approve(address(pool), 100e18);
        pool.depositCollateral(100e18);

        vm.expectEmit(address(pool));
        emit Borrowed(address(this), 1e18, 10e18);
        pool.borrow(1e18);
    }

    function test_TimestampCast_PairSurvivesUint32Wrap() public {
        vm.warp(type(uint32).max - 10);
        MockPair pair = _newPair();

        vm.warp(uint256(type(uint32).max) + 100);
        pair.sync();

        assertEq(pair.price0CumulativeLast(), 10e18 * 110);
    }

    function test_TimestampCast_SecurePoolSurvivesUint32Wrap() public {
        vm.warp(type(uint32).max - 10 minutes);
        MockPair pair = _newPair();
        SecureLendingPool pool = new SecureLendingPool(collateral, usd, pair);
        usd.mint(address(pool), 1000e18);
        collateral.mint(address(this), 100e18);
        collateral.approve(address(pool), 100e18);
        pool.depositCollateral(100e18);

        pool.recordObservation();
        vm.warp(block.timestamp + 31 minutes);
        pool.recordObservation();
        pool.borrow(1e18);

        assertEq(pool.debtOf(address(this)), 1e18);
    }
}
