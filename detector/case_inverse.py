"""Reproduce every number in docs/case_inverse.md from a public archive node.

Usage: python detector/case_inverse.py [rpc-url]
"""

import json
import sys
from pathlib import Path

import pricewatch as p

URL = "https://gateway.tenderly.co/public/mainnet"
PAIR = "0x328dfd0139e26cb0fef7b0742b49b0fe4325f821"  # SushiSwap INV/WETH
COMPTROLLER = "0x4dcf7407ae5c07f8681e1659f626e114a7667339"
XINV = "0x1637e4e9941d55703a7a5e7807d6ada3f7dcd61b"
MANIPULATION_BLOCK = 14506358
FIRST, LAST = MANIPULATION_BLOCK - 10000, MANIPULATION_BLOCK + 20
ATTACK = "0x20a6dcff06a791a7f8be9f423053ce8caee3f9eecc31df32445fc98d4ccd8365"
BORROW_TX = "0x600373f67521324c8068cfd025f121a0843d57ec813411661b07edc5ff781842"
BORROW_TOPIC = "0x13ed6866d4e1ee6da46f845c46d7e54120883d75c5ea9a2dacc1c4ca8984ab80"
FIXTURES = Path(__file__).parent / "fixtures"


def call(url, to, data, block="latest"):
    return p.rpc(url, "eth_call", [{"to": to, "data": data}, block])


def oracle_price(url, block):
    """What Inverse's own oracle said INV was worth at the end of `block`."""
    oracle = "0x" + call(url, COMPTROLLER, "0x7dc0d1d0", hex(block))[26:]
    data = "0xfc57d4df" + "0" * 24 + XINV[2:]  # getUnderlyingPrice(xINV)
    return int(call(url, oracle, data, hex(block)), 16) / 1e18


def symbol_and_decimals(url, market):
    try:
        token = "0x" + call(url, market, "0x6f307dc3")[26:]  # underlying()
    except RuntimeError:
        return "ETH", 18  # the ETH market has no underlying token
    raw = bytes.fromhex(call(url, token, "0x95d89b41")[2:])
    name = raw[64 : 64 + int.from_bytes(raw[32:64], "big")].decode()
    return name, int(call(url, token, "0x313ce567"), 16)


def main(url=URL):
    p.CHUNK = 1000
    logs = [
        {k: log[k] for k in ("blockNumber", "logIndex", "transactionHash", "data")}
        for log in p.fetch_logs(url, PAIR, FIRST, LAST)
    ]
    reserves = call(url, PAIR, p.GET_RESERVES, hex(FIRST - 1))
    (FIXTURES / "inverse_2022_sync_logs.json").write_text(json.dumps(logs, indent=1) + "\n")
    baseline = {"block": FIRST - 1, "reserves": reserves}
    (FIXTURES / "inverse_2022_baseline.json").write_text(json.dumps(baseline) + "\n")

    print(f"blocks {FIRST}-{LAST}, {len(logs)} pool updates")
    for threshold in (100, 300, 1000, 3000):
        alerts = p.scan(logs, threshold, p.price_of(reserves))
        before = sum(a.block < MANIPULATION_BLOCK for a in alerts)
        hit = sum(a.tx == ATTACK for a in alerts)
        print(
            f"{threshold} bps: {len(alerts)} alerts "
            f"({before} before, {hit} attack, {len(alerts) - before - hit} after)"
        )

    for block in range(MANIPULATION_BLOCK - 1, MANIPULATION_BLOCK + 3):
        print(f"oracle at block {block}: ${oracle_price(url, block):,.2f}")

    receipt = p.rpc(url, "eth_getTransactionReceipt", [BORROW_TX])
    for log in receipt["logs"]:
        if log["topics"][0] == BORROW_TOPIC:
            name, decimals = symbol_and_decimals(url, log["address"])
            amount = int(log["data"][66:130], 16) / 10**decimals
            print(f"borrowed {amount:,.2f} {name}")


if __name__ == "__main__":
    main(*sys.argv[1:2])
