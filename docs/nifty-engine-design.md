# Polyworld Nifty Engine Design

**Single-process native engine + capability-sandboxed Nifty VM.**

This document defines the architectural boundary between the **native Polyworld
engine** (written in Nim) and **untrusted game logic** (written in Nifty and
packaged as `.zip` archives or sandboxed directories).

The core principle is:

> **Give shared game code _game capabilities_, never _computer capabilities_.**

Creators and AI agents can author, remix, and live-reload games—rules,
movement, physics, camera rigs, AI, abilities, levels, and tuning UI—at native
ARM64/AMD64 CPU speed without ever gaining direct access to the OS filesystem,
network, shell, or native libraries.

---

## 1. Architecture Overview

```text
+------------------------------------------------------------------+
|  Game Package (.zip or sandboxed dir) + Mounted Art Packs (.zip) |
|    game.json       manifest (title, entry, init, artPacks)       |
|    init.nifty      startup script (loads art + declares UI)      |
|    main.nifty      per-frame game loop (compiled to ARM64/AMD64) |
|    *.nifty         virtual modules imported inside the package   |
|    art/*.glb       bundled or art-pack 3D models & characters    |
+-------------------------------+----------------------------------+
                                |
                    [ Capability Boundary ]
            Handles (int IDs), fixed-point scalars,
          bounded draw commands, strict VM resource caps
                                |
+-------------------------------v----------------------------------+
|  Native Polyworld Engine (Single Process)                        |
|    niftypack.nim    sandboxed zip/dir reader & zip-bomb limits   |
|    niftyvm.nim      Nifty compiler/VM, budgets, hot-reload       |
|    niftyengine.nim  window, input, GPU renderer, shadows, SSAO,  |
|                     Silky UI, screenshot & signal handling       |
+------------------------------------------------------------------+
```

---

## 2. Responsibility Split: Polyworld Engine vs. Nifty VM

The engine owns **hardware, OS resources, heavy rendering, and asset decoding**.
The Nifty VM owns **gameplay state, simulation rules, and what gets drawn each
frame**.

| Subsystem | Polyworld Engine (Native Nim) | Nifty VM (Sandboxed Script) |
| --- | --- | --- |
| **Window & Input** | Opens native window (`windy`), handles OS events, click-drag mouse capture, DPI scaling, vsync, and screenshots. | Reads per-frame scalar inputs (`keyUp`, `mouseDeltaXMilli`, `dtMilli`, etc.) and decides how controls behave. |
| **3D Rendering** | OpenGL / Metal / Vulkan / DX12 passes, toon/studio shading, 4096×4096 PCF sun shadow maps, screen-space ambient occlusion (SSAO), sky dome, skinning, and GPU mesh caching. | Emits per-frame declarative draw commands (`clearScene`, `setCamera`, `drawGround`, `drawBox`, `drawCharacter`, `drawModel`) using integer asset handles and fixed-point transforms. |
| **Art Assets & Packs** | Opens `.zip` game packages and mounted read-only art-pack `.zip`s, normalizes virtual paths, enforces byte limits, decodes `.glb` meshes/rigs/clips, and uploads GPU buffers. | Requests assets by virtual path during `init.nifty` (`loadCharacter`, `loadModel`) and references them by opaque integer handle (`0..255`) in `main.nifty`. |
| **UI & HUD** | Renders Silky windows, sliders, checkboxes, and labels (`silky`), captures mouse interaction so dragging UI doesn't steal camera drag. | Declares tuning windows/widgets in `init.nifty` (`uiWindow`, `uiSlider`, `uiCheckbox`, `uiLabel`) and reads/updates widget values by integer ID in `main.nifty`. |
| **Gameplay & Simulation** | Provides fast pure scalar math helpers (`sinMilli`, `cosMilli`, `atan2Milli`, `sqrtMilli`) and enforces per-frame work/memory/draw limits. | Owns all game state (players, units, velocity, collisions, platform heights, pickups, AI, animation state machine, camera rig, win conditions). |
| **Hot Reloading** | Handles POSIX signals (`SIGUSR1`/`SIGUSR2`), signal files, and JSON status output; recompiles candidate VM, preserves scalar globals, swaps atomically, and keeps previous version on failure. | Simply declares top-level `var` globals and `thread main()`; no special hot-reload boilerplate required. |
| **Storage, Audio, Net** *(planned)* | Owns scoped save slots (`windy/filesystem`), audio playback (`slappy`), and deterministic replay/network transport (`polyworld/replaystores`, `coworld`). | Calls handle-based capabilities (`playSound(id)`, `saveSlot(slot, ...)`) without seeing host paths, sockets, or URLs. |

---

## 3. Why Two-Phase Execution (`init.nifty` + `main.nifty`)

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

New engine capabilities should follow the same **handle + scalar + budgeted**
pattern so `main.nifty` stays 100% native-compiled:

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
