"""Verify parallel build-order batching and deterministic ranking."""

from contextlib import redirect_stdout
from io import StringIO
import unittest
from unittest.mock import patch

from tools.lvd import check_build_orders


class ParallelBuildOrderTests(unittest.TestCase):
    def test_single_goal_is_split_across_available_workers(self):
        candidates = [{"planId": index} for index in range(21)]
        batches = check_build_orders.candidate_batches([{"id": "spiders", "candidates": candidates}], 4)
        shards = [batch[0]["candidates"] for batch in batches]
        self.assertEqual(len(shards), 8)
        self.assertLessEqual(max(map(len, shards)), 3)
        self.assertCountEqual([candidate for shard in shards for candidate in shard], candidates)

    def test_equal_time_candidates_and_refinement_preserve_serial_order(self):
        candidates = [{"plannedSeconds": 9 + index, "initialGoldWorkers": index,
                       "actions": [{"kind": "build", "item": "TowerBuilding"}]} for index in range(6)]
        model = {"scenario": {"seed": 42}, "goals": [{"id": "towers", "candidates": candidates}]}

        def replay(_engine, scenario, goals, _temp, _index):
            return {"scenario": scenario, "goals": [
                {"id": goal["id"], "runs": [
                    {"planId": plan["planId"], "completed": True, "seconds": 10,
                     "ticks": 240, "stopReason": "goal", "finalStateHash": "fixture"}
                    for plan in goal["candidates"]]}
                for goal in goals]}

        with patch.object(check_build_orders, "replay", side_effect=replay), redirect_stdout(StringIO()):
            serial = check_build_orders.check_builds("fixture", model, 6, 6, 1, 1)
            parallel = check_build_orders.check_builds("fixture", model, 6, 6, 1, 3)
        self.assertEqual(serial, parallel)
        self.assertEqual(parallel["goals"][0]["selectedPlan"]["planId"], "towers-001")


if __name__ == "__main__":
    unittest.main()
