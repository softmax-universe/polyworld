"""The published posters must cover their matchups without clipping."""
import json
from pathlib import Path
import struct
import unittest

ROOT = Path(__file__).resolve().parents[1]
EXPORT = ROOT / "docs/lvd-balance"


def png_size(path):
    with path.open("rb") as image:
        header = image.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Invalid PNG signature: {path}")
    return struct.unpack(">II", header[16:24])


class PosterCoverageTests(unittest.TestCase):
    def setUp(self):
        self.manifest = json.loads((ROOT / "tools/lvd/balance_rules.json").read_text())
        self.layout = json.loads((EXPORT / "poster-layout.json").read_text())

    def test_archived_combined_poster_covers_its_published_scope_once(self):
        # The combined poster is linked as an archive; only the tier posters
        # follow current rules. Preserve its original source-manifest coverage.
        published = json.loads((EXPORT / "poster-manifest.json").read_text())
        self.assertCountEqual([r["id"] for r in self.layout["cases"]],
                              published["cases"])
        self.assertCountEqual([r["id"] for r in self.layout["design_goals"]],
                              published["design_goals"])
        panels = {r["panel"] for r in self.layout["cases"] + self.layout["design_goals"]}
        self.assertEqual(panels, set(published["poster_panels"]))

    def assert_rectangles_fit(self, layout):
        rectangles = layout["cases"] + layout["design_goals"]
        for index, a in enumerate(rectangles):
            self.assertGreaterEqual(a["x"], 0)
            self.assertGreaterEqual(a["y"], 0)
            self.assertLessEqual(a["x"] + a["width"], layout["width"])
            self.assertLessEqual(a["y"] + a["height"], layout["height"])
            for b in rectangles[index + 1:]:
                overlaps = (a["x"] < b["x"] + b["width"] and b["x"] < a["x"] + a["width"] and
                            a["y"] < b["y"] + b["height"] and b["y"] < a["y"] + a["height"])
                self.assertFalse(overlaps, (a["id"], b["id"]))

    def test_no_matchup_is_clipped_or_overlaps_another(self):
        self.assert_rectangles_fit(self.layout)

    def test_preview_preserves_the_whole_poster_shape(self):
        width, height = png_size(EXPORT / "poster.png")
        preview_w, preview_h = png_size(EXPORT / "poster-preview.png")
        self.assertEqual((width, height), (self.layout["width"], self.layout["height"]))
        self.assertAlmostEqual(preview_w / width, preview_h / height, delta=1 / height)

    def test_tiers_cover_all_active_primary_non_upgrade_matchups_once(self):
        tiers = json.loads((EXPORT / "poster-tiers-layout.json").read_text())
        self.assertEqual([tier["tier"] for tier in tiers], [1, 2, 3])
        self.assertCountEqual(
            [row["id"] for tier in tiers for row in tier["cases"]],
            [c["id"] for c in self.manifest["cases"]
             if c["poster"] and not c.get("archived") and c["section"] != "Upgrade value"],
        )
        self.assertEqual([row for tier in tiers for row in tier["design_goals"]], [])
        for tier in tiers:
            with self.subTest(tier=tier["tier"]):
                self.assert_rectangles_fit(tier)
                self.assertEqual(png_size(EXPORT / tier["image"]), (tier["width"], tier["height"]))

    def test_compact_tier_two_labels_marked_tower_budgets(self):
        tiers = json.loads((EXPORT / "poster-tiers-layout.json").read_text())
        tier = tiers[1]
        cases = {case["id"]: case for case in self.manifest["cases"]}
        badges = {row["id"]: (row["attacker_budget"], cases[row["id"]]["a"]["count"],
                              cases[row["id"]]["b"]["count"])
                  for row in tier["cases"] if "attacker_budget" in row}
        self.assertEqual(badges, {
            "soldiers-take-guard": ("3×", 18, 2), "archers-take-guard": ("3×", 15, 2),
            "riders-take-guard": ("4×", 12, 2), "soldiers-take-cannon": ("3×", 27, 2),
            "archers-take-cannon": ("3×", 23, 2), "riders-take-cannon": ("4×", 17, 2),
            "catapults3-guards5": ("½×", 3, 5), "catapults5-cannons6": ("½×", 5, 6),
        })
        present = {row["id"] for row in tier["cases"]}
        self.assertTrue({"healer5-soldiers", "healer5-archers"} <= present)
        self.assertTrue({"healer5-catapults", "healing-unlock-35", "healing-unlock-50"}.isdisjoint(present))
        self.assertEqual(tier["design_goals"], [])

    def test_requested_topics_are_in_their_tier(self):
        tiers = json.loads((EXPORT / "poster-tiers-layout.json").read_text())
        expected = [
            {"archers7-soldiers8", "mixed-vs-soldiers", "mixed-vs-archers"},
            {"riders5-archers9", "catapult-counter-soldiers", "guard-holds-riders", "healer5-soldiers"},
            {"spider-package-soldiers", "skeleton-package-soldiers", "daemon-guards"},
        ]
        for tier, topics in zip(tiers, expected, strict=True):
            with self.subTest(tier=tier["tier"]):
                self.assertLessEqual(topics, {row["id"] for row in tier["cases"] + tier["design_goals"]})

    def test_tier_two_groups_attacks_and_defenses_by_tower_type(self):
        tiers = json.loads((EXPORT / "poster-tiers-layout.json").read_text())
        columns = {}
        for row in sorted(tiers[1]["cases"], key=lambda row: (row["x"], row["y"])):
            columns.setdefault(row["x"], []).append(row["id"])
        self.assertEqual(list(columns.values()), [
            ["riders5-archers9", "soldiers11-riders5",
             "catapult-counter-soldiers", "catapult-counter-archers", "catapult-counter-riders",
             "healer5-soldiers", "healer5-archers", "healer-screen-riders"],
            ["guard-holds-soldiers", "guard-holds-archers", "guard-holds-riders",
             "soldiers-take-guard", "archers-take-guard", "riders-take-guard", "catapults3-guards5"],
            ["cannon-holds-soldiers", "cannon-holds-archers", "cannon-holds-riders",
             "soldiers-take-cannon", "archers-take-cannon", "riders-take-cannon", "catapults5-cannons6"],
        ])

    def test_tier_three_shows_paid_packages_and_daemons(self):
        tiers = json.loads((EXPORT / "poster-tiers-layout.json").read_text())
        tier = tiers[2]
        opponents = ("soldiers", "archers", "riders", "catapults")
        packages = {f"{kind}-package-{opponent}" for kind in ("spider", "skeleton") for opponent in opponents}
        daemons = {"daemon-spider-package", "daemon-skeleton-package", "daemon-guards", "daemon-cannons"}
        self.assertEqual({row["id"] for row in tier["cases"]}, packages | daemons)
        self.assertEqual(tier["design_goals"], [])


if __name__ == "__main__":
    unittest.main()
