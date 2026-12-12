# LvD equal-cost combat analysis

5,696 battles with corrected siege penetration; 241 timeouts. A further 1,568
archer-only control battles disable the added melee-kiting controller. Engine
baseline: `bf66855`; game balance values are unchanged.

## Findings

The original analysis stopped archers at bow range against siege. That is near
the catapult's four-tile minimum range and fails to exploit its dead zone. The
corrected policy moves archers within 2.5 tiles before attacking, retaining
fire-on-move and automatic catapult dodging during approach. A regression test
verifies entry, damage from inside the dead zone, and a surviving archer killing
an isolated catapult at each tech level and for both owners.

Archer win rates against equally upgraded armies (32 battles per cell):

| Matchup | Tech 0 | Tech 1 | Tech 2 |
|---|---:|---:|---:|
| 8 archers vs 4 catapults, corrected approach | 100% | 100% | 100% |
| 17 archers vs 8 catapults, corrected approach | 31% | 63% | 97% |
| 17 archers vs 8 catapults, original approach | 0% | 3% | 72% |
| 17 archers vs 10 riders, added melee kiting | 72% | 97% | 100% |
| 17 archers vs 10 riders, ordinary attack-move against melee | 9% | 100% | 100% |

The larger catapult group can still stop base archers through concentrated
splash: at tech 0 it wins 18/32, loses 10/32 and times out 4/32. The smaller
siege group loses every time. The ordinary attack-move control retains the
engine's built-in ranged retreats; it removes only this study's extra movement
orders against melee. Siege penetration is identical in both control policies.

**Balance interpretation:** there is evidence that upgraded archers are too
cost-effective against riders in these open-field, pure-army tests. This is not
just an effect of the added kiting controller: tier 1 and 2 archers win all 32
larger rider matchups even in the control. Conversely, base archers win only
3/32 in that control (27 rider wins and two timeouts), and their added kiting
raises that to 23/32 wins (nine timeouts). Both control and upgrade scaling matter.

The upgrade asymmetry is concrete. Archer damage is all piercing and rises
**4.5 → 6.5 → 8.5**, unaffected by armor. Rider damage against equally upgraded
archers stays **14.4** per successful hit: +2 basic damage and +2 armor per tier
cancel. Ten riders also face seventeen archers at the same 8,500 purchase cost.
There is no rider charge damage bonus; the run-up only builds movement speed.

The **+1 rather than +2 arrow damage per research tier** experiment is now
[tested separately](lvd-arrow-upgrade-experiment.md). It improves the tech-1
rider matchup somewhat but tech-2 archers still beat riders in all larger-army
runs, while their Cannon Tower win rate drops from 94% to 0%. The tables in this
document remain the current +2 baseline; the game balance has not changed.

Catapults still beat both tower types in every tested combination, and towers
still beat unsupported soldiers and riders in every tested combination. At the
8,800 budget, archer wins versus Guard Towers rise from 6/32 at tech 0 (26
timeouts) to 32/32 at tech 1 and 2. Against Cannon Towers they rise from 0/32 at
tech 0 and 1 to 30/32 at tech 2. Mages and clerics are measured only by basic
attacks, so these results do not value their spells.

## Scope and method

This measures pure-force combat in the local authoritative engine at revision
`bf66855`, using open, flat terrain. It is a skirmish study, not a complete-game
win-rate estimate. The game was not modified.

- Budgets are **4,400 and 8,800 gold + wood**, valuing one wood as one gold.
  Each force buys the largest whole number under its budget; leftover resources
  do not fight. Gold and wood costs remain separate below.
- Six trainable combat types plus Guard and Cannon Towers; no workers or free
  summons. Base towers cost 550g + 200w but have no weapon.
- Tech 0/1/2 means that side has those completed levels of arrows, melee damage,
  armor, and cavalry speed. Only modifiers applicable to each unit matter.
  Tower armor benefits from plating; tower weapons do not gain arrow damage.
- Every match uses 16 random seeds and both side assignments, 32 battles per
  matchup. Mirroring swaps owners and left/right positions. Both use the same
  faction stats. Terrain and formation remain fixed across seeds.
- Mobile armies start 24 tiles apart, facing each other with up to seven units
  per rank. Riders accelerate through an open run-up using ordinary attack-move;
  natural crowding, turning and braking still apply. There is no artificial speed
  injection or bonus charge damage.
- Archers use fire-on-move and retreat three tiles from visible melee within four
  tiles, checking every 12 ticks. Against a nearest visible catapult they use
  ordinary Move to close to 2.5 tiles before issuing Attack, rather than stopping
  at the four-tile bow range. Fire-on-move remains enabled during approach;
  automatic stone dodging takes priority over movement. Otherwise they
  attack-move. Retreat goals stay
  inside a 56×56 tile arena. This is a reproducible kiting policy, not optimal
  individual micro. Other troops use the game's ordinary attack-move behavior.
- Catapult dodging is enabled for mobile troops; the engine still excludes
  catapults themselves because they are too slow. Normal fog, miss rolls,
  projectiles, splash, friendly fire, minimum range, cooldowns and mana apply.
- Towers are already complete, in a line spaced three tiles apart, centered on
  the approach. No repairs, builders, other structures or supporting troops take
  part. Tower-vs-tower matches are omitted because they cannot approach.
- Mages and clerics use their normal mana-limited attacks; healing, raising and
  other spells are disabled. This measures their basic weapons only.
- A win requires eliminating the opposing test force. Surviving units at 180
  simulation seconds produce a **timeout**, even if one side leads on HP. Tables
  show `T` timeout counts and `D` mutual elimination counts, out of 32. These
  results do not award wins for preserving a lead or merely kiting forever.

### Purchase costs and actual group sizes

| Force | Per unit gold | Wood | 4,400 cap: count / spent | 8,800 cap: count / spent |
|---|---:|---:|---:|---:|
| Soldiers | 400 | 0 | 11 / 4,400 | 22 / 8,800 |
| Archers | 450 | 50 | 8 / 4,000 | 17 / 8,500 |
| Riders | 850 | 0 | 5 / 4,250 | 10 / 8,500 |
| Catapults | 900 | 200 | 4 / 4,400 | 8 / 8,800 |
| Mages | 900 | 0 | 4 / 3,600 | 9 / 8,100 |
| Clerics | 700 | 0 | 6 / 4,200 | 12 / 8,400 |
| Guard Towers, base + upgrade | 1,050 | 350 | 3 / 4,200 | 6 / 8,400 |
| Cannon Towers, base + upgrade | 1,550 | 500 | 2 / 4,100 | 4 / 8,200 |

The small mage army spends 18% below its cap; it is a particularly imperfect
cost match. Larger budgets reduce this rounding effect. Food/production capacity,
training time, prerequisite buildings, research and worker opportunity cost are
excluded from the combat budgets.

### Research and infrastructure costs

Each passive category costs 750g for level 1 and another 1,500g for level 2.
Cumulative costs for upgrades that affect each force:

| Force | Relevant categories | Tech 1 total gold | Tech 2 total gold |
|---|---|---:|---:|
| Soldiers, mages, clerics | damage + armor | 1,500 | 4,500 |
| Archers | arrows + armor | 1,500 | 4,500 |
| Riders | damage + armor + speed | 2,250 | 6,750 |
| Catapults, towers | armor | 750 | 2,250 |

These upgrades are shared across the army. For example, fully upgrading ten
riders allocates 675g research per rider; across thirty it is 225g each. The
cross-tech matrix holds the **army purchase budget** fixed, so its upgraded side
has spent additional research gold. It does not demonstrate that researching is
better than spending that same gold on extra troops.

For a new production setup, add a Barracks (600g/500w); archers need a Lumber Mill
(600g/500w), riders need Stables (1,000g/400w) and Blacksmith (900g/400w), catapults
need Lumber Mill and Blacksmith, and casters need Church (800g/500w). Towers do not
need Barracks to build, but Guard upgrades need Lumber Mill and Cannon upgrades
need Blacksmith (whose prerequisite is Barracks). Add a Blacksmith if researching
armor/damage, and farms if the existing food cap is insufficient. These shared
costs make small armies more expensive to unlock than their unit prices suggest.

### Reproduce

```sh
nim c -d:headless --out:tmp/lvd_cost tools/lvd/cost_analysis.nim
tmp/lvd_cost tmp/lvd-analysis/results.csv 16
nim c -r --out:tmp/lvd_report tools/lvd/cost_report.nim tmp/lvd-analysis/results.csv tmp/lvd-analysis/report
# Optional archer-only control: keep siege penetration but disable melee kiting.
tmp/lvd_cost tmp/lvd-analysis/no-kite-results.csv 16 --archers-no-kite
nim c -r -d:headless --out:tmp/test_lvd_cost_analysis tests/test_lvd_cost_analysis.nim
```

The raw CSV records starting counts, winner, duration, survivors and remaining HP
for each battle. The standalone HTML contains the same win-rate matrices, with
match counts and hover details.

## Army budget 4400 · row tech 0 vs column tech 0

| Row wins | Soldiers | Archers | Riders | Catapults | Mages | Clerics | GuardTowers | CannonTowers |
|---|---|---|---|---|---|---|---|---|
| Soldiers | — | 6% (21T) | 25% | 100% | 100% | 100% | 0% | 0% |
| Archers | 28% (21T) | — | 50% (16T) | 100% | 100% | 100% | 0% | 0% |
| Riders | 75% | 0% (16T) | — | 100% | 100% | 100% | 0% | 0% |
| Catapults | 0% | 0% | 0% | — | 78% (1T) | 25% (2T) | 100% | 100% |
| Mages | 0% | 0% | 0% | 19% (1T) | — | 0% | 0% | 0% |
| Clerics | 0% | 0% | 0% | 69% (2T) | 100% | — | 0% | 0% |
| GuardTowers | 100% | 100% | 100% | 0% | 100% | 100% | — | — |
| CannonTowers | 100% | 100% | 100% | 0% | 100% | 100% | — | — |

## Army budget 4400 · row tech 1 vs column tech 1

| Row wins | Soldiers | Archers | Riders | Catapults | Mages | Clerics | GuardTowers | CannonTowers |
|---|---|---|---|---|---|---|---|---|
| Soldiers | — | 0% (15T) | 3% | 100% | 100% | 100% | 0% | 0% |
| Archers | 53% (15T) | — | 100% | 100% | 100% | 100% | 100% | 63% |
| Riders | 97% | 0% | — | 100% | 100% | 100% | 0% | 0% |
| Catapults | 0% | 0% | 0% | — | 78% (1T) | 25% (2T) | 100% | 100% |
| Mages | 0% | 0% | 0% | 19% (1T) | — | 0% | 0% | 0% |
| Clerics | 0% | 0% | 0% | 69% (2T) | 100% | — | 0% | 0% |
| GuardTowers | 100% | 0% | 100% | 0% | 100% | 100% | — | — |
| CannonTowers | 100% | 38% | 100% | 0% | 100% | 100% | — | — |

## Army budget 4400 · row tech 2 vs column tech 2

| Row wins | Soldiers | Archers | Riders | Catapults | Mages | Clerics | GuardTowers | CannonTowers |
|---|---|---|---|---|---|---|---|---|
| Soldiers | — | 0% (13T) | 28% (1T) | 100% | 100% | 100% | 0% | 0% |
| Archers | 59% (13T) | — | 84% (5T) | 100% | 100% | 100% | 100% | 100% |
| Riders | 69% (1T) | 0% (5T) | — | 100% | 100% | 100% | 0% | 0% |
| Catapults | 0% | 0% | 0% | — | 78% (1T) | 25% (2T) | 100% | 100% |
| Mages | 0% | 0% | 0% | 19% (1T) | — | 0% | 0% | 0% |
| Clerics | 0% | 0% | 0% | 69% (2T) | 100% | — | 0% | 0% |
| GuardTowers | 100% | 0% | 100% | 0% | 100% | 100% | — | — |
| CannonTowers | 100% | 0% | 100% | 0% | 100% | 100% | — | — |

## Army budget 8800 · row tech 0 vs column tech 0

| Row wins | Soldiers | Archers | Riders | Catapults | Mages | Clerics | GuardTowers | CannonTowers |
|---|---|---|---|---|---|---|---|---|
| Soldiers | — | 0% (17T) | 16% | 100% | 100% | 100% | 0% | 0% |
| Archers | 47% (17T) | — | 72% (9T) | 31% (4T) | 100% | 100% | 19% (26T) | 0% |
| Riders | 84% | 0% (9T) | — | 88% | 100% | 100% | 0% | 0% |
| Catapults | 0% | 56% (4T) | 13% | — | 100% | 88% (4T) | 100% | 100% |
| Mages | 0% | 0% | 0% | 0% | — | 0% | 0% | 0% |
| Clerics | 0% | 0% | 0% | 0% (4T) | 100% | — | 0% | 0% |
| GuardTowers | 100% | 0% (26T) | 100% | 0% | 100% | 100% | — | — |
| CannonTowers | 100% | 100% | 100% | 0% | 100% | 100% | — | — |

## Army budget 8800 · row tech 1 vs column tech 1

| Row wins | Soldiers | Archers | Riders | Catapults | Mages | Clerics | GuardTowers | CannonTowers |
|---|---|---|---|---|---|---|---|---|
| Soldiers | — | 0% (20T) | 0% | 100% | 100% | 100% | 0% | 0% |
| Archers | 38% (20T) | — | 97% (1T) | 63% | 100% | 100% | 100% | 0% |
| Riders | 100% | 0% (1T) | — | 91% (2T) | 100% | 100% | 0% | 0% |
| Catapults | 0% | 38% | 3% (2T) | — | 100% | 88% (4T) | 100% | 100% |
| Mages | 0% | 0% | 0% | 0% | — | 0% | 0% | 0% |
| Clerics | 0% | 0% | 0% | 0% (4T) | 100% | — | 0% | 0% |
| GuardTowers | 100% | 0% | 100% | 0% | 100% | 100% | — | — |
| CannonTowers | 100% | 100% | 100% | 0% | 100% | 100% | — | — |

## Army budget 8800 · row tech 2 vs column tech 2

| Row wins | Soldiers | Archers | Riders | Catapults | Mages | Clerics | GuardTowers | CannonTowers |
|---|---|---|---|---|---|---|---|---|
| Soldiers | — | 0% (20T) | 6% | 100% | 100% | 100% | 0% | 0% |
| Archers | 38% (20T) | — | 100% | 97% | 100% | 100% | 100% | 94% |
| Riders | 94% | 0% | — | 100% | 100% | 100% | 0% | 0% |
| Catapults | 0% | 3% | 0% | — | 100% | 88% (4T) | 100% | 100% |
| Mages | 0% | 0% | 0% | 0% | — | 0% | 0% | 0% |
| Clerics | 0% | 0% | 0% | 0% (4T) | 100% | — | 0% | 0% |
| GuardTowers | 100% | 0% | 100% | 0% | 100% | 100% | — | — |
| CannonTowers | 100% | 6% | 100% | 0% | 100% | 100% | — | — |

## Army budget 8800 · row tech 2 vs column tech 0

| Row wins | Soldiers | Archers | Riders | Catapults |
|---|---|---|---|---|
| Soldiers | 100% | 9% (22T) | 100% | 100% |
| Archers | 53% (15T) | 100% | 100% | 97% |
| Riders | 100% | 0% (8T) | 100% | 100% |
| Catapults | 0% | 44% (3T) | 56% (2T) | 0% (16D) |

Win rate counts only complete elimination of the opposing test force. Mutual elimination and timeout are not wins. No tower-vs-tower matches were run.
