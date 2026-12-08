"""The published posters must show the full contract without clipping."""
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

    def test_every_primary_matchup_and_design_goal_appears_once(self):
        self.assertCountEqual([r["id"] for r in self.layout["cases"]],
                              [c["id"] for c in self.manifest["cases"] if c["poster"]])
        self.assertCountEqual([r["id"] for r in self.layout["design_goals"]],
                              [g["id"] for g in self.manifest["design_goals"]])
        panels = {r["panel"] for r in self.layout["cases"] + self.layout["design_goals"]}
        self.assertEqual(panels, set(self.manifest["poster_panels"]))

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

    def test_tiers_cover_all_primary_non_upgrade_matchups_and_goals_once(self):
        tiers = json.loads((EXPORT / "poster-tiers-layout.json").read_text())
        self.assertEqual([tier["tier"] for tier in tiers], [1, 2, 3])
        self.assertCountEqual(
            [row["id"] for tier in tiers for row in tier["cases"]],
            [c["id"] for c in self.manifest["cases"] if c["poster"] and c["section"] != "Upgrade value"],
        )
        self.assertCountEqual(
            [row["id"] for tier in tiers for row in tier["design_goals"]],
            [row["id"] for row in self.layout["design_goals"]],
        )
        for tier in tiers:
            with self.subTest(tier=tier["tier"]):
                self.assert_rectangles_fit(tier)
                self.assertEqual(png_size(EXPORT / tier["image"]), (tier["width"], tier["height"]))

    def test_requested_topics_are_in_their_tier(self):
        tiers = json.loads((EXPORT / "poster-tiers-layout.json").read_text())
        expected = [
            {"archers7-soldiers8", "mixed-vs-soldiers", "territory"},
            {"riders5-archers9", "catapult-counter-soldiers", "guard-holds-riders", "healer5-soldiers"},
            {"spiders4-soldiers", "skeletons", "daemon-guards"},
        ]
        for tier, topics in zip(tiers, expected, strict=True):
            with self.subTest(tier=tier["tier"]):
                self.assertLessEqual(topics, {row["id"] for row in tier["cases"] + tier["design_goals"]})


if __name__ == "__main__":
    unittest.main()
