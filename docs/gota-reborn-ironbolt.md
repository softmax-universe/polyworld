# Ironbolt: normal 6.78c marksman kit

Crossbowman is now **Ironbolt**, using the approved Sniper mapping. Its enum
ordinal, own character model and portrait remain stable. The original port used
gameplay 97; field staging uses 116. Tape format remains 9.

## Reference authority

Use the local archive and SHA-256 in `AGENTS.md`. Records traced: Usyl unit
balance/weapons/data/abilities and unit function metadata; A064, A03S, A03U,
A04P; R005 range upgrade; A19F slow helper; normal script functions HO3 and the
Shrapnel timer path, and H63/H53 targeted vision. Binary ability overrides were
checked; these four normal abilities have no additional modifications.
No downloaded archive, extracted source or reference imagery is tracked.

| Property | Source-derived value |
| --- | --- |
| Strength | 16 + 1.7 per level |
| Agility (primary) | 21 + 2.9 per level |
| Intelligence | 15 + 2.6 per level |
| HP, level 1 / 25 | 454 / 1214 |
| Mana, level 1 / 25 | 195 / 1001 |
| Ordinary level-one damage | 13 + 2d4 + 21 = 36–42 |
| Level-one armor | 1.94 |
| Movement / base attack range | 290 / 550 Warcraft units |
| Base attack time / attack point | 1.7 / 0.17 seconds, modified by agility |
| Cast point / turn rate | 0.3 seconds / 0.6 |
| Attack projectile speed | 3000 Warcraft units/second |
| Day / night sight | 1800 / 1000 |
| Collision | 24 Warcraft units |
| Base HP / mana regeneration | Shared reference 0.25 / 0.01 per second, plus attributes |

## Distinct ability names and rules

| Slot / GotA name | DotA reference | Implemented numbers and mechanics |
| --- | --- | --- |
| Q / Splinter Rain | Shrapnel | 120 mana, 15s cooldown, 1800 range; 0.3s cast point, then 0.8s scripted delay; nine pulses at one-second intervals, 12/24/36/48 magical damage each; 425 search radius; buildings take one third; 15/20/25/30% movement slow refreshed for 2s; point vision radius 360 for 9.4s after release |
| W / Vital Bolt | Headshot | Passive, nominal 40% chance; 15/40/65/90 bonus physical attack damage and 0.25s stun; travelling attack retains bonus and stun; excludes buildings and allied denies |
| E / Farwatch | Take Aim | Passive +75/150/225/300 range, yielding 625/700/775/850 total basic attack range |
| R / Final Verdict | Assassinate | 355/505/655 magical damage; 175/275/375 mana; 20/15/10s cooldown; 2000/2500/3000 range; interruptible aim then homing missile; 0.01s stun |

Q/W/E ranks become eligible at **1/3/5/7**, R at **6/11/16**. Players spend
skill points. The shared level-25 cap and XP curve apply. Damage depends on
ability rank, with no generic hero-level amplification.

Q reads its rank at the first real pulse, matching the script's delayed rank
lookup. Each cast has its own fixed area and nine-pulse counter; moving out
avoids later pulses, entering is permitted, and caster death does not remove
the field. The movement debuff refreshes rather than adding a second copy of
the same buff. Protected structures remain protected.

R's object casting times are 1.7/1.65/1.5 seconds. Adding the unit's 0.3-second
cast point yields 2/1.95/1.8 seconds before release. The inherited AHtb function
metadata specifies a homing 1000-speed missile. Supporting Warcraft engine
context for additive casting time is documented in
[this engine discussion](https://www.hiveworkshop.com/threads/cast-point-and-backswing-point.265781/).
Changing orders, stun, silence or death before release cancels without spending
mana or starting cooldown. After release the projectile follows its original
living target and survives caster death. Target surroundings are revealed while
aiming, with cancellation/death stopping that source.

## Explicit remaining limits

A03S delegates Bash probability to Warcraft, not a map script. GotA currently
uses linear progressive chances with coefficient 0.201547, mathematically
calibrated to the map's nominal 40%. The exact historical Warcraft coefficient,
initialization, attack-start versus release bookkeeping, and miss interactions
remain **unverified**; this is not a claim of bit-identical native RNG. The
progressive-chance mechanism itself is supported by
[Warcraft engine research](https://warcraft3.info/articles/252/luck-in-warcraft-3).
The failure counter is cloned and hashed for deterministic GotA replays.

Engine-wide invisibility, evasion, illusions, spell immunity and historical
native stacking exceptions remain outside this hero port, as in earlier ports.
Area/target vision uses GotA's terrain-occluded visibility model; it is not yet
an exact Warcraft fog-modifier / UnitShareVision implementation. Building damage
gets the source's one-third factor but retains GotA's existing building damage
pipeline; the full Warcraft damage-type versus armor-type matrix is a separate
migration. All delays quantize upward to 30ms simulation ticks; pulse scheduling
uses elapsed milliseconds to avoid accumulating a rounded one-second interval.

## Art, controls and validation

Four original full-color icons live in `polyworld_art/abilities/`, with matching
descriptions, CC0 provenance and catalog entries (art commit `0dbb134`). No
reference art was used. The HUD explains the effects and passive slots. Combat,
BASIC observations, native bots and selected-unit HUD use learned attack range.
The bundled BASIC policy aims Q on the ground, targets R, and skips passive
slots; its published mirror is identical.

`test_ironbolt.nim` covers attributes, rank tables, unlocks, learned range,
nine delayed pulses, area entry/exit, caster death, interrupted aim, homing
release, progressive roll rate, cloned RNG/state, physical impact stun and a
real tick-planning ranged attack, plus temporary vision/cache expiry. Existing hero tests use an unported generic
victim so their assertions continue to isolate the mechanic under test.

Validation: dedicated Ironbolt and 17 integration modules passed, along with
the native game build. Four new art files passed ability color/size validation
and LFS checks; catalog/provenance hashes match. Broader art checks retain
existing unrelated catalog gaps, ignored oversized GLBs, and missing Pillow
for character-source verification.

## Field-staging follow-up — gameplay 116

H33 starts a 0.4s repeating H23 trigger at release. The first callback draws
ten decorative shell destinations: distance 0–450, then angle 0–360 for each.
The second callback, at 0.8s, reads the current skill rank and starts HO3's
one-second timer with an immediate first evaluation. HO3 stops after its ninth
evaluation. Actual damage times are 0.8, 1.8, …, 8.8 seconds from release.

The old adapter anchored later pulses to the first already-rounded simulation
step, introducing another rounding delay. The follow-up derives every due
pulse from release elapsed time and processes due pulses in order. It also
runs the missing first-stage random sampling once at 0.4s, including when the
caster has died after release. Damage rank is captured at 0.8s and stays fixed
for that field. Costs, slow ranks, pulse counts and vision duration are unchanged.
The stage marker, pulse count, rank and shared RNG clone/hash for replays.

The scatter sampling adapter uses integer thousandths for distances/degrees
and preserves distance-before-angle order. It consumes twenty GotA RNG draws;
it does not claim to reproduce Warcraft's random sequence or floating-point
samples. Decorative shell trajectories are not yet rendered. The existing
field effect remains original Polyworld art. Source clock times resolve on
30ms simulation steps; callbacks caught up together see the published state.

The public card and BASIC guide now show Ironbolt's current stats, learned
rank tables, passive slots, names and level gates, using existing colorful
original icons. No reference imagery, extracted source or map is committed.

Follow-up validation: the new timing regression failed on the previous pulse
anchor and now passes at all four ranks. Checks cover first-stage RNG timing,
distance/angle draw order, rank changes before and after field start, exactly
one scatter stage, caster death before scatter, catch-up through all nine pulses,
and snapshot/hash reproduction. Ironbolt, content, base, spells, abilities,
replays, host, controls, tooltips, observations and Stormbound Knight passed
(11 modules total), plus the native GotA build. The added death/catch-up
regression passed a final dedicated rerun. Archive hash, source attributes,
existing original icon paths and embedded guide synchronization were verified.


## Final Verdict release-position follow-up — gameplay 146

The ordinary ultimate A04P uses native AHtb. Its three authored casting times
are 1.7/1.65/1.5 seconds, with the hero's existing 0.3s cast-point adapter.
The inherited HumanAbilityFunc AHtb entry sets `Missilespeed=1000` and
`MissileHoming=1`. Its normal damage remains 355/505/655, and its hero/nonhero
stun duration is 0.01s. These fields come from the local reference map, not a
later version or replacement spell table.

Final Verdict's existing homing adapter now initializes origin and position
from Ironbolt when aiming successfully finishes. Previously it retained the
cast-start position, so displacement during the long windup changed the apparent
launch point and could produce an early or late interrupt/damage arrival.
The released shot still homes on its original target and survives caster death;
later caster movement does not move the launched missile. Ordinary interruption,
resource payment, damage ranks, cooldowns, sight and learned-level gates are
unchanged, as are the original names and colorful ability painting.

This corrects the adapter's planar launch position. It does not claim native
launch-height/animation offsets, substep missile motion, mid-windup native
resource/rank selection, or exact historical event ordering. The existing
30ms travel/arrival quantization and cast-time interpretation remain in use.
Gameplay version 146 rejects older-rule replays; the tape container remains 9.

The new regression fails on the previous cast-start launch position. At every
ultimate rank it displaces the caster toward/away from the victim during aim,
checks no premature release or resource spending, the live launch point and
first step, exact adapter arrival/damage/stun, survival after later caster
displacement/death, and pending-cast snapshot/hash reproduction.

Release-position validation passed: Ironbolt, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks, Veilbinder and Nightveil
(13 modules), plus the native GotA build. The archive SHA-256, A04P's normal
rank tables and unlock metadata, inherited AHtb missile metadata and embedded
guide synchronization were verified. No reference map or extracted content is tracked.


## Repeatable object, upgrade and selected-script audit

Run from the project root:

```sh
python3 games/gods_of_the_arena/tools/audit_ironbolt_spells.py
```

The audit authenticates the reference archive hash and checks **108 values**
across Ironbolt's fifteen normal skill ranks against ignored inspection inputs.
Active costs, cooldowns, ranges and aim/windup use A064/A04P and Usyl's unit
cast point. Final Verdict's damage and tiny stun use A04P; its projectile step
uses the inherited AHtb missile speed, with an explicit A04P metadata override
preferred if present. This follows the port's established additive native
casting-time interpretation and 30ms quantization, not a new runtime measurement.

Vital Bolt's nominal chance, bonus attack damage and stun use A03S's
DataA/DataC/HeroDur fields. Farwatch uses R005's base and per-level ratr effect;
HI3's research/ability linkage is checked before applying that upgrade table.
Splinter Rain's damage multiplier, summed radius and point-vision lifetime are
read from the researched HO3/H33 expressions. Its slow percentage uses the
normal A19F rows. The parser recognizes these narrow expression shapes and
fails if they change; it neither executes arbitrary JASS nor claims to
interpret the whole map. The nine-pulse schedule and structure-damage path
remain covered by the functional tests and source traces above.

Normal-rank ability binary modifications are rejected until reconciled. A19F's
higher-rank modifications are excluded from its ordinary four-rank slow. The
upgrade table, metadata and readable script remain inspection inputs; archive
hash verification does not independently authenticate each extracted file or
resolve arbitrary upgrade/unit binary overrides. Native progressive-chance
coefficients, visibility, targeting, full event order and script wiring remain
outside this selected-value audit. The source's 40% nominal bash chance must
not be represented as proof of historical native RNG parity.

Validation passed all 108 checks, the Ironbolt functional module and the general
482-check roster audit. Twenty-three deliberate negative checks reject altered
compiled fields, upgrade increments/effect type, pulse damage, missile speed,
normal helper overrides, missing skills and unsupported script expressions.
An irrelevant extended slow row is accepted. Negative cases use in-memory
copies; reference files remain untouched. Intermediate Nim, binaries, compiler
cache and JSON remain under ignored tmp paths. No original map, raw reference
export or art is committed. The distinct names, colorful icons, stats, spell
values and gameplay/replay version are unchanged in this verification work.
