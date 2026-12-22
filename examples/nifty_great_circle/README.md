# Great Circle

Command a strategic nuclear exchange in 1983 and watch it arc over the pole.
Turn the globe, choose the opening orders and press **Launch**. This is an
original simulation with real geography and no win condition.

```sh
./tmp/polyworld_nifty examples/nifty_great_circle/game
```

No art pack is required. The player needs desktop OpenGL.

## Controls

| Input | Action |
| --- | --- |
| Drag, **WASD** or left stick | Turn the globe |
| Wheel or triggers | Zoom |
| **1–5** | Atlantic, America, Soviet Union, Pacific, North Pole |
| **F**, **T**, **G** or click a row | First strike, targets, response |
| **Enter**, controller **A** or the button | Launch |
| **Space** or **Start** | Pause or resume |
| **[** and **]** | 15x, 60x or 180x |
| **N** or controller **B** | Reset |
| **Esc** | Quit |

Hover over a symbol to name it. Triangles are missile fields, diamonds are
submarine patrols, squares are bases and radars, and dots are cities.

## Rules

- Tracks follow the minimum-energy ellipse between launcher and target at
  true scale. A 10,000 km shot takes 32 minutes and climbs to 1,300 km.
- The attacked side answers about six minutes after the first launch, or
  rides out the attack and replies after 40 minutes with what is left.
- A hit on a missile field destroys most of the tracks still waiting there.
  Submarines hold half of theirs for a second wave.
- About one booster in twelve fails. Each hit on a city kills a third to
  just over half of the people still there.
- City lights fail and smoke spreads as the hits add up.

Each track stands for a strike package, not one warhead. Launch site
positions are approximate, stocks are chosen for play and patrol areas are
illustrative. Casualties are a rough game rule, not an estimate. The arcs
ignore the Earth's rotation, the atmosphere and missile defenses.

## How it is built

- [`atlas.nim`](atlas.nim) bakes [Natural Earth](https://www.naturalearthdata.com)
  (public domain) into a coast distance map, 19,132 line segments and 201
  places. City sizes use its 1985 figures where it has them. The inner
  German border is drawn by hand.
- [`war.nifty`](game/war.nifty) runs the exchange in one-second steps. Speed
  and frame rate do not change the result.
- [`materials.nifty`](game/materials.nifty) traces the globe per pixel. The
  `track` vertex shader solves Kepler's equation for each missile, so the
  script only sends its end points, its times and a clock.
- The engine draws meshes without blending. Dim line edges write a slightly
  deeper `gl_FragDepth` so the bright core wins, and `finish` adds the glow.

After editing the generator, rebuild the data and run the play test. The
first run downloads about 10 MB into `tmp/naturalearth`.

```sh
nim r -d:release examples/nifty_great_circle/atlas.nim
nim r tests/test_nifty_great_circle.nim
```
