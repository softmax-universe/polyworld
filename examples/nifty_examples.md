# Single-player Nifty games

Build the runner from the Polyworld repository root. These examples run offline
once the art packs are ready. Start with Walker, RTS and Voxel.
Walker uses the astronaut pack from the adjacent Polyworld art checkout.

Most games create a retained scene during `setupFrame`, update properties
on its existing handles and submit it with `scene.render(camera)`. Build the
runner with the Nifty revision in `nimby.lock` for properties and calls
such as `scene.root.add(camera.node)`.
Walker shows vector assignment and scaling, RTS updates groups of meshes,
Voxel attaches and detaches blocks, Tokyo moves one axis of the train group,
and Poseidon updates typed ocean settings. Heartleaf loads sprite sheets
in setup and presents a pixel canvas each frame.

Gameplay compiles to native AMD64 or ARM64 code by default. To debug a game
in the interpreter, append `--interpreted` to its launch command. Hot reload
and benchmarks use the same mode.

Interactive games reload automatically when you save changes to the game
or a mounted art pack. If you launch a ZIP, replace that ZIP to reload it.
Use `--no-auto-reload` for manual control. **R** reloads while preserving
compatible state and **F5** starts over from setup.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
nim c --nimcache:tmp/cache_pack_walker -o:tmp/pack_walker examples/nifty_walker/pack_walker.nim
./tmp/pack_walker --art-root ../polyworld_art --out-dir tmp/nifty_walker
./tmp/polyworld_nifty examples/nifty_walker/game --art-pack tmp/nifty_walker/walker_art.zip
./tmp/polyworld_nifty examples/nifty_rts/game
./tmp/polyworld_nifty examples/nifty_blocks/game
```

See the [scene API](../docs/nifty-engine-design.md) and [Walker controls](nifty_walker/README.md).
On Windows, use `tmp\polyworld_nifty.exe`. If needed, copy
`..\openal\deps\win64\soft_oal.dll` into `tmp`. F5 starts a fresh round
or yard. Escape closes the window. Each session starts with the original layout.

## Heartleaf

[Take a walk through the original 2D village](nifty_heartleaf/README.md).
Choose **Play**. **Esc** returns to the menu and **Resume** continues the visit.
Hold **V** to talk to Yura and release to send. Use **WASD** or the arrows
to walk northwest through the gate to Sasha's cottage. **Shift** runs and
**E** harvests food or opens a door. Press **G** near a gnome to share food.

With a controller, move with the **left stick** or **D-pad** and hold **RT**
to run. **A** selects, harvests or uses a door. **X** gives food. Hold **Y**
to talk and release to send. **Start** pauses or resumes and **B** goes back.

[Voice setup](nifty_heartleaf/README.md#talk-to-a-gnome) uses the player's
OpenAI key. The pixel art is included.

```sh
./tmp/polyworld_nifty examples/nifty_heartleaf/game
```

## RTS

Command white cubes on the grid. Destroy the large graphite HQ to win.
The map has low Perlin hills and a river with three crossings. Units take the
bridges automatically. Place farms on either bank.
You start with 65 credits. Only completed farms generate income.
When either HQ falls, the result menu names the winner. Click **Restart** to
play a fresh match.

- Hold the middle mouse button and drag to pan. Scroll up to zoom in at the
  cursor, or scroll down to zoom out.
- Left-click your HQ or press **H**. Click **Queue unit** or press **Q** to
  spend 15 credits. Each unit takes four seconds. The bar tracks the current
  unit and the six slots count paid orders. Right-click ground with the HQ
  selected to set the rally point for new units.
- Left-click one unit, or drag a box around several white cubes. **1–3** select
  the first three units and **A** selects all units. Right-click ground to move
  the selection in formation, or right-click an enemy cube or the enemy HQ to
  attack. A green ring marks a move, rally point, or farm placement. A red ring
  marks an attack target. Cubes sweep a short particle arc with each melee hit.
  Destroyed units and headquarters scatter gray fragments. Units move around farms,
  construction sites, and both headquarters.
- With one unit selected, click **Build farm** or press **F**, then left-click
  open ground. Right-click cancels placement. The builder walks to the site
  and completes the farm. Giving it a new move order before completion refunds
  the 20 credits. Each completed farm earns one credit per second.
- Click **HQ** in the unit or farm panel to return to the queue. Training
  continues while you give other orders. The army supports 24 units.

The [simulation](nifty_rts/game/field.nifty) advances in 50 ms steps.
The [map script](nifty_rts/game/landscape.nifty) builds three native terrain
layers. Polyworld bakes and draws their surfaces, and Pathy searches the same
layer topology used by the movement controller.
The [game script](nifty_rts/game/main.nifty) handles picking, commands, and the HUD.

## Voxel

Build with a single gray cube on a 20 × 20 yard, up to six blocks high.

- **WASD** moves. Hold the middle mouse button and drag, or use the arrow keys, to look.
- **Space** jumps. Placed blocks and the starting structures support the player.
- Aim at the floor or a block face. The wireframe marks the empty cell where
  one left-click will place a cube. Face placement supports stacking and overhangs.
- Right-click to remove the first gray cube under the crosshair. Each click
  removes one block, including blocks in the starting structures. The floor stays in place.

The [building script](nifty_blocks/game/main.nifty) handles movement, voxel
occupancy, face picking, and placement. The same controls are exercised in
[the native VM tests](../tests/test_nifty_examples.nim).

## Sunvale

[Explore a voxel island](nifty_sunvale/README.md) on foot or in flight.
Walk with **WASD**, hold **Shift** to run and drag with the right mouse
button to orbit the courier. Press **F** to fly or return to the courier.
In flight, climb with **E** and descend with **Q**. Press **1–6** for
flight viewpoints, **7** for the starting meadow and **T** for sunset.
With a controller, move with the left stick, orbit with the right stick
and hold **RT** or **A** to run. Press **Y** to toggle flight.
Jump with **Space** or controller **B**. Rook starts swimming automatically
in deep water. Press **Escape** or **Start** to pause, change the light,
switch travel modes, check the controls or quit.

```sh
./tmp/polyworld_nifty examples/nifty_sunvale/game
```

## Contour Lights

This [ShaderMaterial example](nifty_materials/README.md) uses typed uniform
assignments directly in Nifty. Press **Space** to pause and edit
[`materials.nifty`](nifty_materials/game/materials.nifty) to try a live shader change.

```sh
./tmp/polyworld_nifty examples/nifty_materials/game
```

## Enamel Knot

The [geometry and texture example](nifty_geometry/README.md) builds a curved
indexed mesh in Nifty and wraps a Pixie print around it. Press **C** to
switch textures and **Space** to pause rotation.

```sh
./tmp/polyworld_nifty examples/nifty_geometry/game
```

## Ember | First Light

Watch [Ember's 8.4-second sword routine](nifty_sword/README.md). She draws
her katana, spins, cartwheels and backflips into a finishing cut.
Press **F5** to replay. [Pack the character](nifty_sword/README.md#pack-locally)
once from the sibling Polyworld Anime checkout.

```sh
./tmp/polyworld_nifty tmp/nifty_sword/sword.zip
```

## Impact League

[Play five-a-side impact soccer](nifty_impact/README.md) with two teams
from Polyworld Anime. Move with **WASD**, pass or switch with **J**, shoot
or jab with **K**, push with **L**, pull with **I** and jump with **Space**.
Use **U** for a Comet shot or a defensive Burst. Press **V** to compare the
toon scene with the post-processed frame. [Pack the roster](nifty_impact/README.md#build-the-pack-and-test)
once before playing.

```sh
./tmp/polyworld_nifty tmp/nifty_impact/impact.zip
```

## Breakline

[Surf waves, snowboard downhill or ride dunes](nifty_breakline/README.md).
Preview Water, Snow or Sand at dawn, day, sunset or night. Choose weather
with the left stick, D-pad or arrow keys and press **A** or **Enter** to
ride. Press **Start** or **Esc** to pause and reopen the menu.

Steer with the stick or arrows, boost with **RT** or **Shift + W** and
jump with **A** or **Space**. In the air, steer to spin or flip and use
**LB / RB** or **Z / X** to roll. **Y** or **F** cycles weather and **X**
on the controller or **C** on the keyboard switches cameras. Each biome
keeps its own score, time and weather until restart. No art pack is required.

```sh
./tmp/polyworld_nifty examples/nifty_breakline/game
```

## Cinderwake Sanctum

Explore a [rainy cathedral district](nifty_sanctum/README.md) with a crypt,
flooded cloister, nave and two rooftops. A room graph generates arched
galleries and stepped bridges around the firelit courtyard. Choose Ember,
Briar, Zephyr or Marina and press **Enter** or controller **A**. Use
**Esc** or **Start** to pause and switch mages in place. Move your mage
with the left stick or left mouse button. Aim with the right stick or
cursor. Cast fire with **RT** or right-click and frost with **LT** or **Q**.
**F1** shows the terrain shared with the three Briar patrols.
**H** or controller **Y** finds your mage. Press **0** for
the entire map, **1** to reset or **2–9** for close views. Drag with the
middle mouse button to pan, scroll to zoom at the cursor and use the arrow
keys to orbit. **Space** pauses the weather and lighting.

```sh
./tmp/polyworld_nifty examples/nifty_sanctum/game
```

## Slipstream

Fly a [low-poly scout](nifty_slipstream/README.md) in a live patrol, a
practice range or a short tutorial. New Game sends two fighters and a
cruiser after you. Destroy three ships to face the Bastion. Take cover
behind asteroids or dodge its three-shot spread. Kills repair your hull. Choose
Easy, Standard or Hard on the flight deck.

Fly with the **left stick** and aim with the **right stick**. Release
the right stick to sight along your drift or over the bow at rest.
**RT / R2** fires, **X** or a **touchpad click** reloads and **Start**
opens the menu.

On the keyboard, **Up** accelerates, **Down** reverses thrust
and **Left / Right** turn the hull. Release thrust to drift. Aim with
the mouse, hold the left button to fire and scroll to zoom.
Press **E** to reload early, **Space** to pause
or **Esc** for the menu. **5** starts practice. **1–4** open the demos.
No art pack is required.

```sh
./tmp/polyworld_nifty examples/nifty_slipstream/game
```

## Kōsen Strike

[Fly a twin-engine fighter](nifty_kosen/README.md) over a chain of islands.
On a [game controller](nifty_kosen/README.md#fly-with-a-controller), use
the left stick to fly, the right stick for rudder and throttle, the
triggers to fire and the bumpers to roll.
Move the mouse to aim and steer. Left-click to fire the Gatling gun,
right-click to launch a rocket and middle-click to barrel roll. Press
**F** to center the stick. Use **A/D** for rudder, **W/S** for throttle
and **Shift** for boost. Press **T** for a hands-free mission. Pause with
**P** and press **G** to compare pixel sizes while the glow and instruments
stay at window resolution.
Keys **1–3** switch between sunset, daylight and night. Rebuild the desktop
OpenGL player for the HDR post-process pass. No art pack is needed.

```sh
./tmp/polyworld_nifty examples/nifty_kosen/game
```

## Tidefall

[Settle an alien coast](tidefall/README.md) in a real-time colony builder.
Place blueprints for causeways, farms, power and labs, then let the drones
build them. Pause with **Space** to plan and use **[** and **]** to change
between four speeds. No art pack is required.

```sh
./tmp/polyworld_nifty examples/tidefall/game
```

## Great Circle

[Launch a nuclear exchange](nifty_great_circle/README.md) across a globe in
1983. Drag to turn it, choose who strikes first and press **Enter**. Tracks
follow real ballistic arcs over the pole. Pause with **Space** and change
speed with **[** and **]**. No art pack is required.

```sh
./tmp/polyworld_nifty examples/nifty_great_circle/game
```

## Tokyo Subway and Poseidon

These examples use the same player and scene API with specialized desktop
OpenGL renderers. Prepare the [Tokyo art pack](nifty_tokyo/README.md#run)
once before launching the station. [Poseidon](nifty_poseidon/README.md)
includes both skies and requires OpenGL 4.3 compute shaders.

The [Tokyo shaders](nifty_tokyo/game/shaders.nifty) and
[Poseidon shaders](nifty_poseidon/game/shaders.nifty) compile with the
game. Save a shader to try edits live.
Keep the pass names and resource bindings intact. If you change the
[uniform interface](../docs/nifty-engine-design.md#typed-uniforms), regenerate
the native bindings and rebuild the player. Run these custom GPU
passes only from trusted games.

```sh
./tmp/polyworld_nifty examples/nifty_tokyo/game --art-pack tmp/tokyo_art
./tmp/polyworld_nifty examples/nifty_poseidon/game
```

In Tokyo, click to look around, walk with **WASD** and press **T** to change
eras. **F1** opens the [render debug panel](nifty_tokyo/README.md#f1-render-debug-panel)
with effect switches and lighting, normal and wireframe views.
Press **Escape** to release the pointer, then again to exit. In Poseidon,
hold the right mouse button to look, fly with **WASD**, and use **1** through
**5** to switch views. Press **H** to hide the water controls.
