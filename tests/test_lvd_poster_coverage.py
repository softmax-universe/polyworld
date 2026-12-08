"""The published poster must show the full contract and a complete preview."""
import json
from pathlib import Path
import struct
import unittest

ROOT = Path(__file__).resolve().parents[1]
EXPORT = ROOT / "docs/lvd-balance"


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

    def test_no_matchup_is_clipped_or_overlaps_another(self):
        rectangles = self.layout["cases"] + self.layout["design_goals"]
        for index, a in enumerate(rectangles):
            self.assertGreaterEqual(a["x"], 0)
            self.assertGreaterEqual(a["y"], 0)
            self.assertLessEqual(a["x"] + a["width"], self.layout["width"])
            self.assertLessEqual(a["y"] + a["height"], self.layout["height"])
            for b in rectangles[index + 1:]:
                overlaps = (a["x"] < b["x"] + b["width"] and b["x"] < a["x"] + a["width"] and
                            a["y"] < b["y"] + b["height"] and b["y"] < a["y"] + a["height"])
                self.assertFalse(overlaps, (a["id"], b["id"]))

    def test_preview_preserves_the_whole_poster_shape(self):
        def size(path):
            data = path.read_bytes()
            self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n")
            return struct.unpack(">II", data[16:24])
        width, height = size(EXPORT / "poster.png")
        preview_w, preview_h = size(EXPORT / "poster-preview.png")
        self.assertEqual((width, height), (self.layout["width"], self.layout["height"]))
        self.assertAlmostEqual(preview_w / width, preview_h / height, delta=1 / height)


if __name__ == "__main__":
    unittest.main()
