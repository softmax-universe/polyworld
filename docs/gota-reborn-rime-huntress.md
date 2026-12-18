# Rime Huntress: normal 6.78c ranged agility kit

The existing Ranger is now displayed as **Rime Huntress**, using the approved
Drow Ranger mapping. The hero stays at enum ordinal 1 and keeps its own
existing character and portrait assets. The four stable ability IDs now show
Rime Arrows, Hushfield, Sureflight Chorus and Solitary Aim.

## Source and stats

The authoritative local archive and SHA-256 are identified in `AGENTS.md`.
Source records inspected: Nbrn, A026, A0QB, A029 and A0VC, plus their normal
script paths and hidden helpers A2NX, A2NY and A2O3. Extended aura levels were
reconciled against the binary ability modifications rather than relying on
the first four SLK columns. No downloaded source or reference art is tracked.

| Property | Source-derived implementation |
| --- | --- |
| Primary attribute | Agility |
| Strength / growth | 17 / 1.9 per level |
| Agility / growth | 26 / 1.9 per level |
| Intelligence / growth | 15 / 1.4 per level |
| Level-one HP / mana | 473 / 195 |
| Level-25 HP / mana, without training or items | 1328 / 624 |
| Level-one ordinary attack, before aura | 17 + 1d12 + 26 = 44–55 |
| Base armor field / derived level-one armor | -2 / 0.64 |
| Movement | 300 Warcraft units/second |
| Attack range / projectile speed | 625 / 1250 Warcraft units/second |
| Base attack time / attack point | 1.7 / 0.7 seconds, modified by agility |
| Cast point / turn-rate scalar | 0.4 seconds / 0.6 |
| Day / night sight | 1800 / 1700 Warcraft units |
| Collision | 24 Warcraft units |
| Base HP / mana regeneration | 0.25 / 0.01 per second, plus attribute regeneration |

Normal ranks become eligible at **1/3/5/7**; the ultimate at **6/11/16**.
Players spend skill points, with the shared level-25 cap and XP table.
Ordinary spells are not amplified automatically by hero level. This kit's
attack damage, armor, attack speed and aura do change with agility.

## Four ability rules

| Slot / new name | Normal source rules |
| --- | --- |
| Q / Rime Arrows | Normal physical attacks with 11/24/37/60% movement slow; 12 mana per enchanted arrow; 1.5-second hero slow or seven-second creep slow; no bonus spell damage |
| W / Hushfield | Ground-targeted 300-radius silence for 3/4/5/6 seconds; 900 range; 90 mana; 13-second cooldown; no damage |
| E / Sureflight Chorus | Flat attack damage derived from 16/20/24/28% of the caster's current agility, rounded to a two-damage step; global allied ranged heroes, with toggleable nearby ranged-creep support within 900 |
| R / Solitary Aim | Passive 40/60/80 agility while no living enemy hero is within 400; checks every 0.1 seconds, including unseen enemies |

### Arrows use attacks, not independent damage casts

A026 is a native cold-arrow attack modifier. The normal attack's roll, cadence,
windup, armor mitigation and homing projectile remain authoritative. Mana is
spent at arrow release. The projectile retains its learned slow rank even if
the caster dies or changes rank before impact. The effect slows movement only;
it does not inherit the attack-speed penalty of the separate frost status.
Autocast without enough mana falls back to an ordinary arrow. Structures and
friendly denies do not consume enchantment mana or receive the slow.

A manual Q target order arms the next eligible attack against that unit. It
does not create a separate SpellCast, consume a charge or reset the current
attack cadence. Stop and explicit movement cancel the pending manual arrow.
Repeated orders cannot turn it into a faster independent nuke. Autocast remains
an independent persistent toggle and is preserved through death and buyback.

### Silence is an area control spell

A0QB's DataA=8 disables spells. The source does not deal damage. The area is
fixed at the chosen ground point; enemies occupying it at release are silenced,
while allied units and structures are excluded. It can be cast into fog.
The copied cast point uses the shared interruptible windup, so cancellation
before release spends no mana and starts no cooldown. A ground-target category
now supports that windup without requiring a living unit target.

### Aura damage comes from hidden flat-damage levels

A029 itself is the visible carrier. The script computes the caster's total
whole agility, multiplies by `0.12 + 0.04 * rank`, rounds half the result to the
nearest integer, then selects a hidden aura level. A2NY and A2O3 have 46 levels
of flat damage, 2 through 92 in steps of two; binary overrides establish the
extended levels and flat-damage flag. The implementation follows that table
and clamps the selected level to the authored range.

A2NY reaches allied ranged heroes across the map. A2O3 reaches nearby allied
ranged units within 900. Their shared buff does not double the same bonus on
a hero in both areas; the receiver keeps the strongest applicable amount.
The source's mode starts with creep support enabled. E switches that component
on or off; global hero support remains active. Dead providers supply no aura.
These bonuses add flat attack damage, including to ranged creep attacks, and
do not amplify spells.

For example, at level 25 with rank-three Solitary Aim and no nearby enemy hero,
whole agility is 71 + 80 = 151. Rank-four Chorus converts 42.28 damage to a
42-point aura bonus. The average attack helper then reports 216 damage, with
actual rolls still using the source's one twelve-sided die.

### Ultimate proximity uses the script, not later patch descriptions

A0VC is the visible passive. A2NX supplies **40/60/80 agility**. The script
searches `375 + 25`, so the radius is **400**, and its hero filter does not
require vision. Enemy creeps do not disable the bonus. A hidden enemy hero can
disable it. The bonus affects primary-attribute damage, armor, attack speed and
the agility-fed aura; it does not increase movement, HP or mana.

The two scripted checks use separate 0.1-second phases. GotA carries elapsed
milliseconds across its 30ms ticks rather than substituting a later patch's
behavior. Buff/provider updates occur before copying unit plans so the state
survives publication. The map also supplies MinUnitSpeed=100 and
MaxUnitSpeed=522: reference heroes now respect those limits when movement
modifiers combine, avoiding backward movement under stacked slows.

## Controls, scripting, art and verification

Q or a left-click on its button arms manual targeting. The configured right-
click action over the Q button toggles autocast. E toggles creep support.
The HUD displays On/Off for these modes and marks the ultimate automatic.
`castTarget(Q, self)` and `castTarget(E, self)` encode the toggles without new
replay command kinds. Structured policies read `abilities(slot).toggled`;
legacy policies can query `abilityInfo(slot, 4)`. Hushfield's zero-damage
warnings are classified as hostile control rather than support.

The base policy enables arrow autocast once and uses Hushfield on enemy groups.
Its hosted source mirror is identical. Tests cover the live BASIC toggle read,
so numeric host booleans do not cause repeated on/off toggling.

All four icons are original full-color 128x128 fantasy illustrations in
`polyworld_art` commit `8e45952`. That commit also replaces the earlier neutral
Stormbound Knight and Duskwarden icons. Prompts, descriptions, CC0 provenance,
hashes and LFS pointers are recorded in the art repository. The ability-art
validator checks color and square dimensions separately from transparent UI
glyph rules. The twelve-image contact sheet was reviewed at icon size.
Broader art checks retain the pre-existing inventory discrepancies, oversized
ignored temporary GLBs and missing Pillow dependency; the new records and
LFS pointers pass scoped validation.

Validation covers Rime Huntress, content, spells, base policy, controls,
progression, the previous three ports, replay state, tooltips, shared leveling,
drafts, items, structured fields and observations, plus a native client build.
Dedicated real-combat tests check mana at firing, dry autocast, ordinary damage,
manual-order cadence, travelling slow ranks and toggle persistence through
buyback. Gameplay replay version is **96**; tape format remains 9.

## Remaining engine parity limits

This is the normal kit in GotA's current unit and item model, not a bit-exact
Warcraft runtime. Native orb aggro exceptions, acquisition/weapon range buffers,
exact aura pulse/linger behavior, special unit target categories, illusions,
spell immunity, full disable interactions and native callback order remain
separate work. Aura receivers currently refresh on GotA ticks while scripted
provider values use 0.1-second phases. Native death/sub-one-HP quirks and the
renderer's turn/animation timing are not reproduced exactly. Attribute Bonus
training and reference items remain separate migrations. All fifteen approved
hero core kits have since been ported; existing creep tuning and overall match
parity remain separate work.

## Spell-effect aura refresh follow-up — gameplay 117

J25 registers JI5 both for its 0.1s timer and for the caster's
`EVENT_UNIT_SPELL_EFFECT`. JI5 toggles the creep-helper mode only for A029,
but recalculates current agility, aura rank and hidden damage level on every
callback. The earlier adapter recalculated only on the periodic path; its
mode toggle rebuilt receivers using the previous value.

Sureflight Chorus now shares one value calculation between periodic checks,
its creep-support toggle and Hushfield's successful release. Receivers refresh
through the existing immediate-acquisition adapter. These event paths preserve
the timer's millisecond phase and the ultimate's independent proximity phase.
An event before the first observed periodic update marks initialization complete,
so the default two-damage helper cannot overwrite an already calculated value.

Cancelled windups do not release spells. Changing arrow-autocast mode is not a
spell effect and does not recalculate output. At gameplay 117, native manual-arrow/item effect
event semantics were not newly asserted: those attack-modifier and item
adapters did not route those paths through JI5. The gameplay-155 follow-up
below bridges supported potion activations and portal starts; manual-arrow
spell-effect dispatch remains unresolved. Native aura acquisition/linger
and event ordering across same-time timers remain unverified. This follow-up
does not change the authored percentages, rounding table, radius or stat values.

The public card and BASIC guide now describe Rime Huntress's current identity,
source stats, zero-damage silence, attack modifier, aura toggle and passive
ultimate with their proper gates. Existing original colorful icons remain.
No reference archive, raw exports or artwork is committed.

Follow-up validation: the new event-refresh regression failed on the timer-only
implementation and passes afterward. Checks cover the higher learned ranks,
Hushfield release, immediate hero/creep receiver updates, unchanged periodic
phase, pre-timer initialization, cancelled windups, autocast-mode exclusion and
snapshot/hash reproduction. Rime Huntress, content, base, spells, abilities,
replays, host, controls, tooltips, observations and attacks passed (11 modules
total), as did the native GotA build. Archive hash, J25's event registration,
source unit attributes, original icon paths and embedded guide synchronization
were verified. The downloaded map and extracts remain ignored and untracked.


## Proximity helper through death — gameplay 142

YU5 registers YQ5 on its 0.1s repeating clock without a death listener. YQ5
checks nearby enemy heroes even while its caster is dead; it has no R0I check
on that caster. It adds A2NX through TQI, which calls UnitAddAbility and
UnitMakeAbilityPermanent, and removes it only when an eligible enemy is near.
The old adapter forced the agility bonus to zero during death and cleared it
again on respawn.

Solitary Aim now keeps sampling the neighborhood around the corpse and retains
its last sampled 40/60/80 agility state through death and buyback. A nearby
enemy can suppress the corpse's helper, and leaving range allows the next
sample to restore it. Buyback preserves that sampled result until the next
check instead of unconditionally waiting with zero agility.

Sureflight Chorus retains its distinct JI5 life check: dead providers give no
aura output. Its existing phase survives death and its own next refresh restores
the aura after revival. Arrow/slows and other temporary combat state are still
cleared normally. Stats, ordinary rank values, skill gates and colorful original
icons are unchanged. Gameplay version 142 excludes older-rule replays; the tape
container remains 9. Native corpse attribute presentation, exact revival/event
priority and aura refresh/linger remain engine adapters rather than verified
historical-client behavior.

Regressions cover every ultimate rank, enemies entering/leaving the 400-unit
radius while the caster is dead, inactive aura output and recipients, exact
timer phases, a real death and buyback, immediate retained attack damage,
separate aura recovery and snapshot/hash reproduction. The corpse-sampling
regression fails with the old forced-zero bonus and passes after this correction.

Lifecycle validation passed: Rime Huntress, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks, Venom Archer,
Nightveil and buybacks (14 modules), plus the native GotA build. Archive SHA-256
and embedded guide synchronization were verified. No reference archive or
extracted source is tracked.


## Own item spell-effect refresh — gameplay 155

J25 subscribes JI5 to `EVENT_UNIT_SPELL_EFFECT` on its saved caster, alongside
its repeating 0.1-second timer. JI5 recalculates current whole agility and
`R2I(agility × (0.12 + 0.04 × rank) / 2 + 0.5)` on either callback. Only an
A029 spell-effect toggles creep support; other spell effects still recompute
the helper levels without toggling it. This subscription is caster-local,
unlike Embermaw's separate global listener.

GotA now routes that hero's successful Health Potion, Vitality Elixir, Mana
Potion, Mana Elixir and Poison Potion activations, plus validated Portal Scroll
starts, into the existing aura-value calculation and recipient refresh.
Notification follows validation and precedes the item's supported effects,
matching the existing spell-effect integration adapter. Failed uses, other
heroes' activations, recovery ticks and portal cancellation/completion do not
notify this listener. The independent 0.1-second phase is not reset. A first
item refresh also uses the existing initialization guard against the default
helper overwriting a calculated value.

The JASS subscription, formula and local caster scope are observed map rules.
Mapping GotA's supported item activations onto spell-effect events is an
explicit event adapter, using the same activation points already bridged for
Embermaw. These items retain GotA's balance and effects; this is not a claim of
reference item numerical parity or exact native item event priority. Native
manual-arrow dispatch, aura acquisition/linger, special categories and the
other engine limitations above remain unresolved.

No stats, ability ranks, unlock levels, costs, original hero/spell names or
colorful ability paintings change. Gameplay version 155 rejects old-rule
replays; the tape container remains 9. No new persistent state is introduced.

The new regression fails on the old missing notification. It covers all five
potions, ranks 2/3/4, own/allied/enemy activation scope, immediate ranged hero
and creep recipients, unchanged timer phase, rejected consumables, validated
portal starts, rejected portal points, cancellation and exact snapshot/hash
reproduction.

Item-event validation passed: Rime Huntress, potions, portals, Embermaw, content,
base, spells, abilities, replays, host, controls, tooltips, observations and
attacks (14 modules), plus the native GotA build. The archive SHA-256, J25/JI5
subscription/formula and embedded guide mirror were verified. The archive and
readable extracts remain ignored and untracked.


## Skill-event timer anchors — gameplay 163

In the authoritative map, J35 creates J25's spell-effect listener and repeating
0.1-second Chorus timer only when A029 is first learned. Independently, J05
creates YU5's repeating 0.1-second proximity timer when A0VC is first learned.
Neither first-rank trigger runs again on later upgrades. JI5 and YQ5 read the
currently learned rank at their callbacks. These are normal-map script rules;
no replacement balance data is taken from another version.

The previous adapter counted a full 30ms status step in the same tick as the
learning command. GotA now saves each timer's first eligible advance tick on
successful first-rank training. The learning tick contributes zero elapsed
time. The first 100ms callback therefore occurs on the 120ms simulation
boundary; subsequent callbacks retain their fractional phase (200ms maps to
210ms), rather than restarting or repeatedly rounding each interval. Learning
one skill does not reset the other skill's clock, and higher-rank training
changes the callback's rank without resetting either phase.

The two saved timer anchors clone and hash with RangerStatus and remain through
its existing death/respawn clearing path. Preconfigured authoring/test heroes
that bypass learning commands retain their existing sampled-clock initialization.
Spell-effect aura refresh remains immediate through the existing adapter and
does not restart the periodic timer. The initial two-damage helper presentation,
recipient acquisition/linger, native dummy placement and native event priority
remain the existing adapters; this correction does not claim their historical
runtime parity.

Hero attributes, movement, spell numbers, distinct names, unlock gates and the
four original colorful icons are unchanged. Normal ranks remain 1/3/5/7 and
ultimate ranks 6/11/16. Gameplay version 163 excludes older-rule replays; the
tape container remains 9.

The regression fails with the previous same-tick counter increment. It checks
both skills learned at tick zero and later ticks, no elapsed learning step,
no callback at 90ms, rank-two values on the first 120ms callback after a late
upgrade, ranged ally aura damage, independent staggered learning phases and
exact snapshot/hash reproduction.

Validation passed: Rime Huntress, Frost Warden, attribute training, leveling,
replays, base policies, BASIC host, controls, observations, structures and
content (11 modules), plus the native client build. The source audit passed
all 482 roster/stat/name/unlock checks and authenticated the original archive
hash. No map archive or raw source is tracked.


## Repeatable object, effective-aura and live-rounding audit

Run from the project root:

```sh
python3 games/gods_of_the_arena/tools/audit_rime_huntress_spells.py
```

The audit authenticates the map archive hash and performs **838 checks** across
all fifteen normal skill ranks and both 46-level hidden aura tables. A026
supplies arrow mana, range, slow and hero duration; A0QB supplies silence cost,
cooldown, range, area, control mask and duration. Nbrn's unit cast point supplies
the ordinary silence windup. Solitary Aim uses A2NX's agility and YQ5's radius
expression, rather than unrelated fields of its visible carrier. All four
skills' normal unlock gates are checked against the carrier records and the
established ordinary level-skip inheritance.

Sureflight Chorus uses JI5's percentage and rounding expressions. The resolver
applies binary Ear1/Ear4/aare overrides before SLK cells, with the established
repeated-tail interpretation for missing higher SLK columns. It checks both
tables' flat-bonus flags and matching damage, the global hero radius, and
creep-support range through all 46 helper levels. The apparent 0.3 in the
fourth SLK damage cell is overridden to 8; the effective final level is 92.
Known target-mask overrides are recognized but target eligibility is outside
this numerical audit. Unknown or ambiguous numerical overrides require explicit
reconciliation; unrelated levels beyond the ordinary helper table are excluded.

A real own-E refresh is sampled at synthetic whole-agility values 1–600 for
each normal Chorus rank. For every helper level, the lower and upper in-range
rounding-boundary samples are compared with its effective damage: 368 live
boundary comparisons across four ranks and 46 levels. Synthetic bonus agility
is an authoring fixture for table coverage, not new legal hero/item stats.
The formula is interpreted with decimal arithmetic; this does not establish
Warcraft single-precision tie behavior. Samples whose computed helper level
would be zero or above 46 are not used to assert native clamping behavior.

Archive hashing does not independently authenticate every extracted file or
resolve arbitrary unit binary overrides. Native aura acquisition/linger, target
categories, invisibility, full script execution and out-of-table helper handling
remain separate limitations. The functional tests/source traces above retain
coverage of actual recipients, corpse sampling, item events, toggles and clocks.

Validation passed all 838 checks, the Rime Huntress functional module and the
general 482-check roster audit. Thirty deliberate negative checks reject altered
compiled fields/live outputs, effective damage/flat/range overrides, unsupported
normal overrides, formula/radius changes, missing skills and unrecognized script
forms. Positive cases verify binary precedence over a changed base SLK cell
and exclusion of an irrelevant extended helper row. All negative inputs use
in-memory copies; authoritative files are untouched. Generated source, binaries,
compiler cache and JSON remain under ignored tmp. No map archive, raw reference
export or reference artwork is committed. No stats, spell values, distinct names,
colorful icons or gameplay/replay version changed in this verification work.
