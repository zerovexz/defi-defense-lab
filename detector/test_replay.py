"""Replay real attacks from saved chain data.

Fixtures come from fetch_fixtures.py and case_inverse.py.
"""

import json
import unittest
from pathlib import Path

from pricewatch import price_of, scan

FIXTURES = Path(__file__).parent / "fixtures"
WARP = "0x8bb8dc5c7c830bac85fa48acad2505e9300a91c3ff239c9517d0cae33b595090"
CHEESE_BANK = "0x600a869aa3a259158310a233b815ff67ca41eab8961a49918c2031297a02f1cc"


def replay(name, threshold_bps):
    logs = json.loads((FIXTURES / f"{name}_sync_logs.json").read_text())
    baseline = json.loads((FIXTURES / f"{name}_baseline.json").read_text())
    return scan(logs, threshold_bps, price_of(baseline["reserves"]))


class ReplayTest(unittest.TestCase):
    def test_only_the_attack_is_flagged(self):
        for name, attack in (("warp_2020", WARP), ("cheese_bank_2020", CHEESE_BANK)):
            for threshold in (100, 300, 1000, 3000):
                with self.subTest(name=name, threshold=threshold):
                    self.assertEqual([a.tx for a in replay(name, threshold)], [attack])

    def test_inverse_attack_is_the_largest_alert_among_many(self):
        # Run unchanged on a thin pool: it catches the attack and is noisy.
        alerts = replay("inverse_2022", 300)
        self.assertEqual(len(alerts), 40)
        largest = max(alerts, key=lambda a: abs(a.move_bps))
        self.assertTrue(largest.tx.startswith("0x20a6dcff"))

    def test_warp_price_came_back(self):
        (alert,) = replay("warp_2020", 300)
        self.assertGreater(alert.move_bps, 100_000)
        self.assertTrue(alert.restored)

    def test_cheese_bank_price_stayed_higher(self):
        (alert,) = replay("cheese_bank_2020", 300)
        self.assertGreater(alert.end_bps, 10_000)
        self.assertFalse(alert.restored)


if __name__ == "__main__":
    unittest.main()
