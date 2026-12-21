# Slipstream

Watch a scout bank through its own wake or take control of its twin
cannon. Press **2** for a firing demonstration. Look for the muzzle
flashes reflected in the hull, then watch the gun retract as it reloads.
This desktop OpenGL example builds both ships in Nifty and runs offline
without an art pack.

From the Polyworld root, [build the player](../nifty_examples.md) and run

```sh
./tmp/polyworld_nifty examples/nifty_slipstream/game --auto-reload
```

| Control | Effect |
| --- | --- |
| **1** | Follow the scout through a 12-second flight loop. Watch the corner jets switch sides as it brakes. |
| **2** | Track the cruiser and fire repeated six-round bursts. |
| **3** / **4** | Orbit the scout or the cruiser up close. |
| **Mouse** | Move to aim in **1** or **3**. Right-click to take over aiming in **2**. |
| **Left click** | Take control and fire once when aligned. Hold to keep firing across reloads. |
| **A** | Toggle automatic aiming and fire in **2**. |
| **E** | Reload a partially spent magazine. An empty magazine reloads automatically. |
| **C** | Toggle a neutral clay finish and hide the sky and effects. |
| **Space** | Pause the animation. Camera controls and material changes still work. |
| **Arrow keys** / **scroll** | Orbit, tilt or zoom. Press a view key to reset the camera and weapon. |
| **F5** | Restart the flight. |

The sight lines follow the barrels. In manual mode a small circle marks
the point under the mouse. The two lines turn amber while reloading.
The six segments next to the scout's range ring show rounds left, then
fill as the magazine slides home. The same lights appear on the gun in
close-up. Impacts are visual effects and leave the cruiser intact.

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
the green channel holds the cruiser. Nearby heights also darken joints
and recesses. This approximation suits the overhead camera. It treats
overhangs as solid underneath. The rotating gun casts a separate
projected shadow. Muted graphite and pearl finishes pick up colour from
the sky, the thrusters, the muzzle flashes and the impacts.

[Flight motion](game/main.nifty) samples the nozzle position and engine
power at nine points over the previous 1.24 seconds. The space shader
uses those samples to bend and fade the wake independently of the
current thrust. It projects the wake and tactical rings onto the flight
plane and draws them with the sky in one full-screen triangle. The
nozzle glow also lights the hull. Each ship has four side thrusters.
The sign of the angular acceleration selects the active diagonal pair.
One pair starts a turn and the other slows it down.

[Battery](game/battery.nifty) keeps the gun level as the ship banks and
projects the pointer onto the plane of the barrels. It alternates barrels
at 155 ms intervals and takes 1.64 seconds to reload. Each tracer keeps
its original muzzle position and direction in world space. A tapered
outline of the cruiser gives the approximate distance to impact. The
sky and hull shaders share the same tracer, flash and spark calculations.

## Editing the ships

Change the light direction or paint in `materials.nifty` while paused to
compare finishes at the same angle. After changing hull geometry, rebuild
the height texture from the two meshes and restart with **F5**. The bake
uses the same Nifty model code as the player.

```sh
nim c -r --nimcache:tmp/cache_slipstream_bake -o:tmp/slipstream_bake examples/nifty_slipstream/bake_relief.nim
```

Run the native and interpreted scene tests with

```sh
nim c -r --nimcache:tmp/cache_test_nifty_slipstream -o:tmp/test_nifty_slipstream tests/test_nifty_slipstream.nim
```
