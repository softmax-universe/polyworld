# Stormbound Knight: normal 6.78c melee kit

The existing Vanguard Knight identity is now displayed as **Stormbound Knight**.
Its reference is the user-approved Sven mapping. Hero enum ordinal 0 and ability
IDs remain stable; Q/W/E/R now contain Thunderbrand, Sweeping Edge, Rallying Cry,
and Titan's Might. Existing original character assets remain in use.

## Source and derived stats

The local map and SHA-256 recorded in `AGENTS.md` are authoritative. Source
records are `H001` and its transformed `H0CQ`, with matching attributes,
weapons and movement. `UnitBalance`, `UnitWeapons`, `UnitData`, `UnitAbilities`,
ability SLK data, binary ability overrides, normal-mode scripts and the shared
map constants were inspected. No extracted source or reference art is tracked.

| Property | Source-derived implementation |
| --- | --- |
| Primary attribute | Strength |
| Strength | 23 + 2.7 per level |
| Agility | 21 + 2.0 per level |
| Intelligence | 14 + 1.3 per level |
| Level-one HP / mana | 587 / 182 |
| Level-25 HP / mana, without training or items | 1803 / 585 |
| Level-one attack damage | 30 + 1d3 + 23 = 54–56 |
| Level-one armor | 1.94 from the shared map attribute rule |
| Movement | 295 Warcraft units/second, without automatic level growth |
| Melee range / collision | 128 / 24 Warcraft units |
| Base attack time / attack point | 1.7 / 0.4 seconds, modified by agility |
| Cast point / turn rate scalar | 0.3 seconds / 0.6 |
| Day / night vision | 1800 / 800 Warcraft units |
| Base HP / mana regeneration | 0.25 / 0.01 per second, plus shared attribute regeneration |

Terrain remains one tile per 128 Warcraft units. Simulation coordinates retain
Q16.16 tiles and the existing world-coordinate adapter. Shared level cap is 25;
normal skills learn ranks at 1/3/5/7, ultimate at 6/11/16. Players spend points;
these are eligibility gates, not automatic learned ranks. Ordinary hero levels
do not amplify spell damage. Full shared XP details and optional Innate Potential attribute training
are in [the leveling notes](gota-reborn-leveling.md).

## Four independently implemented abilities

| Slot and new name | Traced records | Normal ranks |
| --- | --- | --- |
| Q: Thunderbrand | A190; projectile and impact script paths | 100/175/250/325 magical area damage; 140 mana; 15-second cooldown; 600 cast range; 1000 projectile speed; 280 blast radius; 2-second stun |
| W: Sweeping Edge | A01K, native ANca | Passive 20/35/50/65% attack damage splash; 300 cleave radius; no mana, charges or activation command |
| E: Rallying Cry | A2IS and its scripted hidden ability bundles | 4/8/12/16 armor and 12% movement for seven seconds; 925 ally radius; 25 mana; 36/30/24/18-second cooldown |
| R: Titan's Might | A1WH, H0CQ, A0WO and A0WM/A0WE/A0WN | +100/150/200% base/primary-attribute attack damage; 25-second duration; bonus activates after the scripted 0.31-second delay; 100/150/200 mana; 80-second cooldown |

Thunderbrand homes to its selected unit. All eligible enemies in the impact
radius receive the same damage and stun; allies and structures are excluded.
The script's 280 radius takes precedence over the channel ability's 255 UI
area field. Cast interruption before the release point spends no mana and
starts no cooldown. Replacing an order, stopping, silence, stun and death all
use the shared interruptible cast path.

Cleave is a circle positioned one radius ahead of the attacker toward the
primary victim, with collision reach included. It excludes the primary victim,
allies and structures as secondary victims, and ignores secondary armor.
Native engine shape and armor behavior are inheritance, rather than values
stored by the map: supporting descriptions are [this Warcraft engine probe](https://saschb2b.github.io/open-work-work/docs/games/warcraft-3/attack-damage/)
and the [Warcraft ability notes](https://liquipedia.net/warcraft/Cleaving_Attack).
These sources explain the native operation; map A01K supplies the percentages,
radius and target filters. A new actual melee-combat regression verifies the
passive triggers from a basic hit without a spell command.

Rally affects the caster and nearby living allied heroes and creeps. Armor
combines with defensive frost armor. Its percentage movement bonus combines
additively with the existing frost movement penalty. Titan's Might multiplies
the rolled base attack and whole primary attribute; flat item damage is added
afterward. Timed effects expire, clear on hero death/respawn, clone separately
and contribute to replay hashes. Cooldowns continue while the hero is dead.

## UI, bots, icons and verification

The passive is marked automatic in the HUD and cannot be armed or cast. Hover
cards explain the four mechanics, ranks and unlocks. The base bot skips the
passive, targets Thunderbrand at an enemy, and uses its two self buffs during
combat. The hosted base policy mirror is updated with the same source.

The four runtime ability icons are full-color 128x128 fantasy paintings,
published in `polyworld_art` commit `8e45952`, with CC0 provenance, descriptions,
hashes and Git LFS pointers. They replace the initial neutral glyphs from
`ec9483b`. Individual built-in imagegen prompts and color finishing are recorded
in `abilities/reborn_color_provenance.md`. No reference game's art was used.

Validation includes the dedicated Stormbound Knight tests, content, spells,
controls, progression, shared leveling, base bot, Frost Regent, drafts,
tooltips and replay tests, plus a native client build. Replay-event builds also
exercise the event path; an invalid old sacrifice event identifier was corrected
to the existing Death event. The original port used gameplay replay version 94; the projectile follow-up
uses 113. Tape format stays 9.

The current color paintings pass ability-art dimension, substantive-color and
matching-description checks. The complete square paintings were visually
reviewed at icon size; transparent-glyph padding is not applied. All nine new asset records and four staged LFS pointers were
verified, and `git lfs fsck` passed. The broader art checkout checks still have
pre-existing inventory discrepancies, oversized ignored temporary GLBs, and a
missing Pillow dependency for CharGen validation. The inventory discrepancy was
compared against HEAD and is unchanged by the new assets.

## Remaining engine parity limits

This ports the normal kit within GotA's current unit and item model, rather
than claiming a bit-exact Warcraft runtime. Durations/projectile travel use
GotA's 30ms clock (a two-second stun lasts 67 ticks). The subsequent [Duskwarden damage integration](gota-reborn-duskwarden.md)
preserves fractional cleave damage at 1/10000 HP precision.
The turn-rate scalar uses GotA steering. Native transformation visual timing,
dispels, spell block, illusions, spell immunity and special Warcraft target
categories are not fully modeled. Attribute Bonus training and reference item
stats remain separate migrations. All fifteen approved core hero kits have
since been ported; this does not establish complete engine or match parity.

## Scripted projectile follow-up — gameplay 113

HS3 registers HN3 on a repeating **0.035-second** timer and snapshots rank.
HN3 moves the projectile **1000 × 0.035 = 35 reference units** toward the
selected unit, then checks whether the new position is within one such step.
Arrival is therefore a post-movement check, not a 30ms native missile step.
The adapter now derives callback count from elapsed time since release,
resolving due callbacks on 30ms steps without accumulated interval drift.
A target 100 units away resolves on callback two (70ms, observed at 90ms).

JYI/JWI retain and retrieve the selected unit handle without a life filter;
HN3 likewise does not cancel for target death. Released hammers now continue
toward dead hero or creep actors and run HM3's area blast at that target's
current position. Dead targets take no damage, but eligible living neighbors
still receive the authored full damage and stun. Caster death also does not
cancel the released projectile. This does not permit beginning a new cast on
a dead target. Ironbolt's separately inherited projectile keeps its prior rule.

Target positions are sampled on GotA simulation steps; several callbacks
caught up in one step observe the same published position. Fixed-point vector
rounding, removed actor handles, native spell-block snapshot behavior and
historical callback ordering remain adapters, not asserted Warcraft runtime
parity. No later-patch numbers or reference terrain/artwork are introduced.

The reference card and bot guide now show Stormbound Knight's actual renamed
kit, stats, costs and gates. Obsolete claims that Thunderbrand stuns for 0.5s
or that Titan's Might deals a damaging stun have been removed. Existing original
colorful icons remain in use.

Follow-up validation: the new flight regression failed on the old 30ms movement
path and passes at all four Q ranks. It checks no movement before the first
35ms callback, post-move arrival, a longer flight without interval drift, moving
targets, dead hero/creep targets, surviving neighbors, caster death and snapshot/
hash reproduction. Stormbound Knight, content, base, spells, abilities, replays,
host, controls, tooltips, observations and Ironbolt passed (11 modules total),
as did the native GotA build. The authoritative archive hash, script movement/
arrival ordering, card image paths and embedded guide were verified. Reference
archives and extracted source remain ignored and untracked.


## Hammer release-state follow-up — gameplay 130

HT3 dispatches HS3 on EVENT_PLAYER_UNIT_SPELL_EFFECT. HS3 reads the caster's
learned A190 rank and creates the projectile at the caster's current coordinates,
then stores the rank for HN3/HM3. HM3/HL3 use that saved rank for 100/175/250/325
area damage. The old port retained both position and rank from the start of
the 0.3s windup.

Thunderbrand now captures position and damage rank when casting finishes.
External displacement during windup changes the launch position; a legal skill
upgrade during windup changes the saved damage rank. Movement and training
after launch cannot relocate or strengthen that hammer. The 35ms callbacks,
post-move arrival threshold, dead-target tracking, 280-radius impact and fixed
two-second stun remain unchanged. Mana and cooldown are the same 140/15s at
all ranks. Source stats and skill gates are retained, with the existing colorful
original Thunderbrand icon.

Regressions train into ranks 2/3/4 while displacing the caster both toward and
away from its victim. They verify release coordinates/rank, no release-tick
movement, shortened and lengthened travel, no early damage, primary and nearby
enemy damage/stun, independence from later caster movement and training, and
exact pending-cast restore/hash replay. The new regression fails on the old
rank snapshot and passes with this correction. Gameplay version 130 excludes
older-rule replays; the tape container remains 9. Native disjoint, special
unit-category and event-priority limitations remain as documented above.

Release-state validation passed: Stormbound Knight, content, base, spells,
abilities, replays, host, controls, tooltips, observations, attacks and Frost
Warden (12 modules), plus the native GotA build. Archive SHA-256 and embedded
guide synchronization were verified. The reference archive and extracted
source remain ignored and untracked.


## Rally/ultimate rank timing follow-up — gameplay 139

HW3 reads learned A2IS rank on spell effect and selects one of four rank-specific
seven-second helpers for HV3 to apply to nearby allies. Rallying Cry now captures
that release rank instead of the windup's initial rank.

Titan's Might has a different source rule. HJ3 starts 0.31s and 25s timers at
release, but does not save the ultimate's rank. HY3 reads current learned A1WH
rank only when adding the damage helper at the first timer callback. The old
adapter enabled the rank saved when casting began. When the existing activation
delay reaches zero, the port now captures the currently learned ultimate rank.
Learning during windup or the activation delay can improve it; learning after
activation cannot change the existing helper. The original 25s clock is not
restarted. Delays retain the existing upward 30ms quantization.

Stats, rank values, eligibility gates, helper duration, damage formula, flat-item
ordering, purges and death handling are otherwise unchanged. Existing colorful
original icons are reused. Rally's mana cost and ultimate cooldown are rank-
independent. Shared cast-start resource specifications remain unchanged; native
resource selection for training during windup is not runtime-verified. Native
metamorphosis/death cleanup and event-ordering limits remain as documented.
Gameplay version 139 excludes older-rule replays; the container remains 9.

Regressions train Rally into ranks 2/3/4 during windup, checking allied heroes
and creeps exactly at the radius, exclusion just beyond it, and immutable rank
after later training. Real simulation tests train the ultimate into ranks 2/3
on the last step before activation, verify no early damage increase, correct
activation strength, no update after later training, and the unchanged expiry
clock. Both paths reproduce exact hashes after restore. The new Rally regression
fails on the old snapshot and passes with this correction.

Timed-buff validation passed: Stormbound Knight, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks, Veilbinder and Grove
Sentinel (13 modules), plus the native GotA build. Archive SHA-256 and embedded
guide synchronization were verified. No reference archive or extracted source
is tracked.


## Repeatable spell, helper-book and selected-script audit

Run from the project root:

```sh
python3 games/gods_of_the_arena/tools/audit_stormbound_knight_spells.py
```

The tool authenticates the map archive hash and performs **132 checks** across
all fifteen normal skill ranks. Active costs and cooldowns use A190/A2IS/A1WH;
H001's unit cast point supplies the ordinary windup. A01K supplies Sweeping
Edge's percentage and radius. All four skills' normal level gates are checked
against their carriers and the established inherited ordinary level skip.

Thunderbrand's damage formula and stun come from HL3, blast radius from HM3,
and nominal speed/motion interval from HN3 with HS3's timer checked for agreement.
The 280-unit script radius is checked instead of the carrier's 255 UI area.
Rallying Cry's book choices are read from HW3's rank branches, with its radius
and HV3's lifetime. The selected rank-one spellbooks supply authored armor and
movement helpers. Titan's Might's bonus follows the HY3-selected book's normal
rank entries to their damage helpers; duration is checked against both A1WH and
HJ3. A small real self-cast fixture captures the pending activation delay after
successful release and compares it with HJ3's 0.31s timer, rounded to eleven
30ms ticks. This is a pending-delay check, not a historical engine timing probe.

The common A1FE AIde row has no authored numerical armor field. The audit
compares the explicit rank-specific armor fields and does not independently
resolve that common helper's native default. A newly missing rank-specific
armor field is rejected. Native helper defaults, geometry, aura behavior,
dispel/death ordering and full script execution remain separate research/testing
requirements. The narrow script parser rejects unsupported forms rather than
executing arbitrary JASS. Normal-rank binary overrides require reconciliation;
unrelated extended helper/carrier ranks do not replace normal values. Archive
hashing does not independently authenticate every extract or resolve arbitrary
unit binary overrides.

Validation passed all 132 checks, the Stormbound Knight functional module and
the general 482-check roster audit. Twenty-nine negative checks reject changed
compiled values, helper values/book links, timer/damage expressions, missing
armor fields, unknown helper kinds, normal overrides and missing skills. An
irrelevant extended helper row is accepted. All negative inputs are in-memory
copies; the authoritative files are untouched. Intermediate source, binaries,
compiler cache and JSON remain under ignored tmp paths. No map, raw reference
export or reference art is committed. No stats, spell values, distinct names,
colorful icons or gameplay/replay version changed in this verification work.
