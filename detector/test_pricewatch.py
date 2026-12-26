import unittest

from pricewatch import MULTIPLE, WARMUP, scan


def sync(block, index, tx, reserve0, reserve1):
    return {
        "blockNumber": hex(block),
        "logIndex": hex(index),
        "transactionHash": tx,
        "data": f"0x{reserve0:064x}{reserve1:064x}",
    }


class ScanTest(unittest.TestCase):
    def test_small_trades_are_quiet(self):
        logs = [sync(1, 0, "a", 1000, 10_000), sync(2, 0, "b", 999, 10_010)]
        self.assertEqual(scan(logs, 300), [])

    def test_large_move_is_flagged(self):
        # The shape of the lab's oracle case: price 10 to about 89.8.
        logs = [
            sync(1, 0, "a", 100_000, 1_000_000),
            sync(2, 0, "b", 33_401, 3_000_000),
        ]
        [alert] = scan(logs, 300)
        self.assertEqual(alert.tx, "b")
        self.assertGreater(alert.move_bps, 70_000)
        self.assertFalse(alert.restored)

    def test_move_and_restore_inside_one_transaction_is_flagged(self):
        logs = [
            sync(1, 0, "a", 1000, 10_000),
            sync(2, 0, "b", 500, 20_000),
            sync(2, 1, "b", 1000, 10_000),
        ]
        [alert] = scan(logs, 300)
        self.assertTrue(alert.restored)

    def test_baseline_lets_the_first_transaction_be_judged(self):
        attack = [sync(5, 0, "0xa", 1, 2)]
        self.assertEqual(scan(attack, 300), [])
        (alert,) = scan(attack, 300, baseline=1.0)
        self.assertEqual(alert.tx, "0xa")

    def test_large_leftover_is_not_restored_however_high_the_peak(self):
        logs = [sync(5, 0, "0xa", 1, 1000), sync(5, 1, "0xa", 2, 5)]
        (alert,) = scan(logs, 300, baseline=1.0)
        self.assertFalse(alert.restored)

    def test_logs_may_arrive_out_of_order(self):
        logs = [sync(2, 0, "b", 500, 20_000), sync(1, 0, "a", 1000, 10_000)]
        self.assertEqual([a.tx for a in scan(logs, 300)], ["b"])

    def test_first_transaction_and_empty_pool_are_skipped(self):
        logs = [sync(1, 0, "a", 0, 0), sync(2, 0, "b", 1000, 10_000)]
        self.assertEqual(scan(logs, 300), [])

    def jumpy_pool(self, swings, last_price):
        """A pool alternating between 1000 and 1050, then one more trade."""
        logs = [sync(n, 0, str(n), 1000, 1000 if n % 2 else 1050) for n in range(1, swings)]
        return logs + [sync(swings, 0, "last", 1000, last_price)]

    def test_adaptive_ignores_what_is_usual_for_the_pool(self):
        logs = self.jumpy_pool(WARMUP + 10, 1100)
        self.assertEqual(scan(logs, 300)[-1].tx, "last")
        flagged = [a.tx for a in scan(logs, 300, multiple=MULTIPLE)]
        self.assertNotIn("last", flagged)

    def test_adaptive_still_flags_an_unusual_move(self):
        logs = self.jumpy_pool(WARMUP + 10, 9000)
        self.assertEqual(scan(logs, 300, multiple=MULTIPLE)[-1].tx, "last")

    def test_adaptive_uses_the_fixed_threshold_while_warming_up(self):
        logs = self.jumpy_pool(5, 1100)
        self.assertEqual(scan(logs, 300, multiple=MULTIPLE), scan(logs, 300))


if __name__ == "__main__":
    unittest.main()
