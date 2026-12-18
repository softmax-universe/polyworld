# Iron Guardian: normal 6.78c reactive frontline hero

The first expansion hero follows the approved Iron Guardian → Axe mapping.
Its four new abilities are Iron Challenge, Searing Grudge, Reprisal Whirl and
Severing Verdict. The original port brought the roster to 11 heroes / 44
abilities; all fifteen approved core kits are now ported. Existing IDs remain
unchanged. The core port used gameplay 103; curse scheduling uses 120. The
replay container remains version 9.

## Source authority and stats

Use the ignored local `DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
Traced Opgh's unit balance/weapons/data/abilities records and normal-rank
A0I6, A0S1, A0C6 and A0E2, reconciled against binary ability modifications.
Script traces: N23/N33/N43/N53/N63/N73/N83; N93/NC3/ND3/NF3/NG3;
NH3/NZ3/NV3; NW3/NY3/NX3; filters UWI/UZI/I21; and MQI's damage dispatcher.
Helpers A0I5, A1W3/A1W2, A2AR/AS/AU/AT/AQ/AP and their nested auras
A2AO/AM/AJ/AK/AN/AL, plus A2IC/A2IB/A2KD were inspected.

The learned Call/Hunger carriers are **A0I6 / A0S1**, not the obsolete
A0C7 / A0C5 tooltip records. In particular, the actual armor helper grants
40 at every rank, and Hunger's script uses 15/21/27/33 damage over
10/13/16/19 seconds. Older descriptive text is not allowed to override these
records. No map archive, extracted source, raw export or reference art is tracked.

| Property | Source-derived value |
| --- | --- |
| Strength, primary | 25 + 2.5 per level |
| Agility | 20 + 2.2 per level |
| Intelligence | 18 + 1.6 per level |
| HP, levels 1 / 25 | 625 / 1765 |
| Mana, levels 1 / 25 | 234 / 728 |
| Physical attack, level 1 | 23 + 1d5 + 25 = 49–53, average 51 |
| Average physical attack, level 25 | 111 |
| Base armor / derived armor, level 1 | 0 / 1.8 |
| Movement / melee range | 290 / 128 Warcraft units |
| Base attack time / attack point | 1.7 / 0.5 seconds, modified by agility |
| Cast point / turn rate | 0.3 seconds / 0.6 |
| Sight, day / night; collision | 1800 / 800; 24 Warcraft units |
| Base HP regeneration | **2 HP/s**, plus strength; not the usual 0.25 |
| Base mana regeneration | 0.01 MP/s, plus intelligence |

Q/W/E ranks are eligible at 1/3/5/7; R at 6/11/16. Players spend skill points
under the shared level-25 XP system. E is passive. Strength increases ordinary
attack damage; hero levels do not automatically amplify spell damage.
A0C6's self Brilliance Aura also contributes its authored 0.01 MP/s when learned.

## Four abilities

| Slot / GotA name | DotA reference | Normal rank behavior |
| --- | --- | --- |
| Q / Iron Challenge | Berserker's Call | Fixed enemy cohort within 300, forced attacks for 1.5/2/2.5/3s; +40 armor; 80/90/100/110 mana; 10s cooldown |
| W / Searing Grudge | Battle Hunger | 15/21/27/33 magical damage each second for 10/13/16/19s; 8% movement slow; ends when the victim kills a unit; 900 cast range; 75/85/95/105 mana; 20/15/10/5s cooldown |
| E / Reprisal Whirl | Counter Helix | Uniform 17% chance on an incoming enemy attack start; 100/135/170/205 physical damage within 300; 0.55/0.5/0.45/0.4s internal cooldown |
| R / Severing Verdict | Culling Blade | Executes at or below 300/450/625 current HP; otherwise 150/250/300 magical damage; range 150; 120/160/200 mana; 75/65/55s cooldown |

All active abilities use the 0.3s unit cast point. Interrupting before release
spends no mana. Spell/ability names and artwork are original GotA identities.

### Fixed forced-attack cohort

NF3 snapshots enemy units within 300 and adds A0I5. ND3 reissues attack orders
every quarter second and intercepts subsequent voluntary orders. Leaving the
radius does not leave the cohort. Call affects spell-immune enemies. Ordinary
GotA movement, attack, item and cast orders are rejected with ActionTaunted;
queued windups and portal channels are interrupted. The forced target is not
restored to an older player order afterward. The old script continues its timer
after the caller dies, so the adapter keeps the victim disabled until expiry.

Forced orders are integrated before planning heroes and creeps. Neutrals use
GotA's shared camp/return behavior; native ancient exceptions, sleep rules,
instant item/ability ordering and exact command-rewrite priority are unverified.
This is an order-control adapter, not a new silence flag or copied engine code.

### Killing curse and movement aura

N23 snapshots rank and schedules one-second damage callbacks. The last callback
still deals damage when it removes the helper. Killing or denying a creep,
killing a hero, or destroying a building ends the curse; caster death does not.
Recasting on the same victim replaces that caster's previous timer. Each target
has one 8% slow even if several timers exist. Spell immunity blocks the magical
pulses; the native self-aura slow is represented independently of that immunity.
The repeating clock is derived from the launch tick to avoid accumulated
rounding drift on the 30ms simulation step.

N53 counts marked, living enemies every 0.1s within 9999 Warcraft units of the
map origin, independent of which caster marked them. The six helper choices
give +8/+16/+24/+32/+40/+48% movement. The adapter preserves that cap and
origin-distance filter. Shared movement-slow stacking and native aura reapply/
dispel behavior remain approximations; it does not invent a modern armor bonus.

### Reactive physical spin

NV3 explicitly uses GetRandomReal(0,100) < 17, then checks its cooldown flag.
This is a uniform roll, not the native progressive passive model used by other
heroes. The adapter consumes its random roll even during cooldown, as the
script does. Towers do not trigger it. Attacks can trigger it before landing,
including attacks that are later cancelled or miss. Reactive attacks are
collected during planning and resolved after actor publication, preserving the
simulator's simultaneous-turn model. A short original circular effect marks a
proc. Spins deal physical damage, respect armor and affect spell-immune units.

The integer RNG samples one million possible outcomes; historical Warcraft RNG
sequences, exact event priority, mechanical/ancient unit categories, aura startup
and the native spin animation are not claimed to be identical.

### Execution and ordinary damage are separate paths

NY3 reads current life at spell effect and uses an **inclusive** threshold.
The source strips buffs and applies a 100-million physical killing blow from
an owned dummy. The GotA adapter queues a lethal mitigation-free Execution hit,
clearing its supported shields, immunity and death-prevention buffs first.
This defeats Last Ember and Reclaim the Night in the supported status model.
It does not model native Ghost Form/Phase Shift exceptions, every buff-removal
side effect, or full native damage-event ordering during execution.

The ordinary branch deals magical damage after the inherited native 0.25s
Chain Lightning delay; spell immunity blocks that damage. The delay and native
immunity interpretation have supporting [legacy engine documentation](https://dotasecrets.wordpress.com/2009/09/23/kill-or-not-culling-blade/);
the map supplies damage, range, thresholds and costs. Above-threshold damage
that happens to kill does not trigger the threshold-execution reward.

On the threshold path, NW3 grants **allied heroes** within 625 of the caster
+25% movement for six seconds. Creeps do not receive it. There is no cooldown
reset, permanent armor award or Scepter upgrade in the normal kit.

## Eleven choices, ten seats

The first expansion separates `HeroClassCount` (11 choices) from
`MatchPlayerCount` (10 seats). Draft metadata, structured hero-choice arrays,
reference bot loops and hero diagnostics use the roster size. Rooms, network
policy slots, live defaults, replay player limits and local configuration use
ten seats. Default non-draft team rosters stay five per team; Iron Guardian is
available through drafting and explicit hero selection. Existing replay hero
ordinals are preserved; its new class ID is 10.

The hero currently reuses Polyworld's own Vanguard Knight model and portrait.
This keeps it playable with existing original assets; it is not a bespoke
character art/model port. Four independently generated colorful 128×128 RGBA
ability paintings, descriptions, CC0 provenance and manifest hashes are pushed
in `polyworld_art` commit `a6b8f25`. Scoped image/color, contact-sheet, manifest
and LFS checks pass. The older unrelated art-catalog validator debt is unchanged.

`test_iron_guardian.nim` covers stats, rank gates, cohort/range/immunity,
command rejection, clocks, curse damage and deny cleanup, clone/hash state,
uniform procs and cooldown, physical immunity interactions, execution boundaries,
death prevention, haste and unchanged cooldown, plus ten-seat replay roundtrips.
Roster, bot, combat, replay, room/rematch, sparse-match, player-name, recording
and native frontend checks run before committing. Network fixtures use the
existing exact 100/3 Hz protocol rather than their obsolete 24 Hz setup.

Validation completed: 39 relevant test modules and the native GotA build pass.
The broad art validators still report pre-existing unregistered catalog files,
oversized ignored temporary GLBs and missing Pillow; scoped new-art checks pass.

## Curse scheduling follow-up — gameplay 120

N33 snapshots the learned rank and starts N23 every second. N23 increments
its callback count, removes A1W3/B0DO on callback **10/13/16/19**, then still
applies the authored **15/21/27/33** magical damage. The old adapter processed
only one callback per update even if several were due, and relied on a separate
tick countdown to clear the slow helper.

The scheduler now processes every due callback up to the captured limit and
explicitly clears the target's helper flag before scheduling the final hit.
Each callback remains anchored to the cast's start. This also preserves the
map's shared-helper behavior when opposing Iron Guardians curse the same
neutral actor: expiration of the earlier timer removes the helper, while the
other script keeps dealing its remaining damage without reapplying the slow.
The existing per-caster replacement and kill/deny cancellation rules remain.

Damage resolves after timer-list compaction, so kill callbacks that remove an
incoming curse cannot invalidate or restore entries during that compaction.
The ordinary collected-combat model remains in use. Catch-up callbacks share
the published actor state; native callback ordering across overlapping timers,
same-frame kill cancellation, and native aura linger are not claimed exact.
No source damage, mana, cooldown, stat or unlock values are changed.

The tooltip/reference card now make the final damage pulse clear, and the
BASIC guide includes current stats and the overlap rule. Existing colorful
original ability icons remain in use. Source archives and raw extracts stay
ignored and untracked.

Follow-up validation: the new overdue-callback regression failed before the
fix and passes at all four ranks. Checks cover full damage totals, final slow
removal, opposing curses on a neutral actor, continued damage after helper
removal, kill-triggered cancellation during scheduler updates and snapshots/
hashes. Iron Guardian, content, base, spells, abilities, replays, host, controls,
tooltips, observations, attacks and structures passed (12 modules total), plus
the native GotA build. Archive identity, N23's removal-before-damage path,
Opgh's source attributes and 2 HP/s regeneration, existing original card images
and embedded guide synchronization were verified.


## Active release-rank follow-up — gameplay 131

NF3 reads the learned A0I6 rank at spell effect and saves it with the forced
cohort. N33 reads A0S1 rank then stores it for N23's fixed damage and duration.
NY3 reads the current learned A0E2 rank when checking the execution threshold.
The old adapter instead froze all three active effect ranks at order start.

Iron Challenge, Searing Grudge and Severing Verdict now snapshot their effect
rank when casting finishes. A legal upgrade during windup changes the taunt
duration, curse damage/duration, or execution threshold for that cast. Later
training cannot extend the existing taunt, strengthen the curse, or upgrade a
pending ordinary Verdict hit. The existing native-delay damage adapter uses
the saved release rank. Fixed cohorts, pulse clocks, kill cancellation, armor,
reactive spins and execution protections remain unchanged. Stats, normal rank
values and skill gates are retained, with existing colorful original icons.

This establishes the scripted effect-rank selection. Mana payment and cooldown
still use the shared cast-start specification; native carrier cost/cooldown
selection after mid-windup training has not been runtime-verified. Ordinary
Verdict damage and delay retain the existing native-engine adapter described
above. Gameplay version 131 excludes older-rule replays; the container remains 9.

Regressions train Q/W into ranks 2/3/4 during casting, then train again after
release when possible. They check full taunt duration, curse rank, full curse
damage through final expiry, and immutable released effects. R tests train into
ranks 2/3 and verify execution exactly at the newly available threshold and
ordinary delayed damage above it. Every scenario reproduces its hash after
pending-cast restore. The new taunt regression fails before the fix and passes
afterward; existing tests retain source stats, rank tables and unlock coverage.

Release-rank validation passed: Iron Guardian, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Stormbound Knight
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. No reference archive or extracted source is tracked.


## Movement-aura clock through revival — gameplay 156

N83 creates N73's trigger when the first ordinary A0S1 rank is learned.
N73 registers N53 on a repeating 0.1-second timer. That trigger has no death
listener, and N53 has neither a caster-life guard nor trigger destruction.
Its living-enemy cohort filter applies to potential marked enemies, not to
the caster. Thus the clock and marked-enemy sampling continue while its
provider is dead; revival does not create a fresh timer.

GotA already ran that sampler while dead, but its general hero death and
respawn resets erased `guardian.auraMilliseconds`. Death could therefore
restart the phase, and buyback or automatic respawn restarted it again.
The lifecycle cleanup now retains just that elapsed timer phase while clearing
the other temporary Guardian combat state as before. A due sample keeps its
existing modulo-100 carry across the 30ms simulation steps. Actor publication,
snapshots and hashes already preserve the field, so no additional persistent
state is required.

The six movement-helper amounts (+8 through +48%), origin-centered 9999-unit
search, marked-target rules, damage pulses, hero attributes, spell ranks,
unlock levels, original names and colorful ability paintings are unchanged.
This establishes the scripted timer lifetime, not identical native helper
buff acquisition/linger or historical death/revival event priority. The
existing movement-buff cleanup and native aura adapters remain unchanged.
Gameplay version 156 excludes older-rule replays; the tape container remains 9.

The new regression fails with the old unconditional reset. At every W rank
and five initial timer phases it checks real death cleanup, continued corpse
sampling of a living marked enemy, exact phase on every step, buyback and
automatic respawn, clearing of other temporary combat statuses, and exact
snapshot/hash reproduction of both revival paths.

Lifecycle validation passed: Iron Guardian, buybacks, progression, content, base,
spells, abilities, replays, host, controls, tooltips, observations, attacks and
Rime Huntress (14 modules), plus the native GotA build. The archive SHA-256,
N73/N53/N83 timer lifetime and embedded guide mirror were verified. The map
archive and extracted source remain ignored and untracked.


## Searing Grudge victim-death cancellation — gameplay 165

N33 registers each normal Searing Grudge timer for global unit-death events.
N23 cancels the timer when either the dead unit is its saved victim or the
killing unit is that victim, removing the slow helper in both cases. The
source therefore does not allow a dead victim's curse timer to survive until
a later revival. Caster death alone does not cancel a curse on another unit.

GotA already handled cancellation when the cursed unit killed or denied a
unit. It previously removed a dead victim's timer only on the next Guardian
status update. Reviving that same handle before the update allowed the timer
to survive and damage the revived unit. Applied lethal damage now removes
all curses on that victim immediately, using the same compacting helper as
kill cancellation. Direct hero death cleanup and Soul Tithe's direct creep
sacrifice also notify the victim-death path. Other victims' timers remain.

Cancellation occurs after supported mitigation, shields, conversion and the
Last Ember floor: nonlethal or fully absorbed hits and prevented deaths do not
cancel the curse. This changes no bounty, deny or kill-credit rules. The
existing pending-hit/compaction ordering is preserved, rather than modifying
the simulator's simultaneous-turn model to reproduce arbitrary historical
Warcraft event reentrancy. The existing dead/missing-victim poll remains a
fallback for authoring/test worlds that bypass death handling.

Hero stats, spell numbers, distinct names, normal 1/3/5/7 and ultimate 6/11/16
unlock gates, and all four original colorful icons are unchanged. Gameplay 165
rejects older-rule replays; tape container remains 9. No new persistent fields
or reference assets are introduced.

The regression fails on the old retained timer. It covers all four ranks,
hero and creep victims, shield absorption, Last Ember preventing death,
immediate cancellation without a status update, unrelated victim retention,
revival before polling without renewed poison, direct creep sacrifice and
exact snapshot/hash reproduction.

Validation passed: Iron Guardian, Nightveil, Frost Regent, Duskwarden,
Veilbinder, buybacks, replays, base policies, BASIC host, controls, observations,
attacks, content and spells (14 modules), plus the native client build. The
source audit authenticated the archive hash and passed all 482 roster/stat/
name/unlock checks. The map archive and raw extracts remain ignored and untracked.


## Searing Grudge learning-event aura clock — gameplay 166

N83 starts N73 only on the first learned rank of A0S1. N73 registers N53's
repeating 0.1-second timer. N53 counts eligible marked enemies independently
of who supplied their curses, including while its caster is dead. Later skill
upgrades do not create another timer or restart the existing one. These are
observed normal-map script rules from the authoritative download.

The adapter previously added 30ms during the learning command's own status
step, allowing its first movement-helper update at 90ms rather than the first
simulation boundary at or after 100ms. It now saves the first elapsed-time tick
on successful first-rank training, with no elapsed contribution in the learning
tick. The first callback lands at 120ms; later callbacks retain phase rather
than accumulating rounded intervals. Later ranks preserve that phase.
The clock anchor also survives real death and buyback alongside its existing
phase, and clones/hashes with GuardianStatus. Preconfigured authoring/test
heroes without skill-learning commands retain their sampled initialization.

The regression fails with the former same-tick counter increment. It checks
learning at tick zero and later ticks, no movement bonus before the first
callback despite an existing marked enemy, an upgrade at 90ms without a reset,
the +8% one-victim helper at 120ms, snapshot/hash reproduction, and preservation
through real simulation death and buyback. Existing corpse-sampling tests
retain the source's independent dead-caster timer behavior.

The 8% increments, six-victim cap, origin/range filter, curse damage and duration,
hero stats, spell names, 1/3/5/7 and 6/11/16 gates and original colorful icons
remain unchanged. Native helper acquisition/linger and event priority remain
adapters; this does not claim a complete native aura reconstruction. Gameplay
166 excludes older-rule replays; the tape container remains 9.

Validation passed: Iron Guardian, Nightveil, Rime Huntress, Frost Warden,
buybacks, replays, base policies, BASIC host, controls, observations, content,
leveling and attribute training (13 modules), plus the native client build.
The source audit authenticated the archive hash and passed all 482 roster/stat/
name/unlock checks. The original map and raw extracts remain ignored and untracked.


## Severing Verdict and scripted shields — gameplay 168

NY3's threshold branch removes native buffs and then applies a 100-million
physical hit from its helper. Umbral Shell is an independent damage/timer
trigger created by MN3, rather than a native buff cancelled by UnitRemoveBuffs.
ML3 reacts when the stored absorption is strictly less than incoming damage,
consumes the trigger and calls MK3/MJ3 with the saved shell rank. Every normal
110/140/170/200 pool is below that execution hit, even when fully intact.
An exhausted-but-active shell also reacts because zero is below a positive hit.
ML3's explicit 4250 damage-conversion guard suppresses this reaction while
Reclaimed Time is active. These are direct observations of the downloaded
normal-kit scripts; no modern replacement balance values are introduced.

GotA's Execution path previously erased DuskStatus during its explicit cleanse,
so an eligible shell never burst. The path now invokes the existing shell-burst
routine before discarding that state, provided its represented conversion guard
is inactive. This consumes the shell first, uses its saved full rank, applies
its existing 700-radius/visibility/immunity rules and prevents a later duplicate
expiry burst. The mitigation-free lethal execution, threshold reward and normal
above-threshold magical-damage path remain unchanged. Active conversion keeps
the existing guarded no-burst behavior while execution still uses its existing
lethal cleanse adapter.

This closes the missing supported shield reaction. It does not reconstruct
Warcraft's nested damage-event reentrancy, native dispel ordering, special
invulnerability exceptions, every simultaneous kill interaction or the full
100-million-damage arithmetic. Burst damage uses the existing GotA hit pipeline.
Hero stats, rank tables, distinct names, 1/3/5/7 and 6/11/16 gates and original
colorful spell art remain unchanged. Gameplay 168 excludes older-rule replays;
the tape container remains 9 and no new persistent fields are introduced.

The regression fails on the previous missing explosion. It casts a real shield
and covers all three execution ranks, all four shield ranks, hero and creep
victims, zero/half/full remaining absorption, immunity and Last Ember, no burst
before release, full-rank magical damage to nearby enemies, exactly one burst,
lethal execution and exact snapshot/hash reproduction. A separate active-
conversion case verifies the guard still suppresses detonation.

Validation passed: Iron Guardian, Duskwarden, Frost Regent, Veilbinder, Nightveil,
buybacks, replays, base policies, BASIC host, controls, observations, attacks,
content and spells (14 modules), plus the native client build. The source audit
authenticated the archive hash and passed all 482 roster/stat/name/unlock checks.
The archive and raw reference extracts remain ignored and untracked.


## Repeatable object, script and cast-boundary audit

Run `python3 games/gods_of_the_arena/tools/audit_iron_guardian_spells.py`.
The authoring tool verifies the reference archive SHA-256, compiles current
GotA content and isolated real casts, and performs **172 checks across
15 normal ranks**. It compares A0I6/A0S1/A0C6/A0E2 costs, cooldowns, cast points,
rank gates and passive flags. Unsupported normal-rank binary overrides on
those carriers, A0I5 or A1W2 fail for investigation.

Selected script expressions supply ND3/NF3's taunt callback count, quarter-
second interval and cohort radius; N23's four damage/duration pairs; NH3/NZ3's
physical spin damage, radius and internal cooldown; NV3's uniform chance; and
NY3's inclusive execution thresholds. The armor bonus comes from A0I5 and the
curse slow from A1W2, rather than obsolete descriptive records. Ordinary
above-threshold ultimate damage/range comes from A0E2.

Real casts verify the caller's buff and victim's taunt duration at every Q
rank, and the stored curse rank and pulse limit at every W rank. All three
ultimate ranks receive six boundary casts each: threshold minus one, exact
threshold and threshold plus one, each with zero or 0.0001 HP fractional
damage. The probe checks immediate execution at release; above-threshold
victims remain alive while the existing delayed ordinary hit is pending.
These **18 live boundary samples** do not claim native execution arithmetic
or establish the separate inherited Chain Lightning delay.

Fixtures advance only spell release, excluding ordinary attacks, status expiry
and unrelated regeneration. Uniform chance is a field/expression check, not
a statistical proof of historical random sequences. Curse damage scheduling,
full forced-order behavior, native event reentrancy, haste helpers and the
complete damage matrix remain covered by separate tests and the limitations
above. The tool matches selected script expressions rather than executing the
reference script; it does not authenticate every extracted record against the
archive or resolve arbitrary binary overrides.

Validation passed: 172 audit checks, the Iron Guardian functional module and
the shared 482-check hero/stat/name/unlock audit. In-memory mutations exercised
40 mismatch rejections covering compiled fields, cast outcomes, script values,
helpers, gates, missing spells and unsupported overrides. Reference files were
not modified. No gameplay rules, original colorful icons or replay versions
changed. The downloaded map, extracts and generated audit artifacts remain
ignored and untracked.
