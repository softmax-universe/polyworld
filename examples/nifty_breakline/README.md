# Breakline

Ride a moving wall of water, find a steep section and launch into a trick.
The board always has a little forward thrust. Cut across a face to stay
with the swell, turn into it to climb, or point down the slope to gain speed.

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

| Key | On the water | In the air |
| --- | --- | --- |
| Left / Right or A / D | Carve | Spin |
| Up / Down | Drive / brake | Front flip / backflip |
| W / S | Drive / brake | Keep your current trajectory |
| Shift + W or Shift + Up | Boost | Keep your launch speed |
| Space | Jump | No second jump |
| Z / X | | Roll left / right |
| C | Switch between chase and side views | Same |
| H | Toggle speed, score and trick display | Same |
| F5 / Escape | Restart / exit | Same |

For a first trick, press **Space** as the first wave lifts you. Hold
**Down** for about half a second and release. The rider finishes the
nearest rotation when you let go. A clean landing banks the points.
Landing sideways or upside down costs speed and drops the current trick.

A fast climb can launch you straight off a crest. Release and press a
steering key again to start a trick after an automatic launch. Combine axes
or hold through another rotation for more points. Use **W** for forward
drive if you want to keep **Up** free for a front flip.

## How it works

- [surf.nifty](game/surf.nifty) advances in 10 ms steps. It samples the water
  under and around the board to compute pitch, bank and takeoff speed.
- [main.nifty](game/main.nifty) samples the same waves between camera and
  rider to keep a crest from blocking the view.
- [ocean.nifty](game/ocean.nifty) instances one grid sixteen times.
  [materials.nifty](game/materials.nifty) displaces it around the rider,
  lights the water and draws the sky, spindrift, rider and instruments.
  Keep the shader's `swell` and the simulation's `surface` in sync when
  editing the wave profile. The wake follows recent points of contact.
- [rider.nifty](game/rider.nifty) builds the surfer and board around a
  shared mesh. [instruments.nifty](game/instruments.nifty) handles the HUD.

Run the [control and landing tests](../../tests/test_nifty_breakline.nim)
on both gameplay backends with one command.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_breakline -o:tmp/test_nifty_breakline tests/test_nifty_breakline.nim
```
