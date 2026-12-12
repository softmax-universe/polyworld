"""Verify the published matchup sizes and the earlier sizes each one rules out."""

import json
from pathlib import Path
import unittest
from unittest.mock import patch

from tools.lvd import upgrade_matchups


EXPORT = Path(__file__).resolve().parents[1] / "docs/lvd-balance"


class UpgradeMatchupTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.report = json.loads((EXPORT / "upgrade-matchups.json").read_text())
        cls.archive = json.loads((EXPORT / "upgrade-break-even.json").read_text())

    def test_documented_paths_appear_in_both_tiers(self):
        paths = ("archer-arrows", "soldier-sword", "soldier-armor", "archer-armor")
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
                    self.assertEqual(row["opponentCount"], row["count"] + row["extraUnits"])
                self.assertEqual(row["extraUnits"], upgrade_matchups.nearest_extra_units(row))
                for point in ruled_out:
                    self.assertLessEqual((point["wins"] + trials - point["trials"]) * 2, trials)

    def test_new_trials_extend_only_compatible_archived_pairs(self):
        archive = {(row["unit"], row["upgrade"], row["tier"]): row for row in self.archive["rows"]}
        reused = set(self.report["reusedArchiveStudies"])
        self.assertLessEqual(reused, {row["id"] for row in self.report["rows"]})
        added = 0
        for row in self.report["rows"]:
            prior = archive[row["unit"], row["upgrade"], row["tier"]]
            series = upgrade_matchups.matchup_prefix(prior, row["id"] in reused)["series"]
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

    def test_nearest_purchase_counts_half_wood_and_rounds_half_up(self):
        prices = {"unitGold": 450, "unitWood": 50, "researchGold": 750, "researchWood": 0}
        self.assertEqual(upgrade_matchups.nearest_extra_units(prices), 2)
        self.assertEqual(upgrade_matchups.nearest_extra_units(dict(prices, researchGold=1500)), 3)
        self.assertEqual(upgrade_matchups.nearest_extra_units(dict(prices, unitGold=500, unitWood=0)), 2)
        self.assertEqual(upgrade_matchups.nearest_extra_units(dict(prices, unitGold=501, unitWood=0)), 1)

    def test_archive_with_wrong_opposing_army_size_is_rejected(self):
        old = next(row for row in self.archive["rows"] if row["unit"] == "Soldiers")
        with self.assertRaisesRegex(ValueError, "different opposing army size"):
            upgrade_matchups.matchup_prefix(old, reuse_archive=True)

    def test_later_batch_winner_cannot_hide_smaller_army(self):
        study = upgrade_matchups.STUDIES[0]
        rows = [row for row in self.archive["rows"] if (row["unit"], row["upgrade"]) == study[2:]]
        series = [dict(count=count, wins=0, trials=6, draws=0, timeouts=0) for count in range(1, 9)]
        archive = dict(self.archive, maximum=8, rows=[dict(row, series=series) for row in rows])

        def measure_chunk(engine, directory, study, old, first, last, seeds):
            points = []
            for count in range(first, last + 1):
                won = old["tier"] == 1 and count in {2, 5}
                points.append({**{key: old[key] for key in upgrade_matchups.BUDGET_FIELDS},
                               "count": count, "wins": 9 if won else 0, "trials": 16 if won else 8,
                               "draws": 0, "timeouts": 0})
                if won:
                    break
            return points

        with patch.object(upgrade_matchups, "STUDIES", (study,)), \
                patch.object(upgrade_matchups, "measure_chunk", side_effect=measure_chunk), \
                patch.object(upgrade_matchups, "as_completed", side_effect=reversed), \
                patch("builtins.print"):
            report = upgrade_matchups.build_report(None, archive, jobs=2)
        first, second = report["rows"]
        self.assertEqual(first["count"], 2)
        self.assertEqual(first["additionalBattles"], 24)
        self.assertIsNone(second["count"])


if __name__ == "__main__":
    unittest.main()
