# Kōenji Station

A first-person walk on the platform at Kōenji in Tokyo, adapted from
[norio/tokyo-platform](https://github.com/norio/tokyo-platform/tree/66be30773d9e396975f0b93f82faf935b3d9e141).
Click the window to look around. Walk with WASD or the arrow keys, hold Shift
to run and C to crouch. Escape releases the pointer, then exits on a second
press. R reloads the script and keeps your position. F5 resets the walk.

T cycles through the 2026 sunset, the flooded summer of 2126 and a new
night view of the intact station. You keep your position and viewing angle.
All three views use the same platform boundaries and obstacle boxes.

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
./tmp/polyworld_nifty examples/nifty_tokyo/game --art-pack tmp/tokyo_art --require-native
```

## Implementation

[main.nifty](game/main.nifty) selects the pack, places the player in millimetres
and milliradians, requests pointer capture and handles T. The
[station controller and loader](../../src/polyworld/stations.nim) handle
movement, collision and the model manifest. The station occupies the world
pass, so there is no need to submit scene nodes. The normal Silky and Pixie
overlays remain available.

The source constructs its models procedurally. [The packer](pack_tokyo.nim)
uses the Nim JS backend to call those builders and rasterize the signs
without a browser. It bakes the two station models, train, material maps,
HDR skies, probe volumes and collision data into an approximately 518 MiB
directory pack in `tmp/tokyo_art`. Each mesh stream uses 16 MiB pages
so the existing per-entry sandbox limit stays in force. Game scripts receive
no filesystem access or shader source.

The [OpenGL passes](../../src/polyworld/backends/opengl/stationrenderer.nim)
use Polyworld's shader programs and frame targets. The native shaders implement
directional light probes, sun shadows, surface wear, leaf transmission,
volumetric sunlight, contact shadows, temporal antialiasing, bloom and film
grading. The renderer captures and filters a station cubemap the first time
you enter each mode. Glass and metal use it for highlights. The water pass
traces reflections against the scene depth and uses the cubemap for offscreen
rays. The WebGPU transition, avatar, webcam and streaming systems are outside
this example. Rebuild older art packs to include the separate window lighting
and material maps.

## Verify

Run these after baking. The GL test drives a full T cycle through the native
script, checks the rendered frames and writes three views under `tmp/livetest`.

```sh
nim c -r --nimcache:tmp/cache_station -o:tmp/test_nifty_station tests/test_nifty_station.nim
nim c -r --nimcache:tmp/cache_station_gl -o:tmp/test_nifty_station_gl tests/test_nifty_station_gl.nim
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

The reference capture fixes the clock at 16 ms per frame and reads the
original WebGPU canvas on frame 12, before browser UI compositing. Both
renderers use the first-person spawn and a 1600 × 900 viewport. The comparison
checks camera matrices, field of view, dimensions and time before measuring
absolute RGB errors on the original pixel grid. The two difference images
under `tmp/livetest` show absolute channel differences multiplied by three.
Open `tmp/livetest/comparison.html` and drag across either frame to compare.
Night is specific to this port and has no equivalent reference.

The original station code is © 2026 norio, under the [MIT license](LICENSE).
The pack includes the original [asset credits](https://github.com/norio/tokyo-platform/blob/66be30773d9e396975f0b93f82faf935b3d9e141/CREDITS.md)
for the CC0 skies, surfaces and poster photographs.
