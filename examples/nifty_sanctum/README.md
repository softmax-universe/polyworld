# Cinderwake Sanctum

A rainy cathedral district built around a firelit courtyard. Explore the two
loops from the sunken crypt to the rooftop belfry. There is no HUD, player
character or collision. The camera can cross the water between buildings.

```text
   Cloister ======== Nave ======== Belfry
      |               |               |
    gallery        gatehouse        gallery
      |               |               |
    Crypt -------- Court ========= Orrery
```

The double lines are open bridges. The crypt also has an arched gallery to
the court. Press **0** to see the entire district, then drag with the middle
mouse button and scroll toward a landmark. Press **1** to return to the gate.

## Run

From the Polyworld root with the dependencies in `nimby.lock` and desktop OpenGL,
build the standard Nifty runner and launch the game directory.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_sanctum/game --auto-reload
```

On Windows the executable is `tmp\polyworld_nifty.exe`. All assets are included.

| Input | Action |
| --- | --- |
| 0 | See the whole district |
| 1 | Reset to the starting courtyard |
| 2 | Look down on the wet stone and steps |
| 3 | Move closer to the well |
| 4 | Nave and altar |
| 5 | Sunken crypt |
| 6 | Flooded cloister |
| 7 | High bridge to the belfry |
| 8 | Rooftop orrery |
| 9 | Bell tower |
| Arrow keys | Orbit and tilt around the current focus |
| Hold middle mouse and drag | Pan across all levels |
| Mouse wheel | Zoom at the cursor, including during a drag |
| Space | Pause or resume the weather and light while inspecting the scene |
| Escape | Exit |

## How it works

[plan.nifty](game/plan.nifty) defines a fixed graph of six rooms and seven
links. Every room has a footprint, a floor elevation and an open-air,
interior or rooftop type. The plan uses millimetres, with north along
negative Z. Each link runs east or north from the lower room. The gatehouse
uses the original offset doorway. The other links join centered doorways on
aligned walls.

[district.nifty](game/district.nifty) builds the openings, stair flights,
landings, galleries and bridges from those links. Interiors have cutaway
walls and shelter the paving from rain. The roofs have windows and buttresses
on the levels below. Each room has its own landmark. The camera follows the
floor inside the footprint and blends heights between rooms.

[main.nifty](game/main.nifty) builds the original courtyard and controls the
camera. [fittings.nifty](game/fittings.nifty) and [masonry.nifty](game/masonry.nifty)
supply shared meshes and materials for arches, stepped piers, railings,
branches and metalwork. The seed fixes foliage and rubble across runs.

[materials.nifty](game/materials.nifty) uses world coordinates for the paving
joints, puddles and ripple rings. It samples turbulent flame density along the
view ray up to the visible surface, so the basket can obscure the fire.
Reflections approximate the openings, bars and light sources analytically.

The paving uses a [visibility texture](game/shadows.png). Red holds the moon
shadow and alpha holds contact occlusion. Green and blue hold fire shadows for
the west and east sides of each room. Rooms with more than two fires blend
shadows on each side by light intensity. The lights flicker live. The shadows
assume stationary scenery and light positions. After moving a caster or a
light, regenerate the texture
with the [Nim baker](bake_shadows.nim) and restart the scene.

```sh
nim c -r --nimcache:tmp/cache_sanctum -o:tmp/bake_shadows examples/nifty_sanctum/bake_shadows.nim
```

## Check

```sh
nim c -r --nimcache:tmp/cache_test_nifty_sanctum -o:tmp/test_nifty_sanctum tests/test_nifty_sanctum.nim
./tmp/polyworld_nifty examples/nifty_sanctum/game --windowSize 1600x1000 --frames 101 --screenshot tmp/livetest/sanctum.png
```

The lighting study was inspired by [Dream Loop](https://github.com/achimala/dream-loop)
and its [Drowned Cathedral demo](https://dream-loop-demo.anshu.dev/).
The geometry, shader code and lighting texture are original to this example.
