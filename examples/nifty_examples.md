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

Command white cubes on the grid. Destroy the large graphite HQ to win.
The map has low Perlin hills and a river with three crossings. Units take the
bridges automatically. Place farms on either bank.
You start with 65 credits. Only completed farms generate income.
When either HQ falls, the result menu names the winner. Click **Restart** to
play a fresh match.

- Hold the middle mouse button and drag to pan. Scroll up to zoom in at the
  cursor, or scroll down to zoom out.
- Left-click your HQ or press **H**. Click **Queue unit** or press **Q** to
  spend 15 credits. Each unit takes four seconds. The bar tracks the current
  unit and the six slots count paid orders. Right-click ground with the HQ
  selected to set the rally point for new units.
- Left-click one unit, or drag a box around several white cubes. **1–3** select
  the first three units and **A** selects all units. Right-click ground to move
  the selection in formation, or right-click an enemy cube or the enemy HQ to
  attack. A green ring marks a move, rally point, or farm placement. A red ring
  marks an attack target. Cubes sweep a short particle arc with each melee hit.
  Destroyed units and headquarters scatter gray fragments. Units move around farms,
  construction sites, and both headquarters.
- With one unit selected, click **Build farm** or press **F**, then left-click
  open ground. Right-click cancels placement. The builder walks to the site
  and completes the farm. Giving it a new move order before completion refunds
  the 20 credits. Each completed farm earns one credit per second.
- Click **HQ** in the unit or farm panel to return to the queue. Training
  continues while you give other orders. The army supports 24 units.

The [simulation](nifty_rts/game/field.nifty) advances in 50 ms steps.
The [map script](nifty_rts/game/landscape.nifty) builds three native terrain
layers. Polyworld bakes and draws their surfaces, and Pathy searches the same
layer topology used by the movement controller.
The [game script](nifty_rts/game/main.nifty) handles picking, commands, and the HUD.

## Ash Yard

Build with a single gray cube on a 20 × 20 yard, up to six blocks high.

- **WASD** moves. Hold the middle mouse button and drag, or use the arrow keys, to look.
- **Space** jumps. Placed blocks and the starting structures support the player.
- Aim at the floor or a block face. The wireframe marks the empty cell where
  one left-click will place a cube. Face placement supports stacking and overhangs.
- Right-click to remove the first gray cube under the crosshair. Each click
  removes one block, including blocks in the starting structures. The floor stays in place.

The [building script](nifty_blocks/game/main.nifty) handles movement, voxel
occupancy, face picking, and placement. The same controls are exercised in
[the native VM tests](../tests/test_nifty_examples.nim).
