"""The upgrade poster's breakpoints must follow the tested budgets and results."""

import json
from pathlib import Path
import sys
import unittest


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools/lvd"))

from upgrade_break_even import summarize


class UpgradeBreakEvenTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.report = json.loads((ROOT / "docs/lvd-balance/upgrade-break-even.json").read_text())

    def test_studies_cover_both_tiers_for_each_research_and_troop(self):
        expected = [("Archers", "Keenflight Arrows"), ("Soldiers", "Tempered Edges"),
                    ("Riders", "Tempered Edges"), ("Riders", "Windrunner Training"),
                    *((unit, "Runed Plating") for unit in ("Archers", "Soldiers", "Riders", "Catapults"))]
        rows = self.report["rows"]
        self.assertCountEqual([(row["unit"], row["upgrade"], row["tier"]) for row in rows],
                              [(unit, upgrade, tier) for unit, upgrade in expected for tier in (1, 2)])

    def test_counts_are_first_pass_and_sustained_pass_under_whole_unit_budget(self):
        metadata = ("unit", "upgrade", "tier", "researchGold", "researchWood", "unitGold", "unitWood", "extraUnits")
        for row in self.report["rows"]:
            with self.subTest(unit=row["unit"], upgrade=row["upgrade"], tier=row["tier"]):
                unit_cost = 2 * row["unitGold"] + row["unitWood"]
                research_cost = 2 * row["researchGold"] + row["researchWood"]
                self.assertEqual(row["extraUnits"], research_cost // unit_cost)
                source = [{**{key: row[key] for key in metadata}, **point} for point in row["series"]]
                summary = summarize(source, self.report["maximum"], self.report["seedCount"])
                for key in ("minimumCount", "qualifyingWins", "sustainedFrom"):
                    self.assertEqual(row[key], summary[key])

    def test_report_preserves_actual_trial_counts(self):
        points = [point for row in self.report["rows"] for point in row["series"]]
        self.assertTrue(all(point["trials"] % self.report["mirrors"] == 0 for point in points))
        self.assertTrue(all(0 < point["trials"] <= self.report["trials"] for point in points))
        self.assertEqual(sum(point["trials"] for point in points), self.report["totalBattles"])


if __name__ == "__main__":
    unittest.main()
