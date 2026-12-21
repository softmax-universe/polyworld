# Breakline

Choose a biome, time of day and weather in the main menu. Use the **left
stick**, **D-pad** or **arrow keys** to move up and down the rows and left
and right through the options. The scene previews each choice. Press **A**
or **Enter** to ride. You can also click the arrows and **Play**.

Press **Start** or **Esc** during a ride to pause and open the same menu.
Choose **Resume ride** to apply the light and weather exactly where you
paused, even in midair. **B** or **Esc** cancels your changes and goes
back to the ride. Select **Quit game** twice to exit.

Each biome remembers its score, time and weather until restart. Changing
biomes starts a new run and drops any unfinished trick. You can also
switch directly with the HUD tabs or **1**, **2** and **3**.

## Biomes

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

## Time and weather

Choose **Dawn**, **Day**, **Sunset** or **Night** independently of the
weather. Water starts in daylight. Snow and Sand start at sunset.

While riding, press **Y** on a controller, press **F** or click the weather
button below the level tabs. Changes fade in over one second, even during
a jump. Weather affects visibility and lighting. The slopes, wave motion
and handling stay the same.

| Level | Starting weather | Press Y or F to cycle through |
| --- | --- | --- |
| Water | Clear | Rainstorm, Clear |
| Snow | Snowfall | Blizzard, Clear, Snowfall |
| Sand | Clear | Sandstorm, Clear |

Try **Snowfall** at **Night** for drifting flakes over snow-covered firs.
**Blizzard** brings windblown snow and fog.

## Running Breakline

From the Polyworld root, build the desktop OpenGL player with the Nifty
revision in `nimby.lock`. The three rider models are included with the
game. Nifty generates the boards, terrain and weather and shades the scene.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_breakline/game
```

On Windows, run `tmp\polyworld_nifty.exe examples\nifty_breakline\game`.
Shader edits reload automatically. Add `--interpreted` to run gameplay in
the interpreter.

## Controls

The first connected controller drives the rider. The prompts use Xbox
button names. Press **F6** to rescan for controllers in the desktop player.

| Controller | Keyboard | Action |
| --- | --- | --- |
| Left stick or D-pad left / right | Left / Right or A / D | Carve on the surface, spin in the air |
| Left stick or D-pad up / down | Up / Down | Drive / brake, front flip / backflip in the air |
| RT | Shift + W or Shift + Up | Boost |
| LT | S | Brake without flipping |
| A | Space | Jump |
| LB / RB | Z / X | Roll left / right in the air |
| X | C | Switch between chase and side views |
| Y | F | Cycle this biome's weather |
| View / Select or touchpad click | H | Toggle HUD and level tabs |
| Start | Esc | Pause and open the main menu |
| | F5 | Restart and clear scores |

For a first trick, press **A** on the controller or **Space** as the first
wave lifts you. Hold **Down** for half a second and release. The rider
finishes the nearest rotation when you let go. A clean landing banks the points.
Landing sideways or upside down costs speed and drops the current trick.

A fast climb can launch you straight off a crest. After an automatic
launch, release the controls and steer again to start a trick. Combine axes
or hold through another rotation for more points. Use **RT** for boost
or **W** for forward drive to keep **Up** free for a front flip.

## How it works

- [surf.nifty](game/surf.nifty) advances in 10 ms steps. The board samples
  the surface for pitch, bank and takeoff speed. Snow uses a descending
  reference height so the rider stays near the origin on long runs.
- [menu.nifty](game/menu.nifty) handles the menu layout, input and pending
  choices. [main.nifty](game/main.nifty) renders a separate preview while
  the ride is paused. The board, wave, spray and weather share a clock
  running at one seventh of normal speed. During play, the camera samples
  the terrain between itself and the rider to keep crests out of the way.
- [ocean.nifty](game/ocean.nifty) instances one grid sixteen times for all
  three surfaces. [materials.nifty](game/materials.nifty) displaces it
  around the rider. The board stores close contact samples for the wake
  and spray, then keeps every third older sample for the track on land.
  The shader uses the change in heading to curve the cut between samples.
  The precipitation and spray shaders share a mesh of billboard triangles.
  Keep `swell`, `snowPark` and `dunes` in sync with the functions of the
  same name in the simulation when editing the terrain.
- [rider.nifty](game/rider.nifty) pairs each board with a skinned rider.
  The two-second Carve and Tuck loops share their foot positions. The game
  blends between them as you jump, steer and absorb a landing. The board
  and rider rotate together during tricks. The boardwear shader animates
  the red ribbon tips on the same clock as the scenery.
- [instruments.nifty](game/instruments.nifty) draws the HUD and handles
  level and weather selection by mouse and keyboard.

## Editing the rider

All three GLBs use the same 83-joint [Polyworld Anime](https://github.com/treeform/polyworld_anime)
rig with Sample G hair. The [credits](game/CREDITS.txt) list the source assets.
The fitted swimwear is painted onto the body UVs. The watch, ankle cuff,
snow gear, cover-up, wrap, boots, and bow are skinned geometry. The outfits
are fitted to this body shape. Each GLB also includes an idle loop for
viewing the outfit off the board.

To regenerate the models, place Polyworld Anime revision `611b2d3` with
its data and dependencies in `../polyworld_anime`. From the Polyworld root run

```sh
nim c -r --path:../polyworld_anime/src --nimcache:tmp/cache_breakline_pack -o:tmp/pack_riders examples/nifty_breakline/pack_riders.nim
```

[pack_riders.nim](pack_riders.nim) builds the three outfits from
[swimgear.nim](swimgear.nim), [snowgear.nim](snowgear.nim) and
[sandgear.nim](sandgear.nim). [stance.nim](stance.nim) solves the legs
for fixed ankle positions and bakes both riding clips. The builder writes
the GLBs to `game/` and inspection views to `tmp/livetest/breakline/rider/`.
Append `--no-render` to skip those views.

## Tests

Run the [control and landing tests](../../tests/test_nifty_breakline.nim)
on both gameplay backends with one command.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_breakline -o:tmp/test_nifty_breakline tests/test_nifty_breakline.nim
```
