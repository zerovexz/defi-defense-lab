import unittest

from pricewatch import scan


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

    def test_logs_may_arrive_out_of_order(self):
        logs = [sync(2, 0, "b", 500, 20_000), sync(1, 0, "a", 1000, 10_000)]
        self.assertEqual([a.tx for a in scan(logs, 300)], ["b"])

    def test_first_transaction_and_empty_pool_are_skipped(self):
        logs = [sync(1, 0, "a", 0, 0), sync(2, 0, "b", 1000, 10_000)]
        self.assertEqual(scan(logs, 300), [])


if __name__ == "__main__":
    unittest.main()
