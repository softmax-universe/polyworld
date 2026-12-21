# Sunvale

Fly over a river valley with terraced meadows, woods, limestone bluffs and
snowy peaks. Press **T** to see the same blocks at sunset. The island stays
fixed while clouds drift overhead and ripples move through the reflections.

From the Polyworld root, build the desktop OpenGL player and run the game
directory. All terrain data is included.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty --out:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_sunvale/game
```

On Windows, run `tmp\polyworld_nifty.exe examples\nifty_sunvale\game`.
See the [Nifty examples](../nifty_examples.md) for dependency setup.

| Input | Action |
| --- | --- |
| **W / S** | Fly forward or backward along the viewing direction |
| **A / D** | Strafe |
| **E** or **Space** / **Q** | Climb / descend |
| **Shift** | Fly faster |
| Hold the right mouse button and drag, or use the arrow keys | Look around |
| **1 / 2 / 3 / 4** | River bend / treetops / high ridge / water level |
| **5** | Inspect patches of grass and stones on the riverbank |
| **6** | Look up at the voxel clouds over the river bend |
| **T** | Switch between daylight and sunset |
| **Escape** | Release the mouse or close the player |

Try **3**, then **T**, and hold **W** to fly down through the bands of
mist. The camera stays above the terrain and water at low altitude. You
can pass through the trees. There is no editing or player simulation.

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

The PNGs in `game/` are raw data textures. Each channel stores one byte.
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

After changing the seed or terrain formulas, regenerate the maps together
and restart the example.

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
the camera, wind clock and light switch in both VM backends.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_sunvale --out:tmp/test_nifty_sunvale tests/test_nifty_sunvale.nim
./tmp/polyworld_nifty examples/nifty_sunvale/game --frames 2 --screenshot tmp/livetest/sunvale.png
```
