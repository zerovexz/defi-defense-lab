# Triage of the detector's real alerts

Triage by Claude (AI), requested by zerovexz. No person has independently
reviewed these verdicts.

`detector/README.md` reports 4 alerts at a 100bps threshold from a 9,000
block scan of two Uniswap V2 pools (USDC/WETH and WETH/USDT), and says
plainly that none of them had been looked into. This closes that gap: each
alert's transaction was pulled from Etherscan and read.

## Method

For each alert, open its transaction hash on Etherscan and check:

- How many logs and token transfers it has. A single swap has a handful; a
  multi-hop route or bundle has dozens or hundreds.
- Who the sender and the contract are, and whether funds flow out to
  anywhere other than the sender.
- Whether the swap is a plain, direct trade on the watched pool, or a leg of
  something larger.

A verdict of "not an attack" means the shape of the transaction does not
match a drain: no flash loan taken and repaid in the same transaction, no
funds leaving to an address other than the sender, no reentrant call back
into the pool. It does not mean the trade was unprofitable or that the
sender was an ordinary retail trader.

## The 4 alerts, 3 transactions

All 4 alerts are in block 26706799 and reduce to 3 unique transactions
(one transaction moved both watched pools and so produced one alert in
each pool's log).

| Pool | Move | Transaction |
| --- | --- | --- |
| USDC/WETH | -263bps | [`0x5bfb9565...`](https://etherscan.io/tx/0x5bfb95653c9d150949352d5fd4c30c758f53135cbfea6ea0ac4eb7002d273878) |
| USDC/WETH | +177bps | [`0x24e4b15b...`](https://etherscan.io/tx/0x24e4b15bc8b9e4078f29cc890cdd388c91bbd1e57012f11f515ab2de36c66609) |
| WETH/USDT | +241bps | [`0x5bfb9565...`](https://etherscan.io/tx/0x5bfb95653c9d150949352d5fd4c30c758f53135cbfea6ea0ac4eb7002d273878) (same tx) |
| WETH/USDT | -193bps | [`0xfe58283e...`](https://etherscan.io/tx/0xfe58283e5492d37e0d6d8750d1895d5ef6973e46241dd78d25fee313a12a9eda) |

### `0x5bfb9565...`: a large multi-protocol route, not an attack

301 logs and 165 token transfers, touching Uniswap V2, V3 and V4, Curve,
Morpho, Fluid, Ekubo, Sky and Ring Protocol, all from and back to the same
address. It borrows 30,000,000 crvUSD from Curve's flash lender partway
through and repays it in the same transaction, alongside the rest of the
route. The transaction fee was 0.0027 ETH (about $4) against roughly a
million dollars of value moved, and the last internal transfer pays
BuilderNet, which is how a searcher pays a block builder to include a
bundle.

This is a large automated arbitrage or rebalancing route, not a drain: the
flash-borrowed crvUSD is repaid, nothing leaves to a third party, and the
same address is both sender and ultimate receiver throughout. It happened
to pass through both watched pools as two legs of a much longer route,
which is why it set off alerts in both.

### `0x24e4b15b...` and `0xfe58283e...`: plain large swaps

Both are a single, direct swap straight on the watched Uniswap V2 pool: WETH
for USDC in one, WETH for USDT in the other, each worth $56,000-70,000, four
logs, two token transfers, sender and contract behaving exactly like an
ordinary trade. Both landed in the same block as the route above, and both
moved the price in the opposite direction from it, which is consistent with
the earlier transaction's slippage being partly arbitraged back by other
traders in the same block.

## What this does and does not establish

Reading a transaction's logs and transfers rules out the attack shapes a
flash-loan oracle manipulation or a drain would leave (borrow, manipulate,
profit, repay, to a different final address than the pool's own
counterparties). It does not prove intent, and it does not rule out a more
subtle strategy this method would not catch. No private mempool data or
order flow was available, only what Etherscan shows from the public chain.

## What this changes

`detector/README.md` previously said no alert had been investigated. All 4
alerts from the measurement it reports now have a verdict, and all 4 are
real price moves that are not attacks: two are ordinary large swaps, and one
large route (producing 2 of the 4 alerts) is an automated arbitrage/
rebalancing transaction using a flash loan it repays, not an exploit.
