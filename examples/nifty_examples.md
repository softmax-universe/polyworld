# Single-player Nifty games

Build the runner from the Polyworld repository root and launch either game directory.
Both examples generate their geometry in Nifty during setup and run offline.

```sh
nim c -o:tmp/polyworld_examples tools/polyworld_nifty.nim
./tmp/polyworld_examples examples/nifty_rts/game --require-native
./tmp/polyworld_examples examples/nifty_blocks/game --require-native
```

On Windows, the runner is `tmp\polyworld_examples.exe`. F5 starts a fresh round
or yard. Escape closes the window. Each session starts with the original layout.

## Relay Field

Command three white vehicles against three graphite defenders. Disable the relay
with the antenna on the far side of the board. The scout moves fastest, the
bulwark fights at medium range, and the lancer has the longest reach.

- Left-click a friendly vehicle or press **1**, **2**, or **3** to select it.
- Press **A** to select the squad. A white outline marks each selected unit.
- Right-click the board to attack-move. Units fire automatically within range
  and resume their order when the threat is clear.

The [RTS script](nifty_rts/game/main.nifty) advances the battle in 50 ms steps.
The battle ends when the enemy relay falls or all three friendly units are lost.

## Ash Yard

Build with a single gray cube on a 20 × 20 yard, up to six blocks high.

- **WASD** moves. Hold the right mouse button and drag, or use the arrow keys, to look.
- **Space** jumps. Placed blocks and the starting structures support the player.
- Aim at the floor or a block face. The wireframe marks the empty cell where
  one left-click will place a cube. Face placement supports stacking and overhangs.

The [building script](nifty_blocks/game/main.nifty) handles movement, voxel
occupancy, face picking, and placement. The same controls are exercised in
[the native VM tests](../tests/test_nifty_examples.nim).
