# Inverse Finance, 2 April 2022: detection and triage

Written by Claude (AI), requested by zerovexz. No person has independently
reviewed it. Reproduce the numbers with `python detector/case_inverse.py`
(Python standard library, public archive node).

## The report being triaged

"INV's price in Inverse's lending market can be pushed up by trading in one
thin SushiSwap pool, and then borrowed against."

**Verdict: real. Severity: critical.** It needed capital for one block and
led to loans of other depositors' assets.

## Evidence

| Block | What happened | Oracle price of INV |
|---|---|---|
| 14506357 | Before | $394.23 |
| 14506358 | [One transaction](https://etherscan.io/tx/0x20a6dcff06a791a7f8be9f423053ce8caee3f9eecc31df32445fc98d4ccd8365) pushes the INV/WETH pool price up about 56 times | $393.88 |
| 14506359 | [Next block, the loans](https://etherscan.io/tx/0x600373f67521324c8068cfd025f121a0843d57ec813411661b07edc5ff781842) | $20,926.79 |
| 14506360 | After | $10,517.52 |

Borrowed in that one transaction: 3,999,669.03 DOLA, 1,588.26 ETH, 94.03 WBTC
and 39.37 YFI.

Prices come from the oracle the market's comptroller pointed to at each block,
read at the end of the block.

**Cause.** Public analyses attribute it to a Keep3r-based time-weighted oracle
on the SushiSwap pool with a very short window
([CertiK](https://www.certik.com/resources/blog/inverse-finance-02-april-2022),
[RedStone](https://blog.redstone.finance/2022/08/03/oracle-attacks-1-inverse-finance-15m-stolen/)).
The table fits that: the oracle does not move in the manipulation block and
jumps in the next. The oracle's source code was not reviewed here.

**Fix.** Use an averaging window long enough that holding a manipulated price
costs more than can be borrowed, cross-check an independent feed, and cap
borrowing against thinly traded collateral.

## Detection

`detector/` was run on the pool with no code change, over a window fixed before
the first run: 10,000 blocks before the manipulation to 20 after.

| Threshold | Alerts | Before the attack | The attack | After |
|---|---|---|---|---|
| 100 bps | 51 | 40 | 1 | 10 |
| 300 bps (default) | 40 | 29 | 1 | 10 |
| 1000 bps | 9 | 1 | 1 | 7 |
| 3000 bps | 5 | 0 | 1 | 4 |

- **Caught:** yes, and it is the largest move in the window by far.
- **Lead time:** the alert is for block 14506358 and the loans are in the next
  block. That is one block, about 13 seconds, useful only to an automatic pause.
- **Noise:** bad. 48 transactions touched the pool before the attack block, and
  29 of them alerted at the default. A fixed threshold does not suit a thin
  pool. 3000 bps looks clean here, but it was picked after seeing this data, so
  it is not evidence that it would work elsewhere.

## Limits

One pool and one incident, chosen because it was known to be a manipulation of
a pool this tool can read. It does not show how often the tool would miss
attacks or raise false alarms in general.
