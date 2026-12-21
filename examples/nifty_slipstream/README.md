# Slipstream

Watch a scout fire its main engine, bank through its own wake, coast and
reignite. The manoeuvre repeats every 12 seconds. This is a rendering
example for the desktop OpenGL player. Both ships are built in Nifty and
the example runs offline without an art pack.

From the Polyworld root, [build the player](../nifty_examples.md) and run

```sh
./tmp/polyworld_nifty examples/nifty_slipstream/game --auto-reload
```

| Control | Effect |
| --- | --- |
| **1** | Follow the scout in flight. |
| **2** | Show both ships with range rings in the flight plane. |
| **3** / **4** | Orbit the scout or the cruiser up close. |
| **C** | Toggle a neutral clay finish and hide the sky and effects. |
| **Space** | Pause the animation. Camera controls and material changes still work. |
| **Arrow keys** / **scroll** | Orbit, tilt or zoom. Press the current view key to reset the camera. |
| **F5** | Restart the flight. |

## How it renders

[Shipyard](game/shipyard.nifty) joins six-sided cross sections into
armour panels and revolves the profiles of the nozzle and bridge. Each
ship uses one indexed mesh. The vertex normal slot carries a finish ID.
The [alloy shader](game/materials.nifty) computes flat normals from
position derivatives and uses face UVs for panel seams and edge highlights.

The sun stays fixed in world space. The shader traces towards it in
ship coordinates through [relief.png](game/relief.png), which stores the
highest surface at each XZ location. The red channel holds the scout and
the green channel holds the cruiser. Nearby heights also darken joints
and recesses. This approximation suits the overhead camera. It treats
overhangs as solid underneath.

[Flight motion](game/main.nifty) samples the nozzle position and engine
power at nine points over the previous 1.24 seconds. The space shader
uses those samples to bend and fade the wake independently of the
current thrust. It projects the wake and tactical rings onto the flight
plane and draws them with the sky in one full-screen triangle. The
nozzle glow also lights the hull.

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
