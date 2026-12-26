"""Pin the results on the attacks that played no part in the design."""

import unittest

import evaluate
import pricewatch

CAUGHT = {"indexed_finance_2021", "sushi_badger_digg_2021", "snood_2022"}


def results(name, multiple):
    return evaluate.score(evaluate.load(name), multiple)


class UnseenTest(unittest.TestCase):
    def test_three_of_six_are_caught_by_both_rules(self):
        for multiple in (0, pricewatch.MULTIPLE):
            caught = {
                name
                for name in evaluate.CASES
                if any(pool["caught"] for pool in results(name, multiple))
            }
            self.assertEqual(caught, CAUGHT)

    def test_alerts_before_the_attacks(self):
        for multiple, expected in ((0, 38), (pricewatch.MULTIPLE, 32)):
            total = sum(
                pool["alerts_before"]
                for name in evaluate.CASES
                for pool in results(name, multiple)
            )
            self.assertEqual(total, expected)

    def test_the_missed_attacks_barely_moved_any_price(self):
        for name in set(evaluate.CASES) - CAUGHT:
            case = evaluate.load(name)
            for pool in case["pairs"].values():
                logs = [dict(zip(evaluate.KEYS, row)) for row in pool["logs"]]
                baseline = pricewatch.price_of(pool["reserves"])
                (attack,) = [
                    a for a in pricewatch.scan(logs, 0, baseline) if a.tx == case["tx"]
                ]
                self.assertLess(abs(attack.move_bps), 10)


if __name__ == "__main__":
    unittest.main()
