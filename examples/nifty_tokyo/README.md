# Kōenji Station

A first-person walk on the platform at Kōenji in Tokyo, adapted from
[norio/tokyo-platform](https://github.com/norio/tokyo-platform/tree/66be30773d9e396975f0b93f82faf935b3d9e141).
Click the window to look around. Walk with WASD or the arrow keys, hold Shift
to run and C to crouch. Escape releases the pointer, then exits on a second
press. R reloads the script and keeps your position. F5 resets the walk.

T cycles through the 2026 sunset, the flooded summer of 2126 and the eclipse.
Each crossing lasts 3.35 seconds. Walk or look around as the wave passes.
All three views use the same platform boundaries and obstacles.

Stand still when entering the eclipse to look up at the disk automatically.
Moving the mouse, walking or crouching immediately returns control to you.
For a close look at the floating return ticket, stay near the starting point
and aim down the platform. The eclipse lasts until the next T press. Its
collapse restores daylight and restarts the train.

## F1 render debug panel

Press **F1** to free the pointer and open the panel. Press **F1** again
to hide it and resume mouse look if it was active. Closing with the X
leaves the pointer free. The train and the era clock keep moving. Choices
stay active with the panel hidden. **Reset defaults** restores the full
render with all six switches enabled.

| Switch | What changes |
| --- | --- |
| Post effects | Bloom, light shafts, lens effects, grading, grain, drifting debris and the crossing wave. Basic tone mapping stays on. |
| Sun shadows | Direct sunlight on the station, the train shadow, shafts and flood lighting. The baked light probes stay in place. |
| Ambient occlusion | Material AO and the half-resolution contact pass, including through the water. |
| Normal maps | Normal textures and procedural surface relief. Compare the two settings in World normals. |
| Temporal AA | Camera jitter and temporal accumulation. Changing settings starts a fresh history. |
| Flood water | The reflective water layer in the flooded 2126 station. |

**Full render** applies the switches above. **Lighting only** uses neutral
matte surfaces with direct and indirect light, retaining cutout silhouettes,
sun shadows and screen-space AO. **World normals** maps the XYZ components
of the shading normal to RGB. **Wireframe** draws visible triangle edges
with a depth prepass. Normals and wireframe bypass post effects and temporal
filtering. Inspection views show the destination immediately during a crossing.

## Run

From the Polyworld root, with its Nim dependencies available, build the engine
and prepare the art once. The packer needs Git, Node.js 24, npm, a Japanese
font such as Yu Gothic, and network access for the pinned source and packages.
The player runs offline using desktop OpenGL with BC5, BC6H and BC7 support
and an 8192-pixel texture limit or higher.

```sh
nim c --nimcache:tmp/cache_engine -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
nim r --nimcache:tmp/cache_pack -o:tmp/pack_tokyo examples/nifty_tokyo/pack_tokyo.nim
```

On Windows, put the 64-bit OpenAL DLL beside the engine if it is missing.

```powershell
Copy-Item ..\openal\deps\win64\soft_oal.dll tmp\
```

Launch from the same directory.

```sh
./tmp/polyworld_nifty examples/nifty_tokyo/game --art-pack tmp/tokyo_art
```

## Implementation

[main.nifty](game/main.nifty) creates a Scene and PerspectiveCamera, mounts
the station under its root and moves the train group. The
[station module](../../src/polyworld/nifty_station.nifty) exposes separate
groups for the present, the flooded platform and the train. Each child is
one mesh batch with its own transform and visibility. The
[controller](../../src/polyworld/stations.nim) handles walking, collision,
camera motion and the crossing. The script submits the scene and camera
with `render`. The station's depth, color and reflection passes use the
submitted batches. Static changes invalidate cached shadows and probes.
This pipeline owns the world target and cannot share a submission with
the standard toon pass. Silky and Pixie overlays remain available.

The source constructs its models procedurally. [The packer](pack_tokyo.nim)
uses the Nim JS backend to call those builders and rasterize the signs
without a browser. It bakes the two station models, train, material maps,
HDR skies, ticket artwork, turbulence, probes and collision data into a 519 MiB
directory pack in `tmp/tokyo_art`. Each mesh stream uses 16 MiB pages
so the existing per-entry sandbox limit stays in force. Game scripts access
these assets through the pack API.

The [OpenGL passes](../../src/polyworld/backends/opengl/stationrenderer.nim)
bind the 12 programs in [game/shaders.nifty](game/shaders.nifty) to
Polyworld's frame targets. These shaders compile alongside the game and implement
directional light probes, sun shadows, surface wear, leaf transmission,
volumetric sunlight, contact shadows, temporal antialiasing, bloom and film
grading. The renderer prepares both station cubemaps and shadow maps at
startup. Glass and metal use the cubemaps for highlights. The water pass
traces reflections against the scene depth and uses the cubemap for offscreen
rays. Rebuild older packs with the command above to include the eclipse art.

During a crossing the renderer shades both scenes from one camera. Each
linear frame stores view depth in alpha, including the water surface. The
front in `stationCrossing`
follows the nearer surface, with the original erosion texture shaping the
golden rim. Temporal accumulation resumes when the crossing ends.
The original automatic eclipse is now the third selectable mode. Its timing
holds before collapse, while the sky, 216 bent tickets and 12,000 embers
continue moving. The avatar, webcam and streaming systems are outside this
example.

## Verify

Run these after baking. The GL test drives a full T cycle through the native
script, checks the rendered frames and writes five views under `tmp/livetest`.

```sh
nim c -r --nimcache:tmp/cache_station -o:tmp/test_nifty_station tests/test_nifty_station.nim
nim c -r --nimcache:tmp/cache_station_gl -o:tmp/test_nifty_station_gl tests/test_nifty_station_gl.nim
```

With FFmpeg and libtheora installed, record a 22-second cycle in
`tmp/livetest/transitions.ogv` using scripted mouse, walking and T inputs.

```sh
nim c -r --nimcache:tmp/cache_record -o:tmp/record_station tests/record_nifty_station.nim
```

### Compare with the original in Chrome

This optional check needs Chrome with WebGPU. Create a second checkout of
the pinned source for Vite and Playwright once, after preparing the art.

```sh
git clone tmp/tokyo-platform tmp/tokyo_browser
npm ci --prefix tmp/tokyo_browser --ignore-scripts --no-audit --no-fund
```

Run the GL test above and then run the browser capture and comparison.

```sh
nim js -d:nodejs -o:tmp/tokyo_browser/reference.mjs tests/capture_nifty_station.nim
node tmp/tokyo_browser/reference.mjs
nim c -r --nimcache:tmp/cache_compare -o:tmp/compare tests/compare_nifty_station.nim
```

The browser capture fixes the clock at 16 ms per frame and reads the
WebGPU canvas before browser UI compositing. It starts the original travel
and eclipse events directly. Both renderers use the first-person spawn and
a 1600 × 900 viewport. Compare the two resting views at 192 ms, the wave at
1.568 seconds, the ticket at 5.12 seconds and the sky at 7.04 seconds.
The comparison checks camera matrices, field of view, dimensions and time
before measuring absolute RGB errors on the original pixel grid. The difference images
under `tmp/livetest` show absolute channel differences multiplied by three.
Open `tmp/livetest/comparison.html` and drag across any frame to compare.

The original station code is © 2026 norio, under the [MIT license](LICENSE).
The pack includes the original [asset credits](https://github.com/norio/tokyo-platform/blob/66be30773d9e396975f0b93f82faf935b3d9e141/CREDITS.md)
for the CC0 skies, surfaces and poster photographs.
