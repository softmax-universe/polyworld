# LvD: riders as a cost-effective archer counter

## Recommendation

**Buff mounted pursuit and movement through attacks first.** In this study,
small standalone stat buffs did not make riders a reliable counter to kiting
archers. The promising prototype keeps their actual speed useful during pursuit
and melee contact, and prevents their wounded fallback against ranged targets.
It leaves purchase cost, HP, armor, attack damage, attack cooldown and top speed
unchanged.

With the proposed +1 arrow upgrades, the final movement prototype makes riders
trade positively against archers in **188/192 equal-tech fights**. They win
87/192 outright, lose 1/192 and time out in 104/192. Thus it is a substantial
improvement in cost effectiveness, not yet a guaranteed kill counter. It is an
isolated experiment, not a released game change.

At equal tech and the larger purchase cap, ten riders cost 8,500 and seventeen
archers also cost 8,500. Rider results with +1 arrow upgrades:

| Tech | Current rider wins / losses / timeouts | Movement prototype | Favorable resource trades | Mean net resources |
|---|---:|---:|---:|---:|
| 0 | 0 / 23 / 9 | 6 / 0 / 26 | 32/32 | +3,525 |
| 1 | 0 / 24 / 8 | 11 / 0 / 21 | 29/32 | +2,664 |
| 2 | 0 / 32 / 0 | 14 / 1 / 17 | 31/32 | +3,742 |

At the smaller cap, five riders cost 4,250 against eight archers costing 4,000.
They go from zero outright wins at all tiers to 16/32, 20/32 and 20/32 wins,
with every other outcome a timeout and no losses. All 96 smaller fights have
positive destroyed-unit resource trades. The extra 250 spent on the rider army
should be kept in mind when interpreting that smaller matchup.

A favorable trade means **destroyed enemy unit purchase cost exceeds lost rider
purchase cost**, using one gold = one wood. It includes timeouts and excludes
surviving-unit damage, repairs/healing, research, production infrastructure,
food and travel opportunity costs. It is a practical attrition measure, not a
replacement for the elimination win rate. Neither a timeout nor having a
positive trade is counted as a win in the tables below.

## Why movement matters

The ordinary chase can retain an old goal until its target moves more than four
tiles, with a 60-tick/2.5-second refresh cooldown. Riders also stop movement when
attacking and lose their carried velocity. Against repeated archer retreats,
this limits effective contact despite the higher cavalry top speed.

A controlled straight-retreat probe disables the archer's firing, starts it
three tiles ahead, and runs for 25 seconds. Baseline riders at all three speed
tiers never land a hit in that interval, despite reaching their normal top
speeds. Direct pursuit lands the first hit at approximately **12.6, 9.8 and 7.7
seconds** at tiers 0/1/2. This isolates a pursuit limitation from archer damage.
It does not alone establish that pursuit is the only weakness in full armies.

The final prototype has three behavior changes:

1. When chasing a visible unit within eight tiles along a clear terrain segment,
   steer toward its current body position rather than a stale route endpoint.
   Existing turning, collision and top-speed calculations still constrain each
   movement step; blocked or hidden targets retain ordinary pathing.
2. Continue that movement through melee attacks while the target has a movement
   goal. Attacks retain their normal range test and cooldown. The rider moves
   once per tick; this does not add an extra attack, damage bonus or movement
   step. Stationary targets do not receive this follow-through behavior.
3. Do not initiate the wounded attack-move fallback against ranged unit targets.
   Hold Position and ordinary catapult self-preservation/dodging remain active.
   Wounded fallback against melee targets retains its existing rule.

## Alternatives tested

The primary study assumes +1 arrow upgrades. Each pilot uses four seeds and both
side assignments: 48 equal-tier fights and sixteen cross-tech fights, or 64
battles per profile.

| Pilot | Result against equal-tech kiting archers |
|---|---|
| HP 90 → 110 alone | 0 wins out of 48 |
| +10% top speed alone | 0/48 wins |
| Refresh chase every 6 ticks when target tile changes | 0/48 wins |
| Refresh plus retain intended speed toward moving targets | 0/48 wins |
| Direct body-position pursuit alone | 0/48 wins |
| Direct pursuit plus moving melee follow-through | 15/48 wins, mostly remaining outcomes time out |
| Follow-through plus HP 90 → 100 | 18/48 wins, all other outcomes time out |
| Follow-through plus commit against ranged targets | 22/48 wins, all other outcomes time out |

The first follow-through profile was expanded to 1,568 rider matchups against
all ordinary unit types and towers, before adding the ranged-commit behavior.
It produced 189/192 positive equal-tech archer trades, but only 63 outright wins.
The final profile improves that to 87 outright wins and larger mean net value at
the larger army size, while slightly reducing positive-trade frequency to
188/192. That is a tradeoff, not a uniform improvement in every fight.

Eight pilots (512 battles), two full 1,568-match studies, and a 256-match
current-arrow control total **3,904 simulated battles**. Controlled pursuit
probes and regression tests are additional checks, not included in that total.

## Other matchups and current arrows

With +1 arrows and the final movement prototype:

- Riders still lose all **384 tower fights**, covering both tower types, both
  caps and every equal tier. Tower resistance buffs are not bundled here; their
  unit-projectile protection does not modify mounted melee damage.
- They beat exposed catapults, basic-attack mages and Necrolytes in every tested
  equal-tier fight. Spell casting is outside this study.
- Against soldiers, their win rates remain between 69% and 100%, depending on
  size and tier. Some low-tier results get worse, so the change is not a uniform
  stat increase against every opponent.

With the **current +2 arrow upgrades**, the same movement package is less
successful. At the larger cap, rider tech-2 versus archer tech-2 produces
**0 wins, 10 losses and 22 timeouts**, with only 12/32 positive trades and a mean
net resource loss of about 759. Thus this is a recommendation for the proposed
+1-arrow balance package, not evidence that movement alone solves the current
+2-arrow matchup.

## Scope, validation and reproduction

The original cost-study map, formation, kiting, minimum-range approach against
catapults and dodge settings are retained. There are 16 seeds and both side
assignments per full cell. The caps are 4,400 and 8,800 combined resources, with
whole-unit groups rounded down. The 180-second elimination limit remains;
prolonged pursuit, visibility loss and residual-unit behavior can cause a
failed finish even after a favorable exchange. These results do not prove a
counter on every map, against mixed armies or optimal micro.

The isolated checkout is based on `3fd2c3e`. Its prototype source and compile
flags are retained in ignored `tmp/lvd-rider-balance/` and the CSVs in
`tmp/lvd-analysis/`. All prototype tuning flags default to baseline behavior;
none are added to the main checkout's game source. A production implementation
still needs focused pursuit/attack-motion regression coverage, an appropriate
hashed combat-content revision and visual inspection of mounted attack poses.

Checks completed:

- `nim check` for the benchmark and paired report.
- Existing travel-speed, mounted steering, cargo and cavalry-research tests pass
  on the final movement prototype.
- Existing WC1 damage, projectile, friendly-fire, shot-safety and minimum-range
  tests pass on the final prototype.
- The straight-pursuit probe confirms baseline top speeds and earlier contact,
  without increasing those top speeds.
- The paired report rejects duplicate/unmatched records and checks consistent
  samples per populated matchup. Its baseline uses current-rule data for
  nonarchers and overrides archer rows with the +1-arrow study where appropriate.

The final isolated build uses these flags, with arrow research set to +1:

```sh
nim c -d:headless -d:RiderDirectPursuit=1 -d:RiderAttackOnMove=1 -d:RiderCommitVsRanged=1 --nimcache:tmp/rider-commit-cache --out:tmp/rider-commit tools/lvd/cost_analysis.nim
tmp/rider-commit tmp/lvd-analysis/rider-commit-full.csv 16 --riders-only
```

Reports are reproducible from the retained raw CSVs:

```sh
nim r tools/lvd/rider_cost_report.nim tmp/lvd-analysis/deadzone-results.csv tmp/lvd-analysis/plus-one-results.csv tmp/lvd-analysis/rider-commit-full.csv
```

## Final movement prototype with +1 arrows

1568 paired rider battles. Cells show baseline → candidate rider win rate; T/D counts are timeouts/mutual eliminations.
32 trials per populated cell.

### Equal tech, army purchase budget 4400

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 75% → 69% | 97% → 84% | 69% (1T) → 84% |
| Archers | 0% (16T) → 50% (16T) | 0% (4T) → 63% (12T) | 0% (6T) → 63% (12T) |
| Catapults | 100% → 100% | 100% → 100% | 100% → 100% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 0% → 0% | 0% → 0% | 0% → 0% |
| CannonTowers | 0% → 0% | 0% → 0% | 0% → 0% |

### Equal tech, army purchase budget 8800

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 84% → 72% | 100% → 100% | 94% → 97% |
| Archers | 0% (9T) → 19% (26T) | 0% (8T) → 34% (21T) | 0% → 44% (17T) |
| Catapults | 88% → 100% | 91% (2T) → 100% | 100% → 100% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 0% → 0% | 0% → 0% | 0% → 0% |
| CannonTowers | 0% → 0% | 0% → 0% | 0% → 0% |

### Cross-tech, army purchase budget 8800

| Opponent | Rider tech 2 vs enemy tech 0 | Rider tech 0 vs enemy tech 2 |
|---|---:|---:|
| Soldiers | 100% → 100% | 0% → 0% |
| Archers | 0% (8T) → 63% (12T) | 0% (1T) → 0% (16T) |
| Catapults | 100% → 100% | 38% (2T) → 97% (1T) |

### Archer trade value, including timeouts

Net = destroyed archer purchase cost minus lost rider purchase cost; surviving HP and research are excluded.

| Budget | Tech | Candidate wins / trials | Timeouts | Positive trades / trials | Mean net resources, baseline → candidate |
|---:|---:|---:|---:|---:|---:|
| 4400 | 0 | 16/32 | 16 | 32/32 | -3150. → 2759. |
| 4400 | 1 | 20/32 | 12 | 32/32 | -4144. → 3002. |
| 4400 | 2 | 20/32 | 12 | 32/32 | -3891. → 2555. |
| 8800 | 0 | 6/32 | 26 | 32/32 | -7552. → 3525. |
| 8800 | 1 | 11/32 | 21 | 29/32 | -7645. → 2664. |
| 8800 | 2 | 14/32 | 17 | 31/32 | -8234. → 3742. |

## Pursuit and moving attacks, before the ranged-commit change

1568 paired rider battles. Cells show baseline → candidate rider win rate; T/D counts are timeouts/mutual eliminations.
32 trials per populated cell.

### Equal tech, army purchase budget 4400

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 75% → 69% | 97% → 84% | 69% (1T) → 84% |
| Archers | 0% (16T) → 50% (16T) | 0% (4T) → 56% (14T) | 0% (6T) → 50% (16T) |
| Catapults | 100% → 100% | 100% → 100% | 100% → 100% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 0% → 0% | 0% → 0% | 0% → 0% |
| CannonTowers | 0% → 0% | 0% → 0% | 0% → 0% |

### Equal tech, army purchase budget 8800

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | 84% → 72% | 100% → 100% | 94% → 97% |
| Archers | 0% (9T) → 3% (31T) | 0% (8T) → 16% (26T) | 0% → 22% (25T) |
| Catapults | 88% → 100% | 91% (2T) → 100% | 100% → 100% |
| Mages | 100% → 100% | 100% → 100% | 100% → 100% |
| Clerics | 100% → 100% | 100% → 100% | 100% → 100% |
| GuardTowers | 0% → 0% | 0% → 0% | 0% → 0% |
| CannonTowers | 0% → 0% | 0% → 0% | 0% → 0% |

### Cross-tech, army purchase budget 8800

| Opponent | Rider tech 2 vs enemy tech 0 | Rider tech 0 vs enemy tech 2 |
|---|---:|---:|
| Soldiers | 100% → 100% | 0% → 0% |
| Archers | 0% (8T) → 63% (12T) | 0% (1T) → 0% (15T) |
| Catapults | 100% → 100% | 38% (2T) → 97% (1T) |

### Archer trade value, including timeouts

Net = destroyed archer purchase cost minus lost rider purchase cost; surviving HP and research are excluded.

| Budget | Tech | Candidate wins / trials | Timeouts | Positive trades / trials | Mean net resources, baseline → candidate |
|---:|---:|---:|---:|---:|---:|
| 4400 | 0 | 16/32 | 16 | 32/32 | -3150. → 2786. |
| 4400 | 1 | 18/32 | 14 | 32/32 | -4144. → 2844. |
| 4400 | 2 | 16/32 | 16 | 32/32 | -3891. → 2519. |
| 8800 | 0 | 1/32 | 31 | 32/32 | -7552. → 2778. |
| 8800 | 1 | 5/32 | 26 | 29/32 | -7645. → 2562. |
| 8800 | 2 | 7/32 | 25 | 32/32 | -8234. → 3009. |

## Final movement prototype with current +2 arrows

256 paired rider battles. Cells show baseline → candidate rider win rate; T/D counts are timeouts/mutual eliminations.
32 trials per populated cell.

### Equal tech, army purchase budget 4400

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | — | — | — |
| Archers | 0% (16T) → 50% (16T) | 0% → 41% (19T) | 0% (5T) → 44% (11T) |
| Catapults | — | — | — |
| Mages | — | — | — |
| Clerics | — | — | — |
| GuardTowers | — | — | — |
| CannonTowers | — | — | — |

### Equal tech, army purchase budget 8800

| Opponent | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| Soldiers | — | — | — |
| Archers | 0% (9T) → 19% (26T) | 0% (1T) → 13% (25T) | 0% → 0% (22T) |
| Catapults | — | — | — |
| Mages | — | — | — |
| Clerics | — | — | — |
| GuardTowers | — | — | — |
| CannonTowers | — | — | — |

### Cross-tech, army purchase budget 8800

| Opponent | Rider tech 2 vs enemy tech 0 | Rider tech 0 vs enemy tech 2 |
|---|---:|---:|
| Soldiers | — | — |
| Archers | 0% (8T) → 63% (12T) | 0% → 0% (1T) |
| Catapults | — | — |

### Archer trade value, including timeouts

Net = destroyed archer purchase cost minus lost rider purchase cost; surviving HP and research are excluded.

| Budget | Tech | Candidate wins / trials | Timeouts | Positive trades / trials | Mean net resources, baseline → candidate |
|---:|---:|---:|---:|---:|---:|
| 4400 | 0 | 16/32 | 16 | 32/32 | -3150. → 2759. |
| 4400 | 1 | 13/32 | 19 | 32/32 | -4250. → 2347. |
| 4400 | 2 | 14/32 | 11 | 25/32 | -3981. → 939. |
| 8800 | 0 | 6/32 | 26 | 32/32 | -7552. → 3525. |
| 8800 | 1 | 4/32 | 25 | 17/32 | -8098. → 297. |
| 8800 | 2 | 0/32 | 22 | 12/32 | -8297. → -759. |
