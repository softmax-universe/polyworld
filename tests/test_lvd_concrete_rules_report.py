import copy
import importlib.util
import json
import unittest
from pathlib import Path
import sys

TOOLS = Path(__file__).resolve().parents[1] / "tools" / "lvd"
EXPORT = Path(__file__).resolve().parents[1] / "docs" / "lvd-balance"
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
        self.assertEqual(report.description({"kind": "Mages", "count": 4,
            "summon": "SpidersSpell"}, current_labels=True), "4 warlocks → 16 spiders")
        necrolytes = {"kind": "Necrolytes", "count": 5, "summon": "RaiseDeadSpell", "research_gold": 750}
        self.assertEqual(report.resources(necrolytes, self.prices), (4250, 0))
        self.assertEqual(report.description(necrolytes), "5 necrolytes → 15 skeletons")

    def test_raise_dead_audit_checks_corpse_count_casts_and_survivors(self):
        army = {"kind": "Necrolytes", "count": 5, "summon": "RaiseDeadSpell", "corpses": 15}
        row = dict(mages_withdraw="true", summon_casts_a="5", summon_spell_a="RaiseDeadSpell",
                   corpses_staged_a="15", skeletons_a="15", live_skeletons_a="4", left_a="4")
        report.validate_summon(row, army, "a")
        for field, bad in {"mages_withdraw": "false", "summon_casts_a": "4",
                           "corpses_staged_a": "14", "skeletons_a": "14", "left_a": "5"}.items():
            with self.subTest(field=field), self.assertRaises(ValueError):
                report.validate_summon(dict(row, **{field: bad}), army, "a")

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

    def test_spider_majority_requires_three_types_rather_than_all_four(self):
        manifest = {"rule_groups": [dict(id="spiders", title="Spiders", aggregation="majority")]}
        cases = [dict(id=str(i), rule_id="spiders", passed=i < 3) for i in range(4)]
        result = report.rule_catalog(manifest, cases)[0]
        self.assertEqual(result["target"], 3)
        self.assertEqual(result["status"], "PASS")
        cases[0]["passed"] = False
        self.assertNotEqual(report.rule_catalog(manifest, cases)[0]["status"], "PASS")

    def test_inventory_covers_every_active_primary_case(self):
        manifest = json.loads((TOOLS / "balance_rules.json").read_text())
        cases = [dict(c, passed=False) for c in manifest["cases"]]
        catalog = report.rule_catalog(manifest, cases)
        covered = {id for group in catalog for id in group["case_ids"]}
        primary = {c["id"] for c in cases if not c.get("diagnostic")}
        archived = {c["id"] for c in cases if c.get("archived")}
        self.assertEqual(covered, primary - archived)
        self.assertEqual({c["id"] for c in cases if c["poster"]}, primary)
        for kind in ["Soldiers", "Archers", "Riders", "Catapults"]:
            self.assertEqual({c["a"]["count"] for c in cases if c["section"] == "Upgrade value"
                              and c["a"]["kind"] == kind}, {15, 30})
        self.assertTrue(any(c["a"].get("summon") == "DaemonSpell" for c in cases if c["poster"]))
        self.assertTrue(any(c["a"].get("summon") == "SpidersSpell" for c in cases if c["poster"]))

    def test_removed_healing_cases_are_archived_outside_active_rules(self):
        evidence = json.loads((EXPORT / "report.json").read_text())
        rules = report.render_rule_table(evidence)
        active, archive = report.render_html(evidence).split("<summary>Archived matchups (")
        for case_id in ("healer5-catapults", "healing-unlock-35", "healing-unlock-50"):
            self.assertNotIn(case_id, rules)
            self.assertNotIn(case_id, active)
            self.assertIn(case_id, archive)
        for title in ("Soldiers + archers + healer", "Costly, rewarding tech"):
            self.assertNotIn(title, rules)
        healer_rule = next(group for group in evidence["rule_catalog"] if group["id"] == "healer-value")
        self.assertEqual(healer_rule["case_ids"], ["healer5-soldiers", "healer5-archers"])

    def test_summon_deployments_use_current_costs_and_fixed_opponents(self):
        evidence = json.loads((EXPORT / "report.json").read_text())
        cases = {case["id"]: case for case in evidence["cases"]}
        rules = report.render_rule_table(evidence)
        active, archive = report.render_html(evidence).split("<summary>Archived matchups (")
        opponents = {"soldiers": 10, "archers": 9, "riders": 5, "catapults": 4}
        for opponent, count in opponents.items():
            with self.subTest(opponent=opponent):
                spiders = cases[f"spider-package-{opponent}"]
                skeletons = cases[f"skeleton-package-{opponent}"]
                for case, cost, unlock in ((spiders, 6000, 66_000), (skeletons, 3500, 750)):
                    self.assertNotIn("budget_gold_equivalent", case)
                    self.assertEqual(case["a"]["equivalent"], cost)
                    self.assertEqual(case["a"]["unlock_gold"], unlock)
                    self.assertEqual(case["goal"], "surviveA" if opponent == "archers" else "winA")
                    self.assertEqual(case["b"]["count"], count)
                    self.assertIn(case["id"], active)
                    self.assertIn(case["id"], rules)
                self.assertEqual(skeletons["a"]["corpses"], 15)
                bare = f"spiders4-{opponent}"
                self.assertNotIn(bare, rules)
                self.assertNotIn(bare, active)
                self.assertIn(bare, archive)
        for force, count, cost in (("soldiers", 11, 4400), ("riders", 5, 4250)):
            case = cases[f"spider-near-budget-{force}"]
            self.assertTrue(case["diagnostic"])
            self.assertFalse(case["poster"])
            self.assertEqual(case["a"]["count"], 3)
            self.assertEqual(case["a"]["equivalent"], 4500)
            self.assertEqual(case["b"]["count"], count)
            self.assertEqual(case["b"]["equivalent"], cost)

    def test_daemon_vs_raise_dead_lists_unlocks_separately(self):
        evidence = json.loads((EXPORT / "report.json").read_text())
        case = next(case for case in evidence["cases"] if case["id"] == "daemon-skeleton-package")
        self.assertNotIn("budget_gold_equivalent", case)
        self.assertEqual(case["a"]["count"], 1)
        self.assertEqual(case["a"]["summon"], "DaemonSpell")
        self.assertEqual(case["a"]["equivalent"], 1500)
        self.assertEqual(case["a"]["unlock_gold"], 68_000)
        self.assertEqual(case["b"]["count"], 4)
        self.assertEqual(case["b"]["summon"], "RaiseDeadSpell")
        self.assertEqual(case["b"]["equivalent"], 2800)
        self.assertEqual(case["b"]["unlock_gold"], 750)
        self.assertEqual(case["b"]["corpses"], 12)
        self.assertEqual([(result["upgrade"], result["trials"]) for result in case["results"]],
                         [(0, 16), (1, 16), (2, 16)])


if __name__ == "__main__":
    unittest.main()
