# Breakline

Click a level in the HUD or press **1**, **2** or **3** to switch at any time.
Changing levels returns the rider to the start of that run. Each level keeps
its own score for the session. An unfinished trick is lost when you switch.

- **1 · Water** starts you on a moving wave. Cut across the face to stay
  with the swell or turn up the face to catch the lip.
- **2 · Snow** sends you downhill between banks of firs. Carve across the
  hill to slow down, then ease off the steering to point downhill again.
  Hold **Shift + W** from the start to launch off the first snow ramp.
- **3 · Sand** gives you room to turn in any direction. Pick up speed
  going down one dune and carry it up the next. Hit a ridge at speed
  to get airborne.

The hills and dunes stay fixed as you ride. All three boards have a little
forward thrust to help you climb, and share the same trick controls.
Carving throws snow or sand off the outside edge of the board. The track
follows your turns for a few seconds, breaks at takeoff and starts again
with a burst of powder or grit when you land.

## Weather

Press **F** or click the weather button below the level tabs. Changes fade
in over one second, even during a jump. Each level remembers its setting
until restart. Weather affects visibility and lighting. The slopes, wave
motion and handling stay the same.

| Level | Starting weather | Press F to cycle through |
| --- | --- | --- |
| Water | Clear | Rainstorm, Clear |
| Snow | Snowfall | Blizzard, Clear, Snowfall |
| Sand | Clear | Sandstorm, Clear |

**Snowfall** is a quiet twilight ride with drifting flakes and Christmas
lights in the trees. **Blizzard** brings windblown snow and fog. Choose
**Clear** for daylight on the mountain.

## Running Breakline

From the Polyworld root, build the desktop OpenGL player with the Nifty
revision in `nimby.lock`. The example generates all its geometry and shading
in Nifty and needs no art pack.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_breakline/game
```

On Windows, run `tmp\polyworld_nifty.exe examples\nifty_breakline\game`.
Add `--auto-reload` for live shader edits or `--interpreted` to run gameplay
in the interpreter.

## Controls

| Key | On the surface | In the air |
| --- | --- | --- |
| 1 / 2 / 3 | Water / Snow / Sand | Same |
| Left / Right or A / D | Carve | Spin |
| Up / Down | Drive / brake | Front flip / backflip |
| W / S | Drive / brake | Keep your current trajectory |
| Shift + W or Shift + Up | Boost | Keep your launch speed |
| Space | Jump | No second jump |
| Z / X | | Roll left / right |
| C | Switch between chase and side views | Same |
| F | Cycle this level's weather | Same |
| H | Toggle HUD and level tabs | Same |
| F5 / Escape | Restart and clear scores / exit | Same |

For a first trick, press **Space** as the first wave lifts you. Hold
**Down** for about half a second and release. The rider finishes the
nearest rotation when you let go. A clean landing banks the points.
Landing sideways or upside down costs speed and drops the current trick.

A fast climb can launch you straight off a crest. Release and press a
steering key again to start a trick after an automatic launch. Combine axes
or hold through another rotation for more points. Use **W** for forward
drive if you want to keep **Up** free for a front flip.

## How it works

- [surf.nifty](game/surf.nifty) advances in 10 ms steps. The board samples
  the surface for pitch, bank and takeoff speed. Snow uses a descending
  reference height so the rider stays near the origin on long runs.
- [main.nifty](game/main.nifty) handles level changes and samples the
  terrain between camera and rider to keep crests out of the way.
- [ocean.nifty](game/ocean.nifty) instances one grid sixteen times for all
  three surfaces. [materials.nifty](game/materials.nifty) displaces it
  around the rider. The board stores close contact samples for the wake
  and spray, then keeps every third older sample for the track on land.
  The shader uses the change in heading to curve the cut between samples.
  The precipitation and spray shaders share a mesh of billboard triangles.
  Keep `swell`, `snowPark` and `dunes` in sync with the functions of the
  same name in the simulation when editing the terrain.
- [rider.nifty](game/rider.nifty) builds three riders and boards around
  a shared mesh. [instruments.nifty](game/instruments.nifty) draws the HUD
  and handles level and weather selection by mouse and keyboard.

Run the [control and landing tests](../../tests/test_nifty_breakline.nim)
on both gameplay backends with one command.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_breakline -o:tmp/test_nifty_breakline tests/test_nifty_breakline.nim
```
