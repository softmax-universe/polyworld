"""Check the price-study ledger and its all-upgrade-level value criterion."""
import sys
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools/lvd"))
import healing_price_report as prices


def cases(fee=1500, infrastructure=0, wins=(True, True, True)):
    groups = {}
    budget = 15 * 475 + 3 * 700 + fee + infrastructure
    opponent = budget // 475
    for upgrade in range(3):
        label = f"fee{fee}-building{infrastructure}-u{upgrade}"
        groups[("healing-price-study", label)] = [dict(
            a="Archers", b="Archers", count_a="15", healers="3", healing="true",
            research_a=str(fee), infrastructure_a=str(infrastructure),
            upgrade_a=str(upgrade), upgrade_b=str(upgrade), count_b=str(opponent),
            cost_a=str(budget), cost_b=str(opponent * 475), seed=str(seed), mirror=str(mirror),
            outcome="A" if wins[upgrade] else "B")
            for seed in [1, 2] for mirror in [0, 1]]
    return groups


class HealingPriceTests(unittest.TestCase):
    def test_building_and_research_costs_are_separate_but_share_the_same_budget(self):
        groups = cases()
        groups.update(cases(fee=450, infrastructure=1050))
        result = prices.analyze(groups)
        self.assertEqual(len(result), 2)
        for row in result:
            self.assertEqual(row["budget"], 10725)
            self.assertEqual(row["opponent_archers"], 22)
            self.assertTrue(row["passes_screen"])
            self.assertEqual(row["upgrades"][0]["healer_price"], 700)

    def test_every_upgrade_level_must_meet_the_target(self):
        result = prices.analyze(cases(wins=(True, False, True)))
        self.assertFalse(result[0]["passes_screen"])

    def test_missing_upgrade_or_wrong_ratio_is_rejected(self):
        groups = cases()
        groups.pop(next(iter(groups)))
        with self.assertRaises(ValueError): prices.analyze(groups)
        groups = cases()
        for rows in groups.values():
            for row in rows: row["healers"] = "2"
        with self.assertRaises(ValueError): prices.analyze(groups)

    def test_opponent_cannot_leave_an_extra_archer_unpurchased(self):
        groups = cases()
        for rows in groups.values():
            for row in rows:
                row["count_b"] = "21"
                row["cost_b"] = str(21 * 475)
        with self.assertRaises(ValueError): prices.analyze(groups)

    def test_averaged_price_result_keeps_matched_seeds_across_upgrade_levels(self):
        groups = cases()
        last = list(groups)[-1]
        groups[last] = groups[last][:2]
        with self.assertRaises(ValueError): prices.analyze(groups)


if __name__ == "__main__":
    unittest.main()
