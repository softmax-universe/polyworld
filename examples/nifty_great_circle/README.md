# Great Circle

Launch the nuclear forces of 2026 and watch them arc over the pole. The
United States, Britain, France and their allies face Russia and China.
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
| **1–5** | Atlantic, America, Russia, China, North Pole |
| **F**, **T**, **G** or click a row | First strike, targets, response |
| **Enter**, controller **A** or the button | Launch |
| **Space** or **Start** | Pause or resume |
| **[** and **]** | 15x, 60x, 240x or 1200x |
| **N** or controller **B** | Reset |
| **Esc** | Quit |

Hover over a symbol for its name, weapon and remaining launchers. Upward
triangles are silo fields and downward ones mobile launchers. Diamonds are
submarine patrols, wide boxes submarine ports, crosses bomber bases,
squares other bases and dots cities.

## Forces

Every missile and aircraft is modeled one for one, and every missile
warhead flies its own track.

| | Land missiles | Submarine missiles | Aircraft | Warheads |
| --- | --- | --- | --- | --- |
| United States | 400 | 240 | 60 | 1,660 |
| United Kingdom | | 24 | | 120 |
| France | | 48 | 50 | 290 |
| Russia | 324 | 208 | 60 | 1,696 |
| China | 354 | 72 | 20 | 550 |

China's land total includes 100 DF-26 missiles, which reach Japan, Korea and
Guam but not the United States. Its three new fields have 320 silos. The
game loads 100 of them, following the Pentagon's "more than 100". An
attacker still has to aim at all 320.

Totals follow the Nuclear Notebooks by the Federation of American
Scientists: [United States 2026](https://thebulletin.org/premium/2026-03/united-states-nuclear-weapons-2026/),
[Russia 2026](https://thebulletin.org/premium/2026-05/russian-nuclear-weapons-2026/),
[China 2026](https://thebulletin.org/premium/2026-07/chinese-nuclear-weapons-2026/),
[France 2025](https://thebulletin.org/premium/2025-07/french-nuclear-weapons-2025/) and
[United Kingdom 2024](https://thebulletin.org/premium/2024-11/united-kingdom-nuclear-weapons-2024/).
Base positions and Russia's division table use the
[2025 Russian](https://thebulletin.org/wp-content/uploads/2025/05/rbul_a_2494386_t0002-full.pdf) and
[2025 Chinese](https://fas.org/wp-content/uploads/2025/03/Chinese-nuclear-weapons-2025.pdf) editions.

These parts are estimates made for the game:

- Submarine patrol areas are invented. Real ones are secret. So is the split
  between boats at sea and in port, apart from the published US range.
- Bombers per base, British missiles per boat, launchers per Chinese
  brigade and warheads per missile are averages fitted to published totals.
- Russia's 60 bombers are the Notebook figure. A
  [November 2026 count](https://ukranews.com/en/news/1191183-russia-lost-about-one-fifth-of-its-tu-95-bombers-since-2022-and-now-has-only-24-such-aircraft-in)
  found only 24 Tu-95s in working order.
- Other tactical weapons, missile defenses, India, Pakistan, Israel and
  North Korea are left out. China and Russia fighting as one side is a
  simplification.

## Rules

- Missiles follow the minimum-energy ellipse at true scale. A 10,000 km shot
  takes 32 minutes and climbs to 1,300 km. Aircraft cruise at 850 km/h.
- The attacked side answers about six minutes after the first launch, or
  rides out the attack and replies after 40 minutes with what is left.
- Silos and patrols fire first, then mobile launchers, ports and bombers.
  Patrols keep a third of their missiles for a second wave.
- One warhead threatens one silo. Ports and bomber bases lose nearly
  everything still there. Mobile units lose a quarter.
- One missile in sixteen fails and air defenses stop a third of bombers.
- A warhead kills up to about 900,000 people in a city. City lights fail
  and smoke spreads as the hits add up. Casualties are a rough game rule.

## How it is built

- [`atlas.nim`](atlas.nim) bakes [Natural Earth](https://www.naturalearthdata.com)
  (public domain) into a coast distance map and line segments. It also holds
  the force tables. Crimea is kept with neutral Ukraine.
- [`war.nifty`](game/war.nifty) runs the exchange in one-second steps. Speed
  and frame rate do not change the result.
- [`materials.nifty`](game/materials.nifty) traces the globe per pixel. The
  `track` vertex shader solves Kepler's equation for each warhead. Eight
  tracks share a mesh, so 4,096 need at most 512 draws.
- [`hud.nifty`](game/hud.nifty) draws a plain gray interface. The engine
  collects it in a texture, the `phosphor` shader turns it green, or red
  once the launch order is given, and adds the glow, and a bowed mesh bends it. The pointer and city labels follow
  the same [HUD mesh](../../docs/nifty-engine-design.md#hud-shaders-and-curved-screens).
- The engine draws meshes without blending. Dim line edges write a slightly
  deeper `gl_FragDepth` so the bright core wins, and `finish` adds the glow.

After editing the generator, rebuild the data and run the play test. The
first run downloads about 10 MB into `tmp/naturalearth`.

```sh
nim r -d:release examples/nifty_great_circle/atlas.nim
nim r -d:release tests/test_nifty_great_circle.nim
```
