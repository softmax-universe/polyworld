# Polyworld Nifty Engine & 3rd-Person Walker Demo

Single-process Polyworld engine that runs sandboxed Nifty scripts from `.zip`
game packages and mounted read-only art-pack `.zip` archives at native CPU speed.

## Architecture

- **`src/polyworld/niftypack.nim`**: Sandboxed ZIP & art-pack loader with strict
  virtual path normalization (rejects traversal, host paths, backslashes) and
  `zippy` decoded-byte limits.
- **`src/polyworld/niftyvm.nim`**: Capability-based Nifty VM (`nifty/scripting`)
  with `allowImports = true` (virtual zip modules only) and `allowExterns = false`.
  - Optional `init.nifty` loads art assets from the game zip and mounted art packs.
  - Per-frame `main.nifty` uses fixed-point integer inputs/callbacks so Nifty
    compiles game logic directly to in-memory ARM64/AMD64 machine code.
- **`src/polyworld/niftyengine.nim`** & **`tools/polyworld_nifty.nim`**:
  Single-process Polyworld 3D renderer and CLI runner.

## Quick start

```sh
# Build the engine and demo packer
nim c -o:build/polyworld_nifty tools/polyworld_nifty.nim
nim c -o:build/pack_walker examples/nifty_walker/pack_walker.nim

# Pack walker_art.zip (animated Polyworld character) and walker_game.zip (Nifty scripts)
./build/pack_walker --art-root ../polyworld_art

# Play the 3rd-person walker (Arrow keys/WASD to walk, mouse to look, Space to jump, Shift to sprint)
./build/polyworld_nifty build/nifty_walker/walker_game.zip \
  --art-pack build/nifty_walker/walker_art.zip \
  --require-native

# Benchmark pure native Nifty game-logic throughput
./build/polyworld_nifty build/nifty_walker/walker_game.zip \
  --art-pack build/nifty_walker/walker_art.zip \
  --require-native --benchmark-ticks 10000

# Run security, sandbox, hot-reload, and native-execution tests
nim c -r tests/test_nifty_engine.nim
```

## AI Hot Code Reloading

The engine accepts either a `.zip` package or a sandboxed game directory and
reloads on an explicit signal once all edits are finished (preserving compatible
scalar game state, or keeping the previous version running if compilation fails):

```sh
# Launch against the editable game directory with PID, signal, and status files
./build/polyworld_nifty examples/nifty_walker/game \
  --art-pack build/nifty_walker/walker_art.zip \
  --require-native \
  --pid-file build/nifty_walker/engine.pid \
  --reload-signal build/nifty_walker/reload.signal \
  --status-file build/nifty_walker/reload.status.json

# After editing main.nifty / math_helpers.nifty (or repacking walker_game.zip),
# signal the running engine to hot-reload:
kill -USR1 $(cat build/nifty_walker/engine.pid)       # preserve state
# or cross-platform:
echo reload > build/nifty_walker/reload.signal        # preserve state
echo reset  > build/nifty_walker/reload.signal        # full state reset

# Inspect structured JSON reload result (ok, error, compileMillis, preservedGlobals):
cat build/nifty_walker/reload.status.json
```

Keyboard shortcuts in the live window: `R` (hot-reload preserving state), `F5` (reload with full state reset).
