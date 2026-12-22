# Suncroft

Walk around a solarpunk smallholding on a round green hill. A mossy brick and
timber farmhouse opens into a glass sunroom hung with drying flowers. An old
oak shades a long garden table laid for a feast. Farms, wind kites and a
planted city fill the valley to the north. Nobody is home yet.

From the Polyworld root, build the desktop OpenGL player and run the game.
All art is included.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_suncroft/game
```

Suncroft needs a player built with `loadGeometry` and `loadTiledTexture`.

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Walk | **W A S D** | Left stick |
| Look | Click, then move the mouse, or arrow keys | Right stick |
| Walk faster | Hold **Shift** | Hold **RT** or **A** |
| Fly or land | **F** | **Y** |
| Climb / descend in flight | **E** or **Space** / **Q** | **RB** / **LB** |
| Switch between day and dusk | **T** | **B** |
| Turn ink and brushwork on or off | **B** | **X** |
| Hill path / feast / sunroom | **1 / 2 / 3** | |
| Vegetable garden / wind kites | **4 / 5** | |
| Overview from the air / inside the kitchen | **6 / 7** | |
| Release the mouse | **Esc** | |

## What to look for

- Gourd-shaped pickers tend the lanes between the raised beds and stop to
  reach into the rows. Seed-pod drones carry fruit overhead.
- Fabric ring kites hold turbines up in the steadier wind.
- Glass pipes of glowing algae feed a column of lettuces in the kitchen. The
  arched cabinet is a seed library.
- The soup pot on the feast table shows its level and heat in blue light.

## How it is made

[paint.nim](paint.nim) prepares the [generated paintings](PROMPTS.md). It
wraps the tiles, sharpens sprite edges and fits each sprite inside its grid
cell. It reads the originals from `tmp/paint`, which are not in Git.

[generate.nim](generate.nim) builds everything else and takes about twenty
seconds. Run it after changing the layout.

```sh
nim c -r -d:release --nimcache:tmp/cache_suncroft -o:tmp/suncroft_generate examples/nifty_suncroft/generate.nim
```

| Source | Contents |
| --- | --- |
| [land.nim](world/land.nim) | Hill, valley, paths, stream, field pattern and shared meshes |
| [house.nim](world/house.nim) | Farmhouse, sunroom, kitchen and hanging plants |
| [food.nim](world/food.nim) | Furniture, tableware and the feast |
| [garden.nim](world/garden.nim) | Oak, beds, farms, woods, lawn and skyline |
| [machines.nim](world/machines.nim) | Pickers, drones, kites, lanterns and lamp |
| [meshkit.nim](meshkit.nim) | Boxes, lathes, tubes, cards, ambient light and shadows |

The generator writes these files to `game/`.

- `world.glb` holds one named mesh per material. The second UV set carries
  ray-traced sky visibility in U. V is wind strength on cards and a piece
  number everywhere else.
- `shadows.png` packs two sun depth maps into 16-bit channel pairs. Red and
  green cover the garden, blue and alpha cover the farms.
- `nearground.png` marks path, soil and wheat. `fields.png` colours the valley
  and drops its alpha over water.
- `walk.png` stores ground height in red and green and obstacles in blue.

The sun direction appears in `world/land.nim` and
[materials.nifty](game/materials.nifty). Change both together. The city is a
set of flat paintings at different depths, best seen from the hill.

The last pass paints and then inks. A Kuwahara filter averages each pixel with
its calmest neighbours, which gives brush strokes with clean edges. The ink
follows anime practice: furniture, food and machines get a dark outline and
hard two-tone shading, while fields, trees and buildings stay painted. The
generator numbers every modelled piece in the second UV set. Materials write
that number to alpha, and a line falls wherever neighbouring numbers differ.
Lines fade between 8 and 30 m. Set a material's `ink` uniform in
[main.nifty](game/main.nifty) to choose what gets drawn in line.

## Record and test

[record.nim](record.nim) renders stills or the walkthrough offscreen at any size.

```sh
nim c -d:release --nimcache:tmp/cache_suncroft_record -o:tmp/suncroft_record examples/nifty_suncroft/record.nim
./tmp/suncroft_record still tmp/hill.png 5.6 10.4 23 -17 4
./tmp/suncroft_record film tmp/film 1280 720
SUNCROFT_DUSK=1 ./tmp/suncroft_record still tmp/dusk.png 12 10.6 7.6 4 9
nim c -r --nimcache:tmp/cache_test_suncroft -o:tmp/test_suncroft tests/test_nifty_suncroft.nim
```
