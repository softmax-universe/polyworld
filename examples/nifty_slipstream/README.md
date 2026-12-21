# Slipstream

Pilot a scout through an endless patrol. Slipstream runs offline in the
desktop OpenGL player and builds the ships in Nifty without an art pack.

From the Polyworld root, [build the player](../nifty_examples.md) and run

```sh
./tmp/polyworld_nifty examples/nifty_slipstream/game
```

## Flight deck

Click a row, or use the arrow keys and **Enter**. On a controller, use
the left stick or D-pad and **A**. Open the menu during flight with
**Esc** or **Start**. Choose **Resume** to continue where you left off.

The menu fits the window automatically. **Ctrl + minus** shrinks the UI,
**Ctrl + plus** grows it back, and **Ctrl + 0** restores the fitted size.
Use **Command** on macOS. These shortcuts also work during flight. The
wheel and D-pad zoom the flight camera separately.

- **New Game** starts combat in an asteroid belt. Two fighters and a cruiser
  fly in. Dashed red lines show where they plan to fire. Change course to
  dodge or take cover behind a rock. The first asteroid straight ahead takes
  two hits. Ramming it costs one hull segment. Tiny rocks and fragments are
  harmless. Lose your last segment and you can retry from the flight deck.
- **Difficulty** changes the next game. Use left and right to select
  Easy, Standard or Hard. Higher levels fire more often, send faster
  rounds and aim farther ahead of your drift.
- **Practice Range** lets you fight all three ship types with their guns disabled.
  Both training modes have clear skies and no asteroids.
- **Flight Tutorial** starts in empty space. Accelerate, release thrust
  to coast, then take one shot. Press **E**, **X** or click the controller
  touchpad to reload. Finish the three amber targets. Each takes one hit. The
  targets never fire. Fly too far past one and it reappears ahead.

## Enemy ships

| Ship | Hits to destroy | How it fights |
| --- | ---: | --- |
| Fighter | 2 | Look for the small amber ring. Fighters bank into fast passes, then pull away. Lead them as they turn. |
| Cruiser | 5 | Follows a wider orbit and fires a single aimed round. |
| Bastion | 16 | Keeps its bow toward you and fires three rounds in a spread. Watch the three dashed lines and move out of their path. |

Each fighter or cruiser kill repairs one hull segment. After three kills
the Bastion takes the next vacant patrol slot. Its armour meter turns red
at eight hits remaining, when overdrive speeds up its volleys. Destroy it
to recover up to three hull segments. The patrol then sends another
Bastion after three more kills. Only one can be active at a time.

## Controller

Slipstream uses the first controller detected by Paddy. Press **F6** to
rescan after connecting one. You can fly and shoot in opposite directions.
Try pushing the left stick right while aiming up with the right stick.

| Control | Effect |
| --- | --- |
| **Left stick** | Accelerate in the direction you point on screen. Tilt farther for more thrust. Release to coast. |
| **Right stick** | Point the crosshair. Tilt farther to move it outward. Release to aim along your drift, or over the bow at rest. |
| **RT / R2** | Tap for one round or hold to keep firing. Full stick tilt alone never fires. |
| **X** or **touchpad click** | Reload early. Touching the pad without pressing it does nothing. |
| **D-pad up / down** | Zoom in or out. |
| **Start / Menu** | Open the flight deck or resume. |

The scout turns to face the left stick while its side and reverse jets
push it along the requested heading. To brake, push against the cyan
velocity arrow. The right stick sets a direction in the flight plane.
The crosshair shows that direction and the twin lines follow the
actual barrels. The gun waits for alignment before firing.

You can also fly with the left stick and aim with the mouse. Release the
right stick and trigger, then move or click the mouse to take over.

## Keyboard and mouse

| Control | Effect |
| --- | --- |
| **Up** | Accelerate along the bow. Release to coast. |
| **Down** | Apply reverse thrust. Hold it to back up. |
| **Left / Right** | Turn the hull with the corner thrusters. |
| **Mouse** | Aim the turret independently of the hull. Lead fast targets. |
| **Left click** | Fire once when aligned. Hold to keep firing across reloads. |
| **Mouse wheel** | Zoom in or out. |
| **E** | Reload a partially spent magazine. An empty magazine reloads automatically. |
| **C** | Toggle a neutral clay finish and hide the sky and effects. |
| **Space** | Pause or resume flight and weapons. |
| **Esc** | Open the flight deck or resume. |
| **5** | Start a fresh practice range. |

Try holding **Up** for a second, releasing it and turning left. The ship
keeps drifting in the old direction. The small cyan arrow points along
your velocity and moves closer to the range ring as you slow down.
Turn the bow into the drift and use reverse thrust to brake.

The sight lines follow the barrels. In manual mode a crosshair marks
the point under the mouse. The two lines turn amber while reloading.
The six segments next to the scout's range ring show rounds left, then
fill as the magazine slides home. The same lights appear on the gun in
close-up.

## Rendering views

**1** follows the scripted flight loop. **2** demonstrates automatic fire
against a single indestructible cruiser. Right-click to take over aiming
or press **A** to toggle automatic fire in this view. **3** and **4** show
the scout and cruiser up close. In these four views the arrow keys orbit
and tilt the camera. Press **5** for practice or **Esc** for the flight deck.

## Simulation

[Patrol](game/patrol.nifty) advances in 10 ms steps. Each step applies
thrust along the commanded heading and removes 0.2% of velocity through
drag. Steering accelerates the hull into a turn and fires the opposite
diagonal pair to stop the spin. The camera follows the scout with a small
offset in the direction of travel. [Stick input](game/sticks.nifty) uses
radial dead zones and corrects the heading for the camera tilt.

Enemy ships steer towards separate moving waypoints. Each live tracer
tests the rotated hull outline every 40 cm. The first contact stops the
round. Destruction uses Polyworld's **CombatSparks**, **FireBurst**,
**HeatEmbers** and **DebrisBurst** effects. The reactor goes first,
followed by the bow and stern. The replacement enters 1.45 seconds later.
Enemy cannons lock their aim 850 ms before firing. Shots travel in world
space and can still hit after the firing ship breaks apart.

The [belt](game/belt.nifty) places twelve rocks from a repeatable seed.
It recycles distant rocks ahead of your drift and replaces broken ones
after nine seconds. Each ship steers around obstacles with room for its hull.
Both sides' rounds chip away at cover. Rocks take one to three hits and
split into six spinning fragments. Fragments fade out after a few seconds.
The scout bounces off rocks with a radius of at least 1.25 metres and
loses one hull segment on contact. Shooting rocks earns no kills.

## How it renders

[Shipyard](game/shipyard.nifty) joins six-sided cross sections into
armour panels. Each hull, the turret housing and the magazine have
separate indexed meshes. Both barrels share one mesh and recoil
independently. The vertex normal slot carries a finish ID.
The [alloy shader](game/materials.nifty) computes flat normals from
position derivatives and uses face UVs for panel seams and edge highlights.

The sun stays fixed in world space. The shader traces towards it in
ship coordinates through [relief.png](game/relief.png), which stores the
highest surface at each XZ location. The red channel holds the scout and
the green channel holds the cruiser. [Reinforcements](game/reinforcements.png)
uses the same channels for the fighter and Bastion. Nearby heights darken joints
and recesses. This approximation suits the overhead camera. It treats
overhangs as solid underneath. The rotating gun casts a separate
projected shadow. Muted graphite and pearl finishes pick up colour from
the sky, the thrusters, the muzzle flashes and the impacts.

[Stonework](game/stonework.nifty) shares one triangulated mesh across
the belt and its fragments. A vertex shader displaces each surface, and
the material adds rough facets and occasional mineral seams.

In combat the space shader marches 18 samples through a drifting dust
volume below the flight plane. A low sun lights the hulls and rocks from
the upper right. Each view ray intersects the shadows of the rocks and
ships once, then reuses those depth intervals at every sample. Spheres
approximate the rocks and rotating ellipsoids approximate the hulls.
The scattering fades in thin dust, and reactor flashes light the clouds.
The two channels of [density.png](game/density.png) hold neighbouring
noise slices. Regenerate this texture from the repository root with

```sh
nim c -r --nimcache:tmp/cache_slip_density -o:tmp/slip_density examples/nifty_slipstream/bake_density.nim
```

[Flight motion](game/main.nifty) samples the nozzle position and engine
power at nine points over roughly 1.2 seconds. The space shader
uses those samples to bend and fade the wake independently of the
current thrust. It projects the wake and tactical rings onto the flight
plane and draws them with the sky in one full-screen triangle. The
nozzle glow also lights the hull. Each ship has four side thrusters.
The sign of the angular acceleration selects the active diagonal pair.
One pair starts a turn and the other slows it down.

[Battery](game/battery.nifty) keeps the gun level as the ship banks and
projects the pointer onto the plane of the barrels. It alternates barrels
at 155 ms intervals and takes 1.64 seconds to reload. Each tracer keeps
its original muzzle position and direction in world space. The sky and
hull shaders share the same tracer, flash and spark calculations.

## Editing the ships

Change the light direction or paint in `materials.nifty` while paused to
compare finishes at the same angle. After changing hull geometry, rebuild
both height textures from the four meshes and restart with **F5**. The bake
uses the same Nifty model code as the player.

```sh
nim c -r --nimcache:tmp/cache_slipstream_bake -o:tmp/slipstream_bake examples/nifty_slipstream/bake_relief.nim
```

## Editing the menu

Edit the [wordmark](game/slipstream.svg), [selection bar](game/selection.svg)
or [labels](game/lettering.nifty) directly. Silky rasterizes the SVG paths
and Rubik glyphs at the current framebuffer scale. [Menu input](game/menu.nifty)
uses the same logical coordinates as the overlay. The sky shader draws the
instrument rings and lighting behind it. Rebuild the Nifty player when
updating from the earlier bitmap version to pick up the new Silky bindings.

## Tests

Run the native and interpreted scene tests with

```sh
nim c -r --nimcache:tmp/cache_test_nifty_slipstream -o:tmp/test_nifty_slipstream tests/test_nifty_slipstream.nim
```

The OpenGL test measures the change in cloud shadows when an asteroid
disappears or the scout turns. It also checks pixel alignment and atlas
refreshes across zoom changes, portrait windows and high-DPI framebuffers. Add
`-d:slipstreamScreenshots` to save the frames in `tmp/livetest/slipstream`.

```sh
nim c -r --nimcache:tmp/cache_slipstream_gl_test -o:tmp/test_slipstream_gl tests/test_nifty_slipstream_gl.nim
```
