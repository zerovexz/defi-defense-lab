"""Rebuild fixtures/warp_2020_sync_logs.json from a public RPC endpoint.

Uses block receipts, because free endpoints refuse eth_getLogs for old blocks.
"""

import json
import sys
import time
from pathlib import Path

from pricewatch import SYNC_TOPIC, rpc

PAIR = "0xa478c2975ab1ea89e8196811f51a7b7ade33eb11"  # Uniswap V2 DAI/WETH
KEEP = ("blockNumber", "logIndex", "transactionHash", "data")


def receipts(urls, number, attempts=10):
    for attempt in range(attempts):
        try:
            url = urls[attempt % len(urls)]
            return rpc(url, "eth_getBlockReceipts", [hex(number)])
        except (OSError, RuntimeError):
            if attempt == attempts - 1:
                raise
            time.sleep(2 * (attempt + 1))  # free endpoints rate limit


def main(urls):
    logs = []
    for number in range(11473280, 11473351):
        for receipt in receipts(urls, number):
            logs += [
                {key: log[key] for key in KEEP}
                for log in receipt["logs"]
                if log["address"].lower() == PAIR and log["topics"][0] == SYNC_TOPIC
            ]
    out = Path(__file__).parent / "fixtures" / "warp_2020_sync_logs.json"
    out.write_text(json.dumps(logs, indent=1) + "\n")
    print(f"{len(logs)} logs written")


if __name__ == "__main__":
    main(sys.argv[1:] or ["https://eth.drpc.org", "https://ethereum-rpc.publicnode.com"])
