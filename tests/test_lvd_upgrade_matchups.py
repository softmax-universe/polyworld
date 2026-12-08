"""Verify the published matchup sizes and the earlier sizes each one rules out."""

import json
from pathlib import Path
import unittest


EXPORT = Path(__file__).resolve().parents[1] / "docs/lvd-balance"


class UpgradeMatchupTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.report = json.loads((EXPORT / "upgrade-matchups.json").read_text())
        cls.archive = json.loads((EXPORT / "upgrade-break-even.json").read_text())

    def test_documented_paths_appear_in_both_tiers(self):
        paths = ("archer-arrows", "soldier-sword", "soldier-armor", "archer-armor", "rider-speed")
        self.assertCountEqual([row["id"] for row in self.report["rows"]],
                              [f"{path}-{tier}" for path in paths for tier in (1, 2)])

    def test_every_smaller_army_is_ruled_out_and_each_winner_completed_all_trials(self):
        trials = self.report["trials"]
        for row in self.report["rows"]:
            with self.subTest(study=row["id"]):
                observations = row["observations"]
                checked = row["examinedThrough"]
                self.assertEqual([point["count"] for point in observations], list(range(1, checked + 1)))
                if row["count"] is None:
                    ruled_out = observations
                    self.assertEqual(checked, self.report["maximum"])
                    self.assertIsNone(row["opponentCount"])
                    self.assertIsNone(row["wins"])
                else:
                    ruled_out = observations[:-1]
                    winner = observations[-1]
                    self.assertEqual(winner, {"count": row["count"], "wins": row["wins"], "trials": trials})
                    self.assertGreater(winner["wins"] * 2, trials)
                    unit_cost = 2 * row["unitGold"] + row["unitWood"]
                    research_cost = 2 * row["researchGold"] + row["researchWood"]
                    self.assertEqual(row["opponentCount"], row["count"] + research_cost // unit_cost)
                for point in ruled_out:
                    self.assertLessEqual((point["wins"] + trials - point["trials"]) * 2, trials)

    def test_new_trials_extend_the_archived_mirrored_pairs(self):
        archive = {(row["unit"], row["upgrade"], row["tier"]): row["series"] for row in self.archive["rows"]}
        added = 0
        for row in self.report["rows"]:
            series = archive[row["unit"], row["upgrade"], row["tier"]]
            added_to_series = 0
            for earlier, continued in zip(series, row["observations"]):
                extra_trials = continued["trials"] - earlier["trials"]
                extra_wins = continued["wins"] - earlier["wins"]
                self.assertLessEqual(0, extra_wins)
                self.assertLessEqual(extra_wins, extra_trials)
                self.assertEqual(extra_trials % self.report["mirrors"], 0)
                added_to_series += extra_trials
            self.assertEqual(added_to_series, row["additionalBattles"])
            added += added_to_series
        self.assertEqual(added, self.report["additionalBattles"])


if __name__ == "__main__":
    unittest.main()
