"""Keep shared compact menus and every LvD home variant within its canvas."""
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

class HomeSpacing(unittest.TestCase):
    def test_compact_home_omits_shared_caption_and_moves_logo(self):
        source = (ROOT / 'src/polyworld/homes.nim').read_text()
        self.assertIn('compact = false', source)
        self.assertRegex(source, r'logoY = if compact: 105\S* else: 30')
        self.assertRegex(source, r'if not compact:\s+sk.drawLabel\("Polyworld"')
        self.assertIn('vec2(536, logoY)', source)

    def test_lvd_home_variants_fit_the_art_canvas_without_overlapping(self):
        # LvD now draws its own replay/cogent-aware home instead of routing
        # through sharedHomes.drawHome. Guard the layout, not the old call.
        source = (ROOT / 'games/light_vs_dark/homes.nim').read_text()
        canvas = re.search(r'HomeSize\s*=\s*vec2\(([\d.]+),\s*([\d.]+)\)', source)
        origin = re.search(
            r'at = origin \+ vec2\(([\d.]+),\s*([\d.]+) \+ index\.float32 \* ButtonStep\)',
            source)
        width = re.search(r'size = vec2\(([\d.]+), ButtonHeight\)', source)
        for value in (canvas, origin, width):
            self.assertIsNotNone(value, 'Home geometry must have explicit canvas coordinates')
        canvas_width, canvas_height = map(float, canvas.groups())
        x, y = map(float, origin.groups())
        button_width = float(width.group(1))
        layouts = re.findall(
            r'HomeLabels\s*=\s*\[(.*?)\].*?ButtonHeight = ([\d.]+).*?ButtonStep = ([\d.]+)',
            source, re.DOTALL)
        self.assertEqual(len(layouts), len(re.findall(r'HomeLabels\s*=', source)))
        self.assertTrue(layouts)
        for labels, height, step in layouts:
            labels = re.findall(r'"([^"]+)"', labels)
            height, step = float(height), float(step)
            with self.subTest(labels=labels):
                self.assertTrue({'Single Player', 'Multiplayer', 'Replays', 'Settings'} <= set(labels))
                self.assertGreaterEqual(x, 0)
                self.assertGreaterEqual(y, 0)
                self.assertGreater(step, height)
                self.assertLessEqual(x + button_width, canvas_width)
                self.assertLessEqual(y + (len(labels) - 1) * step + height, canvas_height)

if __name__ == '__main__':
    unittest.main()
