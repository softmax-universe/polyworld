# Light vs Dark simulation fairness

## How a tick works in v154

Each unit plans its action against the same starting positions. The simulation
commits movement together, shares the available gap when enemies approach each
other, and resolves crowd pressure in two passes. Each pass reads all positions
before applying any correction. Exit placement and starting workers keep the
destination rules introduced in v153.

An attack can land on the same tick that its attacker dies. Units, towers,
projectiles and ongoing spells contribute hits to a single damage total per
victim. Healing happens before that damage is applied. All health totals update
before deaths are processed, and only survivors react to hits. The hostile
player who dealt the most damage that tick gets credit for a kill. The match
seed, tick and home positions break equal contributions.

Workers already inside a mine or depot finish their visits before new workers
enter. Surviving miners who waited longest get priority. Workers arriving
together draw for the available space using the match seed, tick and positions.
Simultaneous woodcutters split the last wood evenly up to their carrying limits,
with the same draw deciding any remainder.

Equally ranked targets keep their existing lock when possible. New choices
use relative positions and the match seed. These draws are independent of
the random numbers used for attack misses and damage.

## Running the benchmarks

The Linux build runs these checks on pushes and pull requests to the main
branches and on manual builds.

Run the headless benchmarks and focused regression cases from the repository root.

```sh
nim c -r -d:headless -d:release -d:fairnessRegressions --out:tmp/lvd_fairness tools/lvd/fairness.nim
```

Omit `-d:fairnessRegressions` to run only the benchmarks. All scenarios use the
game simulation with scripted orders. They need no art checkout, network match
or bot policies. A failed assertion exits with an error.

Each pair in the output lists the physical left and right positions, in that
order. Times are simulation ticks. The controlled arenas vary the owner slot
and creation order independently, giving four arrangements. They also repeat
the original arrangement to check that identical inputs reproduce the outcome.

| Scenario | What must hold |
| --- | --- |
| Barracks | Both soldiers spawn toward their rally point and arrive together. Travel times must match across arrangements for a 20-tile advance with vertical offsets of 0, −6 and +6 tiles. |
| Battle Map | On each seed from 2026 through 2033, all starting workers harvest their assigned home mine. The first mine entry, first deposit and total gold at 30 and 60 seconds must match exactly. |
| Melee | Two soldiers in range have one HP each. Both opening swings land with the fixed combat seed. Both soldiers must die on the same tick. |
| Full-health duels | Two soldiers start within reach and attack each other. Each seed must produce identical HP and cooldowns on every tick under all four arrangements, including missed swings. A mutual kill is a draw. A 30-second timeout fails the benchmark. |
| Contact | Opposing workers start half a tile apart and cross paths. Their trajectories must be identical across arrangements. They must maintain clearance within 0.002 tiles and finish within one tick of each other. |
| Last gold load | Exactly one of two workers arriving at a mine together gets the remaining load. |
| First auto target | An idle soldier must pick one of two equally distant, equally ranked workers. |

For the last two scenarios, the same physical position must win a given seed
regardless of which player owns it or which unit was created first. Across
seeds 0 through 127, each position must receive between 35% and 65% of the
last loads, first target selections and decisive full-health duel wins.
The duel check requires at least one decisive result. This broader check
catches persistent directional preferences that a slot swap alone would
miss. It counts each seed once.

These scenarios isolate simulation rules. Full-match win rates also depend on
maps, strategies and player decisions.
