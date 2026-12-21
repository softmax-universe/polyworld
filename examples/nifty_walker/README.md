# Walker

Walker is a third-person walking demo written in Nifty. It runs on the
Polyworld engine and loads its animated character from a separate art pack.

## Game interface

[main.nifty](game/main.nifty) owns both setup and the frame update. During
`setupFrame`, it builds the courtyard, loads the astronaut as a `Node`,
and resolves animation clips by name. Static text constants resolve when
the package loads. The frame loop works with the returned values.

Each frame reads Windy buttons, calls Silky widgets, updates the hero and
coin nodes, then calls `scene.render(camera3d)`. For example,
`scrubber(WalkLabel, walkSpeed)` edits the script variable in place and
takes its limits from the variable's declared range. F1 hides or reopens
the controls. R reloads compatible game state and F5 resets the game.
Movement and camera edits keep the existing nodes and clips. Setup edits
and resets rebuild those handles.

## Scripted 2D graphics

The walker builds its courtyard minimap in [minimap.nifty](game/minimap.nifty).
It rasterizes the background and two markers once during setup. Each frame
places the player and remaining coins using the same positions as the 3D scene.

| Nifty import | Available operations |
| --- | --- |
| `vmath` | Construct an `IVec2` with `ivec2`, then use `add`, `sub`, `scale`, `dot`, `length`, and `dist`. Components saturate at ±2,147,483,647. Length and distance round to the nearest integer. |
| `bumpy` | Construct a `Rect` or `Circle`. Use `shape.contains(point)`, `a.overlaps(b)` for two shapes of the same type, and `circle.overlapsRect(rect)` for a mixed pair. Edge contact counts. |
| `pixie` | Create a transparent `Image` with `newImage`. Use `rgba`, `fill`, `fillRect`, `fillCircle`, `strokeLine`, `blit`, and `getPixel`. Place it on screen with `image.drawImage(position)`. |

All three modules share integer coordinates on the native Nifty backend.
`viewportSize()` reports the current frame's logical UI size. The top-left is
`(0, 0)`, and Y increases downward. The engine draws queued images over the
scene and ordinary UI in submission order, using the final pixels for that
frame. Reusing an image at another position reuses its GPU texture.

Create images in setup. Live edits keep their handles and resets recreate
them. Each game can retain up to 64 images, each up to 1024 pixels on a side,
with a combined limit of 4,194,304 pixels and 256 visible placements per frame.
Image allocation and raster operations count toward the script work budget.

## Quick start

```sh
# Build the engine and demo packer
nim c -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
nim c -o:tmp/pack_walker examples/nifty_walker/pack_walker.nim

# Pack walker_art.zip (animated Polyworld character) and walker_game.zip (Nifty scripts)
./tmp/pack_walker --art-root ../polyworld_art --out-dir tmp/nifty_walker

# Play the 3rd-person walker (Arrow keys/WASD to walk, mouse to look, Space to jump, Shift to sprint)
./tmp/polyworld_nifty tmp/nifty_walker/walker_game.zip \
  --art-pack tmp/nifty_walker/walker_art.zip

# Benchmark pure native Nifty game-logic throughput
./tmp/polyworld_nifty tmp/nifty_walker/walker_game.zip \
  --art-pack tmp/nifty_walker/walker_art.zip \
  --benchmark-ticks 10000

# Run security, sandbox, hot-reload, and native-execution tests
nim c --nimcache:tmp/cache_engine_tests -o:tmp/test_nifty_engine tests/test_nifty_engine.nim
./tmp/test_nifty_engine
```

## AI Hot Code Reloading

The player accepts a ZIP or a game directory. Save an edit to `updateCamera`
in the game directory to try a live change while keeping the current scene. The
[reload status](../../docs/nifty-engine-design.md#7-ai-hot-code-reloading-protocol)
shows how many functions were reused. For automated edits use a signal file.

```sh
# Launch against the editable game directory with PID, signal, and status files
./tmp/polyworld_nifty examples/nifty_walker/game --no-auto-reload \
  --art-pack tmp/nifty_walker/walker_art.zip \
  --pid-file tmp/nifty_walker/engine.pid \
  --reload-signal tmp/nifty_walker/reload.signal \
  --status-file tmp/nifty_walker/reload.status.json

# After editing main.nifty / math_helpers.nifty (or repacking walker_game.zip),
# signal the running engine to hot-reload:
kill -USR1 $(cat tmp/nifty_walker/engine.pid)       # preserve state
# or cross-platform:
echo reload > tmp/nifty_walker/reload.signal        # preserve state
echo reset  > tmp/nifty_walker/reload.signal        # full state reset

# Inspect structured JSON reload result (ok, error, compileMillis, preservedGlobals):
cat tmp/nifty_walker/reload.status.json
```

Keyboard shortcuts in the live window: `R` (hot-reload preserving state), `F5` (reload with full state reset).
