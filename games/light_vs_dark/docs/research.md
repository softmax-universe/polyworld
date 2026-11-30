# Passive research

All players and both factions have the same four passive research categories.
These are multiplayer technology rules, **not campaign-level unlocks**.
They also have six independent Orc spell unlocks described in
[Orc spellcasting](healing.md). Spell unlocks have one level, and use their own
750/1500/3000-gold prices with no wood cost.

| Category | Completed producer | Effect per completed tier |
|---|---|---|
| Keenflight Arrows | Lumber Mill | Archer +2 piercing damage |
| Tempered Edges | Blacksmith | Soldier, Knight, Necrolyte and Warlock +2 basic damage |
| Runed Plating | Blacksmith | Mobile units and owned buildings +2 armor per tier, up to +4 |
| Windrunner Training | Stables | Knight / Raider walking 1.224 → 1.379 → 1.629 tiles/s |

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
Cavalry uses the measured base, first-upgrade and second-upgrade travel speeds.
A third speed upgrade cannot be purchased. Unit movement uses fixed-point
division without rounding to whole
step ticks. Armor reduces basic damage, not piercing.

## Walking speed

Both player appearances use this calibration to original WC1's **Fast** setting:

| Unit | Speed rating | LvD tiles per second |
|---|---:|---:|
| Worker, empty / carrying | 8 / 7 | 1.224 / 1.046* |
| Soldier / Grunt | 7 | 1.046 |
| Archer / Spearman | 8 | 1.224 |
| Knight / Raider, base / I / II | 8 / 9 / 10 | 1.224 / 1.379 / 1.629 |
| Catapult | 4 | 0.562 |
| Necrolyte / Warlock | 6 | 0.874 |
| Daemon | 7 | 1.121 |
| Skeleton | 5 | 0.747* |
| Spider | 10 | 1.629 |

The rates come from [timed original-game movement measurements](https://www.youtube.com/watch?v=xkKdzEUxILE&t=109s):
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
units. This calibration targets **Fast**, not Fastest, and does not convert the
video timing through the separate 40 Hz convention used by construction/research.

`unitMoveMilliTiles` owns travel rates, cargo penalty and mounted upgrades.
`passiveMoveSpeed` converts thousandths of tiles per second to Q16.16 per tick.
`unitMoveSpeed` supplies that value to movement and the selected-unit HUD.
The old whole-number `stepTicks` metadata is not the movement authority.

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
normalized to the same 40 Hz reference used by LvD's unit/building tables:

| Category | Reference frames | Seconds per tier | Simulation duration |
|---|---:|---:|---|
| Tempered Edges | 1200 | 30 | `30 * TickRate` |
| Runed Plating | 1200 | 30 | `30 * TickRate` |
| Keenflight Arrows | 1400 | 35 | `35 * TickRate` |
| Windrunner Training | 1400 | 35 | `35 * TickRate` |

Both upgrade tiers use the same category duration. A third tier cannot be
purchased, and completed research keeps its tier-II icon and maximum status.

Timing provenance: the [WC1 building reference](https://warcraft.wiki.gg/wiki/Stables_%28WC1_Human%29)
lists 1200/1400 frame values. Section 3.3.1 of the
[Insider's Guide](https://device.report/m/25a1bd31004095b916610f5b1168e2e6d5c741024d42d80e3a3d05b90ad7ee47.pdf#page=25)
and [War1gus's upgrade definitions](https://github.com/Wargus/war1gus/blob/master/scripts/upgrade.lua#L30-L72)
corroborate the category mapping in 120/140 research units. The guide's next
table swaps weapons/projectiles, and its clock arithmetic is inconsistent.
The chosen 40 Hz normalization is consistent with this game's existing content;
it is not an independently measured wall-clock match to the original executable
at every game-speed setting. War1gus is a recreation, not original engine code.

## Acceptance, lifecycle and cancellation

- Acting player must be valid and undefeated in a running match.
- Producer must be living, complete, owned, and the matching building kind.
- Its ordinary completed-building prerequisites must currently exist: Barracks
  for Blacksmith/Stables; no extra prerequisite for Lumber Mill.
- Resources must cover the next tier; pay once when the command is accepted.
- Only the next tier is requested. The command never supplies a target tier.
- One active research per building and no duplicate category anywhere for that
  player. Different categories can progress in separate eligible buildings.
- The producer must have no training queue. Churches train both Orc caster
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
Gameplay version is **68**, replay format remains **9**, network protocol remains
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

Select an owned Blacksmith, Lumber Mill, or Stables/Kennels and open **Upgrades**.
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
