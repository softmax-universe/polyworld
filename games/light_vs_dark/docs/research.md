# Passive research

All players and both factions have the same four passive research categories.
These are multiplayer technology rules, **not campaign-level unlocks**.
They also have six independent spell unlocks described in
[Spellcasting and healing](healing.md). Spell unlocks have one level and use
their own gold prices with no wood cost. Flesh Bind healing costs 750 gold.

| Category | Completed producer | Effect |
|---|---|---|
| Keenflight Arrows | Lumber Mill | Archers gain +1 piercing damage per tier |
| Tempered Edges | Blacksmith | Soldiers gain +2 basic damage at tier I and +11.8 total at tier II. Riders, Necrolytes and Warlocks gain +2 basic damage per tier. |
| Runed Plating | Blacksmith | Mobile units and owned buildings +2 armor per tier, up to +4 |
| Windrunner Training | Lizard Den | Rider top speed 1.763 → 1.949 → 2.249 tiles/s |

All four passive categories have WC1's two sequential equipment upgrades.
Effects apply dynamically to existing and future
units; there is no per-unit upgrade stamp or HP modification.
Workers receive the same two armor upgrades as other mobile units.
Completed shield upgrades also protect existing and future owned buildings,
including unfinished sites. Neutral gold mines gain no shield bonus. Building
armor reduces basic damage, including direct catapult hits; piercing attacks
and unit siege splash bypass it. Cannon Tower splash is separately reduced
by each target's armor. Towers start with 20 base armor, so shields raise them
to 22 and 24. Selected buildings show their current armor.
Cavalry starts with a cruising speed about 40% higher than Archers and retains the
original speed increments between research tiers. Riders build speed on
straight runs, carry momentum into turns, and coast to a halt after a Stop order.
A third speed upgrade cannot be purchased. Unit movement uses fixed-point
division without rounding to whole
step ticks. Armor reduces basic damage, not piercing.

## Walking speed

Both player appearances use original WC1's **Fast** setting as a baseline,
then apply a shared **20% movement boost**. LvD adjusts unit speeds before
applying that boost, including the Daemon's 20% reduction and cavalry's higher
cruising speed. Displayed top speeds are rounded.

| Unit | Speed rating | WC1 baseline tiles/s | LvD top speed (tiles/s) |
|---|---:|---:|---:|
| Worker, empty / carrying | 8 / 7 | 1.224 / 1.046* | 1.469 / 1.255* |
| Soldier / Grunt | 7 | 1.046 | 1.255 |
| Archer / Spearman | 8 | 1.224 | 1.255 |
| Rider (WC1 Knight / Raider), base / I / II | 8 / 9 / 10 | 1.224 / 1.379 / 1.629 | 1.763 / 1.949 / 2.249 |
| Catapult | 4 | 0.562 | 0.674 |
| Necrolyte / Warlock | 6 | 0.874 | 1.255 |
| Daemon | 7 | 1.121 | 1.076 |
| Skeleton | 5 | 0.747* | 0.896* |
| Spider | 10 | 1.629 | 2.280 |

The baseline rates come from [timed original-game movement measurements](https://www.youtube.com/watch?v=xkKdzEUxILE&t=109s):
six horizontal tiles, a 60-fps recording timer, and an explicit Fast-setting
results table. These are empirical measurements rounded to three decimals,
not recovered exact engine constants. The
[period guide](https://www.blizzardarchive.com/pub/Misc/INSIDE.PDF#page=4)
states that corresponding Human/Orc units share movement speed, supporting the
Footman-to-Grunt, Archer-to-Spearman, Knight-to-Raider and caster mappings.
[Firsthand racing tests](https://warcraft.wiki.gg/wiki/Talk%3AWarcraft%3A_Orcs_%26_Humans_units)
support mapping Scorpion to Spider and Water Elemental to Daemon.

The starred rates remain estimates: loaded workers use the Grunt's measured
pace from their shared rating 7; Skeleton uses five-sevenths of that pace because
its exact travel time is unavailable and reports conflict. Ratings are rankings,
not a proven linear scale. They must not replace the measured rates for other
units. The baseline calibration targets **Fast**, not Fastest. Other WC1 timers now
use a shared Fast calibration instead of the previous mixed speed assumptions.

`unitMoveMilliTiles` owns baseline travel rates, cargo penalty and mounted upgrades.
Archers, Necrolytes and Warlocks use the Soldier's base rate of 1.046 tiles/s.
Spiders use a tuned base rate of 1.900 tiles/s before the shared multiplier.
`passiveMoveSpeed` converts thousandths of tiles per second to Q16.16, applies
`UnitMoveSpeedPercent = 120`, then converts the result to distance per tick.
`unitMoveSpeed` supplies that value to movement and the selected-unit HUD.
The old whole-number `stepTicks` metadata is not the movement authority.

## Shared Fast timing

`wc1Ticks` converts reference counts at **50 counts/second** (DOS Fast) to
LvD's 24 simulation ticks/second, rounding up by less than one tick. Production,
research, mining, depot delivery, attack cooldowns, mana regeneration,
and summon decay all use this conversion. Flesh Bind has a seven-tick cooldown (about 0.29 seconds).
Walking applies the 20% boost to its measured baseline; other timers are unchanged by that boost.
Prices do not change with this clock correction.

The [original scheduler](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/mod_19470/game_run_active_loop_reference.c)
uses alternating delays from a speed table and a
[centisecond clock](https://github.com/NSArtem/warcraft-i-decompile/blob/main/analysis/symbols/clib.toml).
Read-only inspection of the [original 1.21 patch](https://www.blizzardarchive.com/pub/Patches/war1/pc/War121_2.rar)
finds the seven delay pairs `07 07 | 05 06 | 04 04 | 03 03 | 02 02 | 01 02 | 01 01`
at virtual address `0x517f1`, file offset `0x475f1` in `WAR.EXE`.
The [original DOS demo](https://www.blizzardarchive.com/pub/Demos/War1Demo3.rar)
options resource `0x178` lists Slowest, Slower, Slow, Normal, Fast, Faster,
Fastest in that order. Fast is index four: `02 02`, or 50 updates/second.
The patched executable's SHA-256 is
`aac8ae8d2a9e27039851147433d3365a61d7633acf003fc409ef5e5df5434dd5`.
This is the scheduled rate; slow original machines can fall behind it.

| Work | Reference count | LvD duration |
|---|---:|---:|
| Mine / Town Hall / Lumber Mill interior | 80 | 39 ticks / 1.625s |
| Chop a full 100-wood tree | 1500 (derived) | 720 ticks / 30s |
| Worker training | 750 | 15s |
| Soldier / ranged training | 600 / 700 | 12s / 14s |
| Rider / Necrolyte training | 800 | 16s |
| Warlock / Catapult training | 1800 / 1000 | 36s / 20s |
| Hall / Farm construction | 1000 | 20s |
| Barracks / Mill construction | 1500 | 30s |
| Lizard Den / Blacksmith construction | 1500 (doubled in LvD) | 60s |
| Sanctum construction | 2000 | 40s |

The [original harvest entry handler](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/harvest/order_update_harvest_enter_building_reference.c)
sets the 80-count interior timer and allocates mine gold or credits delivery on
entry. The [chopping handler](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/harvest/order_update_harvest_reference.c)
counts 50 work cycles. The 1500-count duration combines those cycles with the
reported 30-count worker chop cadence; animation timing remains unverified.
The former 22.5-second chopping observation was at Fastest, a different setting.

Construction uses published expanded counts; the original construction handler
advances its byte-sized duration every ten simulation ticks. Training and
research depend on animation updates whose exact cadence is not recovered.
These conversions preserve the reference durations without introducing an
additional multiplier from the period guide's inconsistent clock arithmetic.
Completion boundaries therefore remain calibrated rather than tick-perfect.

WC2-style Towers retain their selected 15/30/40-second construction/upgrade
times. Repair cadence, corpse windows and Poison Cloud remain documented LvD
approximations. Mines admit one worker at a time; others wait outside until the
occupant exits. Multiple Town Halls and Lumber Mill wood delivery are LvD rules.
New Halls must stay outside the five-tile circular exclusion zone centered on each gold mine.

## Prices and duration

The same escalating price ladder applies to every category:

| Target tier | Gold | Wood |
|---|---:|---:|
| 1 | 750 | 0 |
| 2 | 1500 | 0 |

Prices and the two-tier cap match WC1's equipment research, including cavalry
speed upgrades. The [original research cost implementation](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/status/panel_text_reference.c)
lists 750 and 1500 gold; equipment research consumes no wood. Duration retains
the Warcraft I category cadence,
normalized with the same Fast calibration as unit and building production:

| Category | Reference frames | Seconds per tier | Simulation duration |
|---|---:|---:|---|
| Tempered Edges | 1200 | 24 | `wc1Ticks(1200)` |
| Runed Plating | 1200 | 24 | `wc1Ticks(1200)` |
| Keenflight Arrows | 1400 | 28 | `wc1Ticks(1400)` |
| Windrunner Training | 1400 | 28 | `wc1Ticks(1400)` |

Both upgrade tiers use the same category duration. A third tier cannot be
purchased, and completed research keeps its tier-II icon and maximum status.

Timing provenance: the [WC1 building reference](https://warcraft.wiki.gg/wiki/Stables_%28WC1_Human%29)
lists 1200/1400 frame values. Section 3.3.1 of the
[Insider's Guide](https://device.report/m/25a1bd31004095b916610f5b1168e2e6d5c741024d42d80e3a3d05b90ad7ee47.pdf#page=25)
and [War1gus's upgrade definitions](https://github.com/Wargus/war1gus/blob/master/scripts/upgrade.lua#L30-L72)
corroborate the category mapping in 120/140 research units. The guide's next
table swaps weapons/projectiles, and its clock arithmetic is inconsistent.
The shared Fast conversion and its remaining animation uncertainties are above.
War1gus is a recreation, not original engine code.

## Acceptance, lifecycle and cancellation

- Acting player must be valid and undefeated in a running match.
- Producer must be living, complete, owned, and the matching building kind.
- Its ordinary completed-building prerequisites must currently exist: Barracks
  for Blacksmith/Lizard Den; no extra prerequisite for Lumber Mill.
- Resources must cover the next tier; pay once when the command is accepted.
- Only the next tier is requested. The command never supplies a target tier.
- One active research per building and no duplicate category anywhere for that
  player. Different categories can progress in separate eligible buildings.
- The producer must have no training queue. Sanctums train both Orc caster
  types, so their training and spell research cannot overlap.
- On the final countdown tick, the target tier becomes player-wide permanent
  state. Units have already advanced that tick; they use the new bonus next tick.
- `Cancel` on a researching building clears research immediately. Destruction
  also clears it immediately. Neither refunds research costs nor grants a partial
  tier. Destroying prerequisite structures after acceptance does not pause work.
- Destroying the producer after completion never removes completed research.

## Deterministic integration

`content.nim` owns category identifiers, producer/name lookup, the cost ladder and
hashed tuning constants. `passiveresearch.nim` contains pure effective-stat and
fixed-point speed functions. `sim.nim` owns validation, countdown, player tiers,
combat/movement integration, cancellation and hashes. Arrays/scalars participate
in existing clone/restore semantics; research adds no global mutable simulation
state. No renderer, icon substitution or speculative spell system is involved.

UI submits `controls.queueResearch(player, buildingId, kind)` and reads
`canResearch`, `researchLevel`, `researchInProgress`, `unitStats` and
`unitMoveSpeed`. A building's `researchTicks > 0` denotes active work;
`researchTotal` is its original duration and `researchLevel` its target tier.

Action 10 (`ActionResearch`) uses the existing opaque action envelope:
`entityId = producer`, `first = ResearchKind ordinal`; `second`, `third`, offset
and append must remain zero/false. Network intent does not mutate the local world.
Accepted commands use the same recording/authoritative replay path as training.
Gameplay version is **102**, replay format remains **9**, network protocol remains
**5**. Old gameplay tapes require archived clients; shared relay code is unchanged.

Spell unlocks share research completion, payment, cancellation, and replay
handling. They use `researchMaxLevel(kind) = 1`; all four passive categories have
two tiers. Casting has its own mana and target validators
through `ActionCast`.

## Verification

`tests/test_research.nim` covers sequential tiers, affordability and prerequisites,
category/building locks, cancellation/destruction, both-faction stat coverage,
actual combat and movement, hashing and clone/restore, human command queue,
submission codec, peer tick parity, serialized action replay and invalid payloads.
`tests/test_research_network.nim` additionally exercises two human controls through
an in-process real Relay, ordinary authoritative packets, same-tick duplicate
rejection, paid-once accounting, completion and serialized replay. Its registered
opening-building fixture is intentional; it does not claim live browser coverage.
Run it and `games/light_vs_dark/tests/tests.nim` headlessly; run root
`tests/tests.nim` without `-d:headless` (its CLI expectations require that).
UI rendering, generated icons and browser acceptance are separate integration
work and are not established by these simulation tests.

## Upgrades HUD integration

Select an owned Blacksmith, Lumber Mill, or Lizard Den and open **Upgrades**.
Only that selected producer's categories appear (no implicit redirection). Cards
read authoritative tiers, costs, total/remaining duration, progress and MAX LEVEL;
busy, unfinished, prerequisite/resource and duplicate-category locks disable clicks.
Active research also occupies the selected building's first production-queue
slot, using the researched tier's icon. Its top-edge bar reads the authoritative
total and remaining ticks, just like the active unit-training slot. Deselecting
hides it; reselecting restores current progress. Completion, cancellation and
destruction clear it. Waiting unit slots have no progress bar.
A click uses ordinary `queueResearch`; it neither spends resources nor grants a tier
before the authoritative command is accepted. Replay/watch, chat, results and
existing covered-HUD input guards apply. Build/Units and placement shortcuts are
unchanged. Hover for half a second for affected/excluded units, prerequisites,
per-tier effects and cancellation rules. Selected single-unit HUD stats read live
`unitStats` and Q16.16 `unitMoveSpeed`, including worker armor without hiding cargo.

Passive research uses `keenflight_arrows_1` and `_2`,
`tempered_edges_1` and `_2`, `runed_plating_1` and `_2`, and
`windrunner_training_1` and `_2`. Cards show the upcoming tier, retain that
icon while research runs, and keep tier II after completion. The
shared HUD loads these PNGs from `polyworld_art/icons` and includes them in asset
packaging automatically. If an icon is absent from an older asset set, the HUD
falls back to `bow`, `attack`, `armor`, or `speed_1x` and labels the tooltip
**Temporary icon**.

Native checks: `test_research_presentation.nim` (content/state),
`test_research_render.nim` (actual glyph/contrast/progress FBO), and
`test_research_ui.nim` (production HUD mouse presses, all four categories and all
two tiers, ordinary queued network submissions, authoritative acceptance,
replay/watch/chat and producer locks, full HUD/tooltip/selected-stat FBO captures).
Use separate scratch `--nimcache`/outputs; set `LVD_RESEARCH_FIXTURE` to a PNG path
and `LVD_RESEARCH_UI_FIXTURE` to a scratch directory. The UI fixture supplies
native per-frame mouse state, not OS event delivery or browser evidence. Its black
world area is intentional: it draws the full HUD but not the 3D battlefield.
