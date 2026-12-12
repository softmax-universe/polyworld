# LvD arrow-upgrade experiment: +1 per tier

Tested **3,136 new battles** against 3,136 paired baseline battles at engine
revision `024a6201ac8bf06fa9133d9480056110a2ba0a01`: 1,568 with added archer melee
kiting and 1,568 using ordinary attack-move against melee. Each cell contains 16
seeds and both side assignments (32 battles). All 896 equal-tech-0 records match
the baseline exactly, including outcomes, durations and remaining health.

The only gameplay change in the isolated experimental checkout is replacing
`ResearchDamagePerTier` with `1` in the archer piercing bonus in
`games/light_vs_dark/passiveresearch.nim`. Archer damage becomes
**4.5 / 5.5 / 6.5**, versus **4.5 / 6.5 / 8.5** currently. Melee damage, armor,
speed, costs, research prices and timings retain their current rules. This is
an experiment; the main checkout's game balance has not changed.

## Findings

At the larger purchase budget, 17 archers cost 8,500 combined resources; their
opponents are 22 soldiers (8,800), 10 riders (8,500), 8 catapults (8,800), 9 mages
(8,100), 12 clerics (8,400), 6 Guard Towers (8,400), or 4 Cannon Towers (8,200).
Research and production infrastructure are extra. The study values one wood as
one gold and uses whole-unit groups below an 8,800 cap.

Archer win rates with added melee kiting, **current +2 → experimental +1**:

| Opponent | Tech 1 | Tech 2 |
|---|---:|---:|
| Soldiers | 38% → 47% | 38% → 38% |
| Riders | 97% → 75% | 100% → 100% |
| Catapults | 63% → 81% | 97% → 63% |
| Mages | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% |
| Guard Towers | 100% → 100% | 100% → 100% |
| Cannon Towers | 0% → 0% | 94% → 0% |

Tech 0 is unchanged. With kiting, the tech-1 rider matchup becomes 24 archer wins
and eight timeouts; **riders still never win**. At tech 2 archers still win all
32 rider matchups. Without the added kiting controller, their tech-1 rider wins
drop from 32/32 to 26/32 (four timeouts, two rider wins), while tech-2 archers
still win 32/32. Built-in ranged retreats remain active in that control.

At the smaller budget, eight archers still beat four catapults every time at
all three tech levels. Against five riders, their tech-1 kiting win rate falls
from 32/32 to 28/32 (four timeouts); at tech 2 it barely changes, from 27/32 to
26/32 (six timeouts). Again riders get no wins with added kiting.

**Interpretation:** +1 improves the tech-1 rider matchup somewhat and weakens
tech-2 archers against concentrated siege and Cannon Towers. It does **not**
solve the rider counter problem. In this arena it removes the tech-2 archer
answer to Cannon Towers before it makes riders beat tech-2 archers. Rider
pursuit and attack contact are sensible next areas to investigate; this study
does not identify a specific movement defect or prove a particular fix.

Some measured win rates rise after the nerf. Damage changes alter kill timing,
positions, target selection and the subsequent RNG sequence; using the same
seed does not keep later combat events identical. With only 32 runs per cell,
these results do not imply that less damage generally improves a matchup.
Timeouts are not wins. Pure armies, fixed formations and open terrain limit how
far to generalize the results. Casters use basic attacks without spells.

## Verification and reproduction

- `nim check` passed for the benchmark and paired comparison tool.
- An isolated stat probe verified archer piercing damage 45/55/65 tenths and
  unchanged health, cost, range, cooldown, armor rules and nonarcher damage rules
  across every unit kind at all three tiers.
- The catapult penetration regression passed in the +1 checkout for every tier
  and both owners: archers close well inside the minimum range and kill isolated
  siege with automatic dodging enabled.
- The comparison tool rejects duplicate or unmatched battles, checks group
  sample counts and verifies byte-identical equal-tech-0 results.

Create a detached checkout from the revision above, copy the current
`tools/lvd/cost_analysis.nim` into it (for `--archers-only`), and make the one-line
archer-only change described above. Build the benchmark there, then run:

```sh
arrow-plus-one tmp/lvd-analysis/plus-one-results.csv 16 --archers-only
arrow-plus-one tmp/lvd-analysis/plus-one-no-kite-results.csv 16 --archers-no-kite
```

Compare with the corrected baseline CSVs from the original study:

```sh
nim r tools/lvd/compare_archer_costs.nim tmp/lvd-analysis/deadzone-results.csv tmp/lvd-analysis/plus-one-results.csv
nim r tools/lvd/compare_archer_costs.nim tmp/lvd-analysis/no-kite-results.csv tmp/lvd-analysis/plus-one-no-kite-results.csv
```

## Paired results with added melee kiting

1568 paired battles; 448 base-tech outcomes exactly unchanged.

Each cell shows baseline +2 → candidate +1 archer win rate. T = timeout count. D = mutual elimination count.

### 4400 army budget, equal tech

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 28% (21T) → 28% (21T) | 53% (15T) → 34% (21T) | 59% (13T) → 53% (15T) |
| Riders | 50% (16T) → 50% (16T) | 100% → 88% (4T) | 84% (5T) → 81% (6T) |
| Catapults | 100% → 100% | 100% → 100% | 100% → 100% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 0% → 0% | 100% → 63% | 100% → 100% |
| CannonTowers | 0% → 0% | 63% → 13% | 100% → 75% |

### 8800 army budget, equal tech

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 47% (17T) → 47% (17T) | 38% (20T) → 47% (17T) | 38% (20T) → 38% (20T) |
| Riders | 72% (9T) → 72% (9T) | 97% (1T) → 75% (8T) | 100% → 100% |
| Catapults | 31% (4T) → 31% (4T) | 63% → 81% (1T) | 97% → 63% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 19% (26T) → 19% (26T) | 100% → 100% | 100% → 100% |
| CannonTowers | 0% → 0% | 0% → 0% | 94% → 0% |

### 8,800 army budget, cross-tech

| Opponent | Archer tech 2 vs enemy tech 0 | Archer tech 0 vs enemy tech 2 |
|---|---:|---:|
| Soldiers | 53% (15T) → 19% (26T) | 22% (22T) → 22% (22T) |
| Riders | 100% → 97% (1T) | 75% (8T) → 75% (8T) |
| Catapults | 97% → 63% | 47% (3T) → 47% (3T) |

## Paired results without added melee kiting

1568 paired battles; 448 base-tech outcomes exactly unchanged.

Each cell shows baseline +2 → candidate +1 archer win rate. T = timeout count. D = mutual elimination count.

### 4400 army budget, equal tech

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 3% (2T) → 3% (2T) | 0% (3T) → 3% (5T) | 19% (16T) → 0% (3T) |
| Riders | 22% (8T) → 22% (8T) | 84% (5T) → 69% (8T) | 100% → 91% (3T) |
| Catapults | 100% → 100% | 100% → 100% | 100% → 100% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 0% → 0% | 100% → 63% | 100% → 100% |
| CannonTowers | 0% → 0% | 63% → 13% | 100% → 75% |

### 8800 army budget, equal tech

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 0% → 0% | 0% (3T) → 0% (3T) | 0% (10T) → 0% (3T) |
| Riders | 9% (2T) → 9% (2T) | 100% → 81% (4T) | 100% → 100% |
| Catapults | 31% (4T) → 31% (4T) | 63% → 81% (1T) | 97% → 63% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 19% (26T) → 19% (26T) | 100% → 100% | 100% → 100% |
| CannonTowers | 0% → 0% | 0% → 0% | 94% → 0% |

### 8,800 army budget, cross-tech

| Opponent | Archer tech 2 vs enemy tech 0 | Archer tech 0 vs enemy tech 2 |
|---|---:|---:|
| Soldiers | 100% → 69% (9T) | 0% → 0% |
| Riders | 100% → 100% | 0% → 0% |
| Catapults | 97% → 63% | 47% (3T) → 47% (3T) |
