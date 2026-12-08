"""Check uncertainty boundaries and independence assumptions in balance reports."""
import importlib.util
import csv
import math
from pathlib import Path
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "tools/lvd/balance_rules_report.py"
SPEC = importlib.util.spec_from_file_location("balance_rules_report", SOURCE)
REPORT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(REPORT)


def cell(pairs):
    return [dict(seed=str(seed), mirror=str(mirror), outcome=outcome)
            for seed, pair in enumerate(pairs, 1) for mirror, outcome in enumerate(pair)]


def win(row):
    return row["outcome"] == "A"


class BalanceUncertaintyTests(unittest.TestCase):
    def test_adaptive_diagnostics_allow_different_complete_seed_budgets(self):
        rows = []
        for label, pairs in [("short", [("A", "B")]), ("refined", [("A", "B")] * 2)]:
            for row in cell(pairs):
                rows.append(dict(row, rule="healing-price-study", label=label, a="Archers", b="Archers"))
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "results.csv"
            with path.open("w") as f:
                writer = csv.DictWriter(f, fieldnames=rows[0].keys())
                writer.writeheader(); writer.writerows(rows)
            with self.assertRaises(ValueError): REPORT.load(path)
            self.assertEqual(len(REPORT.load(path, balanced_within_rule=False)), 2)
            with path.open("w") as f:
                writer = csv.DictWriter(f, fieldnames=rows[0].keys())
                writer.writeheader(); writer.writerows(rows[:-1])
            with self.assertRaises(ValueError): REPORT.load(path, balanced_within_rule=False)

    def test_riders_must_destroy_both_tower_types_at_two_times_cost(self):
        groups = {}
        for label, force, tower, pair in [
                ("riders-guard-x2-", "Riders", "GuardTowers", ("timeout", "B")),
                ("riders-cannon-x2-", "Riders", "CannonTowers", ("A", "A")),
                ("archers-guard-x2-", "Archers", "GuardTowers", ("A", "A")),
                ("riders-guard-x1-", "Riders", "GuardTowers", ("A", "A"))]:
            rows = cell([pair])
            for row in rows:
                row.update(rule="units-towers", label=label, a=force, b=tower)
            groups[("units-towers", label)] = rows
        result = next(r for r in REPORT.summarize(groups) if r["rule"].startswith("Riders at 2x cost"))
        self.assertEqual(result["battles"], 4)
        self.assertEqual(result["rate"], .5)
        self.assertEqual(result["met"], 1)
        self.assertEqual(result["cells"], 2)
        self.assertEqual(result["status"], "Partial")
        self.assertEqual(result["timeouts"], 1)
        self.assertEqual(result["criterion"], "wins")

    def test_soldier_survival_requires_the_full_limit_or_an_early_win(self):
        for outcome, seconds, a, b, expected in [
                ("timeout", 180, 2, 1, True),
                ("B", 45, 0, 3, True),
                ("timeout", 179.99, 2, 1, False),
                ("A", 70, 1, 0, False),
                ("draw", 180, 0, 0, False)]:
            self.assertEqual(REPORT.soldiers_outlast_archers(dict(outcome=outcome,
                             seconds=str(seconds), left_a=str(a), left_b=str(b))), expected)

    def test_mixed_survival_is_scored_separately_against_both_pure_types(self):
        groups = {}
        for opponent, outcome in [("Soldiers", "timeout"), ("Archers", "B")]:
            rows = cell([(outcome, outcome)])
            for row in rows:
                row.update(b=opponent, outcome=outcome, seconds="180" if outcome == "timeout" else "40",
                           left_a="1" if outcome == "timeout" else "0", left_b="2")
            groups[("mixed-army", opponent)] = rows
        results = [r for r in REPORT.summarize(groups) if r["rule"].startswith("Mixed")]
        self.assertEqual(len(results), 2)
        self.assertEqual([r["rate"] for r in results], [1, 0])
        self.assertEqual([r["status"] for r in results], ["Pass", "Fail"])
        self.assertTrue(all(r["criterion"] == "survival successes" for r in results))

    def test_only_two_and_three_times_soldiers_get_survival_credit(self):
        groups = {}
        for multiple in [1, 2, 3]:
            rows = cell([("timeout", "timeout"), ("B", "A")])
            for row in rows:
                outcome = row["outcome"]
                row.update(rule="archers-soldiers", label=f"{multiple}x-u0-a7-s8",
                           seconds="180" if outcome == "timeout" else "60",
                           left_a="0" if outcome == "B" else "1",
                           left_b="0" if outcome == "A" else "1")
            groups[("archers-soldiers", rows[0]["label"])] = rows
        summary = REPORT.summarize(groups)
        self.assertEqual(summary[0]["rate"], .25)
        self.assertEqual(summary[0]["criterion"], "wins")
        for result in summary[1:3]:
            self.assertEqual(result["rate"], .75)
            self.assertEqual(result["criterion"], "survival successes")
            self.assertEqual(result["status"], "Pass")
            self.assertEqual(result["timeouts"], 2)

    def test_tech_stages_are_separate_from_passive_upgrade_levels(self):
        row = REPORT.normalize_upgrade_terms(dict(label="1x-t2-a7-s8", tech_a="2", tech_b="1"))
        self.assertEqual(row["label"], "1x-u2-a7-s8")
        self.assertEqual(row["upgrade_a"], "2")
        self.assertNotIn("tech_a", row)
        self.assertEqual(REPORT.tech_stage("Archers"), "Tech 1")
        self.assertEqual(REPORT.tech_stage("Soldiers", 1), "Tech 2")
        self.assertEqual(REPORT.tech_stage("Riders"), "Tech 2")
        self.assertEqual(REPORT.tech_stage("Catapults"), "Tech 2")
        self.assertEqual(REPORT.tech_stage("Spiders"), "Tech 3")
        self.assertEqual(REPORT.tech_stage("Skeletons"), "Tech 3")
        self.assertEqual(REPORT.tech_stage("Mages"), "Tech 3")
        self.assertEqual(REPORT.tech_stage("GuardTowers"), "Defense")
        research = REPORT.normalize_upgrade_terms(dict(label="Archers-KeenflightArrows-tier1-n15-extra2"))
        self.assertEqual(research["label"], "Archers-KeenflightArrows-upgrade1-n15-extra2")
        with self.assertRaises(ValueError):
            REPORT.normalize_upgrade_terms(dict(label="conflict", tech_a="2", upgrade_a="0"))

    def test_only_explicit_mage_summoning_study_is_retained_and_full_mana_is_primary(self):
        rows = []
        for label, rule, mana, pairs in [
                ("plain-mages", "units-catapult", "255", [("A", "A")] * 2),
                ("full-spiders", "spider-summoners", "255", [("A", "A")] * 2),
                ("over-budget", "spider-summoners", "255", [("B", "B")] * 2),
                ("fresh-spiders", "spider-summoners", "85", [("B", "B")] * 2)]:
            for row in cell(pairs):
                rows.append(dict(row, rule=rule, label=label, a="Mages", b="Soldiers",
                                 count_a="4", mage_start_mana=mana, cost_a="4350",
                                 cost_b="5100" if label == "over-budget" else "4000", mages_withdraw="true"))
        stale = dict(rows[4], mages_withdraw="false")
        rows.insert(0, stale)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "results.csv"
            with path.open("w") as f:
                writer = csv.DictWriter(f, fieldnames=rows[0].keys())
                writer.writeheader()
                writer.writerows(rows)
            groups = REPORT.load(path)
        self.assertEqual(len(groups), 3)
        summoner_rule = next(r for r in REPORT.summarize(groups) if r["rule"].startswith("Four full-mana"))
        self.assertEqual(summoner_rule["battles"], 4)
        self.assertEqual(summoner_rule["rate"], 1)

    def test_daemons_keep_both_summoner_sides_and_score_only_within_budget(self):
        rows = []
        for label, rule, opponent, cost_b, outcomes in [
                ("spiders-under", "daemon-spiders", "Mages", "3450", [("A", "A")]),
                ("spiders-over", "daemon-spiders", "Mages", "4350", [("B", "B")]),
                ("towers-under", "daemon-towers", "GuardTowers", "7350", [("A", "A")]),
                ("towers-over", "daemon-towers", "GuardTowers", "8575", [("B", "B")])]:
            for row in cell(outcomes):
                rows.append(dict(row, rule=rule, label=label, a="Mages", b=opponent,
                                 count_a="1", count_b="3", mage_start_mana="255", mage_start_mana_b="255",
                                 cost_a="3900", cost_b=cost_b, mages_withdraw="true",
                                 summon_spell_a="DaemonSpell", summon_spell_b="SpidersSpell"))
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "results.csv"
            with path.open("w") as f:
                writer = csv.DictWriter(f, fieldnames=rows[0].keys())
                writer.writeheader()
                writer.writerows(rows)
            groups = REPORT.load(path)
        self.assertEqual(len(groups), 4)
        summaries = REPORT.summarize(groups)
        for name in ["One daemon summoner", "Daemons beat towers"]:
            result = next(r for r in summaries if r["rule"].startswith(name))
            self.assertEqual(result["battles"], 2)
            self.assertEqual(result["rate"], 1)

    def test_equal_number_spider_rule_requires_most_types_not_all(self):
        groups = {}
        for enemy in ["Soldiers", "Archers", "Riders", "Catapults"]:
            for tier in [0, 1, 2]:
                rows = cell([("B", "B")] if enemy == "Riders" else [("A", "A")])
                for row in rows:
                    row.update(rule="spider-numbers", label=f"{enemy}-{tier}", a="Spiders", b=enemy)
                groups[("spider-numbers", f"{enemy}-{tier}")] = rows
        result = next(r for r in REPORT.summarize(groups) if r["rule"].startswith("Spiders beat most"))
        self.assertEqual(result["status"], "Pass")
        self.assertEqual(result["met"], 9)
        self.assertEqual(result["cells"], 12)

    def test_healer_unlock_uses_large_armies_and_allows_a_smaller_screening_budget(self):
        rows = []
        for label, rule, size, pairs in [
                ("old-five", "healer-unlock", "5", [("B", "B")] * 2),
                ("old-fifteen", "healer-unlock", "15", [("B", "B")] * 2),
                ("large-35", "healer-unlock", "35", [("A", "A")]),
                ("large-50", "healer-unlock", "50", [("A", "A")]),
                ("small-support", "healer-value", "5", [("A", "A")] * 2)]:
            for row in cell(pairs):
                rows.append(dict(row, rule=rule, label=label, a="Archers", b="Archers",
                                 count_a=size, healers=str(int(size) // 5), healing="true"))
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "results.csv"
            with path.open("w") as f:
                writer = csv.DictWriter(f, fieldnames=rows[0].keys())
                writer.writeheader()
                writer.writerows(rows)
            groups = REPORT.load(path)
        self.assertEqual(len(groups), 3)
        unlock = next(r for r in REPORT.summarize(groups) if "first healing unlock" in r["rule"])
        self.assertIn("35+ archers", unlock["rule"])
        self.assertEqual(unlock["battles"], 4)
        self.assertEqual(unlock["rate"], 1)
        self.assertEqual(unlock["status"], "Pass")

    def test_caster_core_armies_are_excluded_but_added_healers_are_retained(self):
        rows = []
        for label, a, b, healers in [("mage-core", "Mages", "Catapults", "0"),
                                     ("necro-core", "Necrolytes", "Archers", "0"),
                                     ("necro-opponent", "Soldiers", "Necrolytes", "0"),
                                     ("archers-with-healer", "Archers", "Archers", "1")]:
            for row in cell([("A", "B"), ("A", "A")]):
                rows.append(dict(row, rule="healer-value", label=label, a=a, b=b,
                                 healers=healers, healing="true"))
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "results.csv"
            with path.open("w") as f:
                writer = csv.DictWriter(f, fieldnames=rows[0].keys())
                writer.writeheader()
                writer.writerows(rows)
            groups = REPORT.load(path)
        self.assertEqual(list(groups), [("healer-value", "archers-with-healer")])
        self.assertEqual(len(next(iter(groups.values()))), 4)
        healer_rule = next(r for r in REPORT.summarize(groups) if r["rule"].startswith("1 healer"))
        self.assertEqual(healer_rule["battles"], 4)
        self.assertEqual(healer_rule["rate"], .75)

    def test_same_seed_mirrors_and_repeated_matchups_are_not_independent(self):
        rows = cell([("A", "A"), ("B", "B")])
        one = REPORT.seed_uncertainty([rows], win)
        repeated = REPORT.seed_uncertainty([rows] * 100, win)
        self.assertEqual(one, repeated)
        self.assertEqual(one["seed_count"], 2)
        self.assertAlmostEqual(one["seed_sd"], math.sqrt(.5))
        self.assertAlmostEqual(one["seed_se"], .5)

    def test_owner_assignment_difference_is_not_seed_noise(self):
        rows = cell([("A", "B")] * 16)
        stats = REPORT.seed_uncertainty([rows], win)
        self.assertEqual(stats["seed_se"], 0)
        lower, upper = REPORT.mirrored_interval(rows, win)
        self.assertLess(lower, .5)
        self.assertGreater(upper, .5)

    def test_zero_observed_variance_does_not_give_zero_width_interval(self):
        rows = cell([("B", "B")] * 16)
        self.assertEqual(REPORT.seed_uncertainty([rows], win)["seed_se"], 0)
        lower, upper = REPORT.mirrored_interval(rows, win)
        self.assertEqual(lower, 0)
        self.assertAlmostEqual(upper, 1 - .0125 ** (1 / 16))
        self.assertGreater(upper, REPORT.exact_binomial_interval(0, 32)[1])
        all_wins = REPORT.mirrored_interval(cell([("A", "A")] * 16), win)
        self.assertAlmostEqual(all_wins[0], 1 - upper)
        self.assertEqual(all_wins[1], 1)

    def test_exact_interval_known_one_trial_boundary(self):
        self.assertAlmostEqual(REPORT.exact_binomial_interval(0, 1)[1], .975)
        self.assertAlmostEqual(REPORT.exact_binomial_interval(1, 1)[0], .025)

    def test_exact_interval_coverage_at_small_sample_sizes(self):
        for trials in (2, 4, 16):
            intervals = [REPORT.exact_binomial_interval(k, trials, alpha=.025)
                         for k in range(trials + 1)]
            for p in (.01, .1, .25, .5, .75, .9, .99):
                coverage = 0
                for k, (lower, upper) in enumerate(intervals):
                    if lower <= p <= upper:
                        ways = math.factorial(trials) // (math.factorial(k) * math.factorial(trials - k))
                        coverage += ways * p ** k * (1 - p) ** (trials - k)
                self.assertGreaterEqual(coverage + 1e-12, .975)

    def test_single_seed_error_is_unavailable(self):
        self.assertIsNone(REPORT.seed_uncertainty([cell([("A", "B")])], win)["seed_se"])


if __name__ == "__main__":
    unittest.main()
