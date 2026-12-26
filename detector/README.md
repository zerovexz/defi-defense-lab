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
multi-protocol arbitrage route produced the other two. This still does not
show the detector catches attacks, since it has not been run against a known
incident. Unit tests use synthetic logs.

## Limits

- An alert means a sharp move, not an attack. Ordinary large trades trigger it,
  and this is exactly what happened in every alert measured so far.
- A move and its reversal split across two transactions show as two alerts and
  are not marked as restored.
- Uniswap V2 `Sync` events only; no V3 or Curve.
- Free endpoints often serve only recent logs.
