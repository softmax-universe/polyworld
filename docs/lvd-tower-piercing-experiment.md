# LvD: tower protection against archers

## Recommendation

**Yes: buff upgraded towers against unit projectile piercing damage.** Their
ordinary armor already stops most basic troop damage, but archer arrows ignore
it. A targeted resistance addresses the archer matchup without increasing the
number of catapult hits needed to destroy a tower.

For the proposed +1 arrow upgrades, **65% resistance** met the tested target.
For the current +2 arrow upgrades, **75% resistance** cleared every tested
non-catapult engagement. Both are isolated prototypes, not released balance
changes. If +1 arrows are adopted, start with the smaller 65% tower buff.

The study ran **6,528 new battles** from engine revision `88fd619`: two 576-match
pilots at 50% and 75% resistance, plus 2,304 current-arrow and 384 +1-arrow matches
for each of 65% and 75%. Full sample cells contain sixteen seeds and both side
assignments (32 battles). Pilot cells contain four seeds and two sides (eight).

## Results

The hardest observed matchup is six Guard Towers versus seventeen equally
upgraded archers, around an 8,800 gold + wood purchase cap:

| Arrow rule | Resistance | Guard wins / losses / timeouts | Sample |
|---|---:|---:|---:|
| Current +2, tech 2 | None | 0 / 32 / 0 | Full baseline |
| Current +2, tech 2 | 50% | 0 / 8 / 0 | Pilot |
| Current +2, tech 2 | 65% | 22 / 0 / 10 | Full |
| Current +2, tech 2 | 75% | 32 / 0 / 0 | Full |
| Proposed +1, tech 2 | None | 0 / 32 / 0 | Full baseline |
| Proposed +1, tech 2 | 65% | 32 / 0 / 0 | Full |
| Proposed +1, tech 2 | 75% | 32 / 0 / 0 | Full |

At 75% resistance with current arrows:

- Both tower types beat archers in **384/384** full-sample battles across both
  budgets and all three equal tech levels.
- They also beat soldiers, riders, mages and Necrolytes in **1,536/1,536**
  battles. Caster spells are excluded, as in the original cost study.
- Towers lose to catapults in **384/384** battles. Every siege CSV record is
  byte-identical to its baseline: outcome, duration, survivors and remaining HP.
- Therefore the final 75% prototype wins all **1,920 tested ordinary troop
  fights**, with no non-siege timeouts, while preserving the siege counter.

At 65% resistance with proposed +1 arrows, both tower types beat archers in
**384/384** battles. At 65% with current +2 arrows, towers never lose, but ten
large tech-2 Guard engagements time out. In that case they kill an average of
about 16.2 of the seventeen archers across all 32 trials. Holding ground can
still be economically useful, but a timeout is not recorded as a win.

The +1 follow-up tests archers only: other unit damage does not use arrow
research and is unchanged by switching that category from +2 to +1.

## What the prototype changes

For completed Guard and Cannon Towers only, reduce the piercing component of
incoming **unit projectiles** before applying the existing basic armor and
stochastic health rounding. Other buildings and the unarmed base Tower receive
no new protection. The prototype rounds the modified piercing component to the
nearest tenth, matching existing combat precision.

At 75% resistance, current archer damage against these towers changes from
4.5/6.5/8.5 to approximately **1.1/1.6/2.1** at tech 0/1/2. At 65% resistance,
proposed +1 arrows become **1.6/1.9/2.3**, versus 4.5/5.5/6.5 without protection.
The protection also affects Necrolyte/Warlock piercing projectiles. Melee,
nonprojectile spells, tower-generated projectiles, catapult basic damage and
catapult splash are outside this new reduction.

This is a durability change: tower prices, HP, weapon damage, range, fire rate,
upgrade costs and armor rules remain as in the baseline. In particular catapult
stones have no piercing component on direct hits, and their separate splash
path is unchanged.

The experimental code inside `projectileDamage` is equivalent to:

```nim
var piercing = shot.piercingTenths
if target.isBuildingId:
  let index = w.buildingIndex(target)
  if index >= 0:
    let tower = w.buildings[index]
    if tower.kind == TowerBuilding and tower.state == BuildingComplete and
        tower.towerUpgrade != NoTowerUpgrade:
      piercing = (piercing * retainedPercent + 50) div 100
# Then use existing mitigatedDamageTenths/basic armor and roundCombatDamage.
```

`retainedPercent` is 35 for 65% resistance or 25 for 75%. The ignored experimental
checkout uses a compile-time parameter for these trials. A shipped implementation
should put the value in hashed content and expose the protection in tower
information; this prototype is not a release and is not suitable for public
replays under the old content identity.

## Scope and validation

The original cost-study formation and AI are retained: armies begin across an
open field; towers are in a spaced line; archers kite melee and rush inside
catapult minimum range. Tower costs include the base shell plus weapon upgrade.
Budgets are 4,400 and 8,800 at one gold = one wood, with whole groups rounded down.
At the larger cap this is six Guard Towers (8,400), four Cannon Towers (8,200),
or seventeen archers (8,500). Tech 0/1/2 grants equal equipment levels to both
sides; shared prerequisites and research costs are extra.

These are tests of the specified armies and controller, not proof that towers
win every map, placement, mixed army, spell or focus-fire strategy. Cannon Towers
still have their two-tile minimum range. The current archer controller deliberately
penetrates catapult dead zones, but uses ordinary attack-move against towers;
a deliberate rush into the Cannon Tower dead zone remains a separate check.
The recommendation concerns armed towers; unarmed Towers cannot fight back.

Validation completed:

- `nim check` passed for the benchmark and paired-report tools.
- Dedicated real-hit probes at 65% and 75% confirmed the intended arrow/magic
  mitigation, unaffected unarmed towers and non-tower buildings, and unchanged
  direct catapult damage at all three equipment levels.
- The final 75% +1-arrow prototype passed the existing tower/catapult weapon,
  timing, determinism and replay tests.
- The paired report rejects duplicate/unmatched trials, checks samples and
  verifies all 384 final siege results exactly against baseline.

Reproduce in an isolated checkout with the prototype above:

```sh
nim c -d:headless -d:TowerPiercingDamagePercent=25 --nimcache:tmp/tower75-cache --out:tmp/tower75 tools/lvd/cost_analysis.nim
tmp/tower75 tmp/lvd-analysis/tower75-current.csv 16 --towers-only
nim r tools/lvd/tower_cost_report.nim tmp/lvd-analysis/deadzone-results.csv tmp/lvd-analysis/tower75-current.csv
```

For +1 arrows, apply the separate one-line arrow research change, rebuild using
a distinct cache/output, and pass `--towers-only --archers-only`. Compare against
`plus-one-results.csv`. Raw data, source changes and probe tests remain under
`tmp/lvd-analysis/` and the ignored `tmp/lvd-tower-balance/` checkout.

## Final 75% resistance: current +2 arrows

2304 paired battles; 16 seeds × two side assignments.
384 siege battles verified byte-identical to baseline.

Each cell shows **baseline → candidate tower win rate**; T is the number of timeouts.

### Army purchase budget 4400

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Archers | 100% → 100% | 0% → 100% | 0% → 100% | 100% → 100% | 38% → 100% | 0% → 100% |
| Riders | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Catapults | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |

### Army purchase budget 8800

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Archers | 0% (26T) → 100% | 0% → 100% | 0% → 100% | 100% → 100% | 100% → 100% | 6% → 100% |
| Riders | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Catapults | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |

## Final 75% resistance: proposed +1 arrows

384 paired battles; 16 seeds × two side assignments.
0 siege battles verified byte-identical to baseline.

Each cell shows **baseline → candidate tower win rate**; T is the number of timeouts.

### Army purchase budget 4400

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | — | — | — | — | — | — |
| Archers | 100% → 100% | 38% → 100% | 0% → 100% | 100% → 100% | 88% → 100% | 25% → 100% |
| Riders | — | — | — | — | — | — |
| Catapults | — | — | — | — | — | — |
| Mages | — | — | — | — | — | — |
| Clerics | — | — | — | — | — | — |

### Army purchase budget 8800

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | — | — | — | — | — | — |
| Archers | 0% (26T) → 100% | 0% → 100% | 0% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Riders | — | — | — | — | — | — |
| Catapults | — | — | — | — | — | — |
| Mages | — | — | — | — | — | — |
| Clerics | — | — | — | — | — | — |

## Smaller 65% resistance: current +2 arrows

2304 paired battles; 16 seeds × two side assignments.
384 siege battles verified byte-identical to baseline.

Each cell shows **baseline → candidate tower win rate**; T is the number of timeouts.

### Army purchase budget 4400

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Archers | 100% → 100% | 0% → 100% | 0% → 100% | 100% → 100% | 38% → 100% | 0% → 100% |
| Riders | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Catapults | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |

### Army purchase budget 8800

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Archers | 0% (26T) → 100% | 0% → 100% | 0% → 69% (10T) | 100% → 100% | 100% → 100% | 6% → 100% |
| Riders | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Catapults | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% | 0% → 0% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |

## Smaller 65% resistance: proposed +1 arrows

384 paired battles; 16 seeds × two side assignments.
0 siege battles verified byte-identical to baseline.

Each cell shows **baseline → candidate tower win rate**; T is the number of timeouts.

### Army purchase budget 4400

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | — | — | — | — | — | — |
| Archers | 100% → 100% | 38% → 100% | 0% → 100% | 100% → 100% | 88% → 100% | 25% → 100% |
| Riders | — | — | — | — | — | — |
| Catapults | — | — | — | — | — | — |
| Mages | — | — | — | — | — | — |
| Clerics | — | — | — | — | — | — |

### Army purchase budget 8800

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | — | — | — | — | — | — |
| Archers | 0% (26T) → 100% | 0% → 100% | 0% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Riders | — | — | — | — | — | — |
| Catapults | — | — | — | — | — | — |
| Mages | — | — | — | — | — | — |
| Clerics | — | — | — | — | — | — |
