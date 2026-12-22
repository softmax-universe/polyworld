# Polyworld Nifty Engine Design

## 1. Scene API

Use `"api": "scene"` in game.json and import `polyworld_scene`. The game owns
its simulation, collections, controllers and UI. The closed native scene tree
contains only renderable data and transforms. The engine owns the GPU resources
and all passes. A game can map any number of simulation entities to a node.

During `setupFrame`, create a `Scene` with `newScene()`, a camera with
`newPerspectiveCamera(55, 100, 250000)`, and attach the camera's `node` and
the game's objects to `scene.root`. Each frame update the existing handles
and call `scene.render(camera)`. The camera may live under a rig or outside
the submitted tree. The previous `newNode`, `setCamera`, `draw` and `box`
interfaces remain available for older packages.

The scene module exposes properties on typed handles. A `let` handle can
update the node it refers to. The script keeps its own simulation data.

```nim
scene.root.add(camera.node)
let hero = newMesh(BoxGeometry(1000, 1000, 1000), MeshToonMaterial(248, 194, 46))
scene.root.add(hero)
hero.position = Vec3(0, 500, 1000)
hero.rotation.y = 1571
hero.scale = Vec3(760, 760, 760)
hero.visible = true
camera.position = Vec3(0, 2000, 5000)
camera.lookAt(0, 500, 1000)
scene.render(camera)
```

Nifty resolves dot calls at compile time. `scene.root.add(hero)` and
`add(scene.root, hero)` call the same routine. On a sequence, `items.add(hero)`
still appends an element.

Nifty also resolves property accessors at compile time. Assigning a whole vector
uses one host write. Updating a component reads the local vector, changes
one coordinate and writes the vector back. For a large batch such as the
RTS units, use a whole vector when all three coordinates are known.
Older `setPosition(node, x, y, z)`, `setRotation` and `setScale` calls
must migrate to `node.position = Vec3(x, y, z)` and its equivalents.

| Intent | Nifty API and behavior |
| --- | --- |
| Group objects | `newGroup()` creates an empty transform. `parent.add(child)` maintains a single parent, preserves the local pose and rejects cycles. A scene root cannot be parented. |
| Inspect or detach | Read `node.parent`, `node.childCount` and `node.childAt(index)` with a zero-based index. Check missing parents and out-of-range children with `node.isValid()`. Use `parent.remove(child)` to detach a node for reuse. |
| Place and orient | `.position` uses local millimeters. `.rotation` uses XYZ Euler angles in milliradians. `.scale` uses nonzero factors with 1000 representing 1. Baked terrain stays at world identity. Cameras expose position and rotation directly and cannot be scaled. |
| Show and hide | `.visible` reads and writes the local flag. Hiding a node hides the entire subtree while preserving each child's own flag. |
| Create box meshes | `newMesh(BoxGeometry(w, h, d), MeshToonMaterial(r, g, b))` copies the dimensions and RGB values into a mesh node. All boxes use the same native unit cube. |
| Aim and project | Vertical field of view is in degrees, clipping distances in millimeters and aspect follows the viewport. Cameras look along local −Z with +Y up. `camera.lookAt(x, y, z)` takes a world position. Call `camera.useCamera()` before same-frame picking if moving the camera before `render`. |
| Animate | `loadModel` loads an embedded GLB during setup. Resolve `hero.clip(name)` once and call `hero.sample(clip, time)` with instance time in milliseconds. Native skinning and the shadow pass receive the same world matrix. |
| Blend poses | `hero.sampleBlend(source, sourceMs, target, targetMs, weight)` samples both clips on the same node. Weight goes from 0 (source) to 1000 (target). A single `sample` clears the blend. |

Node handles are scoped to one VM. Assignment copies a handle. Live code
edits retain handles. A reset or scene rebuild recreates them during setup.
The graph permits 4,096 nodes per game,
including detached nodes. It caches local matrices and reuses its iterative
traversal stack and draw command buffer. Adding a fresh leaf bypasses the
ancestor walk. Reparenting a subtree charges work for its ancestor checks
and removal from the old child list.

The [Walker](../examples/nifty_walker/game/main.nifty) uses an animated
model, collectible meshes and a grouped arch. [RTS](../examples/nifty_rts/game/main.nifty)
updates its camera before terrain picking. [Voxel](../examples/nifty_blocks/game/main.nifty)
reserves meshes once and attaches only occupied cells.

### Pixel games

With `"api": "scene"`, a 2D game can submit a Pixie image in place of a
camera and scene. [Heartleaf](../examples/nifty_heartleaf/README.md)
does all its drawing at the native resolution of its art.

```nim
import pixie
import vmath
import bumpy

const Sheet = staticText("art/gnomes.png")
var canvas: Image
var sprites: Image

thread main() =
  if setupFrame:
    canvas = newImage(320, 180)
    sprites = loadImage(Sheet)
  else:
    canvas.fill(rgba(31, 44, 30, 255))
    canvas.blitRegion(sprites, rect(0, 0, 32, 32), ivec2(144, 74))
    canvas.presentPixels(4)
```

- `loadImage(path)` decodes a PNG from the game or a mounted pack during
  setup. It shares the limits of `newImage` (64 surfaces, 1024 pixels per
  side, 4,194,304 pixels in total).
- `blitRegion` blends a rectangle from a sheet, clipping against the destination.
  The source rectangle must lie entirely within the image. Work is charged
  by source area. Use `blit` for an entire layer and `getPixel` for masks.
- For bitmap text, import `host` and read a `staticText` constant with
  `textLength(label)` and `textByte(label, index)` (zero-based byte offsets).
- `presentPixels(zoom)` replaces the 3D pass for this frame. The player
  centers the image at an integer zoom of 1 to 32 with nearest sampling,
  clips any excess and clears uncovered areas to black. `viewportSize()`
  gives the available space. Ordinary `drawImage` overlays still use screen
  coordinates.

### Scalable Silky overlays

Scene scripts can `import silky` and call `fitHud(1040,720,520,1100,1100)`
during setup. The first two sizes are the normal and narrow design bounds.
The last argument selects the narrow layout below a width-to-height ratio
of 1100/1000. The player fits the chosen bounds to the framebuffer before
Silky starts each frame. `viewportSize()`, `hudPointerX()`, `hudPointerY()`
and draw positions then use the same logical units. The drawable already
includes display density. Applying another DPI multiplier would scale twice.
Scenes that omit `fitHud` retain their existing coordinates.

Use `loadHudSvg(path, width, height)` during setup and keep the resulting
`HudSvg` for calls to `hudImage(image, x, y)`. Use a static virtual path
and an SVG with a viewBox. Each scene can register 32 images of up to
64 KiB each, with logical dimensions from 1 to 1024 per side. The player
keeps the vector sources and Silky rebuilds them alongside its fonts when
the scale changes. `hudLabel(font, label, x, y, r, g, b)` draws a colored
text constant. See [Slipstream](../examples/nifty_slipstream/game/lettering.nifty)
for a complete setup and draw example.

### HUD shaders and curved screens

A desktop OpenGL game can draw its whole overlay into a texture and
composite it with its own shader. Tint it, blur it for a glow, add noise or
wrap it around a mesh. Call `renderHud` once during setup.

```nim
import polyworld_materials

renderHud(curvedScreen(), newPhosphorMaterial())
```

- Declare `hudColor: Uniform[Sampler2D]` in the shader. That reserved
  sampler holds every Silky and Pixie overlay at window resolution. Colors
  are premultiplied by alpha, and the shader must return them that way.
  Color with zero alpha adds light, which suits a glow.
- The first argument is a `BufferGeometry` with positions in clip space, from
  (-1,-1) at the bottom left to (1,1). Its UVs select the part of the overlay
  shown at each vertex. The vertex stage must pass both through unchanged.
  `renderFlatHud(material)` covers the window without bending it.
- **The mesh is also the pointer map.** The player finds the triangle under
  the mouse and converts its position to HUD coordinates before the script
  runs. `hudPointerX()`, `hudPointerY()` and the built-in Silky controls all
  use it. `worldToScreen` does the same, so labels stay on their targets.
- Outside the mesh the pointer reads (-1, -1). Extend the mesh past the
  overlay if a drag should continue there, and return zero from the shader
  where the UVs leave 0 to 1.
- Bend the picture with the mesh and never with the shader's sampling
  coordinates, because the pointer cannot follow those. Picking the 3D
  scene still uses the real window position.

[Great Circle](../examples/nifty_great_circle/game/main.nifty) bends a
grayscale HUD like an old tube and its `phosphor` shader turns it green.

### Specialized renderers

The renderer chooses the world pass from the visible commands submitted by
`render`. Loading a resource alone does not select a pass. A frame can use
the standard renderer, the station renderer or the ocean renderer. Combining
these in one submission raises an error because each owns the color and depth
targets. The UI is drawn after the world pass. Both specialized renderers
currently require desktop OpenGL.

- [Tokyo Subway](../examples/nifty_tokyo/game/main.nifty) imports
  `polyworld_station`. Attach the `root` of `loadStation` to the scene.
  Its `present`, `flooded` and `train` groups contain batches that share
  native instance buffers. The train keeps its lateral offset while
  `platform.train.position.z` moves the whole group along the tracks.
  `walkStation` updates the perspective camera.
- [Poseidon](../examples/nifty_poseidon/game/main.nifty) imports
  `polyworld_ocean`. Attach the `node` of `newOcean` to the scene and use
  `flyOcean` to update the camera. Assign whole settings to the write-only
  `sea.view`, `sea.wind`, `sea.foam`, `sea.surface` and `sea.lighting` properties.
  The ocean renderer runs the wave simulation
  and sky and water shaders. It needs OpenGL 4.3 compute support.

### Game shaders

For game-defined materials, import `polyworld_materials` alongside
`polyworld_scene`. The player generates typed Nifty setters from
`materials.nifty` when loading the game. The [Contour Lights example](../examples/nifty_materials/README.md)
shows how to animate, share and reload a `ShaderMaterial`. An interface
change reruns game setup without a player build.

[Enamel Knot](../examples/nifty_geometry/README.md) builds indexed and
sequential triangles with `BufferGeometry`. It snapshots Pixie drawings
as textures. Games can also load PNGs from their packs. Each
`Uniform[Sampler2D]` generates a property accepting a `Texture`. The
renderer shares buffers and images across meshes and retains them on
shader-only reloads. The desktop OpenGL path resolves attribute and
sampler names once and uses numeric slots on subsequent frames.

#### Post-processing

For a standard desktop OpenGL scene, call `scene.renderPost(camera, finish, 2)`
to render the world at half width and height. The last argument is an integer
divisor from 1 through 8. Projection and picking retain the window aspect.
The player draws `finish` at window resolution before the UI. A plain
`scene.render(camera)` on the next frame skips the pass.

Create `finish` like any other ShaderMaterial. Declare
`sceneColor: Uniform[Sampler2D]` for the RGBA16F world image and/or
`sceneDepth: Uniform[Sampler2D]` for the matching depth buffer. Either
reserved sampler identifies a post-process shader and has no script setter.
Depth uses nearest filtering. Its red channel holds OpenGL window depth from
0 to 1, which is nonlinear with perspective projection. Both textures follow
the selected world resolution, including after a resize.
The player supplies a full-screen triangle with clip-space `position` and
bottom-left-origin `uv`. Use `texture(sceneColor, st)` for linear sampling
or `texelFetch` for exact pixels. Values above 1.0 survive until this pass,
so bright sources can bleed onto nearby surfaces.

#### Specialized world passes

Tokyo and Poseidon each import a local `shaders.nifty` module from
`main.nifty`. The Nifty compiler emits GPU stages alongside the native game
program. Polyworld matches each required pass by its shader block name at
load or reload. The renderer owns texture slots, buffer bindings, draw order
and compute dispatch sizes. Draws use the linked programs directly.

Keep a pass's name and resource interface stable while editing its code.
The player links changed passes before replacing the active set. An edit to
a dedicated shader module can reuse the live scene and CPU runtime. Changing
lighting invalidates Tokyo's cached probes and shadow maps. Changing
`oceanSpectrum` regenerates the initial wave spectrum.

#### Typed uniforms

The following build step applies only to native Tokyo and Poseidon passes.
Nifty records the declared name, element type, array length and image
binding of each `Uniform[T]` before the graphics driver optimizes it.
The [generator](../tools/generate_nifty_uniforms.nim) merges declarations
shared across stages and orders each pass's fields by name. The Nim player
build turns this small [interface](../src/polyworld/backends/opengl/niftybindings.nim)
into typed setters with fixed numeric indices. For example, the wave
compute pass declares `time: Uniform[float32]` and the renderer writes it
after selecting the program.

```nim
glUseProgram(p.handle)
p.uniforms.time = o.time.float32
p.uniforms.vertical = false
```

The pass must be active for uploads. Each index maps to a device location
resolved at link time. Inactive uniforms have location -1 and skip the
upload. Sampler assignments choose the texture target from the declared
type. Explicit compute image units remain part of the validated interface.
Each reload stages the program and its new locations together. Invalid
declarations or driver errors leave the previous pass set intact.

Body changes and parameter reordering reload automatically. Adding,
removing or retyping uniforms changes the native interface. Update the
renderer assignments, regenerate the bindings and rebuild the player.
Run these commands from the Polyworld root.

```sh
nim r tools/generate_nifty_uniforms.nim
nim c -d:release --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
```

The generator accepts `--check` for a read-only comparison. Run
`tests/test_nifty_uniforms.nim` for setter type checks and build
`tests/test_nifty_station_gl.nim` with `-d:nimAllocStats` to check
allocations in the uniform write loop.

Use trusted games for these custom GPU passes. Nifty's CPU sandbox and
instruction budget do not bound work submitted to the graphics driver.

## 2. Current prototype

The prototype runs a capability-sandboxed Nifty VM in the native Polyworld
process. `niftypack.nim` reads game packages and art packs, `niftyvm.nim`
builds the script host, and `niftyengine.nim` runs the window and renderer.

## 3. Native gameplay and optional legacy setup

By default, the player and benchmark compile the gameplay entry point to
AMD64 or ARM64 machine code. If native compilation fails, the game reports
the error and stops loading. Pass `--interpreted` to run scripts in the
interpreter explicitly. Hot reload keeps the selected backend, and a failed
reload keeps the previous game running. All five scene examples run setup
in the same program as gameplay using `setupFrame`.

Nifty's in-memory native code generator (`Arm64Script` / `Amd64Script` via
`nifty/scripting`) compiles scripts directly to native CPU machine code when
they use:

- Static global storage (fixed-size `array[N, T]` and scalars; no heap-owned globals)
- Checked integer and Boolean operations
- Scalar (`int` / `bool`) host callbacks

1. **Optional legacy startup — `init.nifty` (runs on load and rebuild)**
   - Uses `AutoScript` by default to support string asset paths and UI labels.
     With `--interpreted`, it always uses `InterpretScript`.
   - Loads art assets from the game zip or mounted art packs (`loadCharacter`,
     `loadModel`) and declares Silky UI widgets (`uiWindow`, `uiSlider`,
     `uiCheckbox`, `uiLabel`).
   - Returns compact integer IDs (`0, 1, 2, ...`).
2. **Per-Frame Phase — `main.nifty` (runs every frame at 60–120+ FPS)**
   - Uses **fixed-point milli-units** (`1000 = 1.0 meter / 1.0 second / 1.0 radian`)
     and pure scalar integer/bool callbacks.
   - Compiles directly to **in-memory ARM64/AMD64 machine code** by default.
   - Measured throughput on the 3rd-person walker demo (Apple Silicon):
     - Compile time (zip → verified ARM64 code): **~13 ms**
     - Execution time: **~2.9 µs/tick** (**~347,000 ticks/sec**)
   - Bonus: integer fixed-point simulation is naturally portable and sets up
     future **deterministic lockstep replays and multiplayer**.

---

## 4. Current Host API Surface

### 4.1 Startup Capabilities (`init.nifty`)

| Callback | Signature | Purpose |
| --- | --- | --- |
| `loadCharacter` | `(packRef: string, heightMilli: int): int` | Validates and registers a skinned `.glb` character from the game zip or a mounted art pack (`packName:path/to/file.glb`), returning its integer handle. |
| `loadModel` | `(packRef: string, scaleMilli: int): int` | Validates and registers a static `.glb` prop/model, returning its integer handle. |
| `assetCount` | `(): int` | Pure query returning the number of registered assets. |
| `uiWindow` | `(title: string, x, y, w, h: int): int` | Declares a floating Silky UI window, returning its window handle. |
| `uiSlider` | `(winId: int, label: string, minVal, maxVal, initVal: int): int` | Adds an integer slider widget to a window, returning its widget handle. |
| `uiCheckbox` | `(winId: int, label: string, initChecked: int): int` | Adds a boolean checkbox widget, returning its widget handle. |
| `uiLabel` | `(winId: int, label: string): int` | Adds a dynamic readout label, returning its widget handle. |

### 4.2 Per-Frame Inputs (`main.nifty`, updated via cached `inputId`)

All per-frame inputs are read-only host data updated in O(1) before each tick:

- **Timing**: `frameIndex`, `dtMilli` (clamped `1..100`), `timeMilli`
- **Keyboard**: `keyUp`, `keyDown`, `keyLeft`, `keyRight` (arrows + WASD),
  `keyJump` (Space), `keySprint` (Shift)
- **Mouse**: `mouseDeltaXMilli`, `mouseDeltaYMilli` (DPI-normalized, active
  while dragging with mouse capture), `mouseScrollMilli`, `mouseLeft`,
  `mouseRight`

Scene games can set `"handlesEscape": true` in `game.json` to handle
`buttonPressed(KeyEscape)` in the script. By default, Escape exits the
desktop player. The window close button works in either mode. To support
a controller-accessible Quit action, scene scripts can call
`discard requestWindowClose()` from `host`. The desktop player finishes
the current frame before closing. Screenshot runs ignore this request.

#### Controllers (`import paddy`)

The desktop player scans for controllers at launch. Press **F6** to find
a controller connected later. Scripts read a consistent snapshot for the
whole frame. Input is neutral when the window loses focus.

On Windows, when Paddy returns no gamepads, the player also accepts
stick, trigger and button reports from the Steam Controller Puck
(USB 28DE:1304). The [receiver reader](../src/polyworld/niftysteampads.nim)
shares the device with Steam and uses the common input fields in the
[Triton report format](https://github.com/libsdl-org/SDL/blob/main/src/joystick/hidapi/steam/controller_structs.h).
These controllers use the same script API. The player drops a silent
receiver slot after 100 ms and resumes when state reports return.

```nim
import paddy

thread main() =
  let pad = firstGamepad()
  let steer = gamepadAxis(pad, GamepadLStickX)
  let throttle = gamepadAxis(pad, GamepadRTrigger)
  if gamepadPressed(pad, GamepadA):
    discard setHudNumber(0, steer)
    discard setHudNumber(1, throttle)
```

- `firstGamepad()` returns the first connected slot or `-1`. Slots can have
  gaps. For multiplayer, scan `0 ..< MaxGamepads` with `gamepadConnected(slot)`.
- `gamepadAxis(slot, axis)` returns stick values from −1000 to 1000.
  Right and down are positive. `GamepadLTrigger` and `GamepadRTrigger` return
  0 to 1000, including on devices that report triggers as button pressure.
- `gamepadDown(slot, button)` reports a held button. `gamepadPressed` and
  `gamepadReleased` report transitions for one frame. `gamepadPressure`
  returns 0 to 1000 when the device provides pressure.
- Missing slots and invalid controls yield zero or false. A Nim host can
  supply Paddy snapshots in `FrameInput.gamepads` to test without hardware.

[Kōsen Strike](../examples/nifty_kosen/game/flight.nifty) shows stick
dead zones, trigger handling and how to switch between mouse and pad.

#### Push-to-talk (`import voice`)

Every interactive desktop scene can use the Voice Lab Realtime client.
The host grants one `pushToTalk` request on a focused **V** or Paddy
**GamepadY** press. It records while the original button is held. Releasing
that button stops the microphone and sends one utterance. Capture starts
during connection setup so the first words are kept. A new press interrupts
playback. The script never needs to detect a release or manage devices.

```nim
import host
import voice
import windy
import paddy

const Name = staticText("Mira")
const Sound = staticText("sage")
const Character = staticText("A quiet orchard keeper who loves tart apples.")
const Brief = staticText("Play a neighbor in a cozy cooking game. Keep replies short.")
const Place = staticText("In the orchard.")
const Context = staticText("The visitor is here to pick pears.")

proc talk() =
  if buttonPressed(KeyV) or gamepadPressed(firstGamepad(), GamepadY):
    pushToTalk(VoiceAgent(Name, Sound, Character), Brief, Place, Context)
```

Use `staticText` IDs for all six fields. The name, voice, persona, brief,
place and context are limited to 64, 32, 1024, 2048, 512 and 512 bytes
respectively. On **G** or **GamepadX**, the script can call
`reactToGift(agent, brief, place, context, event, food)`. It accepts
two additional IDs (512 and 256 bytes) for a spoken reaction
without opening the mic. The host ignores calls without the matching
button press. Benchmarks and screenshot runs have no voice access.

- `voiceState()` reports `VoiceOff`, `VoiceRecording`, `VoiceConnecting`,
  `VoiceThinking`, `VoiceSpeaking` or `VoiceReady`. While recording,
  `voiceLevel()` returns a microphone level from 0 to 100.
- Pass `PlayerLine` or `AgentLine` to `voiceCaptionLength(source)` and
  `voiceCaptionByte(source, i)` to draw the latest transcription and
  response. Indices start at zero. Each line holds up to 192 printable
  ASCII bytes. Scripts have no access to credentials or raw audio.
- `VoiceTooShort` and `VoiceTooLong` mean the recording was outside the
  100 ms to 30 second range. Handle `VoiceMissingKey`, `VoiceDeviceError`
  and `VoiceFailed` without blocking gameplay.
- Switching speakers, losing focus, reloading, closing or 45 seconds
  of inactivity ends the session. Losing focus or disconnecting the
  recording controller discards unsent audio.
- Call `discard cancelVoice()` when opening a pause menu to stop playback,
  discard any unfinished recording and close the active session.

See [Heartleaf's profiles](../examples/nifty_heartleaf/game/neighbors.nifty)
and [setup instructions](../examples/nifty_heartleaf/README.md#talk-to-a-gnome).

### 4.3 Per-Frame Queries & Commands (`main.nifty`, all scalar `int64`)

| Category | Callbacks |
| --- | --- |
| **Pure Math Queries** | `sinMilli(radMilli)`, `cosMilli(radMilli)`, `atan2Milli(y, x)`, `sqrtMilli(valMilli)` |
| **Asset Queries** | `assetCount()`, `characterClipCount(assetId)` |
| **Scene & Camera** | `clearScene(r, g, b)`, `setCamera(eyeX, eyeY, eyeZ, targetX, targetY, targetZ)` |
| **3D Draw Commands** | `drawGround(halfSize, tileSize, r1, g1, b1, r2, g2, b2)`, `drawBox(x, y, z, sx, sy, sz, r, g, b)`, `drawCharacter(assetId, x, y, z, yawMilli, clipIdx, animTimeMilli)`, `drawModel(assetId, x, y, z, yawMilli, scaleMilli)` |
| **UI & Diagnostics** | `uiGetSlider(widgetId)`, `uiSetSlider(widgetId, val)`, `uiGetCheckbox(widgetId)`, `uiSetLabelValue(widgetId, val)`, `uiSetWindowVisible(winId, vis)`, `setHudNumber(slot, val)`, `logInt(tag, val)` |

---

### 4.4 Layered terrain and navigation

Scene games can import `polyworld_terrain`. The Nifty game describes its map,
places buildings, and issues movement orders. Nim owns the same quad layers,
terrain renderer, and Pathy traversal topology used by Light vs. Dark and
Gods of the Arena.

| Topic | Nim | Nifty |
| --- | --- | --- |
| Map setup | Stores tile corners and edge connections. Bakes geometry and walkability from those tiles. | In `setupFrame`, call `terrainNewLayer(originX, originZ, width, depth, kind)` for the ground and any slab or water layers. Paint tiles with `terrainRect`, set slopes with `terrainCorners`, optionally apply seeded `terrainPerlin`, then call `terrainBake()`. |
| Drawing and picking | Draws the ground, bridge undersides, and water. Tests the cursor ray against the visible surface. | Attach `terrainNode()` to a scene root at the world origin. Draw the root normally. Use `terrainHeight(x, z, layer)` when placing scene nodes. |
| Queries and route searches | Checks layer connections, water, unit clearance, and registered building footprints. Searches and smooths routes with the requested radius. | Use `terrainFootprint(x, z, halfSize, layer)` for buildable terrain. Use `terrainLine(x1, z1, layer1, x2, z2, layer2, radius)` for a swept segment. With the same arguments, `terrainRoute` returns a waypoint count. Read `routePoint(i)` before the next search. Zero means no route. |
| Moving units | Caches each unit's route, replans when blockers change, and avoids other registered units. | Once per simulation tick, call `navBeginTick()`, publish agents with `navPlace(slot, x, z, layer, radius, moving)`, then call `navMove(slot, goalX, goalZ, goalLayer, stride)` in stable order. Read `agentPosition(slot)` for x, z, and layer. A nonzero move result means the agent reached its destination or its available approach. |
| Changing obstacles | Tracks square blockers per layer and invalidates cached routes. | Register or resize one with `navBlock(slot, x, z, layer, halfSize)`. Zero half-size removes a blocker, and zero radius removes an agent. `navReset()` clears both for a new match. |

Layer origins are world tile coordinates. Rectangle and corner edits are local
to their layer. One tile is 1,000 mm. Tile heights and slab thickness use 125 mm
steps. Movement, clearance, sampled surface heights, and Perlin amplitude and
spacing use millimeters. Use `AutoLayer` for the highest walkable floor at a
point, or retain an explicit layer to move under a bridge. For height queries,
`AutoLayer` samples the highest solid surface and `VisibleSurface` includes water.

Each VM supports up to eight layers totaling 16,384 cells, 128 agent slots,
and 64 blocker slots. The movement controller starts up to three new path
searches per tick and continues pending moves on subsequent ticks. Terrain
geometry is immutable after baking. Reloading the game script rebuilds it.

See the [RTS map](../examples/nifty_rts/game/landscape.nifty) and
[fixed-step simulation](../examples/nifty_rts/game/field.nifty) for a playable example.

### 4.5 Particles and order markers

Scene games import `polyworld_particles` and emit effects when a game event
occurs. The native renderer ages, depth-tests, draws, and retires them between
script calls. Coordinates are world-space millimeters.

| Script call | Use |
| --- | --- |
| `emitParticleBurst(kind, x, y, z)` | Play a one-shot preset at a point. |
| `emitParticleSpan(kind, x, y, z, toX, toY, toZ)` | Supply an origin and endpoint. For `MeleeSweep` the endpoint sets the forward direction and reach. For `DebrisBurst` the span length scales the fragments. |
| `emitParticleFlight(kind, x, y, z, toX, toY, toZ, durationMs)` | Play a travelling preset such as `MagicBolt` for the specified flight time. |
| `emitClickMark(style, x, y, z)` | Play Light vs. Dark’s expanding green `MoveMark` or red `AttackMark` at the accepted destination. |
| `clearEffects()` | Clear active particles and marks when starting another round. |

The module exports named constants for Polyworld's one-shot particle presets.
Each frame accepts up to 128 requests. The renderer retains up to 192 particle
effects and 12 marks of each color. Live edits keep effects. A rebuild clears them.

## 5. Package & Art-Pack Sandboxing (`niftypack.nim`)

A game is distributed as a `.zip` archive (or loaded from a local directory
during development):

```text
walker_game.zip
├── game.json           # title, entry ("main.nifty"), init ("init.nifty"), artPacks
├── init.nifty          # loads art & registers UI widgets
├── main.nifty          # native-compiled per-frame game loop
├── math_helpers.nifty  # virtual module imported via `import math_helpers`
└── art/                # optional game-local .glb / texture assets

walker_art.zip          # mounted read-only via `--art-pack`
└── characters/
    └── adventurer.glb  # Polyworld chargen character + animation clips
```

**Enforcement rules:**
- Every path passes `normalizeVirtualPath`: rejects empty paths, leading `/`,
  `..` traversal, `\` separators, drive letters (`:`), control characters, and
  paths longer than 256 bytes.
- Every zip entry extraction enforces `zippy`'s decoded-byte cap (`MaxScriptBytes
  = 512 KiB`, `MaxManifestBytes = 256 KiB`, `MaxAssetBytes = 32 MiB`,
  `MaxPackFiles = 4096`) to block zip bombs.
- Virtual `import` resolution in Nifty only sees `.nifty` files inside the game
  package; OS filesystem, standard-library I/O, and URL module downloads are
  disabled.

---

## 6. Security & Resource Budgets

### Compile-Time Verification (Nifty Checker)
- `allowExterns = false`: any `extern` block is rejected at compile time.
- `allowImports = true` with virtual-only modules: `import std/os` or any host
  module fails at compile time.
- Integer range proofs, array bounds proofs, and bounded loop checks eliminate
  undefined behavior, out-of-bounds memory access, and unbounded loops before
  machine code is emitted.

### Runtime Resource Caps (`niftyvm.nim`)
- **VM work budget**: `5,000,000` work units/frame (`ExecutionLimitError` on
  exhaustion); every host callback also bills explicit `workUnits`.
- **VM memory budget**: `32 MiB` logical memory, `64` max call depth.
- **Engine caps**: `MaxLoadedAssets = 256`, `MaxDrawCommandsPerFrame = 4096`,
  `MaxUiWindows = 16`, `MaxUiWidgets = 128`.

### Scope & Honest Limitations
- This is an **in-process capability sandbox**, not OS-level process isolation.
- Host callbacks (including `.glb` decoding and GPU rendering) are trusted Nim
  code; they must validate all script-supplied handles, bounds, and byte limits.
- Budgets do not preempt an already-running native host callback, so callbacks
  must remain bounded in cost.

---

## 7. AI Hot Code Reloading Protocol

During interactive play the engine checks the game and mounted art packs
for changes every 200 ms. Save a file in a source directory or replace a ZIP
to reload while keeping compatible state. **R** forces a reload and **F5**
resets the game. Screenshot and benchmark runs skip file watching.

Use `--no-auto-reload` to apply a batch of edits with one manual reload.
The explicit `--auto-reload` flag still works. Both modes use the same
gameplay backend, which defaults to native code.

Each game owns a Nifty `HotProgram` backed by the pack's validated virtual
scripts. Nifty checks changed definitions and their dependents and reuses
cached AMD64 or ARM64 code for unchanged functions. On compatible edits,
`syncRuntime` keeps the runtime, globals (including arrays), scene, textures
and effects. A comment-only edit recompiles zero definitions.

Edits to the setup branch, its helpers, static text, persistent layouts,
assets or the module structure can require a separate runtime. The engine
runs setup there and switches only after success. Automatic reloads and **R**
preserve compatible scalar values. **F5** always runs setup from scratch.
Repacking a ZIP with embedded art counts as an asset change. Compilation
or setup errors leave the previous game running.

1. For manual control, launch with `--no-auto-reload`, `--pid-file`,
   `--reload-signal` and `--status-file`. Keep these files outside the game
   and art directories.
2. Edit the game directory or replace the game ZIP.
3. Write `reload`, `reset` or `status` to the signal file. On POSIX, SIGUSR1
   reloads and SIGUSR2 resets.
4. Read the status file. An example response follows.
   ```json
   {
     "ok": true,
     "pid": 12345,
     "game": "Walker",
     "backend": "ARM64 (native)",
     "compileMillis": 13.4,
     "reloadCount": 2,
     "preservedGlobals": 11,
     "reusedRuntime": true,
     "fullRecompile": false,
     "changedFiles": 1,
     "recompiledDefs": 1,
     "nativeCacheHits": 204,
     "nativeCacheMisses": 1,
     "error": "",
     "timestampUnix": 1797649200
   }
   ```
   `fullRecompile` describes compiler invalidation. `reusedRuntime` describes
   whether the running game kept its state in place. A reset can reuse all
   compiled code while replacing the runtime. If `ok` is false, fix the
   diagnostic in `error` and trigger another reload.

---

## 8. Roadmap: Expanding the Engine API

The following are potential capabilities beyond the walker. The signatures
below use the prototype's scalar calling convention. New public APIs should
follow the library and scene ownership rules in section 1.

1. **Audio (`slappy`)**: `loadSound(packRef): int` in `init.nifty`;
   `playSound(soundId, volumeMilli, pitchMilli)` in `main.nifty`.
2. **Rich Primitives & Effects**: `drawCylinder`, `drawSphere`, `drawLine`,
   `drawParticleBurst(effectId, x, y, z)`, dynamic sun/sky controls
   (`setSun(azimuthMilli, elevationMilli)`).
3. **Terrain & Spatial Queries**: heightmap/tilemap loading from art packs
   (`loadTerrain(packRef): int`), `terrainHeightMilli(x, z)`, and bounded
   raycast / sphere-overlap queries against static level geometry.
4. **Scoped Persistence (`windy/filesystem`)**: per-game namespaced key/slot
   save storage with strict size limits—never arbitrary filesystem paths.
5. **Deterministic Replays & Multiplayer (`polyworld/replaystores`, `coworld`)**:
   record `FrameInput` streams per tick and replay/verify fixed-point Nifty
   games across machines.
