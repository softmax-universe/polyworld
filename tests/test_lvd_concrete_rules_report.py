import copy
import importlib.util
import json
import unittest
from pathlib import Path
import sys

TOOLS = Path(__file__).resolve().parents[1] / "tools" / "lvd"
sys.path.insert(0, str(TOOLS))
spec = importlib.util.spec_from_file_location("concrete_rules_report", TOOLS / "concrete_rules_report.py")
report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(report)


class ConcreteRulesTest(unittest.TestCase):
    prices = {"forces": {"Archers": {"gold": 450, "wood": 50},
                         "Soldiers": {"gold": 400, "wood": 0},
                         "Necrolytes": {"gold": 700, "wood": 0},
                         "Mages": {"gold": 900, "wood": 0},
                         "Spiders": {"gold": 0, "wood": 0}}}

    def test_seven_archers_buy_eight_soldiers(self):
        gold, wood = report.resources({"kind": "Archers", "count": 7}, self.prices)
        self.assertEqual((gold, wood), (3150, 350))
        self.assertEqual((gold + wood / 2) // 400, 8)

    def test_healers_and_first_research_are_charged_once(self):
        self.assertEqual(report.resources({"kind": "Archers", "count": 35,
            "healers": 7, "research_gold": 750}, self.prices), (21400, 1750))

    def test_mixed_army_keeps_wood_separate(self):
        self.assertEqual(report.resources({"kind": "Archers", "count": 4,
            "soldiers": 5}, self.prices), (3800, 200))

    def test_paid_summon_package_has_producer_and_shared_research(self):
        self.assertEqual(report.resources({"kind": "Mages", "count": 4,
            "summon": "SpidersSpell", "research_gold": 750}, self.prices), (4350, 0))
        self.assertEqual(report.description({"kind": "Mages", "count": 1,
            "summon": "DaemonSpell"}), "1 mage → 1 daemon")

    def test_timeout_only_passes_the_correct_goals(self):
        row = dict(outcome="timeout", seconds="180", left_a="1", left_b="1")
        self.assertFalse(report.success(row, "winA"))
        for goal in ["holdA", "nonLossA", "surviveA"]:
            self.assertTrue(report.success(row, goal))
        row["seconds"] = "60"
        self.assertFalse(report.success(row, "surviveA"))
        row.update(outcome="A", seconds="40", left_b="0")
        self.assertTrue(report.success(row, "surviveA"))
        row["left_a"] = "0"
        self.assertFalse(report.success(row, "surviveA"))

    def fixture(self):
        manifest = dict(seeds=8, pass_rate=.75)
        case = dict(id="fixture", goal="winA")
        rows = [dict(seed=str(s), mirror=str(m), outcome="A", seconds="30",
                     left_a="3", left_b="0") for s in range(1, 9) for m in (0, 1)]
        return case, rows, manifest

    def test_unanimous_small_sample_is_not_claimed_certain(self):
        case, rows, manifest = self.fixture()
        result = report.summarize(case, rows, 0, manifest)
        self.assertTrue(result["passed"])
        self.assertEqual(result["confidence"], "uncertain")
        self.assertLess(result["ci95"][0], .75)
        self.assertGreater(result["ci95"][0], .5)
        self.assertEqual(result["seed_sd"], 0)

    def test_missing_or_duplicate_seed_pairs_are_rejected(self):
        case, rows, manifest = self.fixture()
        for broken in [rows[:-1], rows + [copy.copy(rows[0])]]:
            with self.assertRaises(ValueError):
                report.summarize(case, broken, 0, manifest)

    def test_mixed_rules_accept_survival_without_requiring_a_win(self):
        manifest = json.loads((TOOLS / "balance_rules.json").read_text())
        cases = [c for c in manifest["cases"] if c["id"].startswith("mixed-vs-")]
        self.assertEqual(len(cases), 2)
        for case in cases:
            _, rows, _ = self.fixture()
            for row in rows:
                row.update(outcome="timeout", seconds="180", left_a="1", left_b="3")
            result = report.summarize(case, rows, 0, manifest)
            self.assertTrue(result["passed"])
            self.assertEqual(result["outcome_counts"], {"timeout": 16})
            for row in rows:
                row["seconds"] = "179.99"
            self.assertFalse(report.summarize(case, rows, 0, manifest)["passed"])
            for row in rows:
                row.update(outcome="A", seconds="40", left_b="0")
            self.assertTrue(report.summarize(case, rows, 0, manifest)["passed"])


if __name__ == "__main__":
    unittest.main()
