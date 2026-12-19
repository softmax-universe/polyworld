# Polyworld Nifty Engine & 3rd-Person Walker Demo

Single-process Polyworld engine that runs sandboxed Nifty scripts from `.zip`
game packages and mounted read-only art-pack `.zip` archives at native CPU speed.

## Game interface

[main.nifty](game/main.nifty) owns both setup and the frame update. During
`setupFrame`, it builds the courtyard, loads the astronaut as a `Node`,
and resolves animation clips by name. Static text constants resolve when
the package loads. The frame loop works with the returned values.

Each frame reads Windy buttons, calls Silky widgets, updates the hero and
coin nodes, then calls `draw(root)`. For example,
`scrubber(WalkLabel, walkSpeed)` edits the script variable in place and
takes its limits from the variable's declared range. F1 hides or reopens
the controls. R reloads compatible game state and F5 resets the game.
Scene setup runs again in either case to recreate node and clip references.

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
