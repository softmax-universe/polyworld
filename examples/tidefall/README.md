# Tidefall

Land the tug *Petrel* on an unnamed coast and grow a town out of salvaged
hulls. Tidefall is an original real-time colony builder with its own world,
buildings and technology. You place blueprints and drones do the work.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/tidefall/game
```

## Controls

| Input | Action |
| --- | --- |
| **1–9** or the cards | Choose a blueprint. **9** or **X** reclaims |
| Left-click or drag | Place blueprints |
| Right-click or **Esc** | Put the tool away |
| **Space** | Pause or resume. Orders work while paused |
| **[** and **]** | Slower or faster: 1x, 2x, 4x, 8x |
| **WASD** or middle-drag | Pan |
| Wheel, **Q** / **E**, **H** | Zoom, turn, return to the landing site |

Close the window to quit. The engine keeps **R** for reload and **F5** for a
fresh landing.

## Rules

- Drones pick the nearest blueprint, and waiting orders gain priority.
  They fly faster over a causeway.
- Spare food grows each haven while power is positive. New habitats fill
  in outward from the center, one for every three settlers.
- Canopies prefer rich soil and deep bores prefer crystal veins. Reefs go
  in shallow water. A power shortage halves production.
- Settlers and glass labs study new blueprints in order: Glass lab, Reef,
  Haven, Skyglass.
- Reclaiming a waiting blueprint returns its full cost. Finished work
  returns half.

## How it is built

- [`survey.nim`](survey.nim) bakes the 128 × 128 tile world. The ground
  shader, placement rules and pointer picking share its height samples.
- [`foundry.nim`](foundry.nim) builds the models, bakes their occlusion
  and packs the vertices into `foundry.png`. The `plating` shader fetches
  them by index, so models share four small index buffers.
- [`colony.nifty`](game/colony.nifty) holds the simulation. It advances in
  100 ms steps at every speed.
- [`materials.nifty`](game/materials.nifty) adds rust, seams, soot and
  salt. Its `atmosphere` pass traces sun shadows and crevice shade through
  the depth buffer, then adds haze and glow.

After editing a generator, rebuild its output and run the play test:

```sh
nim r -d:release examples/tidefall/foundry.nim
nim r -d:release examples/tidefall/survey.nim
nim r tests/test_nifty_tidefall.nim
```
