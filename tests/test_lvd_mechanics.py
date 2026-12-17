"""Durable invariants for the Light vs Dark mechanics snapshot, cliff detector, and diff engine."""

from __future__ import annotations

import copy
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOOLS_LVD = ROOT / "tools" / "lvd"
if str(TOOLS_LVD) not in sys.path:
    sys.path.insert(0, str(TOOLS_LVD))

import mechanics  # noqa: E402
import scaling_report  # noqa: E402


class MechanicsSnapshotTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.snap_path = ROOT / "docs" / "lvd-balance" / "mechanics-snapshot.json"
        cls.snapshot = json.loads(cls.snap_path.read_text(encoding="utf-8"))

    def test_committed_snapshot_is_cryptographically_valid(self) -> None:
        self.assertEqual(mechanics.validate_snapshot(self.snapshot), [])
        self.assertEqual(len(self.snapshot["rules"]["units"]), 10)
        self.assertEqual(len(self.snapshot["rules"]["buildings"]), 9)
        self.assertEqual(len(self.snapshot["rules"]["tower_upgrades"]), 3)
        self.assertEqual(len(self.snapshot["rules"]["research"]), 10)
        self.assertEqual(len(self.snapshot["rules"]["spells"]), 6)

    def test_cliff_detector_rediscovers_key_discontinuities(self) -> None:
        cliffs = {c["id"]: c for c in mechanics.detect_cliffs(self.snapshot)}
        required_ids = {
            "d3.upgrade_super_buff.SoldierUnit.TemperedEdges",
            "d4.armor_floor.GuardTowerUpgrade:arm0",
            "d4.armor_floor.KnightUnit:arm2",
            "d5.tower_repair_equilibrium.guard_p0",
            "d7.gold_mine_dwell_lock",
            "d2.gold_saturation_knees",
            "d2.wood_chop_cadence_and_plateau",
            "d8.flesh_bind_burst_and_bolt_waste",
            "d8.poison_cloud_stacking",
            "d8.summon_decay_and_mana_cliffs",
            "d9.siege_deadzone_and_dodge",
            "d6.lanchester_army_scaling",
            "d1.upgrade_breakeven_curves",
            "d10.synergy.soldier_te2_x_knight_rp2",
            "d11.phoenix_hall_cancel_cycle",
            "d11.surrender_transfer_cap_bypass",
        }
        self.assertTrue(required_ids.issubset(cliffs.keys()), required_ids - cliffs.keys())
        te2 = cliffs["d3.upgrade_super_buff.SoldierUnit.TemperedEdges"]["metrics"]
        self.assertAlmostEqual(te2["marginal_ratio"], 4.9, places=3)
        self.assertAlmostEqual(te2["cost_normalized_ratio"], 2.45, places=3)

    def test_surrender_and_fog_witnesses(self) -> None:
        candidate = copy.deepcopy(self.snapshot)
        cases = {row["case_id"]: row for row in candidate["measurements"]["spells"]}
        gift = cases["rule:surrender_cap_bypass"]
        m = gift["metrics"]
        self.assertEqual(m["rival_units_gained"], 0)
        self.assertEqual(m["p0_units_after_surrender"] - m["p0_units_before"], gift["inputs"]["initial_units_p1"])

        fog = cases["rule:fog_visibility"]["metrics"]
        self.assertEqual(fog["initial"], fog["hidden"])
        for key, value in fog["initial"].items():
            self.assertNotEqual(fog["scouted"][key], value, key)
        self.assertFalse(any(c["detector"] == "D12" for c in mechanics.detect_cliffs(candidate)))
        fog["hidden"]["mine_gold"] = fog["scouted"]["mine_gold"]
        self.assertTrue(any(c["id"] == "d12.fog_visibility" for c in mechanics.detect_cliffs(candidate)))

    def test_semantic_diff_catches_te2_armor_floor_and_repair_breakeven_jump(self) -> None:
        candidate = copy.deepcopy(self.snapshot)
        # Simulate reducing Soldier TE2 bonus from 7.8 to 7.0 (basic_tenths 208 -> 200).
        candidate["rules"]["combat"]["soldier_te2_bonus_tenths"] = 70
        for row in candidate["derived"]["damage_matrix"]:
            if row["attacker_id"] == "SoldierUnit:atk2" and row["defender_id"] == "GuardTowerUpgrade:arm0":
                row["basic_tenths"] = 200
                row["mitigated_tenths"] = 10
                row["basic_absorbed"] = True
                row["expected_landed_num"] = 1
                row["expected_landed_den"] = 1
                row["expected_dps_num"] = 24
                row["expected_dps_den"] = 25
                row["expected_htk_ceil"] = 286
        candidate["cliffs"] = mechanics.detect_cliffs(candidate)
        rh, ph, resh = mechanics.compute_snapshot_hashes(candidate)
        candidate["rules_hash"], candidate["protocol_hash"], candidate["results_hash"] = rh, ph, resh

        diff = mechanics.diff_snapshots(self.snapshot, candidate)
        self.assertTrue(
            any(
                rs["attacker_id"] == "SoldierUnit:atk2"
                and rs["attackers_exceeding_1_repairer_before"] == 5
                and rs["attackers_exceeding_1_repairer_after"] == 9
                for rs in diff["repair_shifts"]
            )
        )
        self.assertTrue(
            any(
                af["pair"] == ["SoldierUnit:atk2", "GuardTowerUpgrade:arm0"]
                and not af["basic_absorbed_before"]
                and af["basic_absorbed_after"]
                for af in diff["armor_floor_transitions"]
            )
        )

    def test_report_html_matches_committed_snapshot(self) -> None:
        docs_dir = ROOT / "docs" / "lvd-balance"
        concrete = json.loads((docs_dir / "report.json").read_text(encoding="utf-8"))
        build_orders = json.loads((docs_dir / "build-orders.json").read_text(encoding="utf-8"))
        expected = scaling_report.render_scaling_atlas_html(self.snapshot, concrete, build_orders)
        actual = (docs_dir / "report.html").read_text(encoding="utf-8")
        self.assertEqual(actual, expected)


if __name__ == "__main__":
    unittest.main()
