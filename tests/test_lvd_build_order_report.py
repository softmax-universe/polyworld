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
    "spiders": {"SpiderUnit": 8},
    "daemon": {"SummonUnit": 1},
    "guard-towers": {"GuardTowerUpgrade": 2},
    "cannon-towers": {"CannonTowerUpgrade": 2},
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

    def test_summon_costs_and_mine_assignments(self):
        minimum_gold = {"spiders": 10_400, "daemon": 10_900}
        for goal in self.report["goals"]:
            if goal["id"] not in minimum_gold:
                continue
            with self.subTest(goal=goal["id"]):
                self.assertEqual(goal["minimumCost"]["gold"], minimum_gold[goal["id"]])
                self.assertEqual(set(goal["bestByEconomy"]), {"oneHall", "twoHalls"})
                result = goal["bestByEconomy"]["twoHalls"]
                plan = result["plan"]
                run = next(run for run in goal["runs"] if run["planId"] == plan["planId"])
                expansion = run["expansion"]
                workers = plan["workerRally"].count("expansionGold") + plan.get("expandGoldWorkers", 0)
                self.assertEqual(expansion["workersArrived"], workers)
                self.assertEqual(sum(mine["workers"] for mine in expansion["mines"]), workers)
                self.assertTrue(all(mine["goldGathered"] > 0 for mine in expansion["mines"]))

    def test_poster_routes_match_hall_count_and_include_farm_capacity(self):
        for goal in self.report["goals"]:
            for route_id, route in goal["bestByEconomy"].items():
                with self.subTest(goal=goal["id"], route=route_id):
                    halls = {"oneHall": 1, "twoHalls": 2}[route_id]
                    run = next(run for run in goal["runs"] if run["planId"] == route["plan"]["planId"])
                    self.assertEqual(run["finalCounts"]["TownHallBuilding"], halls)
                    self.assertEqual(run["seconds"], route["seconds"])
                    self.assertEqual(run["foodCap"], 10 * halls + 4 * run["finalCounts"]["FarmBuilding"])
                    self.assertLessEqual(run["foodUsed"], run["foodCap"])
                    for item, count in goal["targets"].items():
                        self.assertGreaterEqual(run["finalCounts"][item], count)
                    self.assertEqual(any(event["kind"] == "build" and event["item"] == "TownHallBuilding"
                                         for event in run["events"]), halls == 2)
            asset = EXPORT / "build-armies" / (goal["id"] + ".png")
            with asset.open("rb") as image:
                self.assertEqual(image.read(8), b"\x89PNG\r\n\x1a\n")


if __name__ == "__main__":
    unittest.main()
