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
(600g/500w), riders need Stables (1,200g/400w) and Blacksmith (1,100g/400w), catapults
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

## Upgrade break-even poster

At each army size N, one side fields N units with the selected upgrade. The
other spends the closest whole-unit budget on the same type and keeps the
preceding upgrade level. For tier I the comparison is against unupgraded units.
For tier II both sides already own tier I and the price is just the tier II
purchase. The calculation uses gold + half wood, as in the balance rules
audit. Round to the nearest whole unit, with half-unit ties rounded up.
The opponent can spend slightly more or less than the upgraded army.
Buildings, training, research time and other upgrades are outside this
comparison.

Both sides use attack-move in open terrain without a mine in either deployment
area. The poster shows the first size whose upgraded army won more than half
of 16 elimination trials, mirrored over eight seeds. Draws and timeouts are
nonwins. The search starts at one unit and runs through 65 unless it finds a
winning size first. Larger armies can give different results as their
formations and movement change. Runed Plating adds armor to Archers. The
piercing damage in an Archer mirror bypasses that armor. Rider Speed is
omitted because its value depends on movement and matchups across unit types.

The historical `upgrade-break-even.json` scan rounded the opposing army down
and stopped when 12 wins became impossible. The current report,
`upgrade-matchups.json`, resumes the archived Tier II Archer studies because
they have the same troop counts and combat stats. All other rows run under
the current rules from scratch. The report records the trials used to rule out
every earlier size and the complete 16-trial result for each winning size.

```sh
nim c -d:headless --out:/tmp/lvd-upgrade-rules tools/lvd/balance_rules.nim
python3 tools/lvd/upgrade_matchups.py /tmp/lvd-upgrade-rules docs/lvd-balance/upgrade-break-even.json docs/lvd-balance/upgrade-matchups.json \
  --reuse-archived archer-arrows-2 --reuse-archived archer-armor-2
nim c -r tools/lvd/render_armies.nim docs/lvd-balance/upgrade-armies --upgrade-matchups docs/lvd-balance/upgrade-matchups.json
nim c -r tools/lvd/upgrade_break_even_poster.nim docs/lvd-balance/upgrade-matchups.json
python3 -m unittest discover -s tests -p 'test_lvd_upgrade_*.py'
```

To run a new study with the old rounding and win threshold, run
`python3 tools/lvd/upgrade_break_even.py /tmp/lvd-upgrade-rules /tmp/lvd-break-even.json`.
Keep the historical scan for reference. Omit `--reuse-archived` to measure
all current matchups from scratch, for example after an Archer balance change.

Both upgrade drivers distribute army sizes across the available CPU cores.
Use `--jobs N` to cap concurrent game processes or `--jobs 1` for a serial run.
