# LvD: 3.5 base arrows, +1 first upgrade, +2 second upgrade

## Recommendation

**This curve makes the upgrades, especially the second, more meaningful while
keeping the previous proposal's late-game damage ceiling.** The tested stages
are:

| Arrow level | Damage per successful hit | Increment | Relative gain | Research price |
|---|---:|---:|---:|---:|
| 0 | 3.5 piercing | — | — | — |
| 1 | 4.5 piercing | +1 | +28.6% | 750 gold |
| 2 | 6.5 piercing | +2 | +44.4% | Another 1,500 gold |

The prior +1/+1 proposal was 4.5/5.5/6.5. Thus this change reduces only the base
and first-upgrade damage; maximum upgraded damage stays 6.5. It is an isolated
prototype, not a released game balance change. The main checkout's game data
remain 4.5/6.5/8.5.

## Do the upgrades justify their price?

A separate arrow-only research study compares an upgraded archer army against
spending its research gold on extra archers. No armor, melee or cavalry research
is granted in these duels. Both sides already have production and any previous
arrow tier; only the stated new research is charged.

The second upgrade costs 1,500 gold, exactly three 500-resource archer prices.
These are results for **n level-2 archers versus n+3 level-1 archers**:

| Base army size n | Prior 4.5/5.5/6.5 curve | Proposed 3.5/4.5/6.5 curve |
|---|---:|---:|
| 8 | 0 wins / 32 | 0 / 32 |
| 16 | 0 / 32 | **24 / 32** |
| 32 | 12 / 32 | **32 / 32** |

At n=16, buying the first upgrade also beats buying two extra unupgraded archers
in **25/32** fights, versus **11/32** under +1/+1. The two-archer alternative
costs 1,000, which is 250 more than the 750-gold first research; the companion
one-extra-archer comparison underspends by 250. With only eight archers, the
first upgrade beats one extra archer in 23/32 but loses to two extras every time.

Buying both arrow upgrades costs 2,250. Sixteen fully upgraded archers beat
both twenty and twenty-one base archers in all 32 trials each under the new
curve. Under +1/+1 those results are only 3/32 and 1/32. Again, four/five extras
bracket the true 4.5-archer research cost; they are not both exact-cost duels.

The progression therefore rewards investing in an established army, while
adding units can remain better for a small force. These are fixed-formation
combat results; research build time, food, production queues and waiting for
research to finish are excluded.

## Ordinary unit matchups

There are 1,568 paired matchup trials per curve, with sixteen seeds and both
side assignments. All **448 equal-tier-2 records are byte-identical** between
the prior +1/+1 and new curve: outcome, duration, survivors and remaining HP.
That directly verifies that the late-game matchup ceiling is preserved.

At the larger cap, seventeen archers against eight catapults have win rates
**0%, 31%, 63%** across tech 0/1/2 under the new curve. The prior +1/+1 results
in the same protected arena are **31%, 81%, 63%**. Archers retain the dodge and
minimum-range penetration policy. Eight archers against four catapults still
win every tested duel at all three tiers; density and overlapping siege fire
remain important at the larger army size.

Early archers are weaker against ordinary troops as intended. At 8,800, their
win rate against twenty-two soldiers drops from 47% to 3% at tech 0, mostly
shifting toward pursuit timeouts. Against basic-attack mages and Necrolytes they
still win every equal-tier trial. None of this is a test of full spellbooks.

Some individual win rates rise despite lower damage. Changes in kill timing,
positions, target selection and subsequent RNG consumption make outcomes
nonmonotonic, and 32 trials per cell is a limited sample. Upgraded army value is
therefore tested directly above rather than inferred from one opponent table.

## Compatibility with proposed counters

A further 640 trials combine the curve with the previously tested rider
handling and 65% tower unit-projectile piercing protection:

- Both armed tower types beat archers in **384/384** fights across both caps and
  all equal tiers. This follow-up is archers versus towers only; it does not add
  a new siege cohort. The unchanged catapult damage path was verified in the
  separate tower study.
- With the handling prototype, riders have positive destroyed-unit resource
  trades in **191/192** equal-tech archer fights. At the exactly equal 8,500
  purchase cost, ten riders versus seventeen archers produce:

| Tech | Rider wins / losses / timeouts | Positive resource trades |
|---|---:|---:|
| 0 | 21 / 0 / 11 | 32 / 32 |
| 1 | 14 / 0 / 18 | 32 / 32 |
| 2 | 14 / 1 / 17 | 31 / 32 |

Positive trades count destroyed enemy purchase cost minus lost rider purchase
cost; they do not turn timeouts into wins and do not account for wounded
survivors. Riders still need finishing-chase tuning to be a reliable elimination
counter. The curve alone does not fix their handling. At tech 2 both of these
proposed counter changes remain relevant because archer damage is unchanged.

## Arena correction and validation

The weaker base arrows exposed a benchmark bug in the original open-map
fixture: an army could destroy an unrelated Town Hall while both test forces
still had survivors. The world then stopped advancing, but the old combat loop
continued waiting for troop elimination indefinitely. The first reproducer was
4,400-budget tier-0 Soldiers versus Archers, seed 1, side assignment 0, ending
the economic match at tick 2,912.

The benchmark now stops immediately with a diagnostic if the economic match
ends before the combatants are eliminated. The opt-in `--safe-arena` fixture
moves both required Town Halls into a protected top border and seals its first
twelve rows. Combat staging, formations and scripted retreat goals remain as
before. Both curves were rerun under this same isolated fixture, so the paired
comparison does not mix the old and corrected arenas. Historical tables using
the old fixture are not silently rewritten.

Completed trials total **4,736**: 1,568 new-curve and 1,568 prior-curve protected
matchups, 480 arrow-research-value duels per curve, 256 rider-counter trials and
384 tower-counter trials. Aborted diagnostic attempts and probe tests are not
included.

Validation:

- A stat probe verifies 35/45/65 piercing tenths for both owners, the 750/1,500
  research prices, and unchanged unit cost, HP, armor rules, range and cooldown.
- The existing archer/catapult penetration regression passes at all three tiers.
- A new protected-arena regression verifies valid living Town Halls, the
  impassable border, no movement through it and no economic victory during
  direct orders toward the protected bases.
- `nim check` passes for the benchmark, research-value tool and paired report.
- The comparator verifies all 448 equal-tier-2 records exactly. Its original
  +2-versus-+1 comparison still passes with unchanged-base validation enabled.

## Reproduction

The isolated checkout is based on `770f888` under ignored
`tmp/lvd-archer-curve/`. Its base archer `piercingTenths` is 35. The cumulative
arrow research bonus is `[0, 10, 30]` tenths for levels 0/1/2. Rider/tower changes
are enabled only in the explicitly combined build. Game source in the main
checkout is not changed.

```sh
# New curve and prior +1/+1 curve use separately built binaries and caches.
archer-curve tmp/lvd-analysis/archer-curve-results.csv 16 --archers-only --safe-arena
plus-one-safe-arena tmp/lvd-analysis/plus-one-safe-arena.csv 16 --archers-only --safe-arena
nim r tools/lvd/compare_archer_costs.nim tmp/lvd-analysis/plus-one-safe-arena.csv tmp/lvd-analysis/archer-curve-results.csv --allow-base-change --require-same-tier=2 --baseline-label=4.5/5.5/6.5 --candidate-label=3.5/4.5/6.5
```

Build and run `tools/lvd/archer_upgrade_value.nim` separately in each curve's
checkout, using distinct `--nimcache` and output paths. Its CSV includes actual
attacker and opponent damage for every duel. The combined binary uses the
rider flags from the pursuit study and `TowerPiercingDamagePercent=35`, followed
by `--archers-only --riders-only --safe-arena` or
`--archers-only --towers-only --safe-arena`.

## Full paired matchup results

1568 paired battles; 0 base-tech outcomes exactly unchanged.
448 base-tech records changed.
448 tier-2 records verified byte-identical.

Each cell shows baseline 4.5/5.5/6.5 → candidate 3.5/4.5/6.5 archer win rate. T = timeout count. D = mutual elimination count.

### 4400 army budget, equal tech

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 28% (22T) → 0% (29T) | 34% (21T) → 28% (22T) | 53% (15T) → 53% (15T) |
| Riders | 50% (16T) → 47% (17T) | 88% (4T) → 75% (8T) | 81% (6T) → 81% (6T) |
| Catapults | 100% → 100% | 100% → 100% | 100% → 100% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 0% → 0% | 63% → 0% | 100% → 100% |
| CannonTowers | 0% → 0% | 13% → 0% | 75% → 75% |

### 8800 army budget, equal tech

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 47% (17T) → 3% (28T) | 47% (17T) → 47% (17T) | 38% (20T) → 38% (20T) |
| Riders | 66% (11T) → 19% (26T) | 81% (6T) → 97% (1T) | 100% → 100% |
| Catapults | 31% (4T) → 0% (4T) | 81% (1T) → 31% (4T) | 63% → 63% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 19% (26T) → 0% | 100% → 63% (12T) | 100% → 100% |
| CannonTowers | 0% → 0% | 0% → 0% | 0% → 0% |

### 8,800 army budget, cross-tech

| Opponent | Archer tech 2 vs enemy tech 0 | Archer tech 0 vs enemy tech 2 |
|---|---:|---:|
| Soldiers | 19% (26T) → 19% (26T) | 22% (22T) → 0% (26T) |
| Riders | 97% (1T) → 97% (1T) | 75% (8T) → 53% (15T) |
| Catapults | 63% → 63% | 47% (3T) → 38% (3T) |

## Upgrade purchase value: proposed 3.5/4.5/6.5

| Base archers | Arrow tiers, researched vs opponent | Extra archers instead | New research cost | Upgraded army wins / losses / timeouts / draws |
|---:|---|---:|---:|---:|
| 8 | 1 vs 0 | 1 | 750 | 23/9/0/0 |
| 8 | 1 vs 0 | 2 | 750 | 0/32/0/0 |
| 8 | 2 vs 1 | 3 | 1500 | 0/32/0/0 |
| 8 | 2 vs 0 | 4 | 2250 | 3/29/0/0 |
| 8 | 2 vs 0 | 5 | 2250 | 0/32/0/0 |
| 16 | 1 vs 0 | 1 | 750 | 32/0/0/0 |
| 16 | 1 vs 0 | 2 | 750 | 25/7/0/0 |
| 16 | 2 vs 1 | 3 | 1500 | 24/8/0/0 |
| 16 | 2 vs 0 | 4 | 2250 | 32/0/0/0 |
| 16 | 2 vs 0 | 5 | 2250 | 32/0/0/0 |
| 32 | 1 vs 0 | 1 | 750 | 32/0/0/0 |
| 32 | 1 vs 0 | 2 | 750 | 32/0/0/0 |
| 32 | 2 vs 1 | 3 | 1500 | 32/0/0/0 |
| 32 | 2 vs 0 | 4 | 2250 | 32/0/0/0 |
| 32 | 2 vs 0 | 5 | 2250 | 32/0/0/0 |

480 battles, 32 trials per cell. Research advantage is arrows only.

## Upgrade purchase value: prior 4.5/5.5/6.5

| Base archers | Arrow tiers, researched vs opponent | Extra archers instead | New research cost | Upgraded army wins / losses / timeouts / draws |
|---:|---|---:|---:|---:|
| 8 | 1 vs 0 | 1 | 750 | 15/17/0/0 |
| 8 | 1 vs 0 | 2 | 750 | 0/32/0/0 |
| 8 | 2 vs 1 | 3 | 1500 | 0/32/0/0 |
| 8 | 2 vs 0 | 4 | 2250 | 0/32/0/0 |
| 8 | 2 vs 0 | 5 | 2250 | 0/32/0/0 |
| 16 | 1 vs 0 | 1 | 750 | 32/0/0/0 |
| 16 | 1 vs 0 | 2 | 750 | 11/21/0/0 |
| 16 | 2 vs 1 | 3 | 1500 | 0/32/0/0 |
| 16 | 2 vs 0 | 4 | 2250 | 3/29/0/0 |
| 16 | 2 vs 0 | 5 | 2250 | 1/31/0/0 |
| 32 | 1 vs 0 | 1 | 750 | 32/0/0/0 |
| 32 | 1 vs 0 | 2 | 750 | 31/1/0/0 |
| 32 | 2 vs 1 | 3 | 1500 | 12/20/0/0 |
| 32 | 2 vs 0 | 4 | 2250 | 32/0/0/0 |
| 32 | 2 vs 0 | 5 | 2250 | 31/1/0/0 |

480 battles, 32 trials per cell. Research advantage is arrows only.

## Rider handling with the new curve

256 paired rider battles. Cells show baseline → candidate rider win rate; T/D counts are timeouts/mutual eliminations.
32 trials per populated cell.

### Equal tech, army purchase budget 4400

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | — | — | — |
| Archers | 0% (17T) → 50% (16T) | 0% (8T) → 69% (10T) | 0% (6T) → 63% (12T) |
| Catapults | — | — | — |
| Mages | — | — | — |
| Clerics | — | — | — |
| GuardTowers | — | — | — |
| CannonTowers | — | — | — |

### Equal tech, army purchase budget 8800

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | — | — | — |
| Archers | 0% (26T) → 66% (11T) | 0% (1T) → 44% (18T) | 0% → 44% (17T) |
| Catapults | — | — | — |
| Mages | — | — | — |
| Clerics | — | — | — |
| GuardTowers | — | — | — |
| CannonTowers | — | — | — |

### Cross-tech, army purchase budget 8800

| Opponent | Rider tech 2 vs enemy tech 0 | Rider tech 0 vs enemy tech 2 |
|---|---:|---:|
| Soldiers | — | — |
| Archers | 0% (15T) → 44% (18T) | 0% (1T) → 0% (16T) |
| Catapults | — | — |

### Archer trade value, including timeouts

Net = destroyed archer purchase cost minus lost rider purchase cost; surviving HP and research are excluded.

| Budget | Tech | Candidate wins / trials | Timeouts | Positive trades / trials | Mean net resources, baseline → candidate |
|---:|---:|---:|---:|---:|---:|
| 4400 | 0 | 16/32 | 16 | 32/32 | -3123. → 3059. |
| 4400 | 1 | 22/32 | 10 | 32/32 | -4038. → 3411. |
| 4400 | 2 | 20/32 | 12 | 32/32 | -3891. → 2555. |
| 8800 | 0 | 21/32 | 11 | 32/32 | -5297. → 5886. |
| 8800 | 1 | 14/32 | 18 | 32/32 | -7962. → 5056. |
| 8800 | 2 | 14/32 | 17 | 31/32 | -8234. → 3742. |

## Tower protection with the new curve

384 paired battles; 16 seeds × two side assignments.
0 siege battles verified byte-identical to baseline.

Each cell shows **baseline → candidate tower win rate**; T is the number of timeouts.

### Army purchase budget 4400

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | — | — | — | — | — | — |
| Archers | 100% → 100% | 100% → 100% | 0% → 100% | 100% → 100% | 100% → 100% | 25% → 100% |
| Riders | — | — | — | — | — | — |
| Catapults | — | — | — | — | — | — |
| Mages | — | — | — | — | — | — |
| Clerics | — | — | — | — | — | — |

### Army purchase budget 8800

| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |
|---|---:|---:|---:|---:|---:|---:|
| Soldiers | — | — | — | — | — | — |
| Archers | 100% → 100% | 0% (12T) → 100% | 0% → 100% | 100% → 100% | 100% → 100% | 100% → 100% |
| Riders | — | — | — | — | — | — |
| Catapults | — | — | — | — | — | — |
| Mages | — | — | — | — | — | — |
| Clerics | — | — | — | — | — | — |
