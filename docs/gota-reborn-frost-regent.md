# Frost Regent: first 6.78c hero adaptation

Frost Regent replaces the player-facing Lich identity and preserves its numeric
roster ordinal. The four original GotA icon files and the existing model preset
remain asset identifiers; neither the public hero name nor the new spell names
reuse their reference counterparts' names. Only this hero's individual kit was migrated in its hero-port commit. The
subsequent [shared leveling change](gota-reborn-leveling.md) raises all heroes to
level 25. All fifteen approved hero core kits have since been ported.

## Verified reference inputs

The authoritative input is the local 6.78c map identified in `AGENTS.md`.
Relevant records are the Ulic unit balance, weapons, abilities and function
metadata; A07F, A08R, A053 and A05T ability rows; A091 for bounce damage; map misc
attribute/frost constants; and normal sacrifice/chain script paths. These files
remain ignored inspection inputs, never shipped assets or copied code.

| Property | Normal reference value |
| --- | --- |
| Strength / agility / intelligence | 18 / 15 / 18 |
| Growth per level | 1.55 / 2.00 / 3.25 |
| Starting HP / mana | 492 / 234 |
| Level cap | 25 |
| Movement speed | 315 WC units/s |
| Attack range / missile speed | 550 WC units / 900 WC units/s |
| Base attack interval / attack point | 1.7 s / 0.46 s, adjusted by agility |
| Normal level-one damage | 42–51, rolled per attack |
| Cast point / turn rate / collision radius | 0.4 s / 0.5 / 24 WC units |
| Day / night sight | 1800 / 800 WC units, six-minute phases |
| Natural base regeneration | 0.25 HP/s and 0.01 mana/s, plus map attribute bonuses |

Attribute fractions accumulate across levels. Derived stats use whole attribute
points: HP is 150 + 19 × strength; mana is 13 × intelligence; base armor includes
−1 + 0.14 × agility. Level-two HP is 511 and mana 273; level-25 HP is 1195 and
mana 1248 before items or attribute training. Primary intelligence contributes
to rolled physical attacks. The map's hero spell-damage multiplier is 0.75.

Distances convert at 128 WC units per terrain tile through `referenceunits.nim`.
Existing serialized world units remain 60000 per tile and motion bodies remain
Q16.16. Durations round up to 30 ms boundaries and movement/projectile steps
round to integer world units. This is deterministic quantization, not a claim
that every Warcraft timer runs on GotA's tick boundaries.

## Four active abilities

| Slot / new name | Independently implemented normal mechanics |
| --- | --- |
| Q — Winterburst | Selected enemy plus 200-unit splash. Primary total damage 125/200/275/350; neighboring enemies receive 75/100/125/150. Mana 125/150/170/190; cooldown 8 s; range 600. Movement and attack slow lasts 4 s. |
| W — Rime Mantle | Selected allied hero or lane creep, including self. Armor +3/5/7/9 for 40 s; mana 50; cooldown 5 s; range 800. Melee attackers receive 30% movement slow and 20 attack-speed reduction for 2 s on heroes or 3 s on creeps. |
| E — Soul Tithe | Consumes an allied lane creep at any positive health. Converts 15/30/45/60% of current health to mana, costing 25 mana. Cooldown 35/30/25/20 s; range 400. No kill gold or XP. This replaces the old generic third-slot effect with an active spell. |
| R — Endless Winter | Selected enemy launches a homing orb at 675 WC units/s. Damage 280/370/460 per hit; ten additional bounces (eleven possible impacts), a 600-unit search radius, visible living enemy targets, and ten skipped 20ms callbacks after selecting each new target. May revisit earlier targets, excluding the immediately previous target. Costs 200/325/500 mana; cooldown 145/115/60 s; cast range 750. Frost slowing lasts 4 s. The initial tiny disable is quantized to one tick. |

Ordinary abilities unlock at 1/3/5/7. The ultimate unlocks at 6/11/16, rather
than the legacy 6/12/18. Every spell has one ordinary cooldown, with no legacy
three-charge system and no automatic hero-level spell-damage multiplier.

Mana and cooldowns start at release after the cast point. Movement, stopping,
a replacement cast, stun, silence or death can cancel a pending windup without
spending resources. Cast serials distinguish replacement commands on the same
tick. Already released missiles survive the caster's death. Cooldowns keep running
while dead and survive respawn or buyback.

Timed armor/slow state, pending releases, bounce state and fractional damage
remainders participate in cloning, restoration and replay hashing. Positive
armor uses the inherited Warcraft 0.06 factor; fractional mitigation accumulates
across hits. Full healing clears a remaining fractional health deficit. Legacy
hero damage rules stay in effect until each hero is migrated.

The reference BASIC policy now recognizes the new hero identity, uses the
selected-unit spell paths, protects itself with the mantle during combat, and
can choose a nearby allied creep for a worthwhile sacrifice. Its hosted copy
matches. Existing alternative policies have their hero symbol references
renamed; they have not all been retuned for the replacement kit.

## Validation and remaining scope

Focused checks cover rank tables, attribute boundaries, unlock gates, cast
cancellation, resource timing, primary/splash damage, eligible target categories,
armor retaliation, sacrifice rewards, chain travel/alternation/termination,
normal missile travel, fractional damage, six-minute sight changes, cloning and
hash state. Integration checks cover spells, controls with replay seeking,
drafting, progression, the reference policy, replay encoding and tower shots.
Replay gameplay version is 92; the replay container format remains 9.

This is the normal core kit, not complete Warcraft engine equivalence. Attribute
Bonus training, upgrade-item variants, autocast armor, dispels, spell immunity,
high-ground misses, illusion/ward exceptions and full attack-type interactions
await their shared systems. Global XP rewards, economy, creeps and items still use GotA's
current rules (shared XP thresholds now follow the map); porting this hero does not establish overall match balance.

Engine inheritance was cross-checked against
[Warcraft attack/armor contracts](https://saschb2b.github.io/open-work-work/docs/games/warcraft-3/attack-damage/)
and [attribute behavior discussion](https://www.reddit.com/r/WC3/comments/qldguz/).
Those explain inherited engine behavior; map-authored numbers come from the
local archive, and no later-patch hero values were substituted.

## Scripted orb and sacrifice follow-up — gameplay 115

ET4 registers EN4 on a repeating **0.02s** timer. EN4 first consumes its
pause counter if positive. Otherwise it checks distance to the selected unit:
when farther than **20 reference units**, it moves **13.5** toward that unit
and waits for the next callback. Impact is the other branch, so arrival is
checked before movement rather than immediately after a move. This implements
675 units/s on the map's own timer, rather than one 675-speed step every 30ms.

After impact EN4 searches within 600 of the **target's coordinates**, not the
nearby orb. It keeps the orb's actual position, selects a new target and sets
the pause counter to **10**. Those ten callbacks are skipped; movement or impact
can resume on the eleventh callback, 220ms after the previous impact. The
adapter now derives due 20ms callbacks from elapsed time since release, without
accumulating rounded intervals. It does not execute a callback on release.
The existing eleven-impact limit, full rank damage, visible target selection,
caster-death persistence and dead-target handling remain intact.

The callback count and renamed `bouncePauseSteps` ledger clone and contribute
to replay hashes. GotA resolves callbacks on its 30ms clock, so two callbacks
may observe the same published target position. Fixed-point movement rounding,
native RNG/enumeration order, special target categories, removed handles and
historical helper spell timing remain adapters rather than full Warcraft parity.

KUO also explicitly requires caster `UNIT_STATE_LIFE > 1` before converting
mana and killing the allied creep. Soul Tithe now checks fractional current life
for that condition. At exactly one HP it spends its ordinary cast cost/cooldown
but leaves the creep alive; at 1.0001 HP the script can execute. Its current
integer mana pool retains the existing conversion quantization.

The public reference card and BASIC guide now use Frost Regent's current name,
original colorful icons, stats and skill gates. The obsolete guide claim that
Soul Tithe roots enemies has been removed. No reference artwork or terrain is
imported, and the downloaded map and extracts remain untracked.

Follow-up validation: the new release/callback regression failed before the
change and passes for all three ultimate ranks. Checks cover 20ms callback
accumulation, no release-step impact, pre-move arrival, the ten skipped
callbacks, no impact-position snap, target-centered bounce searches, pause-
sensitive hashes, snapshot reproduction and the one-HP sacrifice boundary.
Existing checks retain eleven impacts and full damage. Frost Regent, content,
base, spells, abilities, replays, host, controls, tooltips, observations and
Frost Warden passed (11 modules total), plus the native GotA build. Archive
hash, script constants/guards, original icon paths and guide synchronization
were verified. The existing colorful Endless Winter icon was visually checked.


## Soul Tithe conversion follow-up — gameplay 136

KUO runs at spell effect. Above the existing caster-life guard it reads both
the creep's current UNIT_STATE_LIFE and the caster's learned A053 rank, then
adds `life × rank × 0.15` mana before killing the creep. The old adapter used
the creep's displayed integer HP and the rank captured at order start.

Soul Tithe now captures learned rank at release and calculates conversion from
real creep life, including its 1/10000-HP damage remainder. It floors only after
applying the percentage, retaining GotA's existing integer mana-grant adapter.
For example, 99.9999 HP at rank four yields 59 whole mana, rather than treating
the creep as 100 HP and granting 60. Whole-health conversions are unchanged.
Damage to the creep and training during windup both affect the released cast;
training afterward cannot retroactively change its grant.

The source can retain fractional mana, whereas this adapter still floors each
grant into the existing integer pool; fractional mana accumulation is not
claimed as reproduced. The 25 mana cost is rank-independent. Cooldown still
uses the shared cast-start specification, with native mid-windup training
behavior unverified. The greater-than-one caster-life guard, ordinary targeting,
sacrifice rewards, stats and skill gates remain unchanged. Existing colorful
original art is reused. Gameplay version 136 excludes older-rule replays; the
tape container remains 9.

Regressions cover all four ranks at integer HP and fractional deficits of
0.0001 and 0.9999 HP. Further cases damage a creep and train into ranks 2/3/4
during windup, check no early effect, exact mana and sacrifice on release,
no retroactive grant after further training, and exact pending-cast restore/hash
replay. The fractional conversion regression fails before the fix and passes
afterward.

Conversion validation passed: Frost Regent, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Embermaw
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. No reference archive or extracted source is tracked.


## Endless Winter release-state follow-up — gameplay 137

ET4 runs at spell effect, reads the ordinary A05T rank, creates its e009 orb at
the caster's current coordinates and saves the rank on EN4's trigger. The old
adapter retained rank and position from the start of the 0.4s windup instead.

Endless Winter now captures both when casting finishes. External displacement
during windup changes its launch position; a legal ultimate upgrade changes
its damage rank. Moving the caster or training again after release cannot
relocate or strengthen that orb, including later bounces. The 20ms callback
clock, 13.5-unit motion, pre-move arrival test, ten skipped bounce callbacks,
600-radius candidate search and eleven-impact budget are unchanged. Stats,
normal rank tables and level gates are retained, with existing colorful art.

This establishes the script's orb setup. Mana payment and cooldown still use
the shared cast-start specification; native carrier resource selection after
mid-windup training is not runtime-verified. Existing movement, targeting,
native enumeration/RNG and event-ordering adapters remain. Gameplay version
137 excludes older-rule replays; the tape container remains 9.

Regressions train into ultimate ranks 2/3 while displacing the caster both
toward and away from the selected enemy. They verify release coordinates/rank,
no release-step movement, changed first-impact time, damage on the primary and
subsequent victim, independence from later caster movement and training, and
exact pending-cast restore/hash replay. The release-rank regression fails on
the old implementation and passes with this correction.

Orb release-state validation passed: Frost Regent, content, base, spells,
abilities, replays, host, controls, tooltips, observations, attacks and Embermaw
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. No reference archive or extracted source is tracked.


## Repeatable spell-object audit

Run from the repository root:

```sh
python3 games/gods_of_the_arena/tools/audit_frost_regent_spells.py
```

This supplements the general 482-check roster audit with **92 checks** across
Frost Regent's fifteen normal skill ranks. It authenticates the original map
archive hash, builds the current compiled spell tables and compares mana costs,
cooldowns, ranges, cast windups and unlocks against the ignored extracted map
records. Normal carriers are A07F/A08R/A053/A05T; Ulic's UnitWeapons castpt
contributes the unit cast point. Selected Winterburst damage uses the port's
established native AUfn interpretation, DataA plus DataB. Endless Winter's
per-impact damage comes from helper A091's DataB, not the carrier's tiny stun
field or the helper's unused fourth rank.

Reference distances use the existing one-tile-per-128-reference-units adapter;
seconds round up to the existing 30ms grid. Ordinary level-skip inheritance is
the documented two-level default; A05T explicitly supplies its five-level skip.
No normal-rank ability binary modifications exist for these records. The tool
fails if any appear, requiring reconciliation instead of silently trusting SLK
fields. Unused extended helper rows do not replace normal three-rank values.

This checks compiled content against the selected extracted object records.
It does not re-extract/authenticate every extract, resolve arbitrary unit binary
overrides, prove native inheritance or independently validate scripted effects,
target categories, sacrifice conversion, armor reactions or bounce event timing.
The functional tests and source traces above remain necessary. Intermediate
Nim, binary and compiled JSON output stay under ignored tmp paths; no map
archive, extracted source or reference artwork is committed.

Validation passed all 92 checks, plus ten negative checks covering compiled
mana/cooldown/range/cast/gate/damage drift, unsupported normal-rank overrides,
changed source values and an incorrect archive hash. An irrelevant fourth-rank
helper override remains outside the normal kit and is accepted. All negative
cases use in-memory copies; the authoritative reference files are untouched.
The general roster audit also passes. No gameplay values or replay version
change in this audit-only commit; the existing distinct names and colorful
icons remain unchanged.
