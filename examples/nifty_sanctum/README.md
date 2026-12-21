# Cinderwake Sanctum

Choose Ember, Briar, Zephyr or Marina at the cathedral gate. Click a
name or use **1–4**, the arrow keys, the D-pad or the left stick. Click
**Enter Sanctum**, press **Enter** or use controller **A** to begin.
Each mage has her own outfit and the same movement and spell controls.

**Esc** or **Start** pauses the game and opens the roster. Pick another
mage and confirm with **Resume**, **Enter** or **A** to switch in place.
**Esc**, **Start** or **B** returns to the game with your previous mage.
Choose **Quit Game** or press **Q** or controller **X** in the menu to
open the exit confirmation.

Three Briar patrols roam
the loops between the sunken crypt and the rooftop belfry. Cast fireballs
or ice shards to light the wet stone. Aim at a guard, her health bar or the
ground nearby. A guard has 100 health. Fire deals 40 damage and frost deals
30, with a wider blast and a two-second slow. Gold shows the latest loss
on the red bar. Both spells make surviving guards recoil.

A fallen guard stops blocking movement and receiving hits immediately.
She returns to her post at full health after eight seconds, or as soon as
the spot clears if someone is standing there.

With a Paddy controller, tilt the left stick to walk and push further to
jog. Aim with the right stick or release it to target the nearest visible
patrol within 11 metres. Your mage casts forward if there is no target. Hold
the trigger or spell button to repeat.

Press **F1** to inspect the Polyworld terrain. Teal cells are walkable.
Red cells are blocked or disconnected from the courtyard. You can toggle
the grid, pause patrols and change camera follow while the panel is open.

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
./tmp/polyworld_nifty examples/nifty_sanctum/game
```

On Windows the executable is `tmp\polyworld_nifty.exe`. All assets are included.

| Input | Action |
| --- | --- |
| Left mouse | Click to move or hold to steer toward the cursor |
| Right mouse / Q | Cast fire / frost toward the cursor |
| Left stick | Move relative to the camera |
| Right stick | Aim with a direction arrow and ground reticle |
| RT or A / LT or X | Cast fire / frost |
| D-pad up / down | Zoom in / out |
| F1 | Open or close the navigation inspector |
| H or Y on the controller | Find your mage and enable camera follow |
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
| Hold middle mouse and drag | Pan freely until the next movement order |
| Mouse wheel | Zoom at the cursor, including during a drag |
| Space | Pause or resume the weather and light while inspecting the scene |
| Escape or Start | Open the roster or resume with the current mage |

## How it works

[menu.nifty](game/menu.nifty) frames the selected model with a second
camera in the courtyard. It samples the idle animation while the game
simulation waits. Switching mages replaces the active model and animation
clips on the existing terrain agent. The menu uses the same layout for
pointer hit tests and the post-processing shader. Tall windows place the
roster below a portrait.

The [lettering atlas](game/lettering.png) is included. To rebuild the
lettering and elemental seals on Windows with Palatino Linotype installed,
run the [Pixie baker](bake_menu.nim) from the repository root.

```sh
nim c -r --nimcache:tmp/cache_sanctum_letters -o:tmp/sanctum_letters examples/nifty_sanctum/bake_menu.nim
```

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

### Navigation

[actors.nifty](game/actors.nifty) projects the assembled scene onto a
256 by 192 Polyworld ground layer. Each 25 cm cell casts a ray
down against the world-space triangles of meshes tagged with
`walkableFloor()`. Use `paving` for floor meshes and `landing` for boxes.
These include the accessible roof terraces, stairs and platforms. Leave
overhead structures untagged. Mark obstacles with `solid` or `barrier` to
block their rotated footprints below head height. After editing geometry,
reload the scene to rebuild the grid.

The first setup pass builds the scenery. A second pass uses
`terrainProjectedLayer(-32,-32,64,48,4)` to cover the same 64 by 48 metres
at four samples per metre on each axis. Each pass runs under the usual
script work limit. Movement and cursor positions stay in millimetres.

The terrain joins neighboring hits within 350 mm and averages their shared
corner heights. Stairs become ramps for movement. A single layer can carry
only one floor at a given X/Z position. The engine removes isolated pockets
before baking and snapshots Pathy's walkability for the material overlay.
Camera culling leaves that topology intact.

The player and patrols use the same `navPlace`, `navMove` and
`agentPosition` calls as the RTS example. They share a 252 mm agent radius
and sample `terrainHeight` for elevation. Selecting a preset or dragging
the camera suspends tracking. The overview stays fixed during movement.

[controls.nifty](game/controls.nifty) reads the first connected Paddy
controller. Both sticks use a circular dead zone. The left stick replaces
the current click order with short steps that slide along obstacles.
[spells.nifty](game/spells.nifty) traces each shot against the same
Polyworld terrain, then checks for patrols along its path. The material
shader tracks one active spell from the casting pose through flight and
impact, including reflected highlights on wet ground.

The `vestment` character material in [materials.nifty](game/materials.nifty)
skins positions and normals with the glTF joint palette. It uses the same
moon direction, shelter map, shadow texture, flickering braziers, glass lamps
and spell light as the district. The `vitality` material faces the camera
and respects scene depth so walls hide the bars.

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

The first check exercises selection, switching and pausing with all four
mages in the native VM and the interpreter. It compares the debug mask
with the terrain and checks movement, simulated Paddy input, spell hits,
death, respawning and camera controls. The OpenGL check measures spell
lighting on all four skinned models
and the entrance steps, then samples the paving,
curved stair and sheltered surfaces at two different times.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_sanctum -o:tmp/test_nifty_sanctum tests/test_nifty_sanctum.nim
nim c -r --nimcache:tmp/cache_test_nifty_sanctum_gl -o:tmp/test_nifty_sanctum_gl tests/test_nifty_sanctum_gl.nim
./tmp/polyworld_nifty examples/nifty_sanctum/game --windowSize 1600x1000 --frames 101 --screenshot tmp/livetest/sanctum.png
```

The lighting study was inspired by [Dream Loop](https://github.com/achimala/dream-loop)
and its [Drowned Cathedral demo](https://dream-loop-demo.anshu.dev/).
The architecture, shader code and lighting texture are original to this example.

## Character assets

[Ember](game/ember.glb), [Briar](game/briar.glb), [Zephyr](game/zephyr.glb)
and [Marina](game/marina.glb) use the presets from
[Polyworld Anime](https://github.com/treeform/polyworld_anime). The exporter
keeps each fitted outfit and just the animation clips used in Sanctum.
See [credits and licenses](game/CREDITS.txt) for the outfits, VRoid base
and Quaternius animations. To regenerate the models, check out
`polyworld_anime` alongside Polyworld and run this from the Polyworld root.

```sh
nim c -r --path:../polyworld_anime/src --nimcache:tmp/cache_sanctum_anime -o:tmp/export_cast examples/nifty_sanctum/export_cast.nim
```
