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

## Replayed against a real attack

The Warp Finance attack of December 2020, on the Uniswap V2 DAI/WETH pair,
blocks 11473280 to 11473350 (59 transactions touched the pool):

- One alert at 100, 300 and 1000 bps: the
  [attack transaction](https://etherscan.io/tx/0x8bb8dc5c7c830bac85fa48acad2505e9300a91c3ff239c9517d0cae33b595090),
  with a peak move of about +200,000 bps.
- The first run found a bug. The attack ended 263 bps from where it started,
  so at 100 and 300 bps it was not labelled "moved and restored". The rule was
  changed to compare the leftover with the peak, not with the threshold.

`test_warp_replay.py` repeats this offline from saved chain data.

Read this narrowly: it is one attack, the window was chosen knowing where the
attack was, the 10% restore rule was set after seeing it, and the detector
only reports a transaction after it is mined, so it could not have stopped it.

## Limits

- An alert means a sharp move, not an attack. Ordinary large trades trigger it,
  and this is exactly what happened in every alert measured so far.
- A move and its reversal split across two transactions show as two alerts and
  are not marked as restored.
- Uniswap V2 `Sync` events only; no V3 or Curve.
- Free endpoints often serve only recent logs.
