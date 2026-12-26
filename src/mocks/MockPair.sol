// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { MockERC20 } from "./MockERC20.sol";
import { SafeTransfer } from "../lib/SafeTransfer.sol";

/// @notice A minimal constant-product AMM pair, reduced to what the oracle
/// case study needs: swaps, reserves, and a Uniswap-V2-style cumulative
/// price accumulator so a TWAP can be built on top of it.
///
/// This is a teaching fixture, not a production AMM: no LP tokens, no
/// protocol fee switch, and `addLiquidity` is permissionless. The constant-
/// product math and the cumulative-price accumulator are the parts that
/// matter for the oracle case study, and both follow the real mechanism.
contract MockPair {
    using SafeTransfer for MockERC20;

    uint256 private constant FEE_BPS = 30; // 0.30%, matches Uniswap V2
    uint256 private constant BPS_DENOMINATOR = 10_000;
    uint256 private constant Q = 1e18;

    MockERC20 public immutable token0; // the asset priced by this pair (e.g. collateral)
    MockERC20 public immutable token1; // the asset it is priced in (e.g. the borrowable asset)

    uint256 public reserve0;
    uint256 public reserve1;

    /// @dev Running sum of (price0 * secondsElapsed), price0 scaled by 1e18.
    /// Two samples taken `dt` seconds apart average to the time-weighted
    /// price over that window: (cumulative_b - cumulative_a) / dt.
    uint256 public price0CumulativeLast;
    uint32 public blockTimestampLast;

    event Swap(address indexed tokenIn, uint256 amountIn, uint256 amountOut, address indexed to);
    event LiquidityAdded(uint256 amount0, uint256 amount1);

    constructor(MockERC20 _token0, MockERC20 _token1) {
        token0 = _token0;
        token1 = _token1;
        // Truncating to uint32 is the same choice real Uniswap V2 pairs
        // make: it does not overflow until year 2106, which is the
        // accepted tradeoff this mock is deliberately mirroring.
        // forge-lint: disable-next-line(unsafe-typecast)
        blockTimestampLast = uint32(block.timestamp);
    }

    function addLiquidity(uint256 amount0, uint256 amount1) external {
        _update();
        reserve0 += amount0;
        reserve1 += amount1;
        token0.safeTransferFrom(msg.sender, address(this), amount0);
        token1.safeTransferFrom(msg.sender, address(this), amount1);
        emit LiquidityAdded(amount0, amount1);
    }

    /// @notice Swap an exact amount of `tokenIn` for the other asset.
    /// @dev No slippage limit: a monitoring/defense repo wants swaps that
    /// can push price as far as the attack needs, not a production guard
    /// that would stop it. Real pairs don't have an in-protocol slippage
    /// floor either; that protection belongs to the caller.
    function swap(address tokenIn, uint256 amountIn, address to)
        external
        returns (uint256 amountOut)
    {
        require(amountIn > 0, "MockPair: amountIn");
        bool zeroForOne = tokenIn == address(token0);
        require(zeroForOne || tokenIn == address(token1), "MockPair: bad token");

        _update();

        (uint256 reserveIn, uint256 reserveOut) =
            zeroForOne ? (reserve0, reserve1) : (reserve1, reserve0);

        amountOut = getAmountOut(amountIn, reserveIn, reserveOut);
        require(amountOut > 0 && amountOut < reserveOut, "MockPair: insufficient liquidity");

        // Effects before interactions: reserves are updated before either
        // token moves, so a token with a transfer hook can't reenter and
        // see stale reserves.
        if (zeroForOne) {
            reserve0 += amountIn;
            reserve1 -= amountOut;
            token0.safeTransferFrom(msg.sender, address(this), amountIn);
            token1.safeTransfer(to, amountOut);
        } else {
            reserve1 += amountIn;
            reserve0 -= amountOut;
            token1.safeTransferFrom(msg.sender, address(this), amountIn);
            token0.safeTransfer(to, amountOut);
        }

        emit Swap(tokenIn, amountIn, amountOut, to);
    }

    /// @notice Bring the cumulative price accumulator up to the current
    /// block without trading. Real Uniswap V2 pairs expose the same
    /// function for the same reason: a TWAP consumer that hasn't seen a
    /// swap in a while still needs an up-to-date observation to sample.
    function sync() external {
        _update();
    }

    function getAmountOut(uint256 amountIn, uint256 reserveIn, uint256 reserveOut)
        public
        pure
        returns (uint256)
    {
        uint256 amountInWithFee = amountIn * (BPS_DENOMINATOR - FEE_BPS);
        uint256 numerator = amountInWithFee * reserveOut;
        uint256 denominator = reserveIn * BPS_DENOMINATOR + amountInWithFee;
        return numerator / denominator;
    }

    /// @notice Spot price of one unit of token0, in token1, scaled by 1e18.
    /// @dev This is exactly the number a naive "read the pool" oracle would
    /// use, and exactly what one swap inside a single transaction can move.
    function spotPrice0() public view returns (uint256) {
        if (reserve0 == 0) return 0;
        return (reserve1 * Q) / reserve0;
    }

    /// @dev Called before every reserve change so the accumulator always
    /// reflects the price that was active up to `block.timestamp`.
    function _update() internal {
        // Same accepted uint32 timestamp truncation as the constructor.
        // forge-lint: disable-next-line(unsafe-typecast)
        uint32 blockTimestamp = uint32(block.timestamp);
        // Must wrap, as in Uniswap V2: a checked subtraction reverts for good
        // once the truncated timestamp rolls over.
        uint32 timeElapsed;
        unchecked {
            timeElapsed = blockTimestamp - blockTimestampLast;
        }
        if (timeElapsed > 0 && reserve0 > 0) {
            price0CumulativeLast += spotPrice0() * timeElapsed;
        }
        blockTimestampLast = blockTimestamp;
    }
}
