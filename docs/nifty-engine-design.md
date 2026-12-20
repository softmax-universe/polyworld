# Polyworld Nifty Engine Design

The proposed game API gives a Nifty author the same way to work with a window,
a Silky layout, and a scene node that a Nim author gets. The walker owns its
variables and scene. Nim implements the library operations those values use.
For example, `walkSpeed` can be a local or field in any Nifty game. The only
thing a native scrubber needs to know about it is its current numeric value
and range.

## 1. Proposed boundary

| Topic | Compiled Nim side | Nifty game side |
| --- | --- | --- |
| Window and input | Implement Windy's window, event polling, button state, pointer capture, and presentation on the selected platform. | Use the game window's Windy interface. Read `window.buttonDown[KeyW]` or `window.buttonPressed[KeySpace]`. Decide what each input does and when to capture the mouse. |
| Loading a model | Resolve the path inside the mounted game or art pack. Decode the glTF hierarchy, meshes, skins, and clips. Return the root as a typed `Node`. Cache shared mesh and texture data. | Keep the return value in an ordinary script variable. Attach it wherever it belongs, inspect its children, set its transform, or remove it from the world. |
| Scene graph | Provide the same node operations to Nim and Nifty. Implement parent/child links, local-to-world transforms, visibility, and resource lifetime. | Create a root and empty grouping nodes. Mix imported subtrees with game-created nodes, reparent them, and keep references to the ones the game changes. |
| Movement and camera | Supply vector, quaternion, transform, and camera operations. | Own movement speed, input bindings, collision rules, and camera behavior. Move the character node and camera using those rules. |
| Animation and skinning | Sample a clip, propagate joint transforms, and skin the mesh when drawing. Share the mesh and clip data across instances. | Select the clip on a character instance and control its playback time or rate. Two walkers using the same mesh can have different poses. |
| UI and layout | Expose Silky's immediate-mode primitives and layout scopes. Silky measures, hit-tests, tracks focus and active drags, and renders the UI. | Call widgets each frame where they belong in the layout. Pass a script variable to a scrubber or checkbox and use the edited value in that same frame. Choose which panels exist with ordinary control flow. |
| Drawing | Traverse the submitted root, use its world transforms and active camera, perform the render passes, and composite the UI above the scene. | Finish updating the tree and call `draw(root)` once. The root describes what is on screen, including objects loaded on earlier frames. |
| Hot reload | Stage the candidate game and its resources. Swap at a frame boundary after successful initialization. Release the outgoing game's resources once rendering has finished with them. | Restore compatible gameplay values such as speed and position. Recreate the scene references by running setup against the new game instance. |

### Model ownership and the glTF starting point

An ordinary assignment keeps a reference to the same live node. Mutating
`hero.pos` changes the node the renderer will visit through `root`. Detaching
the node removes it from that hierarchy. A script holding a reference can
attach it again later. Creating a second instance gives it independent nodes,
transforms, and animation state while reusing immutable asset data. Native
storage is an implementation detail of the typed reference.

The Nim glTF library already has child nodes, local transforms, a mesh, a
skin, and animation data on `Node`. Polyworld can build its runtime scene API
on those types. Loading preserves the imported subtree and joint references.
A game can also construct a tree entirely in code. Adding a child gives it
one parent, and reparenting checks that the result is acyclic. Both languages
should expose those same semantics.

### One frame of the walker

This is proposed API usage in Nifty-like pseudocode. The top-level declarations
run once. The host calls `frame` once per display frame with the game window
and elapsed time. In this example the script polls Windy once, Silky gathers
the overlay during the frame, and the host presents after the final draw.

```nim
let root = newNode()
let hero = loadModel("walker_art:characters/adventurer.glb")
root.add(hero)

var walkSpeed = 2500  # millimeters per second
var controlsOpen = true

proc frame(window: Window, dtSeconds: float) =
  pollEvents()
  subWindow("Walker controls", controlsOpen):
    scrubber(walkSpeed, 500, 6000, "Walk speed (mm/s)")

  if window.buttonDown[KeyW]:
    hero.pos.z += walkSpeed.float * 0.001 * dtSeconds

  draw(root)
```

A Nim `var` widget parameter corresponds to reading the Nifty value and
writing the result back before the call returns. The bridge can do that by
copying a scalar in and out. Silky keeps transient interaction state, such as
which control is being dragged. The game keeps `walkSpeed`, including when
the panel is closed. Pointer handling in the game can consult Silky's
consumed-input state before starting a camera drag.

The shorthand scrubber above omits the explicit widget key in the current
Nim API. For a static control, the binding can supply a key from the call site
and reuse the label literal. Repeated controls at one call site can scope the
key with the corresponding game object's identity so reordering a list keeps
a drag attached to its item. Labels remain display text. Model paths and any
clip-name lookup belong at load time. Moving a node, sampling a resolved clip,
and drawing the root require neither a name lookup nor a new string for
`hero` or `walkSpeed`.

### Walker implementation

The [walker script](../examples/nifty_walker/game/main.nifty) uses the scene
API. Setup and frame updates share a runtime. Setup loads the astronaut,
resolves named clips, and parents the courtyard and coins. Each frame reads
Windy buttons, calls Silky scrubbers with mutable Nifty variables, updates
node transforms and visibility, and calls `draw(root)`. Positions use
millimeters and yaw uses milliradians. Imported mesh and joint hierarchies
render together inside a model node. Script-level parenting currently applies
to the runtime nodes the game creates.

New scene packages select `"api": "scene"` in the manifest. Existing packages
can continue using the two-script and draw-command interface described below.

## 2. Current prototype

The prototype runs a capability-sandboxed Nifty VM in the native Polyworld
process. `niftypack.nim` reads game packages and art packs, `niftyvm.nim`
builds the script host, and `niftyengine.nim` runs the window and renderer.

## 3. Current two-phase execution (`init.nifty` + `main.nifty`)

Nifty's in-memory native code generator (`Arm64Script` / `Amd64Script` via
`nifty/scripting`) compiles scripts directly to native CPU machine code when
they use:

- Static global storage (fixed-size `array[N, T]` and scalars; no heap-owned globals)
- Checked integer and Boolean operations
- Scalar (`int` / `bool`) host callbacks

To combine **ergonomic string-based asset/UI setup** with **native machine-code
per-frame speed**, the engine splits execution into two phases:

1. **Startup Phase — `init.nifty` (runs once on load / reload)**
   - Runs under `AutoScript` (typically `InterpretScript` because it passes string
     asset paths and UI labels).
   - Loads art assets from the game zip or mounted art packs (`loadCharacter`,
     `loadModel`) and declares Silky UI widgets (`uiWindow`, `uiSlider`,
     `uiCheckbox`, `uiLabel`).
   - Returns compact integer IDs (`0, 1, 2, ...`).
2. **Per-Frame Phase — `main.nifty` (runs every frame at 60–120+ FPS)**
   - Uses **fixed-point milli-units** (`1000 = 1.0 meter / 1.0 second / 1.0 radian`)
     and pure scalar integer/bool callbacks.
   - Compiles directly to **in-memory ARM64/AMD64 machine code** (enforced with
     `--require-native`).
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

See the [Relay Field map](../examples/nifty_rts/game/landscape.nifty) and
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
effects and 12 marks of each color. A successful script reload clears live effects.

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

To let an AI agent edit multiple files cleanly without triggering broken
mid-edit reloads, hot reloading is **signal-driven**:

1. Engine launches with `--pid-file`, `--reload-signal`, and `--status-file`.
2. AI edits one or more `.nifty` files (or repacks the game `.zip`).
3. AI signals the engine:
   - `kill -USR1 <pid>` (or `echo reload > <signal-file>`) → hot-reload
     **preserving compatible scalar globals** (`playerX/Y/Z`, camera, score).
   - `kill -USR2 <pid>` (or `echo reset > <signal-file>`) → full state reset.
4. Engine compiles a fresh candidate VM, rebinds host callbacks, swaps
   atomically on success (reloading GPU assets only if assets/art-packs changed),
   or **keeps the previous version running** on error.
5. Engine atomically writes structured JSON to `--status-file`:
   ```json
   {
     "ok": true,
     "pid": 12345,
     "game": "Polyworld Nifty Walker",
     "backend": "ARM64 (native)",
     "compileMillis": 13.4,
     "reloadCount": 2,
     "preservedGlobals": 11,
     "error": "",
     "timestampUnix": 1797649200
   }
   ```
   If `"ok"` is `false`, `"error"` contains the exact Nifty compiler diagnostic
   so the AI can repair the proof or syntax error and re-signal immediately.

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
