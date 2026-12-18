# Veilbinder: normal 6.78c rescue healer

The approved Warlock → Dazzle mapping now appears as **Veilbinder**, preserving
its stable enum ordinal and its own existing model/portrait. Four ability IDs
now display Venom Thread, Last Ember, Mending Cascade and Twilight Loom.
All four abilities are active, including E. The original port used gameplay
100; fractional patient selection uses 114. The replay container remains 9.

## Reference authority and attributes

Use the local archive and SHA-256 identified in `AGENTS.md`. Records traced:
N01W unit balance/weapons/data/abilities/function metadata; A0NQ, A10L, A0OR,
A10Q; Healing_RawCode / N44 / NI4 / N04 / MU4; BlowDart_RawCode / NE4 / ND4;
NV4 / NH4 / NG4 / NF4; NP4 / NS4 / NN4 / NK4; and MQI's damage dispatcher.
Hidden helpers A0NJ, A0NK, A0OW, A0NU, A0NW and A21I were inspected, along
with h007's sight and timed-life creation path. Binary ability overrides were
reconciled, including the full ±1 through ±40 armor tables. A10Q's rank-four
Acid Spray overrides and A0NK's unused higher-rank columns are not the normal
three-rank ultimate or the one-rank hidden stun. No downloaded source or
reference artwork is tracked.

| Property | Source-derived value |
| --- | --- |
| Strength | 16 + 1.85 per level |
| Agility | 21 + 1.7 per level |
| Intelligence, primary | 27 + 3.4 per level |
| HP, levels 1 / 25 | 454 / 1290 |
| Mana, levels 1 / 25 | 351 / 1404 |
| Level-one physical attack | 12 + 2d10 + 27 = 41–59, average 50 |
| Level-25 average physical attack | 131 |
| Base armor / level-one derived armor | 0 / 1.94 |
| Movement / attack range | 305 / 500 Warcraft units |
| Base attack time / attack point | 1.7 / 0.3 seconds, modified by agility |
| Attack projectile speed | 1200 Warcraft units/second |
| Cast point / turn rate | 0.3 seconds / 0.6 |
| Day / night sight | 1800 / 800 Warcraft units |
| Collision | 24 Warcraft units |
| Base HP / mana regeneration | Shared 0.25 / 0.01 per second, plus attributes |

Q/W/E ranks become eligible at **1/3/5/7**, R at **6/11/16**. Players spend
skill points under the shared level-25 cap/XP curve. E's technical slot name is
still PassiveAbility for stable API indices, but its ability spec is active.
Hero levels do not automatically amplify spells.

## Four distinct abilities

| Slot / GotA name | DotA reference | Normal rank rules |
| --- | --- | --- |
| Q / Venom Thread | Poison Touch | 600 cast range; 100/115/130/145 mana; 15/13/11/7s cooldown; staged slowing, higher-rank stun and eight 8/16/24/32-damage physical poison pulses |
| W / Last Ember | Shallow Grave | Five-second damage floor at one HP; allied heroes including self; 550/700/850/1000 range; 140/130/120/110 mana; 60/45/30/15s cooldown |
| E / Mending Cascade | Shadow Wave | 80/100/120/140 healing and physical damage per center; heals caster plus up to 3/4/5/6 other allies; 900 cast range; 500 bounce search; 210 damage search; 80/90/100/110 mana; 12/10/8/6s cooldown |
| R / Twilight Loom | Weave | Fixed hero cohort within 600 of the selected point; starts at ±1 armor, changes by one each second for 12/18/24s; 2000 cast range; 100 mana; 40s cooldown; point sight 800 for five seconds |

All four use the 0.3-second unit cast point. Interrupting before release spends
no mana and starts no cooldown. Channel-based W/E carriers have zero follow-
through; their 0.98 art-duration field is not copied as a gameplay channel.

### Poison stages start at spell effect, not bolt arrival

The visible native AHtb carrier travels at 1300 and gives a 0.01s interrupt
when it arrives. It has no authored initial damage. Separately, NE4 starts the
one-second timer and immediately issues the 33% one-second slow. These are
independent paths: the poison timer does not wait for missile impact.

At a fixed learned rank:

- Rank 1: 33% slow initially; eight damage pulses at seconds 1–8.
- Rank 2: initial slow, 66% slow at second 1; eight pulses at seconds 2–9.
- Ranks 3/4: the same two slow stages, one-second stun at second 2; eight
  pulses at seconds 3–10.

ND4 re-reads the caster's current learned rank on every callback. Learning a
rank during the timer can therefore change its subsequent damage, stages and
finish time. This is preserved rather than freezing the initial rank. The
script's timer also survives caster death and continues to count while the
target is dead; a sufficiently early revival of the same unit can receive
remaining pulses. Normal dead-unit damage/control is ignored.

MQI mode 2 makes the periodic damage physical: it respects armor rather than
hero magic resistance. An existing timer can continue doing physical damage
after an immunity ward; the ward prevents subsequent magical slows/stuns.
The initial unit-targeted cast still rejects an immune target. Multiple casts
have separate clocks, allowing ordinary rank-four recasts to overlap. Ordinary
dispels clear the movement slow, not the underlying scripted damage timer.

### Damage rescue is not healing or invulnerability

NP4 starts five seconds of EVENT_UNIT_DAMAGED handling. The timer is the
protection; its decorative buff is not a shield capacity. Damage can lower the
patient to one HP but cannot cross that floor. Healing can raise the patient,
and subsequent damage can lower it back to one. There is no direct heal.
The universal Channel option allows warded allied heroes; creeps and enemy
heroes are excluded.

GotA implements the floor after mitigation/shield/conversion in its collected
hit pipeline and clears fractional health damage when the floor is reached.
Repeated hits in one tick cannot leak a lethal fractional remainder. Its
per-target duration survives caster death and is not removed by the modeled
ordinary dispels. The exact Warcraft zero-delay damage-event reentrancy and
future execution abilities are not claimed to be fully reproduced.

### Healing-chain ordering and overlapping damage

N44 always heals the caster and emits the caster's physical burst, even at
full health. If another ally was explicitly selected, that ally is first.
Self-targeting instead searches around the caster. Subsequent searches are
around the previous patient, so the chain can reach beyond the caster's own
500-radius neighborhood. Each recipient is visited at most once. Full-health
recipients are still eligible and still emit damage.

N04 admits living, visible allied nonstructures, excluding visited units and
the caster. NI4 uses injured-hero priority and comparisons of current HP, not
missing-health percentage. The port retains those conditional comparisons.
It uses stable unit-ID order for the initial candidate/ties, since Warcraft's
native group enumeration order is not available in GotA. This is an explicit
ordering adapter. Source-script healing of later immune recipients is retained;
initial targeting follows the carrier's ordinary immunity rules.

Each healed unit searches `185 + 25 = 210` for enemies and deals physical
damage. Overlapping circles can hit an enemy repeatedly in one cast. Allies
are not damaged, structures are excluded, and damage searches do not require
vision. The maximum is caster plus six other centers at rank four.

### Armor belongs to the marked heroes, not a persistent ground field

The ordinary NV4 path searches **600**, although the carrier's Area field is
575. ID1 includes living heroes from both teams without requiring vision.
The group is captured once: leaving does not remove the effect and later
entrants are not added. The immediate TriggerEvaluate installs the first ±1
armor; subsequent one-second evaluations increase the absolute value by one.
Cleanup runs at 12/18/24 seconds under the existing callback-count adapter.
Positive and negative AIde helpers are separate and combine; cleanup removes
both on living heroes, or schedules removal 5.1 seconds later on dead heroes.
Ordinary immunity does not prevent these hidden armor abilities, and ordinary
dispels leave them. See the gameplay-151 follow-up for lifecycle details.
The h007 flying dummy has 800 day/night sight and a five-second timed life;
GotA supplies the corresponding temporary point-vision source.

Physical spell damage now shares the existing positive-armor mitigation, with
signed armor modifiers. Negative armor uses the inherited Warcraft factor
`2 - 0.94^(-armor)`; integer exponentiation at 1e9 precision avoids platform
floating-point differences. Supporting engine context is the
[official Warcraft armor guide](https://classic.battle.net/war3/basics/armorandweapontypes.shtml).
The map's armor helpers supply the actual magnitudes.

## Integration and remaining limits

The base and puller policies use all four active abilities, with low-health
self rescue, allied healing and ground-targeted armor manipulation. Both
published mirrors match. Tooltips explain per-pulse damage, extra patients,
fixed cohorts and the one-HP floor. Poison's carrier disappears after impact;
the ultimate's ground cue is brief rather than visually suggesting a 24-second
field that affects new entrants.

Four original colorful icon paintings, matching descriptions, CC0 provenance
and asset hashes are in art commit **1c9760f**. No reference artwork was used.
Scoped icon color/size checks, catalog hashes and LFS integrity pass. Broader
art checks retain existing unrelated catalog gaps, ignored oversized GLBs and
missing Pillow for character-source verification.

Native group ordering, exact zero-distance helper-projectile delay, historical
flying sight/occlusion and dead-hero helper cleanup are not runtime-verified.
Multiple simultaneous Weaves through future refresh/duplicate-hero modes are
not an exact reproduction of the original shared-helper overwrite/removal
behavior. Current normal unique-hero play has a 40s cooldown and at most 24s
duration, so ordinary casts do not overlap. Source-specific immunity exceptions,
illusions, execution overrides, spell disjointing, Scepter/item upgrades and
attribute training remain separate migrations. Existing creep base stats are
unchanged. Timings quantize upward to the existing 30ms simulation tick.

`test_veilbinder.nim` covers stats and unlocks, every poison rank/stage,
live-rank changes, caster/target death and revival, ward interactions, the
five-second rescue and fractional floor, hero-only targeting, caster healing,
creep caps, chain reach, immune secondary recipients, overlapping physical
bursts, the fixed armor cohort, positive/negative mitigation, expiry, real
combat publication, clones/hashes and vision-cache expiry.

Original port validation passed: dedicated Veilbinder checks plus content, spells, base,
controls, progression, Frost Regent, Stormbound Knight, Duskwarden, Rime
Huntress, Ironbolt, Cinderweaver, Grove Sentinel, replays, tooltips, leveling,
drafts, abilities, structures, observations, attacks, targets, host, effects
and audio (25 modules total). The native GotA executable compiled successfully.
Older unarmored fixtures now use a remaining unported hero, and generic legacy
projectile tests use that hero's still-legacy projectile rather than the newly
scripted poison ability.

## Fractional patient selection follow-up — gameplay 114

NI4 compares real `UNIT_STATE_LIFE` with maximum life and with the selected
candidate's current life. The earlier adapter used only displayed integer HP.
Mending Cascade now uses `hp * 10000 - damageRemainder` for injury tests and
patient comparisons. An allied hero with 999.9999/1000 HP is injured and can
take priority over a creep. Allies displaying the same whole HP are ordered
by their actual remaining life; exact ties retain the existing stable-ID
ordering adapter. The script's conditional hero priority is unchanged.

N44 adds healing to each recipient's current life. Creep recipients now clear
their fractional deficit when the heal exceeds maximum life, rather than
leaving an invisible wound on an overhealed unit. An integer heal that merely
brings the whole-HP field to maximum preserves any remaining fraction. This
change is scoped to Mending Cascade's existing creep-heal path; it does not
assert a new shared healing implementation for other abilities.

The public card and BASIC guide now show Veilbinder's current name, original
colorful spell icons, stats, active third skill and source rank gates. The
obsolete claim that Last Ember silences enemies has been removed. No new
hero identities, balance numbers or reference artwork are introduced.

Follow-up validation: the new patient-selection regression failed before the
fix and now passes at all four ranks. Checks include fractional creep/hero
ordering, a hero injured by 1/10000 HP taking priority over creeps, stable exact
ties, overheal cleanup and snapshot/hash reproduction. Veilbinder, content,
base, spells, abilities, replays, host, controls, tooltips, observations and
attacks passed (11 modules total), as did the native GotA build. Archive hash,
source comparisons, original card image paths and embedded guide synchronization
were verified. The downloaded archive and extracted source remain untracked.


## Independent poison carrier follow-up — gameplay 124

The downloaded map's NE4 creates a standalone one-second trigger and ND4
removes that trigger at its last damage callback. Neither function cancels the
native AHtb carrier. Previously our combined cast resolved both paths when
the poison finished, erasing a bolt still chasing a teleported target.

The port now tracks periodic completion separately from carrier impact. A late
bolt can still deliver its brief interrupt after all eight poison pulses.
Learning another rank after periodic completion cannot restart the destroyed
timer. Completion is included in replay hashes and clones. Gameplay version
124 rejects older gameplay tapes; the container remains version 9.

Regression coverage launches a legal cast before teleporting its target across
the 128×128 map at every rank. It checks eight physical pulses, independent
late arrival, no extra pulses after rank upgrades, hash sensitivity, and exact
restore/replay results. The historical native carrier's lifetime and disjoint
rules have not been runtime-verified; this retains the existing homing adapter
rather than claiming those details are reproduced.

Validation passed: Veilbinder, content, base, spells, abilities, replays, host,
controls, tooltips, observations, attacks and Duskwarden (12 modules), plus
the native GotA executable build. The long-teleport regression failed before
the fix and passes afterward. The downloaded archive hash remains unchanged;
the archive and extracted source are ignored and untracked. Existing original
colorful icons are reused.


## Healing/armor release-rank follow-up — gameplay 138

N44 reads learned A0OR rank at spell effect to choose 80/100/120/140 healing
and physical damage, plus 3/4/5/6 other patients. NV4 reads normal A10Q rank
when creating its cohort and stores the resulting 12/18/24-second lifetime.
The old adapter froze both ranks when the 0.3s windup began.

Mending Cascade and Twilight Loom now capture effect rank when casting finishes.
Training during windup improves the healing/damage/patient budget or armor
lifetime for that cast. Training afterward cannot repeat the heal or extend an
existing cohort. The mandatory caster heal, patient priorities, per-center
physical bursts, fractional healing caps and fixed cohort are unchanged.
Venom Thread retains its distinct source rule of re-reading current rank on
each poison callback. Stats, normal rank values and skill gates are retained,
with existing colorful original icons.

Mending Cascade's mana payment and cooldown still use the shared cast-start
specification; native carrier resource selection after mid-windup training is
not runtime-verified. Twilight Loom's costs and cooldown are rank-independent.
Existing native group ordering and armor-timer interpretation limitations remain.
Gameplay version 138 excludes older-rule replays; the tape container remains 9.

Regressions train E into ranks 2/3/4 during windup in a crowded patient group.
They check caster/hero healing, capped creep healing, exact patient count,
physical burst overlap and no repeat after later training. R tests train into
2/3 before release, upgrade again when possible, move a marked enemy away and
an unmarked enemy into the area, and verify the exact captured expiry. Both
paths reproduce their hashes after pending-cast restore. The new caster-healing
regression fails on the old rank snapshot and passes with this correction.

Release-rank validation passed: Veilbinder, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Frost Regent
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. No reference archive or extracted source is tracked.


## Venom Thread release-position follow-up — gameplay 145

A0NQ is the native AHtb carrier. Its HumanAbilityFunc entry authors
`Missilespeed=1300` and `MissileHoming=1`; its normal object ranks specify
0.01-second hero/nonhero stuns and no initial damage. NE4 separately starts
the one-second poison timer and initial slow at spell effect, while ND4 reads
current learned rank on later callbacks. Neither poison event waits for the
native carrier to arrive.

The existing planar homing adapter now initializes the carrier's origin and
position from the caster when the windup successfully releases. Previously it
retained the cast-start position, so displacement during the 0.3s windup could
make the interrupt arrive too early or too late. The poison clock, staged slows,
eight damage pulses and live periodic rank lookup are unchanged. Normal mana,
cooldown, stats and learning gates retain the map's values. The distinct names
and existing colorful original Venom Thread painting are reused.

This fixes the adapter's launch position, not a newly measured native missile
launch-height, animation offset or substep/event-order simulation. Its existing
30ms movement and arrival quantization remain. Gameplay version 145 rejects
older-rule replays; the tape container remains 9.

The new regression fails on the old cast-start launch position. At all four Q
ranks it displaces the caster toward/away from the target during windup, checks
no early release or mana spending, verifies the release point and first travel
step, then checks exact adapter arrival, the independent first poison callback,
and pending-cast snapshot/hash reproduction.

Release-position validation passed: Veilbinder, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks, Nightveil and Frost
Regent (13 modules), plus the native GotA build. The archive SHA-256, A0NQ's
AHtb/1300/homing/0.01s fields, NE4's independent poison timer and embedded guide
synchronization were verified. No reference archive or extracted content is tracked.


## Independent armor helpers and cleanup — gameplay 151

NG4 uses two different AIde abilities: A0NW supplies +1/+2/... armor and
A0NU supplies -1/-2/... armor, with forty authored levels each. The two signs
can coexist. Initial TQI adds the relevant helper; later callbacks call only
SetUnitAbilityLevel. Thus a new cast does not reset an existing helper's level
on addition, and periodic callbacks cannot recreate a missing helper.
The old port kept one signed scalar and overwrote it for each active cast,
so opposing Twilight Loom casts incorrectly replaced one another.

Veilbinder now keeps positive and negative helper levels separately and sums
them for armor. The existing fixed cohort, initial one-point application,
one-second ramp, normal 12/18/24s lifetimes and level-forty cap remain. This
retains the established initial-evaluation/counting adapter; no new measurement
of native GetTriggerEvalCount/event priority is claimed.

NF4 removes **both** helpers from each living marked hero at cleanup, including
the other cast's helper. Later periodic level changes cannot re-add them. For
a dead marked hero, NF4 invokes RUI separately for both IDs with **5.1 seconds**;
RQI removes whichever of those abilities is present at that later deadline.
GotA retains the shared deadline as one removal record for the two IDs. If a
hero revives or receives fresh helpers first, that pending cleanup still runs.
Overlapping removal records stay independent and participate in replay hashes.

These are permanent native armor abilities rather than dispellable buffs.
Their levels survive supported death/respawn/buyback and execution's buff
cleanup; grave protection and movement slows still clear normally. Periodic
armor changes skip corpses, retaining their last level until revival, a later
callback, or cleanup. Net-zero positive/negative levels still hash separately
because future add/set/remove operations depend on which helpers exist.

Ordinary callbacks resolve on the existing 30ms clock with stable cast order;
quantization, collected combat, exact native simultaneous-event ordering and
removed-handle/category exceptions remain adapters. The original cohort and
visibility rules, stats, mana, cooldowns, learned-rank gates, names and colorful
icons are unchanged. Gameplay version 151 rejects older-rule replays; the tape
container remains 9. The downloaded archive and raw extracts remain ignored.

Regressions cover all R ranks, opposing and staggered casts, retained independent
levels, shared cleanup, no spontaneous helper recreation, corpse grace periods,
early revival and delayed removal of fresh helpers, actual execution/death/
buyback, independent helper/deadline hashes and snapshot reproduction.

Armor-helper validation passed: Veilbinder, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks, buybacks, Iron Guardian,
Grove Sentinel and Frost Regent (15 modules), plus the native GotA build.
The opposing-helper regression failed on the previous scalar implementation.
Archive SHA-256, signed AIde rows, NG4/NF4 and RUI/RQI paths and embedded guide
synchronization were verified. No reference map or extracted content is tracked.


## Repeatable object, script and live armor audit

Run `python3 games/gods_of_the_arena/tools/audit_veilbinder_spells.py`.
The authoring tool verifies the reference archive SHA-256, compiles current
GotA content and isolated ultimate casts, and performs **331 checks across
15 normal ranks**. It compares A0NQ/A10L/A0OR/A10Q costs, cooldowns, ranges,
cast points, active flags and unlock gates. Normal-rank binary carrier
overrides are rejected for investigation; A10Q's unrelated fourth-rank
modifications are excluded.

Selected script expressions supply ND4's poison damage multiplier, NP4's
five-second damage-handler lifetime, N44's healing amount and additional
patient budget, and NV4's normal ultimate lifetime. Physical poison pulses
and healing bursts retain their current damage classifications. The poison's
0.01-second carrier interrupt and the Channel carriers' 0.98 art durations
are not substituted for the scripted effects.

All forty levels of both A0NW and A0NU are checked, resolving exact-level
Idef binary overrides over explicit SLK cells. Missing or ambiguous values
and unknown override fields/types/columns fail rather than guessing. Real
Twilight Loom casts at all three ranks record allied and enemy armor at every
whole-second boundary, including initial application and final removal.
The samples compare against the corresponding resolved signed helper values,
using the existing 30ms/counting adapter. This proves the current adapter's
progression, not original Warcraft callback phase or native event priority.

The tool does not execute the complete reference script, prove targeting,
poison stages/live-rank lookup, dispel rules or overlapping helper cleanup,
or authenticate every extracted record against the archive. Dedicated
functional tests and the limitations documented above remain necessary.
Its live samples cover normal ultimate lifetimes, while levels beyond those
lifetimes receive table checks only.

Validation passed: 331 audit checks, the Veilbinder functional module and the
shared 482-check hero/stat/name/unlock audit. In-memory mutations exercised
32 mismatch rejections, including compiled fields, live armor, script values,
SLK/helper overrides, gates, missing spells and unsupported normal overrides.
Existing unused fourth-rank ultimate modifications were correctly excluded.
The reference files were not modified. No gameplay rules, icons or replay
versions changed. The downloaded map, extracted source and generated audit
artifacts remain ignored and untracked.
