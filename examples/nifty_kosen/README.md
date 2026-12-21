# Kōsen Strike

Fly the red and pearl Kite over an archipelago. Pick a fight with a squadron
of interceptors or practice loops and barrel rolls under the stars.

## Fly

From the Polyworld repository root, build the desktop OpenGL player with
the Nifty post-processing API and launch the game. All geometry, lettering
and effects are generated locally. No art pack is needed.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_kosen/game
```

On Windows the executable is `tmp\polyworld_nifty.exe`.

## Choose a mission

Hover over a mission to preview its sky and click to launch. You can also
browse with **↑ / ↓**, **W / S**, the D-pad or the left stick, then press
**Enter** or **A**. Press **T** to watch the autopilot fly either combat
mission. Steering returns control to you.

| Mission | Objective |
| --- | --- |
| **Sunset Run** | Clear three waves over low cloud banks, starting at sunset. Watch for head-on attacks in the later waves. Each wave restores your hull and four rockets. |
| **Cloud Break** | Intercept four fast aces in a single high-altitude battle between towering daytime clouds. |
| **Night Drift** | Fly freely among thin moonlit clouds with no enemies or time limit. |
| **Free Flight** | Practice over the islands in daylight. Start at 340 m with clear air ahead, no enemies and no time limit. |

Press **Escape** or **Start** in flight to open the menu. **Continue**
resumes the current flight. **Escape** or controller **B** takes you back
even if you were previewing another mission. Starting a new mission replaces
the current flight. After a win or loss, **Escape** or **B** opens the
mission list.

## Try Free Flight

From the title screen press **Up**, then **Enter** or controller **A**.
The jet starts level at 55% throttle. Roll partway to the right with the
left stick, release it, then pitch up gently to pull into a turn. Roll
left to bring the wings back to level. Use small rudder inputs to line
up with a target. The jet carries momentum, so its nose moves before its
flight path catches up.

The artificial horizon below the jet shows pitch and bank, with blue
for sky and red for ground. The signed number under **ALT** is climb
rate in metres per second. Watch it when pulling out of a dive.

**THR** shows the selected throttle. **BOOST** gives extra thrust while
held. When you release it, the engine returns to the selected setting and
the airspeed settles gradually. **AIR** shows relative air density.
Climbing costs speed, diving builds it, and a hard pull needs more lift.

To try a stall, reduce throttle to idle with the wings level. **LOW LIFT**
appears before **STALL**. Near sea level in level flight the stall starts
around 126 km/h. The jet sinks and the nose drops. Add power, let airspeed
build, then pull out gently. In thin air even a boosted climb can stall.
Descend into denser air to recover. Leave room for the pullout. Hitting
the water or an island ends the flight.

## Flight controls

Move the mouse to aim. The dotted line connects the gun sight to the
cyan ring at the jet's nose. Small movements near the ring let you aim
without changing course. Move farther out to turn faster. The outer
arcs turn gold at full deflection. Bring the sight back to the ring or
press **F** to hold your current heading.

Try pulling the sight straight up. Center it when the nose points
skyward to climb vertically, or keep pulling to fly a full loop.
Click the mouse wheel during the climb to roll. The first shot captures
the mouse so you can keep steering at the edge of the window. Pause
with **P** to release it.

| Control | Action |
| --- | --- |
| **Mouse** | Aim, bank and turn left or right, and pitch up or down. |
| **Middle mouse** | Barrel roll toward the stick, or right when centered. |
| **Q / E** | Barrel roll left / right. |
| **Left / Right** | Roll the aircraft left / right. |
| **A / D** | Use the rudder to yaw left / right. |
| **W / S** | Increase / decrease throttle. Release to hold that setting. |
| **Shift** / **Z** | Hold for boost / airbrake. Release to return to your throttle setting. |
| **F** | Center the mouse stick. |
| **Up / Down** | Pitch up / down with the keyboard. |
| **Space** or **left mouse** | Hold for continuous Gatling fire. Ammunition is unlimited. |
| **Enter** or **left click** after a crash, loss or win | Retry the same mission. Release and click again to fire. |
| **X** or **right mouse** | Fire a rocket. Hold to fire in succession. Each replacement takes 3.4 seconds. |
| **1 / 2 / 3** | Select sunset, daylight or night lighting. The next wave selects its own palette. |
| **G** | Cycle between 2× pixels, 3× pixels and full resolution. |
| **C** / **H** | Toggle the orbit camera / flight instruments. |
| **Escape** | Open the menu or return to your flight. Close the window to quit. |
| **P** | Pause or resume without leaving the flight view. |
| **F5** | Reload the game and return to the title screen. |

Steer towards the red arrow when the closest threat is out of view. Gold
brackets indicate rocket lock. A rocket without a lock continues straight.
The Gatling gun leads a target close to the sight. Once a round leaves
the barrel, turning has no effect on its path. The side tapes show speed
in km/h and altitude in meters.

## Fly with a controller

The desktop player uses [Paddy](https://github.com/treeform/paddy) and
selects the first connected controller. Move the stick or press **F6**
to scan and select controller steering. Look below the wave counter for
**PAD**. **NO PAD** means the scan found no controller.

| Controller | Action |
| --- | --- |
| **Left stick** | Roll left / right and pitch up / down. Push up to raise the nose. The sight follows the nose. |
| **Right stick** | Move horizontally for rudder and vertically for throttle. Up increases thrust. |
| **D-pad** | Apply full rudder left or right, or adjust throttle up or down. |
| **RT / R2** or **X** | Fire the Gatling gun. |
| **LT / L2** or **Y** | Launch rockets. |
| **LB / L1** and **RB / R1** | Barrel roll left or right. |
| **A** | Hold to boost in flight. Press again after a crash, loss or win to retry. |
| **B** | Hold for airbrake in flight. Go back in the menu. |
| **Start / Menu** | Open the menu, confirm a selection or retry a finished mission. |

Release the stick to stop commanding rotation. The rotation eases to a
stop and the aircraft keeps its pitch and bank. A banked jet continues
to turn. Hold up for a full loop with enough speed and altitude.
Moving either stick takes over from the mouse and clears the old aim.
For half a second after release, the game ignores the mouse. Then wiggle
the mouse briskly to switch back, or press **M** with the sticks centered
for an immediate switch. The indicator changes to **MOUSE**. While **PAD**
is active, mouse clicks and arrow keys are ignored in flight so desktop
controller bindings cannot double up on steering or weapons.

In [the flight code](game/flight.nifty), `import paddy` exposes the
current frame's controller inputs to Nifty. `firstGamepad()` gives the
slot to pass to `gamepadAxis`, `gamepadDown` and `gamepadPressed`.
Stick values range from −1000 to 1000 with positive Y down. A missing
controller returns neutral input, so the same code runs without a pad.

### Steam Controller on Windows

When Steam's [desktop layout](https://partner.steamgames.com/doc/features/steam_controller/legacy_mode)
only sends mouse and keyboard events, the Windows player can read both
sticks directly from a Steam Controller Puck (USB 28DE:1304). This works
with the ordinary launch command above. Move the left stick and check
for **PAD**. Press **F6** after plugging in the receiver.

For other receivers or a custom Steam Input layout, use a Steam shortcut.

1. [Add the player as a non-Steam game](https://help.steampowered.com/en/faqs/view/4B8B-9697-2338-40EC).
   Select `tmp\polyworld_nifty.exe`, set **Start In** to the repository
   root, and use `examples/nifty_kosen/game` as the launch option.
2. Enable Steam Input for that shortcut and choose a **Gamepad** layout
   with both sticks mapped to joystick axes. For the first test, leave
   gyro and trackpad mouse bindings off.
3. Launch through Steam with the controller awake. Focus the game and
   press **F6**. Check for **PAD**, then roll left and release. The sight
   should stay on the nose even if the cursor moves. **NO PAD** means the game
   received no gamepad on the scan. Check the shortcut's Steam Input
   layout and rescan after reconnecting.

## Study the rendering

Pause with **P**, then use **G** to compare the same silhouette at all
three resolutions. At 1280 × 720 the default scene is 640 × 360. The
[display shader](game/materials.nifty) reads exact texels from the
[HDR world pass](../../docs/nifty-engine-design.md#post-processing).
It uses separate filtered samples for glow, then adds the sight, target
markers and a [bitmap font](game/lettering.nifty) at display resolution.
Edits to the shader bodies appear automatically in the paused view.

- [Models](game/models.nifty) builds mirrored wings, chamfered hull sections,
  polygonal clouds, islands and beacons. The normal attribute holds the
  finish ID. Screen derivatives give each triangle its flat normal.
- [Flight](game/flight.nifty) advances the nose and wing axes in 10 ms
  steps so the controls stay continuous through vertical and inverted
  flight. A barrel roll moves the hitbox and weapons along a helix for
  0.88 seconds. Wingtip, enemy and rocket trails sample positions every
  90 ms. The simplified flight model uses air density, speed squared and
  turning load to estimate lift margin. Pitch, roll, yaw and velocity
  each respond over time.
- [Terrain](game/terrain.nifty) supplies island positions, scales and hill
  shapes to both the mesh builder and the contact checks. The checks use
  the nose, belly, wingtips and tail against the sea and an approximation
  of the islands' rock layers and beacons.
- [Main](game/main.nifty) reuses scene nodes and geometry, rolls the chase
  camera into turns, and adds short impulses for recoil and impacts.
- [Menu](game/menu.nifty) handles navigation and selection. The preview
  reuses the fighter and sky with a separate clock so you can browse
  without advancing combat.

Run the menu, flight and combat tests in both VMs, then the OpenGL material tests.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_kosen -o:tmp/test_nifty_kosen tests/test_nifty_kosen.nim
nim c -r --nimcache:tmp/cache_test_nifty_materials_gl -o:tmp/test_nifty_materials_gl tests/test_nifty_materials_gl.nim
```
