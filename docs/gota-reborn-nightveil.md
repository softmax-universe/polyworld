# Nightveil: normal 6.78c melee assassin

The approved Demon Hunter → Phantom Assassin mapping now appears as
**Nightveil**, with Numbing Shard, Umbral Step, Mist Shroud and Fatal Flourish.
The existing enum ordinals and own model/portrait remain stable. Gameplay
version was 101; release-position and release-rank follow-ups use 126 and 127.
Replay container remains 9. This is the ninth existing
hero port, bringing the roster to 36 reference-derived core abilities.

## Authority and attributes

Values come from the ignored local `DotA v6.78c.w3x` archive identified in
`AGENTS.md`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
Trace Ewar in the unit balance/weapons/data/abilities tables; normal-rank
A0YM, A0PL, A03P and A03Q, reconciled with binary ability modifications;
A0YL's four normal slow ranks and A1CO's one-rank attack-speed helper;
VZ4/VV4/VW4, RII/R9I, VY4/VX4, UXI/VK4/VL4/VN4/VS4 and MQI's damage dispatcher in the
map script. A0YL's extra rank-five overrides do not describe normal dagger
ranks. No archive, extracted source, reference artwork or raw export is tracked.

| Property | Source-derived value |
| --- | --- |
| Strength | 20 + 1.85 per level |
| Agility, primary | 23 + 3.15 per level |
| Intelligence | 13 + 1 per level |
| HP, levels 1 / 25 | 530 / 1366 |
| Mana, levels 1 / 25 | 169 / 481 |
| Physical attack, level 1 | 22 + 1d3 + 23 = 46–48, average 47 |
| Average attack, level 25 | 122 |
| Base armor / derived armor, level 1 | 2 / 4.22 |
| Movement / attack range | 310 / 128 Warcraft units |
| Base attack time / attack point | 1.7 / 0.3 seconds, modified by agility |
| Cast point / turn rate | 0.3 seconds / 0.4 |
| Sight, day / night | 1800 / 800 Warcraft units |
| Collision | 24 Warcraft units |
| Base HP / mana regeneration | Shared 0.25 / 0.01 per second, plus attributes |

Q/W/E ranks are eligible at 1/3/5/7, R at 6/11/16, spending skill points under
the shared level-25 system. E and R are passive. Hero levels improve attack
through primary agility, and durability/speed through attributes; they do not
automatically amplify the spells.

## Abilities

| Slot / GotA name | DotA reference | Normal rank rules |
| --- | --- | --- |
| Q / Numbing Shard | Stifling Dagger | 50/100/150/200 pure damage to creeps, half to heroes; 50% movement slow for 1/2/3/4s; range 1200; projectile 1200 units/s; mana 30/25/20/15; cooldown 8s |
| W / Umbral Step | Phantom Strike | Blink to another allied/enemy unit within 1000; enemy jump adds 100 attack speed for up to 3s and orders an attack; mana 50; cooldown 14/11/8/5s |
| E / Mist Shroud | Blur | 20/25/30/40% nominal evasion; nearby enemy-hero detector within 1625; minimap concealment outside that range |
| R / Fatal Flourish | Coup de Grace | 15% nominal critical chance; 2.5/3.5/4.5 times total physical attack damage |

### Dagger is a spell, not an attack

R9I launches a homing projectile at spell effect and schedules 30ms movement
callbacks. RII moves 36 Warcraft units per callback, then tests whether the
projectile is within another 36 units of the target. The adapter preserves
that arrival threshold and does not move on the release tick. Rank is captured
at launch in VV4, including a rank learned during windup. The saved rank then
stays fixed throughout flight.
Released projectiles continue after caster death, stop if the target
dies and follow the selected identity rather than hitting incidental units.

MQI mode 3 produces pure damage: armor and hero magic resistance do not reduce
it. Spell immunity still blocks damage and slow. It does not trigger critical
hits, attack modifiers or item on-hit effects. Do not replace it with a modern
attack-based dagger. Ordinary dispels remove the movement slow.

### Blink speed is tied to attack-start events

VY4 places the caster at the target's coordinates. Enemy targets receive an
attack order and A1CO grants +100 attack speed. VX4 removes the helper on either
unit's death, after three seconds, when attacking another target, or when its
counter reaches the **fourth attack-start event**. The adapter therefore boosts
the first three starts and removes the buff before the fourth. This is a source
script boundary, not an invented four-hit damage bonus. A cancelled attack
still consumes an attack-start event. An allied blink grants no new haste.
Teleporting synchronizes navigation/body coordinates and clears stale walking
paths. There is no spell damage attached to blink.

### Evasion and critical hits

Physical weapon impacts, including creep/tower projectiles, can be evaded.
Evasion prevents damage and attack on-hit slow/stun, and a missed primary attack
does not produce Stormbound Knight cleave. Spells are not evaded. Ironbolt's
A03S declares NeverMiss=1: its successful bonus/stun bolt bypasses evasion.
Critical hits apply only to attacks against enemy units, not buildings or allied
denies; fractional damage is retained. A03Q has no authored NeverMiss override. Its inherited native flag is
unresolved, so the adapter currently allows critical attacks to be evaded.
The cleave interaction has supporting [legacy mechanics documentation](https://www.dotawiki.de/index.php?title=Cleaving_Attack); native edge parity remains unverified.

The map authors nominal probabilities but relies on native Warcraft chance
handling. The shared adapter uses progressive linear probabilities with
coefficients derived numerically from their expected nominal rates, rather
than claiming historical engine coefficient parity. Failure counters, targets,
timers and RNG state are cloned/hashed for replay determinism. Crit rolls occur
at attack release, evasion at impact/resolution. Historical native RNG
initialization, exact coefficients, random-call order and event priority remain
unverified. Background on the native behavior: [Warcraft PRD](https://liquipedia.net/warcraft/Pseudo_Random_Distribution)
and [Warcraft chance mechanics](https://warcraft3.info/articles/252/luck-in-warcraft-3).

### Blur does not remove targetability

The map samples enemy heroes every 0.1s and switches its near/far state after
more than 15 samples (1.6s). The far state hides the enemy minimap marker; the
near state shows it. This is not true invisibility: units can still target,
attack or cast at a concealed hero. Spectators and allies keep their markers.
The learned timer and its state survive death; it evaluates the neighborhood
again after revival. The 30ms simulator accumulates the 100ms sample clock with
at most one tick of
quantization. Source model alpha/alternate texture presentation, invisible-hero
visibility exceptions and the original special hidden-unit filters are not
fully represented. Ordinary fog remains separate.

## Artwork and validation

Four independent original colorful paintings are in `polyworld_art/abilities`:
`numbing_shard`, `umbral_step`, `mist_shroud`, `fatal_flourish`, with matching
Markdown descriptions, CC0 provenance and manifest hashes. Art commits
`5aef135` and `315e4aa` are pushed. They were checked as full-color 128×128 RGBA
ability artwork, including small-size contact-sheet inspection and LFS integrity.
The web reference card and embedded bot guide now describe the new kit.

`test_nightveil.nim` checks source stats/ranks/gates, pure hero/creep damage,
slow duration, launch/arrival timing, homing/rank snapshot/caster death, immunity,
blink/body consistency, allied targeting, haste expiry and attack-start limits,
progressive nominal rates, cloned counters, real critical hits/fractions,
on-hit evasion, never-miss bolts, Blur timing/range and replay hashes. Related
hero, combat, bot, control, replay, HUD and host checks plus the native build are
run before committing. Broader game parity (item system, native RNG, exact
animation/turn scheduling and special visibility states) is not claimed.

Validation completed: 27 relevant test modules and the native GotA build pass.
The broader art checks still report existing unregistered catalog files, oversized
ignored temporary GLBs and missing Pillow; scoped new-art validation, hashes and
LFS checks pass, and the catalog mismatch set is unchanged.


## Release-position projectile follow-up — gameplay 126

VV4 calls R9I from EVENT_PLAYER_UNIT_SPELL_EFFECT. R9I reads GetUnitX/Y of
the caster at that moment and creates the projectile at those coordinates.
The old adapter retained the position from the beginning of the 0.3s windup,
so external displacement during casting left a projectile at the stale origin.

At release, Numbing Shard now snapshots the caster's live position for both
its origin and current projectile position. Movement still starts on the next
30ms callback, at 36 reference units per callback, with the existing arrival
threshold. Moving the caster afterward does not relocate the flying shard.
This does not alter ordinary order-based cast cancellation or shared targeting
and rank-snapshot rules; upgrading a skill during windup remains outside this
position-only follow-up (addressed for effect rank below). Damage, slow, mana, cooldown, stats and unlocks are
unchanged, and the existing colorful original icon is reused.

Regressions cover all four ranks with displacement toward and away from the
victim. They check release coordinates, no release-tick damage, the shortened
and lengthened travel times, independence from later caster movement, original
rank damage/slow, and exact pending-cast restore/hash reproduction. The new
release-coordinate regression failed before the fix and passes afterward.
Gameplay version 126 excludes older-rule replays; the container remains 9.

Follow-up validation passed: Nightveil, content, base, spells, abilities, replays,
host, controls, tooltips, observations, attacks and Hexcaster (12 modules), plus
the native GotA build. Archive SHA-256 and embedded guide synchronization were
verified; the downloaded map and extracted source remain ignored and untracked.


## Release-rank snapshot follow-up — gameplay 127

VV4 is called by the spell-effect handler VW4. It stores the caster's learned
A0YM rank on the projectile trigger. VZ4 later reads that saved integer for
50×rank pure damage (half against heroes) and the A0YL slow-helper rank.
The old adapter instead captured effect rank at the beginning of windup.

Numbing Shard now captures its damage/slow rank once when the cast releases,
alongside its release position. Legal training during the 0.3s windup therefore
improves that shard, while training after launch does not. Hero-level spell
amplification is not added. Stats and unlock levels, normal rank tables,
cooldown and ordinary casting behavior are unchanged; the existing original
colorful icon is reused.

Only the scripted projectile effect's rank capture is established here. Mana
payment still uses the shared cast-start specification. The old
Warcraft native carrier's mana-cost selection when trained mid-windup has not
been runtime-verified; this change does not claim parity for that separate
engine detail.

Regressions use real skill-training commands to upgrade into ranks 2/3/4 during
windup against hero and creep victims. They verify release rank, damage and
full slow duration, no early damage, an immutable rank after a later upgrade,
and exact pending-cast snapshot/hash replay. The regression fails on the old
cast-start effect rank and passes with the release snapshot. Existing tests
retain all source stats, gates, ranks, homing and displacement coverage.
Gameplay version 127 excludes older-rule replays; the container remains 9.

Release-rank validation passed: Nightveil, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Hexcaster
(12 modules), plus the native GotA build. Archive SHA-256 and guide mirror
synchronization were verified. No downloaded map or extracted source is tracked.


## Blink haste death-event removal — gameplay 157

VY4 registers VX4 on both the caster's and selected enemy's `EVENT_UNIT_DEATH`,
as well as the three-second timeout and global attack-start events. VX4's
first branch removes A1CO and destroys that listener when either unit dies.
A later revival cannot reverse the already-consumed death event.

GotA previously checked whether the selected target was dead only in the next
`updateNightMechanics` pass. Lethal damage later in the same simulation step
left the attack-speed bonus in the resulting snapshot. If the target bought
back before the next check, the poll saw a living target and incorrectly kept
that bonus until another termination condition.

Lethal applied damage now removes blink haste from every Nightveil bound to
that target, and from a dying Nightveil herself. Direct hero death cleanup and
Soul Tithe's direct creep sacrifice notify the same removal. Nonlethal hits,
shield absorption, active damage-to-healing and Last Ember's one-HP floor do
not terminate haste. The existing poll remains a fallback for dead or missing
actors. Only haste duration is cleared; no new state or artificial counter reset
is introduced. Unrelated Nightveils keep their own bonuses.

This follows the script's death-event lifetime in GotA's supported collected-hit
and direct-sacrifice paths. It does not reproduce historical native ordering
between simultaneous attack starts, damage reactions and death callbacks.
Existing three-second/fourth-start/retarget boundaries, 100 attack-speed bonus,
blink range/cost/cooldowns, hero stats, learned-rank gates and original colorful
icons are unchanged. Gameplay version 157 excludes older-rule replays; the tape
container remains 9.

The new regression fails with polling alone. It checks every W rank with an
immediate lethal impact, a real tick's collected damage followed by immediate
target buyback, creep weapon death and direct Soul Tithe sacrifice, caster
death, multiple bound Nightveils, unrelated-buff preservation, nonlethal rescue
and shield interactions, plus exact pending-state snapshot/hash reproduction.

Death-event validation passed: Nightveil, Frost Regent, buybacks, content, base,
spells, abilities, replays, host, controls, tooltips, observations, attacks and
creeps (14 modules), plus the native GotA build. The archive SHA-256, VY4/VX4
death registrations and embedded guide synchronization were verified. No map
archive or extracted source is tracked.


## Mist Shroud skill-event clock — gameplay 164

VS4 listens for A03P's first-rank skill-learning event and immediately calls
VN4. VN4 initializes the near/far state to false, the sample counter to zero,
and a repeating 0.1-second timer. VL4 increments that counter on each timer
callback; a live caster changes proximity state only when the opposing state
has lasted more than fifteen samples. Later ranks do not create another timer.
These rules come directly from the authoritative normal-map script path.

The adapter previously counted 30ms in the same status step as first learning.
It now records the first elapsed-time tick on the successful learning command.
The learning tick contributes no elapsed time. The initial 100ms callback lands at
120ms on the 30ms simulator grid, and the sixteenth 100ms callback lands at
1620ms rather than the old premature 1590ms boundary. The clock retains phase
between callbacks; it does not round each 100ms interval separately.
Upgrading Mist Shroud does not reset its timer, counter or proximity state.

The detector's saved clock anchor clones and hashes with NightStatus and is
retained by the existing death/respawn cleanup. Preconfigured authoring/test
heroes without learning commands retain their old sampled initialization.
This corrects the learning-event offset; native visibility-category filters,
alpha/alternate-icon art, historical callback ordering and native RNG remain
outside this change. Minimap concealment still does not prevent targeting,
attacking or spell casting. Ordinary fog remains separate.

All hero stats, normal spell ranks, names, 1/3/5/7 ordinary gates, 6/11/16
ultimate gates and four original colorful icons are unchanged. Gameplay 164
rejects older-rule replays; the tape container remains 9.

The regression fails on the previous same-tick increment. It covers learning
at tick zero and later ticks, nearby and distant enemies, no first sample at
90ms, first minimap state at 120ms, continued concealment at 1560/1590ms, the
correct near-enemy transition at 1620ms, an upgrade just before that transition
without a reset, and exact snapshot/hash reproduction.

Validation passed: Nightveil, Rime Huntress, Frost Warden, attribute training,
leveling, replays, base policies, BASIC host, controls, observations, structures
and content (12 modules), plus the native client build. The source audit passed
482 roster/stat/name/unlock checks and authenticated the archive hash. The
original map and raw reference extracts remain ignored and untracked.


## Repeatable object, helper and selected-script audit

Run from the project root:

```sh
python3 games/gods_of_the_arena/tools/audit_nightveil_spells.py
```

The audit authenticates the reference archive hash and checks **112 values**
across all fifteen normal skill ranks. Active mana, cooldowns, ranges and cast
windups use A0YM/A0PL and Ewar's unit cast point. A0YL supplies Numbing Shard's
normal slow and hero duration; A1CO supplies Umbral Step's attack-speed bonus.
A03P supplies nominal evasion, and A03Q supplies nominal critical chance and
multiplier. All four skills' level gates are checked against the selected
carrier rows and the established ordinary level-skip inheritance.

The tool reads narrow researched expressions from VZ4, VV4, R9I, RII, VY4 and
VL4 for the dagger's base creep-damage multiplier and damage mode, launch speed,
timer/movement intervals, blink-haste lifetime and detection radius. It checks
that the motion/timer intervals agree and that the compiled 30ms clock matches
them. Damage-mode interpretation uses the established MQI mapping in this port;
it is not an independent interpreter of that dispatcher. Geometry, hero damage
halving, arrival thresholds, the fourth-attack boundary and minimap-state
transitions remain covered by the functional tests/source traces above.

Normal-rank binary ability overrides cause an explicit failure until reconciled;
unused higher-rank slow modifications do not replace the ordinary four ranks.
Strict expression matching fails on changed script forms instead of silently
using replacement constants. No arbitrary JASS is executed. Archive hashing
does not authenticate every extracted file, and this tool does not resolve
arbitrary unit binary overrides or establish native event/chance parity.
The nominal percentages must not be described as proof of Warcraft PRD
coefficients, initialization or random-call order.

Validation passed all 112 checks and twenty-five deliberate negative checks
for changed compiled fields, helper/critical values, timer inconsistencies,
detection radius, unsupported normal overrides, missing skills and unsupported
script expressions. An irrelevant extended slow row is accepted. All negative
inputs are in-memory copies, leaving reference files untouched. The Nightveil
functional module and general 482-check roster audit also pass. Intermediate
source, binaries, compiler cache and compiled JSON remain under ignored tmp.
No map archive, raw reference export or reference artwork is committed. No
stats, spell values, distinct names, colorful icons or replay version changed
in this verification work.
