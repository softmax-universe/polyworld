# Cinderwake Sanctum

A rainy cathedral district built around a firelit courtyard. Explore the two
loops from the sunken crypt to the rooftop belfry. There is no HUD, player
character or collision. The camera can cross the water between buildings.

Press **0** for the full layout or **7** to see the sweeping stair from
the court to the orrery. Middle-drag to follow the galleries and wheel
toward a landmark to zoom in. Press **1** to return to the gate.

* The west loop runs through the crypt, flooded cloister and nave.
* The east loop climbs the long curved stair to the observatory, follows
  the gallery to the bell tower and crosses the high bridge to the nave.
* The nave opens back onto the court through the central gatehouse.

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
| 7 | Curved stair to the rooftop orrery |
| 8 | Rooftop orrery |
| 9 | Bell tower |
| Arrow keys | Orbit and tilt around the current focus |
| Hold middle mouse and drag | Pan across all levels |
| Mouse wheel | Zoom at the cursor, including during a drag |
| Space | Pause or resume the weather and light while inspecting the scene |
| Escape | Exit |

## How it works

[plan.nifty](game/plan.nifty) defines a fixed graph of six rooms and seven
links. Each room has its own origin, elevation, rotation and clockwise
outline. Place corners in local millimetres, with negative Z toward the
back of the room. The floor is a triangle fan, so every wall needs a clear
line to the local origin. Rotating a room carries its furnishings and
lights with it.

Each link names two walls by index, counting from zero. The start wall is
on the lower floor. Keep the doorway clear for a 4.2 m span. Two handle
lengths set how far the route extends along the outward normals of the
walls. The final parameter sets the number of risers per flight.

[district.nifty](game/district.nifty) samples a cubic Bezier curve between
the doorways. Each tread spans two consecutive cross sections perpendicular
to the curve. The inner edge shortens as the outer edge fans out. Both
flights meet at a level landing. The same cross sections place piers,
parapets, vaults and lamps.

The camera tracks the floor inside each outline and blends heights between
perimeters. The [district texture](game/district.png) records shelter,
elevation and the room center for rain and lighting.

[main.nifty](game/main.nifty) builds the original courtyard and controls the
camera. [fittings.nifty](game/fittings.nifty) and [masonry.nifty](game/masonry.nifty)
supply shared meshes and materials for arches, stepped piers, railings,
branches and metalwork. The seed fixes foliage and rubble across runs.

[materials.nifty](game/materials.nifty) uses world coordinates for the paving
joints, puddles and ripple rings. Exposed paving, stair treads and landings
share the same rain effect. Each tread reflects the lamps at its own height.
The shelter map keeps the nave and crypt dry, including their raised steps.
The shader samples flame density along the view ray up to the visible surface,
so the basket can obscure the fire.

The paving uses a [visibility texture](game/shadows.png). Red holds the moon
shadow and alpha holds contact occlusion. Green and blue hold fire shadows for
the west and east sides of each room. Rooms with more than two fires blend
shadows on each side by light intensity. The lights flicker live. The shadows
assume stationary scenery and light positions. After editing the plan,
geometry or lights, regenerate both textures with the [Nim baker](bake_shadows.nim)
and restart the scene.

```sh
nim c -r --nimcache:tmp/cache_sanctum -o:tmp/bake_shadows examples/nifty_sanctum/bake_shadows.nim
```

## Check

The first check runs without a window. The OpenGL check samples the paving,
entrance fan, curved stair and sheltered surfaces at two different times.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_sanctum -o:tmp/test_nifty_sanctum tests/test_nifty_sanctum.nim
nim c -r --nimcache:tmp/cache_test_nifty_sanctum_gl -o:tmp/test_nifty_sanctum_gl tests/test_nifty_sanctum_gl.nim
./tmp/polyworld_nifty examples/nifty_sanctum/game --windowSize 1600x1000 --frames 101 --screenshot tmp/livetest/sanctum.png
```

The lighting study was inspired by [Dream Loop](https://github.com/achimala/dream-loop)
and its [Drowned Cathedral demo](https://dream-loop-demo.anshu.dev/).
The geometry, shader code and lighting texture are original to this example.
