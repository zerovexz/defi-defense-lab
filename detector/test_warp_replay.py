"""Replay of the Warp Finance attack (December 2020) from real chain data.

The fixture holds every Sync log of the Uniswap V2 DAI/WETH pair in blocks
11473280-11473350, taken from block receipts. See fetch_warp_fixture.py.
"""

import json
import unittest
from pathlib import Path

from pricewatch import scan

FIXTURE = Path(__file__).parent / "fixtures" / "warp_2020_sync_logs.json"
ATTACK_TX = "0x8bb8dc5c7c830bac85fa48acad2505e9300a91c3ff239c9517d0cae33b595090"


class WarpReplayTest(unittest.TestCase):
    def setUp(self):
        self.logs = json.loads(FIXTURE.read_text())

    def test_only_the_attack_is_flagged(self):
        for threshold in (100, 300, 1000):
            with self.subTest(threshold=threshold):
                alerts = scan(self.logs, threshold)
                self.assertEqual([a.tx for a in alerts], [ATTACK_TX])

    def test_attack_is_reported_as_moved_and_restored(self):
        (alert,) = scan(self.logs, 300)
        self.assertGreater(alert.move_bps, 100_000)
        self.assertTrue(alert.restored)


if __name__ == "__main__":
    unittest.main()
