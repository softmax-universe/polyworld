# Kōsen Strike

Fly the red and pearl Kite through three waves of interceptors over an
archipelago. The first formation is flying away from you. In the next two
waves, watch for pairs breaking off into head-on attacks. Each wave brings
a fresh hull and four rockets.

## Fly

From the Polyworld repository root, build the desktop OpenGL player with
the Nifty post-processing API and launch the game. All geometry, lettering
and effects are generated locally. No art pack is needed.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_kosen/game --auto-reload
```

On Windows the executable is `tmp\polyworld_nifty.exe`. Press **T** to watch
the autopilot fly a mission. Steering returns control to you.

| Control | Action |
| --- | --- |
| **A / D** or **Left / Right** | Bank and turn. Release to level the wings. |
| **W / S** or **Up / Down** | Climb or dive. The jet levels off near the water and at the ceiling. |
| **Shift** / **Z** | Boost / airbrake. Slow down to turn more tightly. |
| **Space** or **left mouse** | Hold for continuous Gatling fire. Ammunition is unlimited. |
| **X** or **right mouse** | Fire a rocket. Hold to fire in succession. Each replacement takes 3.4 seconds. |
| **1 / 2 / 3** | Select sunset, daylight or night lighting. The next wave selects its own palette. |
| **G** | Cycle between 2× pixels, 3× pixels and full resolution. |
| **C** / **H** | Toggle the orbit camera / flight instruments. |
| **P** / **F5** / **Escape** | Pause or resume / restart the mission / quit. |

Steer towards the red arrow when the closest threat is out of view. Gold
brackets indicate rocket lock. A rocket without a lock continues straight.
The Gatling gun leads a target close to the sight. Once a round leaves
the barrel, turning has no effect on its path. The side tapes show speed
in km/h and altitude in meters.

## Study the rendering

Pause with **P**, then use **G** to compare the same silhouette at all
three resolutions. At 1280 × 720 the default scene is 640 × 360. The
[display shader](game/materials.nifty) reads exact texels from the
[HDR world pass](../../docs/nifty-engine-design.md#post-processing).
It uses separate filtered samples for glow, then adds the sight, target
markers and a [bitmap font](game/lettering.nifty) at display resolution.
With auto-reload enabled, edits to the shader bodies appear in the paused
view.

- [Models](game/models.nifty) builds mirrored wings, chamfered hull sections,
  polygonal clouds, islands and beacons. The normal attribute holds the
  finish ID. Screen derivatives give each triangle its flat normal.
- [Flight](game/flight.nifty) runs in 10 ms steps and keeps horizontal
  positions relative to the pilot. The engine exhaust follows the airframe.
  Wingtip, enemy and rocket trails use earlier positions recorded every 90 ms.
- [Main](game/main.nifty) reuses scene nodes and geometry, rolls the chase
  camera into turns, and adds short impulses for recoil and impacts.

Run the flight and combat tests in both VMs, then the OpenGL material tests.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_kosen -o:tmp/test_nifty_kosen tests/test_nifty_kosen.nim
nim c -r --nimcache:tmp/cache_test_nifty_materials_gl -o:tmp/test_nifty_materials_gl tests/test_nifty_materials_gl.nim
```
