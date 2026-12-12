"""Regression guard for the shared WASM build recipe's game policies/socket exports."""
from pathlib import Path
import re
import unittest

class WebGamePackaging(unittest.TestCase):
    def test_lvd_uses_same_socket_exports_as_gota(self):
        recipe = (Path(__file__).parents[1] / 'src/polyworld/emscripten.nims').read_text()
        block = re.search(
            r'^    if game in \["gota", "lvd"\]:\n((?: {6}.*\n|[ \t]*\n)+)',
            recipe, re.MULTILINE)
        self.assertIsNotNone(block,
            'Both multiplayer games must preload policies and export WebSocket callbacks')
        section = block.group(1)
        self.assertIn('_windy_websocket_message_callback', section)
        self.assertIn('"@/policies/" & game', section)
        bot_lists = re.findall(r'@\[(.*?)\]', section, re.DOTALL)
        self.assertEqual(len(bot_lists), 2, 'GotA and LvD each need a policy list')
        for bots in bot_lists:
            self.assertIn('base', re.findall(r'"([^"]+)"', bots))

if __name__ == '__main__':
    unittest.main()
