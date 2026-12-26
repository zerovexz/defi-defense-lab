"""Rebuild the incident fixtures from public RPC endpoints.

Uses block receipts, because free endpoints refuse eth_getLogs for old blocks.
Usage: python detector/fetch_fixtures.py [warp_2020 cheese_bank_2020]
"""

import json
import sys
import time
from pathlib import Path

from pricewatch import GET_RESERVES, SYNC_TOPIC, rpc

URLS = ("https://eth.drpc.org", "https://ethereum-rpc.publicnode.com")
ARCHIVE_URLS = (
    "https://eth.drpc.org",
    "https://gateway.tenderly.co/public/mainnet",
    "https://eth-mainnet.public.blastapi.io",
)
KEEP = ("blockNumber", "logIndex", "transactionHash", "data")
# name: (Uniswap V2 pair, first block, last block)
INCIDENTS = {
    "warp_2020": ("0xa478c2975ab1ea89e8196811f51a7b7ade33eb11", 11473280, 11473350),
    "cheese_bank_2020": ("0x534f2675ff7b4161e46277b5914d33a5cb8dcf32", 11205348, 11205668),
}


def receipts(number, attempts=10):
    for attempt in range(attempts):
        try:
            result = rpc(URLS[attempt % len(URLS)], "eth_getBlockReceipts", [hex(number)])
            if result is not None:
                return result
        except (OSError, RuntimeError):
            pass
        time.sleep(2 * (attempt + 1))  # free endpoints rate limit
    raise RuntimeError(f"no receipts for block {number}")


def reserves(pair, block):
    call = {"to": pair, "data": GET_RESERVES}
    for url in ARCHIVE_URLS:
        try:
            return rpc(url, "eth_call", [call, hex(block)])
        except (OSError, RuntimeError) as error:
            failure = error
    raise RuntimeError(f"no archive endpoint answered: {failure}")


def main(names):
    for name in names:
        pair, first, last = INCIDENTS[name]
        folder = Path(__file__).parent / "fixtures"
        baseline = {"block": first - 1, "reserves": reserves(pair, first - 1)}
        (folder / f"{name}_baseline.json").write_text(json.dumps(baseline) + "\n")
        logs = [
            {key: log[key] for key in KEEP}
            for number in range(first, last + 1)
            for receipt in receipts(number)
            for log in receipt["logs"]
            if log["address"].lower() == pair and log["topics"][0] == SYNC_TOPIC
        ]
        out = folder / f"{name}_sync_logs.json"
        out.write_text(json.dumps(logs, indent=1) + "\n")
        print(f"{name}: {len(logs)} logs written")


if __name__ == "__main__":
    main(sys.argv[1:] or INCIDENTS)
