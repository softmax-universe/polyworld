# Sunvale

Explore the river valley on foot as Rook, a little courier with a red
scarf and a bedroll. Start in the meadow and head downhill to the water,
or take to the air above the treetops. Press **T** to see the same valley
at sunset.

From the Polyworld root, build the desktop OpenGL player and run the game
directory. All terrain data is included.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty --out:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_sunvale/game
```

On Windows, run `tmp\polyworld_nifty.exe examples\nifty_sunvale\game`.
See the [Nifty examples](../nifty_examples.md) for dependency setup.

Press **Escape** or **Start** to pause. Use the arrow keys, left stick or
D-pad to move through the menu, **Enter** or **A** to select and **Escape**
or **B** to go back. You can also click the buttons. Choose **Controls**
and press left or right to switch between keyboard and gamepad bindings.
The light switch previews the new sky while paused. Select **Quit game**
twice to exit.

Sunvale uses the first active controller detected by Paddy. Connect it before
launch or press **F6** to rescan. Tilt the left stick a little to creep or
push it farther to walk at full speed. You can use the keyboard and mouse
at the same time. Holding **WASD** takes priority over the left stick.

At full input, Rook moves 9 tiles per second on land and swims 6 tiles
per second. Sprinting doubles those speeds to 18 and 12 respectively.
The same boost takes free flight from 34 to 68 tiles per second.

| Action | Controller | Keyboard and mouse |
| --- | --- | --- |
| Move relative to the camera | Left stick | **W A S D** |
| Jump | **B** | **Space** |
| Run, swim or fly faster | Hold **RT** or **A** | Hold **Shift** |
| Orbit the courier or look around in flight | Right stick | Right mouse drag or arrow keys |
| Zoom in / out on foot | D-pad up / down | Mouse wheel |
| Fly from here or return to the courier | **Y** | **F** |
| Climb / descend in flight | **RB** / **LB** | **E** or **Space** / **Q** |
| Switch between daylight and sunset | **X** | **T** |
| Return to the starting meadow on foot | — | **7** |
| River bend / treetops / high ridge / water level | — | **1 / 2 / 3 / 4** |
| Inspect patches of grass and stones on the riverbank | — | **5** |
| Look up at the voxel clouds over the river bend | — | **6** |
| Pause or resume | **Start** | **Escape** |

Start at maximum zoom distance with Rook about a fifth of the way up the
screen. Zoom in to center him for a closer view. The camera lifts over
slopes and cuts away leaves and wood between you and the courier.

Hold **W** to follow the slope down across the trail. Rook steps up and
down one-block terraces automatically. Jump to clear two-block ledges.
Walk or jump into the river to swim. Rook wades in the shallows, paddles
in deeper water and treads water when you stop moving. Head back toward
a low bank to climb out.

The **1–6** viewpoints enter flight. Try **3**, then **T**, and hold **W**
to fly through the mist. The flight camera stays above the terrain and
water at low altitude and can pass through trees. Press **F** to pick up
where you left off on foot.

## Courier

[traveler.nim](traveler.nim) builds the model from cubes one eighth of a
terrain block wide, the same size as the grass and rocks. The coat and pack,
head, arm, booted leg and scarf tail each occupy a 16 × 16 × 16 grid.
`traveler.png` stores one row of sixteen XY slices per part, with RGB
colour and alpha occupancy. The renderer traces the camera ray and the
sun ray through the posed parts so the silhouette casts a moving shadow.
The stride follows distance travelled, and the camera smooths elevation
changes independently of the feet.

`walk.png` packs the same island heights into an opaque Pixie image for
movement and camera checks. Each RGB triplet holds three consecutive
tiles in row-major order. Trunks use 255 and water is at height 24 or below.

## Terrain

[generate.nim](generate.nim) creates a fixed 1,280 × 1,280 island. It warps
mountain ridges, cuts a winding river through the hills and rounds the
elevation to whole blocks. Each grove samples the local grade before
planting trees with overlapping ellipsoidal crowns. Lobes that touch or
intersect share a run of leaf blocks. Where a high branch passes above
a lower tree, each crown keeps its own height range and colour.

Grass grows in irregular patches. The generator measures the distance to
water and the change in elevation across nearby terraces. Low, gentle banks
get the most grass. Patches thin out across the plains and give way to
occasional stones on steep slopes and bare rock. Bushes favour grove edges.
Water, trails, snow and trunks stay clear.

Neighbouring tiles can all carry separate tufts. The renderer subdivides
occupied columns into eighths within 112 blocks of the camera. Each model
has an 8 × 8 footprint and one block of padding for shadows. Where shadows
overlap on the same terrace, the renderer takes the strongest shade.

The following PNGs in `game/` are raw data textures. Each channel stores one byte.
Keep the RGB values even when alpha is zero.

| File | Red | Green | Blue | Alpha |
| --- | --- | --- | --- | --- |
| `columns.png` | Ground height | Trunk top | Canopy base | Canopy top |
| `surface.png` | Ground palette | Leaf palette | Day shadow height | Sunset shadow height |
| `bounds.png` | 8 × 8 maximum height | 32 × 32 maximum | 128 × 128 maximum | Coarse ground height |
| `far_columns.png` | Coarse ground height | Unused | Forest base | Forest top |
| `far_surface.png` | Ground palette | Leaf palette | Day shadow height | Sunset shadow height |
| `cover.png` | Tile (0, 0) | Tile (1, 0) | Tile (0, 1) | Tile (1, 1) |
| `models.png` | Height in eighths | Tint | Contact shade | Cast shadow |
| `clouds.png` | Cloud base | Cloud top | Distance to nearest occupied column | Unused |
| `crowns.png` | Leaf base | Leaf top | Leaf palette | Remaining runs |

Each pixel of `cover.png` describes a 2 × 2 group of terrain tiles in XZ.
Each channel stores a six-bit model number (zero for empty) and two bits
for grass colour.

Columns with more than one leaf run use the high bit of blue in
`columns.png`. The remaining seven bits and the alpha byte form an index
into `crowns.png`, with alpha as the low byte. Runs are stored from the
highest branch down. The renderer handles up to three separate runs per
column. The generator checks this limit when baking a new map. Ordinary
columns need no extra texture fetch.

[menuart.nim](menuart.nim) draws the title, icons, labels and controls
into a single pixel-art sheet. After changing the menu art, courier, seed
or terrain formulas, regenerate the assets and restart the example.

```sh
nim c -r --nimcache:tmp/cache_sunvale_gen --out:tmp/generate_sunvale examples/nifty_sunvale/generate.nim
```

## Renderer

[main.nifty](game/main.nifty) creates a perspective camera and submits one
full-screen triangle. [The shader](game/materials.nifty) traces rays across
the XZ grid, skipping whole tiles when the ray stays above their highest
block. Within a column it intersects ground and wood and checks the nearest
leaf surfaces above and below the ray. This preserves the open space under
and between the branches. The first face hit gives the normal for lighting.
Neighbouring blocks darken the corners.

At 376 blocks from the camera, the terrain begins blending toward a
160 × 160 grid. Each coarse tile averages the original 64 columns, uses
a majority vote for the shoreline and groups dense foliage into blocks.
From 528 blocks out, the renderer steps through 8 × 8 × 8 voxels. Reflections
use the same camera distance as the primary rays, so both see the same
shoreline. The height bounds cover both resolutions.

Each lighting preset uses a sweep across the columns to find the altitude
where a point emerges from shadow. The daytime key light sits higher than
the visible disc to keep shadows short. At sunset the shader also samples
the shadow height along the view ray to illuminate the mist. The water
traces a second ray for the reflected silhouettes.

The sky uses a repeating 512 × 512 grid of columns above the flight ceiling.
Each cloud is a cluster of rounded lobes built from cubes 24 terrain blocks
wide. The wind moves the whole grid. Rays step from column to column, using
the stored distance to skip squares of empty sky. Neighbours shade the
edges of each exposed face. River reflections trace the same grid, so a
cloud passing over the sun also dims its glint.

## Check

The test regenerates the island and checks the packed data, planting density,
model footprints, canopy gaps, tile bounds, coarse shoreline and cloud
heights. It checks empty sky distances across the grid seams and exercises
walking, sprinting, jumps at different frame rates, swimming, camera
controls, flight, the wind clock and the light switch in both VM backends.
Paddy snapshots cover stick drift, partial and diagonal movement, camera
control, running, jumping, flight, disconnects and an idle first pad.
Menu tests exercise pause and resume, control cards, resized pointer
targets, travel and lighting changes, and quit confirmation.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_sunvale --out:tmp/test_nifty_sunvale tests/test_nifty_sunvale.nim
./tmp/polyworld_nifty examples/nifty_sunvale/game --frames 2 --screenshot tmp/livetest/sunvale.png
```
