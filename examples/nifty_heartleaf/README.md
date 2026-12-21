# Heartleaf

Explore the pixel village as Ivan, the gnome with the red cap. Meet eight
neighbors and earn a heart from each by sharing something you picked. The
game starts beside Yura. Talk to him, then walk northwest through the gap in
the fence. Pick the crop on the right before stepping up to Sasha's door.

## Play

Build the current [Nifty player](../nifty_examples.md) from the Polyworld
root. The game folder includes the runtime art and runs offline.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_heartleaf/game --auto-reload
```

| Input | Action |
| --- | --- |
| WASD or arrow keys | Walk, including diagonally. Hold Shift to run. |
| E or Space | Talk, advance dialogue, pick a crop at a gold exclamation mark or use a door. The bottom sign shows the current action. |
| G | Share one item during a neighbor's greeting. Each neighbor gives one heart. |
| Q | End the conversation. |
| F5 / Esc | Start over / close the game. |

Each cottage opens onto the same furnished floor plan, as in the original.
Walk to the mat by the round door at the **top** of the room to go outside.
Sasha, Nikita and Egor are home. Look for the other five around the lanes,
gardens and well. The game keeps your harvest and friendships until restart.

## How the example works

- [main.nifty](game/main.nifty) runs the simulation and draws one Pixie
  canvas. The [pixel API](../../docs/nifty-engine-design.md#pixel-games)
  presents it centered at whole-number magnification without a 3D scene.
- [village.nifty](game/village.nifty) checks a foot pixel on each step
  against the current walk mask. The [landmarks](game/landmarks.nifty)
  come from the original resource rectangles.
- [sprites.nifty](game/sprites.nifty) scrolls the map, sorts gnomes by
  foot position, selects four-direction frames from a sprite sheet and
  draws the overhang last. The room uses the same pipeline with its own
  mask and furniture.
- [hud.nifty](game/hud.nifty) uses the portrait sheet, parchment and a
  variable-width bitmap font. Edit the [conversation lines](game/dialogue.nifty)
  and press **R** to reload them.

Run the keyboard tests from the same directory.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_heartleaf -o:tmp/test_heartleaf tests/test_nifty_heartleaf.nim
```

## Source and optional art import

The maps, walk masks, gnomes, portraits, food, banner, Tiny5 glyphs, village
landmarks and resident names come from the original 2D
[BitWorld Heartleaf](https://github.com/softmax-universe/coworld-heartleaf/tree/36acfcaf30668f2723f5447ad36faefccd5abba5)
by treeform. The [MIT notice](game/art/LICENSE) travels with the game.
The single-player dialogue, patrols and food-sharing goal are local to
this example. The hosted players, league and dinner scoring are outside its scope.

To refresh the runtime art, check out that source and its pinned
[BitWorld dependency](https://github.com/softmax-universe/bitworld/tree/64af6ccf789954919a0a2fdd4e8912a7faece645)
in sibling directories. The exporter reads Aseprite layers and both resource
files. It replaces the runtime PNGs, license and `landmarks.nifty`.

```sh
nim c -r --path:../bitworld/src --nimcache:tmp/cache_heartleaf_assets -o:tmp/export_heartleaf examples/nifty_heartleaf/export_art.nim ../coworld-heartleaf/data
```
