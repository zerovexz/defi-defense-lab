# pricewatch

Flags transactions that move a Uniswap V2 style pool's price sharply, including
moves that are undone inside the same transaction. It only reads public logs.
Python standard library, no install.

```bash
python detector/pricewatch.py --rpc <JSON-RPC URL> \
  --pair 0xB4e16d0168e52d35CaCD2c6185b44281Ec28C9Dc --blocks 5000 --threshold-bps 100
python -m unittest discover -s detector
```

## Measured on mainnet

Ethereum blocks 26700865 to 26709864 (9,000 blocks):

| Pool | Transactions | Alerts at 100 bps | Alerts at 300 bps |
|---|---|---|---|
| USDC/WETH | 1143 | 2 | 0 |
| WETH/USDT | 962 | 2 | 0 |

These count how noisy it is. All 4 alerts above were investigated on Etherscan;
see [`docs/alert_triage.md`](../docs/alert_triage.md). All 4 were real large
price moves and none were attacks: two were ordinary large swaps, and one
multi-protocol arbitrage route produced the other two.

## Replayed against real attacks

Both on Uniswap V2 pairs, from saved chain data (`test_replay.py`):

| Attack | Blocks | Transactions on the pool | Alerts at 100 to 3000 bps |
|---|---|---|---|
| [Warp Finance](https://etherscan.io/tx/0x8bb8dc5c7c830bac85fa48acad2505e9300a91c3ff239c9517d0cae33b595090), Dec 2020 | 11473280-11473350 | 59 | 1, the attack |
| [Cheese Bank](https://etherscan.io/tx/0x600a869aa3a259158310a233b815ff67ca41eab8961a49918c2031297a02f1cc), Nov 2020 | 11205348-11205668 | 1 | 1, the attack |

Each replay found a bug:

- Warp: the attack ended 263 bps from its start and was not labelled
  "moved and restored".
- Cheese Bank: **the first run missed the attack.** It was the only transaction
  on the pool in the range, and the first transaction was used as the starting
  price instead of being judged. The detector now reads the price just before
  the range with `getReserves`.
- Cheese Bank also showed that the new Warp label rule was wrong: it called a
  price that ended 152% higher "restored".

Read this narrowly. Both attacks were chosen and located in advance, and the
rules were fixed after seeing them, so neither is now an unseen test. The
Cheese Bank range holds no other trades, so it says nothing about false alarms.
Alerts arrive after a transaction is mined, so nothing is prevented. Reading an
old starting price needs an archive node; without one the tool warns that the
first transaction is not checked.

## A third attack, run without changes

Inverse Finance, April 2022: the attack was flagged one block before the loans,
along with 39 other alerts at 300 bps on the same thin pool.
[Case study](../docs/case_inverse.md).

## Limits

- An alert means a sharp move, not an attack. Ordinary large trades trigger it,
  and this is exactly what happened in every alert measured so far.
- A move and its reversal split across two transactions show as two alerts and
  are not marked as restored.
- Uniswap V2 `Sync` events only; no V3 or Curve.
- Free endpoints often serve only recent logs.
