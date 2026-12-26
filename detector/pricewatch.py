"""Flag transactions that move a Uniswap V2 style pool's price sharply.

Read-only: it only reads public `Sync` event logs. Standard library only.
"""

import argparse
import json
import sys
import urllib.request
from collections import deque
from dataclasses import dataclass

SYNC_TOPIC = "0x1c411e9a96e071241c2f21f7726b17ae89e3cab4c78be50e062b03a9fffbbad1"
CHUNK = 500
GET_RESERVES = "0x0902f1ac"
# The adaptive rule. These were set on the Warp, Cheese Bank and Inverse replays
# and fixed before evaluate.py fetched any other attack. Do not tune them on it.
MULTIPLE = 3  # alert only above this many times the pool's usual large move
HISTORY = 50  # how many earlier price-moving transactions "usual" is taken from
WARMUP = 20  # with fewer than this, only the fixed threshold applies


@dataclass(frozen=True)
class Alert:
    block: int
    tx: str
    move_bps: float  # largest move away from the pre-transaction price
    end_bps: float  # where the price sat when the transaction finished
    restored: bool  # moved and came back inside the same transaction
    usual_bps: float  # 90th percentile of recent moves, 0 while warming up


def decode(log):
    """Return (block, log_index, tx_hash, price) or None for an empty pool."""
    price = price_of(log["data"])
    if price is None:
        return None
    return (
        int(log["blockNumber"], 16),
        int(log["logIndex"], 16),
        log["transactionHash"],
        price,
    )


def price_of(data):
    """Price from reserve0 and reserve1, as laid out by Sync and getReserves."""
    reserve0, reserve1 = int(data[2:66], 16), int(data[66:130], 16)
    if reserve0 == 0 or reserve1 == 0:
        return None
    return reserve1 / reserve0


def usual_move(history):
    """The 90th percentile of recent move sizes, or 0 if there are too few."""
    if len(history) < WARMUP:
        return 0
    ordered = sorted(history)
    return ordered[int(0.9 * (len(ordered) - 1))]


def scan(logs, threshold_bps, baseline=None, multiple=0):
    """Compare every transaction's prices with the price just before it.

    `baseline` is the price before the first log. Without it the first
    transaction only sets the starting price and is never judged.

    With `multiple` set, a move must also be that many times larger than the
    pool's own recent moves, so a thin, jumpy pool raises fewer alerts.
    """
    events = sorted(e for e in map(decode, logs) if e)
    # [(block, tx, [prices])] in chain order
    txs = [(None, None, [baseline])] if baseline else []
    for block, _, tx, price in events:
        if txs and txs[-1][1] == tx:
            txs[-1][2].append(price)
        else:
            txs.append((block, tx, [price]))

    alerts = []
    history = deque(maxlen=HISTORY)
    for (_, _, before), (block, tx, prices) in zip(txs, txs[1:]):
        reference = before[-1]
        moves = [(p / reference - 1) * 10_000 for p in prices]
        peak = max(moves, key=abs)
        usual = usual_move(history)
        # Only transactions that moved the price say what is usual.
        if abs(peak) >= 1:
            history.append(abs(peak))
        if abs(peak) >= max(threshold_bps, multiple * usual):
            # Both limits matter. Warp ended 263 bps off, above a 100 bps
            # threshold. Cheese Bank undid 99.99% of its move and still ended
            # 152% above the start.
            restored = abs(moves[-1]) < min(abs(peak) / 10, 1000)
            alerts.append(Alert(block, tx, peak, moves[-1], restored, usual))
    return alerts


def rpc(url, method, params):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params})
    request = urllib.request.Request(
        url,
        body.encode(),
        {"Content-Type": "application/json", "User-Agent": "pricewatch"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        reply = json.load(response)
    if "error" in reply:
        raise RuntimeError(reply["error"])
    return reply["result"]


def fetch_logs(url, pair, first, last):
    logs = []
    for start in range(first, last + 1, CHUNK):
        logs += rpc(
            url,
            "eth_getLogs",
            [
                {
                    "address": pair,
                    "topics": [SYNC_TOPIC],
                    "fromBlock": hex(start),
                    "toBlock": hex(min(start + CHUNK - 1, last)),
                }
            ],
        )
    return logs


def price_at(url, pair, block):
    """The pool's price at the end of `block`. Old blocks need an archive node."""
    call = {"to": pair, "data": GET_RESERVES}
    return price_of(rpc(url, "eth_call", [call, hex(block)]))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rpc", required=True, help="Ethereum JSON-RPC URL")
    parser.add_argument("--pair", required=True, help="Uniswap V2 style pair address")
    parser.add_argument("--blocks", type=int, default=1000, help="how far back to look")
    parser.add_argument("--to-block", type=int, help="last block (default: latest)")
    parser.add_argument("--threshold-bps", type=float, default=300)
    parser.add_argument(
        "--adaptive",
        action="store_true",
        help=f"also require {MULTIPLE}x the pool's usual large move",
    )
    args = parser.parse_args(argv)

    try:
        last = args.to_block or int(rpc(args.rpc, "eth_blockNumber", []), 16)
        first = last - args.blocks + 1
        logs = fetch_logs(args.rpc, args.pair, first, last)
    except (OSError, RuntimeError) as error:
        print(f"RPC request failed: {error}", file=sys.stderr)
        return 1

    try:
        baseline = price_at(args.rpc, args.pair, first - 1)
    except (OSError, RuntimeError, ValueError):
        baseline = None
        print(
            "warning: no price before the range, so its first transaction is not checked",
            file=sys.stderr,
        )

    multiple = MULTIPLE if args.adaptive else 0
    alerts = scan(logs, args.threshold_bps, baseline, multiple)
    for alert in alerts:
        kind = "moved and restored" if alert.restored else "moved"
        print(
            f"block {alert.block} {alert.tx} {kind} {alert.move_bps:+.0f} bps, "
            f"ended {alert.end_bps:+.0f} bps"
        )
    transactions = len({log["transactionHash"] for log in logs})
    print(
        f"blocks {first}-{last}: {transactions} transactions touched the pool, "
        f"{len(alerts)} alerts at {args.threshold_bps:g} bps"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
