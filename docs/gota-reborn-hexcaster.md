# Hexcaster: normal 6.78c transformation caster

The approved Lion mapping becomes **Hexcaster**, class ID 14, with **Riftspikes**,
**Critter Curse**, **Aether Leech** and **Soul Rupture**. This completes the
approved fifteen reference identities: 15 draft choices / 60 core abilities,
with ten match seats. This describes core ports, not full native-engine parity.
The original core port used gameplay version 107; release-aim parity uses 108; replay container remains 9. Existing IDs are preserved.
The hero currently reuses Polyworld's own Warlock model and portrait.

## Authority and source traces

All authored numbers come from the ignored `tmp/dota-6.78c/DotA v6.78c.w3x`,
SHA-256 `ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
Raw map/script/object exports, terrain and reference assets remain outside git.
Functional rules are independently implemented with our generator and own art.
This covers normal ranks; Scepter, extended ranks and later-patch kill stacks
are excluded.

The active hero is **UC18**, with A0X5, A0MN, A02N and A095. UnitBalance,
UnitWeapons, UnitData, UnitAbilities and CampaignUnitFunc supply its stats.
EP4/O11/IS1/IN1/IK1/IY1/IW1 supply the scripted spike wave and landing path.
A0X6's binary overrides supply the zero-damage landing stun helper.

| Property | Reference value |
| --- | --- |
| Strength | 16 + 1.7 per level |
| Agility | 15 + 1.5 per level |
| Intelligence, primary | 22 + 3 per level |
| Base HP / HP regeneration | 150 / 0.25 per second, before strength |
| Base attack | 19 + 1d7, plus intelligence; level-one 42–48 |
| Attack interval / point / backswing | 1.7 / 0.43 / 0.74 seconds |
| Cast point / backswing | 0.3 / 0.51 seconds |
| Range / projectile speed | 600 / 900 Warcraft units per second |
| Movement / turn rate / collision | 290 units per second / 0.5 / 24 |
| Day / night sight | 1800 / 800 |
| Level-one / level-25 HP | 454 / 1214 |
| Level-one / level-25 mana | 286 / 1222 |
| Level-one / level-25 average attack | 45 / 117 |
| Level-one armor | 1.10, from agility and the shared offset |

All three ordinary skills train at **1/3/5/7**; ultimate at **6/11/16**.
E uses the existing third-slot enum named PassiveAbility but is an **active**
channel, with mana cost and cooldown. Hero levels grant attributes/attack damage,
not generic spell amplification. Native turn/backswing timing remains shared
engine work, rather than a new native animation implementation.

## Riftspikes — Impale, A0X5 and scripted O11 path

A0X5 supplies **500 cast range**, **12s cooldown**, and mana
**100/120/145/170**. It accepts point and unit orders; a visible allied unit
may supply a direction without being an enemy victim. Its ANcl target type is
unit-or-point. EP4 fixes the endpoint **700** Warcraft units from the caster,
regardless of how close the selected point was, and supplies damage
**60/130/200/260**, post-landing stun **0.5/1/1.5/2s**, airborne interval **0.52s**,
radius **150**, and wave speed **1600**.

O11's repeating callback is **0.0625s**. IS1 advances exactly 100 units per
callback, sampling circles centered at 100, 200, …, 700 units. It is not a swept
capsule and has no circle at the origin. The last circle can reach 850 units.
A per-cast hit group prevents repeated lifts by the same wave. UWI/IN1 exclude
allies, buildings, most ancients, dummy categories and magic-immune victims.
Fog visibility is not required for the ground wave.

EP4 reads the caster and selected unit locations at spell effect. Pending unit
orders now retain their selected actor through the windup and resolve its live
position at release; ground orders retain their fixed point. Both recompute the
ray from the caster's actual release position, so non-order displacement during
the windup does not leave a stale ray. A coincident aim uses positive x, matching
the zero-angle convention for the source's `Atan2(0,0)` expression. After release,
the selected actor is no longer tracked: moving out of the ray can evade it.
The existing targeted-windup adapter cancels dead/unavailable or no-longer-visible
unit targets without spending mana, charge or cooldown. Native visibility and
target-loss event priority has not been measured in a live 1.26 client; the source
script defines release geometry, while this validation uses GotA's shared
unit-target casting rule.

IK1 pauses each victim and schedules 26 callbacks over 0.52s. IY1 unpauses on
the final callback, deals magical damage through MQI type 1, and issues the
zero-damage A0X6 stun helper. Rank mapping is 2/4/8/12; binary overrides confirm
0.5/1/1.5/2s stun. Damage therefore happens **on landing**, not on contact.
Released waves and landing effects survive caster death. Gaining immunity during
flight blocks landing damage and the subsequent stun, but does not undo the
already-started airborne pause.

GotA adapts that pause as an independent airborne action/movement disable,
reported through existing stun observation fields, followed by a normal stun.
Ordinary dispels cannot free the airborne phase. The wave-contact plus airborne deadline now rounds once to the existing 30ms
clock; the following stun duration retains its own quantization. See the
gameplay-160 phase follow-up below. The visual-lift follow-up below adds the scripted height
curve. Native PauseUnit freezing of other buff timers, exact landing-helper
missile priority, overlapping native pauses, special invulnerability/group-preseed
rules and ancient categories are not fully reproduced. The status model does not pretend that every stun is a
native unit pause.

## Critter Curse — Voodoo, A0MN / AOhx

The row supplies **500 range**, **15s cooldown**, mana **125/150/175/200**,
and duration **1.75/2.5/3.25/4s**. DataA=99 is the native level limit, not its
movement speed. Its critter lists include nech/nalb/nvul/nsno/nsha/npng/nshw/npnw;
the map's UnitBalance rows give these critters **100 base movement speed**.
The target retains its own HP, armor, mana and supported resistance/aura effects.
`PolymorphedUnitsBestowAuras=1` is explicit in the map's gameplay constants.

The supported transformation disables ordinary attacks, spells, item use and
Nightveil's evasion, cancels channels, and replaces base movement with 100 before
existing bonuses/slows and movement limits. Victims can still walk. It preserves
reactive skills and auras instead of introducing a blanket modern passive break.
Magic immunity blocks/removes the curse; supported dispels remove it. Combat XP
is suppressed for transformed heroes while gold still pays. GotA's explicit
end-of-game god XP award remains a separate game rule.

Supporting native interpretation: [legacy Hex behavior](https://dotasecrets.wordpress.com/2009/03/26/hexvoodoo-the-critters/).
That supports behavior categories, not replacement numeric values. The adapter
uses the longest supported overlapping curse deadline; native morph priority,
illusion destruction, passive/item-specific exceptions, exact XP-pausing rules,
buff-timer freezing and model/sight replacement are not fully reproduced.
The initial port kept the visible unit’s own project model. The visual-form
follow-up below now supplies an original three-dimensional critter form. Transformed lane creeps continue their
lane navigation; transformed neutrals move home using GotA's existing paths.

## Aether Leech — Mana Drain, A02N / AHdr

A02N supplies **850 cast range**, **1200 tether range**, **four seconds**,
**10 mana cost**, and cooldown **20/15/10/5s**. DataB and DataE are
**5/10/15/30 mana per transfer**; DataC is **0.25s**, yielding
**20/40/60/120 mana per second**. The map's own ability tooltips confirm that
interpretation. Normal full-duration transfers total 80/160/240/480 mana, limited
by the target's mana and receiving capacity. These are sixteen quarter-second
pulses, rather than the later 0.1-second cadence.

The native row also authors DataH=1 and DataI=3. The inherited siphon interpretation
used here permits **one extra maximum-mana pool** (2× normal total capacity),
then decays excess at **3 mana/s** after channeling. Normal restoration preserves
existing excess instead of silently clamping it. The implementation transfers
only what the recipient can accept, so a capped recipient does not destroy
additional enemy mana. It keeps normal maximum mana unchanged. The HUD's bar
already clamps its fill while displaying the actual mana amount.

This is an explicit native-engine interpretation, with supporting
[original Blood Mage siphon documentation](https://classic.battle.net/war3/human/units/bloodmage.shtml)
and [drain lifecycle/field analysis](https://saschb2b.github.io/open-work-work/docs/games/warcraft-3/drain-channel-pulses/).
Exact 1.26-era excess-cap/decay/event parity has not been measured against a live
reference client and remains unverified. Field values come from A02N; the
interpretation is not represented as a newly extracted JASS formula.

Orders, stun, silence, transformation, airborne pause, taunt and caster death
interrupt the channel; target death, immunity and exceeding the tether range
also end it. Cast release spends the cost once, without refunds on interruption.
The existing channel field serves both bot interfaces. [Gameplay 192](gota-reborn-unit-mana.md)
adds siphoning and resource observations for the four ported neutral caster pools.
Unmigrated unit mana pools and illusions remain part of the unit-category migration. Native
illusion destruction, ethereal amplification (`DrainUsesEtheralBonus=1`), initial
pulse priority and visibility-update behavior remain outside this adapter.

## Soul Rupture — Finger of Death, A095 / AOcl

A095 supplies **600/725/850 magical damage**, range **900**, mana
**200/420/650** and cooldown **160/100/40s**. DataB=1 means one target; its chain
area/reduction fields do not turn it into an area spell. EU4 rejects immune
targets at cast start. It has no normal-kit kill counter or permanent damage gain.
No binary override replaces these normal ranks.

The native chain base adds a quarter-second initial effect delay after the
hero's 0.3s cast point. The adapter uses that inherited delay, supported by
[native chain damage-delay tests](https://www.hiveworkshop.com/threads/non-projectile-unit-targeted-damaging-ability-with-no-side-effects.346689/).
The source values are not replaced with modern damage/costs. Immunity still
blocks impact damage, and caster death after release does not cancel it.
Native spell-block, special invulnerability and exact timer ordering remain
shared engine limits. Scepter's separate ability is excluded.

## Original art and validation

Four original colorful 128×128 RGBA ability paintings, descriptions, prompt
provenance, CC0 notices and manifest hashes are stored in `polyworld_art/abilities/`
(art commit `715924a`).
The character model/portrait remain shared project assets pending bespoke art.

`test_hexcaster.nim` covers source stats, draft selection, all skill gates,
sampled-circle timing/range, landing damage, immunity before/during flight,
ordinary dispel of the helper stun, caster death, transformation duration,
attack/spell/item rejection, movement, evasion and retained aura/resistance,
all quarter-second transfer ranks, tether breaks, interruption, empty targets,
excess capacity/decay, delayed burst, world snapshots/hashes, real cast costs,
walking while transformed, channel stop and actual excess regeneration behavior.
It also checks that a transformed hero receives gold but no combat XP from an
already released killing spell.

Both reference policies explicitly handle the zero-damage curse and siphon.
The siphon selects visible enemy heroes with mana rather than a manaless creep;
team-relative puller coordinates are converted before range comparison. Roster,
policy, combat, replay, networking and native frontend checks accompany the port.

Validation completed: 43 relevant test modules and the native GotA build pass.
Scoped art dimensions/color, contact-sheet inspection, manifest hashes, unchanged
catalog coverage and LFS checks pass. The reference archive hash is unchanged
and no map/archive/raw extract is tracked.

The release-aim follow-up reproduces a moving-target miss before the fix and
adds regressions for unit tracking, allied direction targets, fixed ground aims,
caster displacement, coincident aims, no homing after release, target-loss
cancellation without resource spending, and pending-cast snapshot/hash replay.
It reuses the existing colorful Riftspikes icon and preserves the map's ranks,
damage, range, timing and costs.

Follow-up validation: 10 affected test modules and the native GotA build pass.
The new moving-unit regression fails on the original implementation and passes
with release-time geometry. Gameplay version 108 excludes older-rule replays.


## Victim-death landing follow-up — gameplay 125

IK1 stores the lifted victim through JYI. JWI reads that retained handle without
a death check, and IY1 keeps its timer until the landing callback, where it calls
MQI and IW1 before JVI clears the handle. The source does not cancel a pending
landing when its victim dies. Previously updateHexMechanics discarded the
pending impact on the first dead frame, losing the landing hit if that same
unit revived before the deadline.

Pending landings now survive death while the unit remains in the world. Dead
units receive no airborne action lock. An early revival receives the remaining
airborne interval, then the original rank's damage and stun at landing. A unit
still dead at the deadline receives neither damage nor control, and the callback
is consumed, so a later revival receives no stale hit. Actually removed units
are discarded. This preserves the existing 0.52s flight and 30ms timing adapter;
it does not claim native death-animation, PauseUnit, resurrection-item, or
helper-projectile priority parity.

Stats, mana, cooldowns, skill ranks and unlock levels are unchanged. The existing
four colorful original ability paintings are reused. Gameplay version 125
excludes older-rule replays; the tape container remains 9.

Regressions cover all four ranks for both hero and creep recipients, death and
early revival, no damage before landing, damage and stun on landing, exact
snapshot/hash reproduction, remaining dead through the deadline, later revival,
and removal of a recipient. The retention regression failed on the old code.

Follow-up validation passed: Hexcaster, content, base, spells, abilities, replays,
host, controls, tooltips, observations, attacks and Veilbinder (12 modules),
plus the native GotA build. The downloaded archive SHA-256 is unchanged, its
archive/extracts are ignored and untracked, and the embedded guide matches its
Markdown source.


## Wave release-rank follow-up — gameplay 128

EP4 runs at spell effect and reads the caster's learned A0X5 rank. It chooses
60/130/200/260 damage and 0.5/1/1.5/2s landing stun, then passes those fixed
values to O11. IS1/IN1 carry them into each IK1 lift; IK1 stores the damage and
stun for IY1 to read on landing. Neither later wave contacts nor landing callbacks
re-read the caster's learned rank.

The port now captures Riftspikes' effect rank at release instead of at the start
of windup. Legal training during casting improves the released wave. Training
after release does not change even its farther victims or pending landings.
The existing sampled circles, 0.52s flight adapter, release geometry and
victim-death handling remain intact. Stats, normal rank values and unlocks
are unchanged. Existing colorful original ability art is reused.

This establishes scripted effect rank. Mana payment still uses GotA's shared
cast-start specification. The native carrier's cost selection when trained
mid-windup is not runtime-verified, so this follow-up makes no parity claim for
that separate engine behavior. Gameplay version 128 excludes older-rule
replays; the tape container remains 9.

Regressions use legal skill-training commands during windup into ranks 2/3/4,
followed where possible by another upgrade after release. A nearby hero and a
far creep are lifted by different samples, retain the release rank, and receive
the correct damage and stun only on their respective landings. The regression
fails on the old rank snapshot and passes with this change. Pending-cast
restore/hash replay reproduces the complete result.

Release-rank validation passed: Hexcaster, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Nightveil
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. No downloaded map or extracted source is tracked.


## Riftspikes visual lift follow-up

IY1 writes fly height `375 - (callback - 13)^2` for callbacks 1–25, then
restores the default height on callback 26. IK1 schedules those callbacks
at `0.02 / 0.52 × airborne duration`; the ordinary 0.52s path therefore
uses 20ms callbacks. The peak is 375 reference units. This is the local
map's authored curve, not a replacement physics trajectory.

GotA now renders that lift for living hero and creep victims during the
existing airborne phase. A pure query originally derived the phase from the retained landing deadline.
The gameplay-160 follow-up below retains the scheduled contact phase directly,
using the established 30ms simulation quantization. Models,
health/name labels, selection and picking volumes, attached effects and action
camera subjects share the lifted render point. Previous/current visual poses
include lift so the existing interpolation also smooths vertical motion.
Simulation positions, navigation, collision, target coordinates, vision, pause
length, landing damage and stun are unchanged. No new simulation state or
replay rule version is needed; gameplay remains 149 and the tape container 9.

Dead victims render without lift. An early revival resumes the retained flight
phase until its existing landing deadline. Overlapping visual flights use the
latest registered flight's pose; this is a deterministic presentation adapter,
not a reproduction of native overlapping PauseUnit/fly-height event priority.
GotA uses its own grounded models and restores their baseline render height;
the source's MWI-excluded proxy forms, native default hover offsets and exact
substep/render timing remain outside the current actor model.

All authored stats, spell names, learning gates, normal-rank damage and original
colorful ability paintings remain unchanged. Tests sample the authored curve
at each 30ms step for all four Q ranks, verify unchanged simulation positions
and landing damage timing, and cover ordinary creeps, death, early revival,
landing reset, overlapping presentation and snapshot reproduction.

Visual-lift validation passed: Hexcaster, content, base, spells, abilities,
replays, host, controls, tooltips, observations and attacks (11 modules), plus
the native GotA build including the renderer changes. Archive SHA-256,
IY1's curve/reset and IK1's timer were checked against the download; embedded
guide text matches its manifest mirror. No reference archive or extracted
content is tracked. Native screen rendering has not been manually inspected.


## Critter Curse visible form — gameplay unchanged at 157

A0MN inherits AOhx. Its normal-rank DataD lists include `nsha,npng`, so a
penguin is one of the map-authored critter categories. This identifies a
supported visual category; none of its reference meshes, textures, animations
or sounds are imported. The existing 100-base-movement transformation and
1.75/2.5/3.25/4-second durations are unchanged.

Critter Curse now renders living transformed heroes and creeps as an original
faceted spell-penguin, generated in `critterforms.nim`. Purple/violet body,
turquoise breast and amber beak/feet keep it readable with the game's colored
spell art. This geometry is dedicated under CC0-1.0; its only inputs are the
source code's authored ellipsoid parameters and palette. Code follows the
repository's code license. It needs no new downloaded or packed model asset.
The existing colorful Critter Curse icon is reused.

The render model and static pose are shared by scene drawing, shadows,
reflections, selection outlines and triangle picking. Heroes and creeps return
to their own model when the modeled curse expires, is removed by immunity or
is cleared; dead units use their own death appearance. Sword trails are cleared
while transformed. The same form is used for all supported victims, without
hero-level or neutral-leader visual enlargement.

This is a presentation adapter: one species instead of the native critter
selection rules, a static pose without a rig/walk animation, and a project-chosen
0.85-tile display height. It does not change unit identity, collision/body size,
coordinates, target eligibility, HP/mana, armor, skills, movement rules, clocks,
sight, RNG or replay state. Native critter sight/animation/morph priority and
other previously documented engine gaps remain. Gameplay stays 157 / container
9; existing replay hashes remain applicable.

The authoring export uses the exact runtime geometry:

```sh
nim c -r games/gods_of_the_arena/tools/export_critter.nim output.glb
```

Checks cover outward triangle winding, normals/UVs, bounded geometry size,
static-model triangle picking, living/dead/expired forms, all four actual curse
ranks on heroes/creeps, immunity removal, snapshot restoration and unchanged
state hashes. The GLB was exported and its rendered preview visually inspected.
Full in-match rendering has not been manually inspected.

Visual-form validation passed: critter forms, Hexcaster, content, replays,
observations, controls and tooltips (seven modules), plus the native GotA build.
Archive SHA-256 and A0MN’s normal-rank `npng` entries were verified; embedded
guide matches its Markdown source. The exported GLB and preview remain ignored
local review artifacts; no downloaded map or extracted source is tracked.


## Wave-contact and landing phase — gameplay 160

O11 schedules wave samples at 0.0625-second intervals. EP4 passes 0.52 seconds
to the airborne helper, and IK1's `0.02 / 0.52 × duration` callback reaches
IY1's landing branch on callback 26. For normal ranks, a victim first contacted
by sample N therefore has a scheduled landing at `N × 62.5ms + 520ms` after
wave release.

The earlier adapter rounded the contact to a simulation step, then added a
separately rounded 520ms flight. It scheduled the first landing at release +
630ms instead of rounding the combined 582.5ms deadline to release + 600ms.
The same extra 30ms affected all seven normal wave samples.

Each impact now retains its scheduled contact tick and sub-tick phase in half-
milliseconds. The landing deadline rounds the combined source intervals once.
The airborne lock lasts only until that deadline. The visible IY1 curve uses
the same contact phase, rather than reconstructing a fresh start by subtracting
an already-rounded duration from the landing deadline. Damage, visible landing
and post-landing stun thus share the corrected clock. For the first sample,
the peak is observed 330ms after release instead of 360ms.

An overdue wave callback uses the current published actor positions as before.
If its landing deadline is already due, it resolves the landing immediately
instead of inventing a fresh 520ms pause. This does not reconstruct historical
positions, native callback priority, nested pauses or historical floating-point
timer drift. The source-authored intervals are represented on GotA's 30ms
clock; exact Warcraft runtime event ordering remains an adapter.

New phase fields participate in existing impact hashing and snapshot copies.
Gameplay version 160 excludes older-rule replays; tape container remains 9.
Hero stats, damage, radius, distance, costs, cooldowns, rank gates, original
names, colorful icons and the procedural critter form are unchanged.

The new deadline regression fails before the fix and passes for every rank and
all seven samples. It checks no early damage, exact landing damage, contact
phase fields, phase-sensitive hashes, independent restore/replay and overdue
landing idempotence. Existing curve tests now sample the same authored formula
from the retained contact phase. The synthetic overlapping-flight fixture
explicitly supplies its contact time; corpse/revival and overlap tests retain
their original lifetime rules.

Phase validation passed: Hexcaster, critter forms, Frost Regent, Veilbinder,
content, base, spells, abilities, replays, host, controls, tooltips, observations
and attacks (14 modules), plus the native GotA build. Archive SHA-256 and the
O11/EP4/IK1/IY1 timing chain were rechecked; embedded guide matches Markdown.
The downloaded archive and extracted source remain ignored and untracked.


## Repeatable object, script and live-transfer audit

Run `python3 games/gods_of_the_arena/tools/audit_hexcaster_spells.py`.
The authoring tool verifies the reference archive SHA-256, compiles current
GotA content and isolated mana-drain casts, and performs **179 checks across
15 normal ranks**. It compares A0X5/A0MN/A02N/A095 costs, cooldowns, cast points,
ranges, rank gates and active flags. Unsupported normal-rank binary overrides
on those carriers fail for investigation. Unused fourth-rank ultimate fields
are excluded.

Selected EP4 expressions supply Riftspikes' damage, landing-stun duration and
nominal airborne duration. Critter Curse's duration and Soul Rupture's normal
damage come from their carrier rows. A02N supplies the channel duration,
per-transfer drain and receipt fields and interval, which derive the displayed
mana-per-second rate without treating transfer amounts as per-second amounts.

Real Aether Leech casts use recipients and casters with ample mana/capacity,
advance only spell processing, and record both target loss and caster receipt
at the first quarter-second boundary and full channel duration. These eight
samples cover all four ranks, verify equal transfer in both directions, and
exclude the initial ten-mana payment from receipt. The fixtures intentionally
exclude ordinary regeneration, interruption, cap pressure and excess decay.
Those behaviors retain their dedicated functional tests and existing native
siphon interpretation rather than being newly proved by this probe.

The tool resolves the four normally selected A0X6 landing-helper levels as
described below. It does not reproduce wave contact/landing phase, prove native
transformation/siphon behavior or establish full target eligibility and event ordering. It compares nominal flight duration,
not the composed contact-plus-flight deadline. Selected expression matching is
not full script execution; extraction provenance and arbitrary override resolution
remain outside scope. Existing original colorful icons and the procedural critter
form are reused.

Validation passed: 150 checks, the Hexcaster functional module and the shared
482-check hero/stat/name/unlock audit. In-memory mutations exercised 28 mismatch
rejections covering compiled fields, transfer outcomes, script values, object
records, gates, missing spells and unsupported overrides. A changed unused
fourth-rank ultimate field was excluded. Reference files were not modified.
No gameplay rules, art or replay versions changed. The map, extracts and generated
audit artifacts remain ignored and untracked.


## Landing-helper audit follow-up

The repeatable audit now follows IW1's IZ1 duration lookup and helper assignment.
IZ1's ordered thresholds map EP4's normal 0.5/1/1.5/2-second stun values to
A0X6 levels 2/4/8/12. Its narrow parser rejects unsupported branch expressions
rather than guessing. Exact-level binary ahdu/adur/Htb1/amcs/acdn overrides
supersede explicit SLK cells, with duplicate or unexpected numerical override
metadata rejected. The existing zero-valued blank damage/cost/cooldown cells
in this AHtb helper are interpreted as zero; missing durations fail.

The selected helper levels now verify both hero and nonhero stun duration,
zero extra damage, zero mana and zero cooldown, alongside the existing compiled
spell comparisons. Unrelated helper levels and target-category strings are not
numerically interpreted. This is source reconciliation for the normal kit,
not execution of Warcraft's native helper projectile or a generic inheritance
resolver. Wave geometry, composed landing phase, native immunity, overlapping
pauses and event ordering retain the documented adapters and functional tests.

The audit now passes 179 checks (29 added). Twenty-three in-memory negative
cases reject changed helper fields, duration mapping, duplicate overrides,
wrong override columns, unknown fields and wrong helper code. A separate parser
check rejects a changed comparison operator without touching reference files.
Positive checks prove binary precedence over a misleading rank-four SLK cell
and exclusion of an unused helper rank. Hexcaster's functional module and the
shared 482-check roster audit also pass. Gameplay values, distinct names,
original colorful icons and replay versions are unchanged; the authoritative
archive and extracts remain ignored and untracked.
