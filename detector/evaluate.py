"""Score the detector on past attacks that played no part in designing it.

The list and the rule in pricewatch.py were both fixed before any of these were
run. Every case is reported, including misses.

Usage:
    python detector/evaluate.py                 score the saved data (offline)
    python detector/evaluate.py --fetch [URL]   download it again (archive node)
"""

import gzip
import json
import sys
from pathlib import Path

import pricewatch as p

URL = "https://gateway.tenderly.co/public/mainnet"
DATA = Path(__file__).parent / "fixtures" / "unseen"
BEFORE, AFTER = 10_000, 20  # blocks around the attack, as in the Inverse case
THRESHOLD_BPS = 300

# Ethereum incidents listed by DeFiHackLabs (github.com/SunWeb3Sec/DeFiHackLabs)
# as price manipulation or a sharp move involving a Uniswap V2 or SushiSwap
# pool. Harvest Finance was left out beforehand: its manipulated pool was Curve.
CASES = {
    "indexed_finance_2021": "0x44aad3b853866468161735496a5d9cc961ce5aa872924c5d78673076b1cd95aa",
    "sushi_badger_digg_2021": "0x0af5a6d2d8b49f68dcfd4599a0e767450e76e08a5aeba9b3d534a604d308e60b",
    "snood_2022": "0x9a6227ef97d7ce75732645bd604ef128bb5dfbc1bfbe0966ad1cd2870d45a20e",
    "circle_1_2022": "0xa4e650772f6e6b7ecc0964fe4c3854850669d1467570a2fa2b6edfa0f112c4b7",
    "circle_2_2022": "0xf1818f62c635e5c80ef16b7857da812c74ce330ebed46682b4d173bffe84c666",
    "mevbot_a47b_2022": "0x35ecf595864400696853c53edf3e3d60096639b6071cadea6076c9c6ceb921c1",
}

KEYS = ("blockNumber", "logIndex", "transactionHash", "data")


def reserves_at(url, pair, block):
    """Raw getReserves reply, or None if the pool did not exist yet."""
    try:
        reply = p.rpc(url, "eth_call", [{"to": pair, "data": p.GET_RESERVES}, hex(block)])
    except RuntimeError:
        return None
    return reply if len(reply) >= 130 else None


def fetch(url):
    p.CHUNK = 1000
    DATA.mkdir(parents=True, exist_ok=True)
    for name, tx in CASES.items():
        receipt = p.rpc(url, "eth_getTransactionReceipt", [tx]) if len(tx) == 66 else None
        if receipt is None:
            print(f"{name}: no transaction with this hash, skipped")
            continue
        block = int(receipt["blockNumber"], 16)
        pairs = sorted(
            {log["address"] for log in receipt["logs"] if log["topics"][0] == p.SYNC_TOPIC}
        )
        case = {"tx": tx, "block": block, "pairs": {}}
        for pair in pairs:
            logs = p.fetch_logs(url, pair, block - BEFORE, block + AFTER)
            case["pairs"][pair] = {
                "reserves": reserves_at(url, pair, block - BEFORE - 1),
                "logs": [[log[key] for key in KEYS] for log in logs],
            }
        with gzip.GzipFile(DATA / f"{name}.json.gz", "wb", mtime=0) as file:
            file.write(json.dumps(case, separators=(",", ":")).encode())
        print(f"{name}: block {block}, {len(pairs)} V2-style pools")


def load(name):
    with gzip.open(DATA / f"{name}.json.gz", "rt") as file:
        return json.load(file)


def score(case, multiple):
    """Per pool: was the attack flagged, and how many earlier alerts were there."""
    results = []
    for pair, saved in case["pairs"].items():
        logs = [dict(zip(KEYS, row)) for row in saved["logs"]]
        baseline = p.price_of(saved["reserves"]) if saved["reserves"] else None
        alerts = p.scan(logs, THRESHOLD_BPS, baseline, multiple)
        earlier = sum(int(row[0], 16) < case["block"] for row in saved["logs"])
        results.append(
            {
                "pair": pair,
                "caught": any(a.tx == case["tx"] for a in alerts),
                "alerts_before": sum(a.block < case["block"] for a in alerts),
                "updates_before": earlier,
            }
        )
    return results


def main(argv):
    if argv[:1] == ["--fetch"]:
        fetch(argv[1] if len(argv) > 1 else URL)
    totals = {0: [0, 0], p.MULTIPLE: [0, 0]}  # caught, alerts before
    print(f"{'case':24} {'pools':>5} {'fixed rule':>16} {'adaptive rule':>16}")
    scored = 0
    for name in CASES:
        if not (DATA / f"{name}.json.gz").exists():
            print(f"{name:24} no data")
            continue
        case = load(name)
        scored += 1
        cells = []
        for multiple in totals:
            results = score(case, multiple)
            caught = any(r["caught"] for r in results)
            noise = sum(r["alerts_before"] for r in results)
            totals[multiple][0] += caught
            totals[multiple][1] += noise
            cells.append(f"{'caught' if caught else 'MISSED'}, {noise} other")
        print(f"{name:24} {len(case['pairs']):>5} {cells[0]:>16} {cells[1]:>16}")
    for multiple, (caught, noise) in totals.items():
        label = "adaptive" if multiple else "fixed"
        print(f"{label}: caught {caught} of {scored}, {noise} alerts before the attacks")


if __name__ == "__main__":
    main(sys.argv[1:])
