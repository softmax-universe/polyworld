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

# Run security, sandbox, and native-execution tests
nim c -r tests/test_nifty_engine.nim
```
