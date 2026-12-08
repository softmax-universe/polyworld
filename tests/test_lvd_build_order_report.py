"""Published build-order times must represent completed stock-game goals."""

import json
from pathlib import Path
import unittest


EXPORT = Path(__file__).resolve().parents[1] / "docs/lvd-balance"
TARGETS = {
    "archers": {"ArcherUnit": 7},
    "soldiers": {"SoldierUnit": 8},
    "mixed": {"ArcherUnit": 6, "SoldierUnit": 6, "ClericUnit": 2, "FleshBindResearch": 1},
    "riders": {"KnightUnit": 5},
    "catapults": {"CatapultUnit": 2},
    "towers": {"TowerBuilding": 2},
    "spiders": {"SpiderUnit": 4},
    "daemon": {"SummonUnit": 1},
    "guard-towers": {"GuardTowerUpgrade": 2},
}


class BuildOrderReportTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.report = json.loads((EXPORT / "build-orders.json").read_text())

    def test_stock_battle_map_and_all_goals(self):
        scenario = self.report["scenario"]
        self.assertEqual(scenario["map"], "Battle Map")
        self.assertEqual(scenario["teams"], [0, 1])
        self.assertEqual(scenario["opponent"], "idle")
        self.assertEqual((scenario["startingWorkers"], scenario["startingGold"], scenario["startingWood"]),
                         (5, 1000, 400))
        self.assertEqual({goal["id"]: goal["targets"] for goal in self.report["goals"]}, TARGETS)

    def test_primary_times_match_fastest_verified_completions(self):
        tick_rate = self.report["scenario"]["tickRate"]
        for goal in self.report["goals"]:
            with self.subTest(goal=goal["id"]):
                candidates = goal["measuredCandidates"]
                winners = [run for run in candidates if run["completed"]]
                self.assertEqual(goal["testedCandidates"], len(candidates))
                self.assertEqual(goal["completedCandidates"], len(winners))
                self.assertEqual(goal["plannedSeconds"], goal["modelBestPlan"]["plannedSeconds"])
                run = next(run for run in goal["runs"] if run["planId"] == goal["selectedPlan"]["planId"])
                self.assertTrue(run["completed"])
                self.assertAlmostEqual(run["seconds"], run["ticks"] / tick_rate)
                self.assertEqual(run["ticks"], min(candidate["ticks"] for candidate in winners))
                for item, count in goal["targets"].items():
                    self.assertGreaterEqual(run["finalCounts"][item], count, item)
                self.assertEqual(sorted(event["tick"] for event in run["events"]),
                                 [event["tick"] for event in run["events"]])

    def test_daemon_compares_both_economies_with_three_extra_miners(self):
        daemon = next(goal for goal in self.report["goals"] if goal["id"] == "daemon")
        self.assertEqual(set(daemon["bestByEconomy"]), {"oneHall", "twoHalls"})
        for key, result in daemon["bestByEconomy"].items():
            run = next(run for run in daemon["runs"] if run["planId"] == result["plan"]["planId"])
            self.assertEqual(run["seconds"], result["seconds"])
            self.assertGreaterEqual(run["finalCounts"]["SummonUnit"], 1)
            self.assertEqual(run["finalCounts"]["TownHallBuilding"], 2 if key == "twoHalls" else 1)
            if key == "twoHalls":
                self.assertEqual(run["expansion"]["workersArrived"], 3)
                self.assertCountEqual([mine["workers"] for mine in run["expansion"]["mines"]], [1, 2])
                self.assertTrue(all(mine["goldGathered"] > 0 for mine in run["expansion"]["mines"]))


if __name__ == "__main__":
    unittest.main()
