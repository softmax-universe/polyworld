# Venom Archer: normal 6.78c poison carry

The approved Viper mapping becomes **Venom Archer**, class ID 11, with
**Caustic Bolts**, **Withering Venom**, **Barbed Scales** and **Virulent Sting**.
The original core port brought the roster to 12 choices / 48 abilities; all
fifteen approved core kits have since been ported, with ten match seats. The
core port used gameplay 104; poison scheduling uses 121. The replay container
remains 9 and existing enum IDs are preserved.

## Authority and source traces

The sole numerical authority is the ignored `tmp/dota-6.78c/DotA v6.78c.w3x`,
SHA-256 `ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
No map, extracted script, object table, terrain or reference artwork is committed.
These independently implemented functional rules follow normal ranks, not
extended ranks or later-patch upgrades.

Hero object **EC77** supplies the attributes, weapon, movement and sight data.
It is not the other native Viper unit row Naka. UnitBalance, UnitWeapons,
UnitData and NightElfUnitFunc supply:

| Property | Reference value |
| --- | --- |
| Strength | 20 + 1.9 per level |
| Agility, primary | 21 + 2.5 per level |
| Intelligence | 15 + 1.8 per level |
| Base life / mana contribution | 150 life; shared attribute formulas |
| Base regeneration | 0.25 HP/s, plus shared strength regeneration |
| Base attack roll | 22 + 1d3, plus agility; level-one 44–46 |
| Attack interval / attack point | 1.7s / 0.33s, adjusted by attack speed |
| Attack backswing | 1s |
| Cast point / backswing | 0.3s / 0.51s |
| Attack range / projectile speed | 575 / 1200 Warcraft units/s |
| Movement / turn rate | 285 units/s / 0.4 |
| Sight day / night | 1800 / 800 |
| Collision / hover height | 24 / 150 |
| Derived level-one / level-25 HP | 530 / 1385 |
| Derived level-one / level-25 mana | 195 / 754 |
| Level-one armor | 1.94, from agility and the shared hero armor offset |

Ordinary skills train at hero levels **1/3/5/7**, ultimate at **6/11/16**.
Hero levels grant attributes and normal attack damage through primary agility;
spell damage follows skill rank, with no automatic hero-level amplification.
Attack/cast backswing, exact native turning and hovering are not new engine
implementations. The playable hero uses Polyworld's own Ranger model/portrait
and ground navigation, rather than reproducing the reference flying appearance.

## Four abilities

| GotA ability | Source | Normal-rank values |
| --- | --- | --- |
| Q Caustic Bolts | Poison Attack, A09V / AEpa | +1 physical attack damage; 10/16/22/28 magical DPS; 10/20/30/40% attack and movement slow; two seconds; mana 20; cooldown 4/3/0/0s; manual range 600 |
| W Withering Venom | Nethertoxin, A1A3 and S84/S94/S74 | Base bonus 2.5 × rank, doubles at each 80/60/40/20% health boundary; half against nonheroes; integer floor after scaling; attack-start bonus lasts 0.35s |
| E Barbed Scales | Corrosive Skin, A0MM and SA4–SE4 | Additional magic resistance 10/15/20/25%; retaliation 10/15/20/25 magical DPS and matching attack/movement slow; four-second refresh deadline |
| R Virulent Sting | Viper Strike, A080 / AEsh | 60/100/145 magical DPS; initial attack/movement slow 40/60/80%; duration 5.1s; mana 125/175/250; cooldown 80/50/30s; range 500; homing speed 1200 |

### Attack modifier and health bands

A09V has no binary overrides. DataA is the single extra attack damage;
DataB is poison DPS, DataC/D are attack/movement slow and stacking type 8
allows lethal poison without stacking damage or speed modifiers. Autocast uses
the ordinary 575 attack range; a manual enemy-target order uses 600. Self-target
cast toggles autocast. Mana and cooldown are spent on release, and the projectile
snapshots rank. Missed attacks do not apply poison. Successful repeated hits
refresh the deadline, preserving the existing one-second pulse phase. Immunity
and the supported ordinary dispel remove the Q poison. Native orb priority,
autocast event sequencing and inherited poison clock details remain adapters.

The W script calculates health at attack start, not projectile impact. Exact
80/60/40/20% belongs to the next doubled band. At rank one the hero bonuses
are 2/5/10/20/40; nonheroes, including buildings, get 1/2/5/10/20 after flooring.
At rank four the maximum is 160 against heroes and 80 against other targets.
The script applies flat attack damage through B61 and clears it after 0.35s.
The adapter snapshots the bonus at swing start and expires it on that deadline;
a heavily slowed attack can lose it before release. S94’s ordinary attack-start path honors its lock, while the explicit poison-
cast path bypasses it. Each S84 calculation owns a separate S74 clear callback;
see the manual-bonus follow-up below for the implemented event adapter.

### Retaliation and resistance

A0MM's native item-defense factor supplies the extra multiplicative magical
resistance: with normal hero resistance, rank four receives 75% × 75% of
ordinary magical damage. Physical and pure damage do not receive this reduction.
Any enemy nonstructure damage source can trigger the scripted retaliation,
including a caster or periodic-damage source; immune attackers are excluded.
The source's MHI test is its magic-immunity predicate. Retaliation is registered
before supported shield absorption for positive incoming damage; native zero-hit,
owned-dummy, illusion-owner and special unit-category behavior remains unverified.

SB4 uses a global per-victim deadline. A hit strictly before that deadline
extends it while preserving the existing timer's source, rank and pulse phase.
A hit at or after the deadline creates another timer, even if the previous
timer has not cleaned up. The timers then read the same refreshed deadline.
SA4 checks once per second and removes the shared helpers and clears that
deadline if it is **strictly earlier** than the callback or the target is immune.
Thus an unrefreshed timer permits a fourth pulse at four seconds, then cleans up
on its next callback. See the gameplay-144 follow-up for the overlapping case.
Caster death does not cancel a released timer. E's magic resistance remains a
passive separate from the removable retaliation status.

### Homing ultimate and native engine interpretation

A080 has no normal-rank binary overrides. DataA is DPS; DataB/C are slows,
DataD is the one-second decay interval, and **Cast1=1 is AEsh's poison pulse
interval**, not the hero's cast point. The normal ranks have no authored DataE
initial damage. The adapter therefore deals five pulses at seconds 1–5 after
impact, totalling 300/500/725 before resistance, with no upfront nuke.

The slow recovers linearly by 8/12/16 percentage points per second. Damage is
blocked by spell immunity, but the slow applies through immunity. Afflicted
allied heroes strictly below 25% maximum life can be explicitly attacked and
denied; this path grants no ordinary kill gold/XP. Enemy deny-XP sharing remains
a separate migration. Caster death after release does not cancel the projectile
or poison. Native Shadow Strike dispel/buff-removal exceptions, repeated ultimate
refreshes, and exact subsecond recovery/event priority are not fully reproduced.

Supporting interpretation only: [AEpa bonus damage](https://www.hiveworkshop.com/threads/spell-ability-damage-types-and-what-they-mean.316271/),
[AEsh pulse interval](https://www.hiveworkshop.com/threads/shadowstrike-casting-time-like-in-x-seconds-before-casting.301135/),
[legacy slow and deny behavior](https://www.dotawiki.de/index.php?title=Viper).
All actual balance values above come from the archive. Slows currently combine
additively in GotA's shared slow model; native buff stacking priority is unverified.
Timers round to the existing 30ms simulation steps, with repeating callbacks
derived from their initial timestamp to avoid accumulated rounding drift.

## Original art and verification

Four new colorful 128×128 RGBA paintings, descriptions, CC0 provenance and hashes
are stored in `polyworld_art/abilities/` (art commit `7c30a55`). They use original text-only generation,
without external artwork. The hero model and portrait remain shared original
assets pending a bespoke character.

`test_venom_archer.nim` checks attributes, all rank gates, health-band boundaries
and flooring, nonhero bonuses, poison refresh/dispels/lethality, resistance and
pure damage, retaliation source/rank retention, immunity and strict deadline,
homing and five pulses, slow recovery, caster death, allied deny boundaries and
rewards, real manual/autocast release, cooldown/mana, evasion and clone/hash state.
Roster, draft, bot, combat, replay, network and native frontend checks accompany
this port. The reference policies enable the new attack toggle and support its
single-target ultimate; their mirrored sources remain identical.

Validation completed: 40 relevant test modules and the native GotA build pass.
Scoped new-art image, color, manifest hash, catalog coverage and LFS checks pass.

## Poison scheduling follow-up — gameplay 121

The poison updater previously processed only one due callback before checking
expiry. If several seconds were due in one update, it could discard Caustic
Bolts or Virulent Sting with scheduled pulses still unprocessed, or delay
Barbed Scales' remaining callbacks across later updates. The scheduler now
processes every due pulse up to the existing deadline before removing a timer.
Each callback remains anchored to its original start and pulse count.

This preserves the port's existing two one-second Q pulses and five R pulses,
using A09V/A080's authored DPS, durations and the documented native-clock
interpretation. SA4 explicitly compares its stored deadline with a strict
less-than test before damage; E still allows its fourth callback at the
four-second deadline and removes the helper on the following callback if
unrefreshed. Its current first source/rank, refresh phase, ordinary-dispel and
immunity behavior are unchanged. Refreshing Q extends duration without delaying
the next pulse. Caster death does not cancel a released poison.

All due damage uses the existing collected-hit phase after timer compaction.
A time jump does not reconstruct intervening actor history: callbacks share the
published life/immunity state. Exact native floating timer boundaries, same-
frame dispel/death ordering, and native AEpa/AEsh pulse/refresh priority remain
adapters. No authored damage, speed, mana, cooldown or rank-gate numbers change.

The tooltip/reference card clarify Q refresh phase and the BASIC guide includes
current stats and callback behavior. Existing original colorful ability icons
remain in use. The downloaded archive, raw extracts, terrain and artwork stay
out of the repository.

Follow-up validation: the overdue-pulse regression failed on the old updater
and now passes across all Q/E/R ranks. Checks cover expiry damage totals,
strict retaliation cleanup, caster death, same-step idempotence, refresh-phase
retention and snapshot/hash reproduction. Venom Archer, content, base, spells,
abilities, replays, host, controls, tooltips, observations, attacks, Duskwarden
and Grove Sentinel passed (13 modules total), as did the native GotA build.
Archive hash, EC77 attributes, A09V/A080 damage fields, SA4's deadline test,
existing original card assets and embedded guide synchronization were verified.


## Manual bonus/callback follow-up — gameplay 140

S94's EVENT_PLAYER_UNIT_SPELL_CAST branch calls S84 for A09V without checking
the 4277 lock. Its ordinary attack-start branch checks that lock first. S84
always samples the selected victim's health and current A1A3 rank, then creates
an independent 0.35s trigger. S74 unconditionally clears the B61 bonus and lock.
Consequently a later calculation does not cancel earlier clear callbacks.

The old port rejected recalculation during the ordinary lock for manual shots
too, and represented the lifetime with only one countdown. Manually ordered
Caustic Bolts now recalculate Withering Venom at their attack start even while
locked. Each calculation records its own clear callback. An earlier callback
can remove a newer manual bonus; the later callback can in turn clear another
bonus created after the first expires. Ordinary starts still respect the lock.
An unlearned W creates neither a bonus nor a clear callback.

The callback ledger is cloned/restored with the world and included in replay
hashes. It retains callbacks through death, matching S74's lack of a life check;
removed recipients are ignored on expiry. Damage tables, health bands, mana,
poison, attack cadence, stats and skill gates are unchanged. Existing colorful
original icons are reused. Gameplay version 140 excludes older-rule replays;
the tape container remains 9.

The explicit native spell-cast event is adapted to the beginning of GotA's
manually ordered attack swing, after range/target acquisition rather than when
the command is accepted. Exact native orb/autocast event ordering, same-step
callback priority and the old client's substep clock remain unverified. Callbacks
quantize upward to 30ms steps and run before planning the next attacks.

Regressions exercise real ordinary and manually ordered attacks at all four W
ranks, change the target from full life to the 20% band during the lock, and
check the recomputed bonus. They then verify both overlapping clear callbacks,
a fresh ordinary bonus between them, full cleanup, ledger hash sensitivity,
independent snapshots, exact restore/replay results and no timers at rank zero.
The manual-bonus regression fails before the fix and passes afterward.

Manual-bonus validation passed: Venom Archer, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks, Rime Huntress and
Nightveil (13 modules), plus the native GotA build. Archive SHA-256 and embedded
guide synchronization were verified. No reference archive or extracted source
is tracked.


## Posthumous retaliation follow-up — gameplay 141

SC4 excludes allied/structure and immune damage sources, but does not require
a living source. SB4 registers SA4 for a future death and a repeating one-second
clock. SA4 cancels on that death event, expiry or immunity; it has no ordinary
life check before MQI. A timer created after an attacker has already died is
therefore different from a timer whose recipient dies later.

The port now permits retaliation from a dead attacker's released damage. Such
a newly registered timer retains its original pulse clock while the recipient
is dead. Dead pulses deal no damage and are not banked for revival. An early
revival receives only remaining pulses and supported slowing. Once observed
alive, a later death removes the timer normally. Buyback/respawn preserves only
these posthumously registered timers; ordinary incoming poison is still cleared.
Removed recipients are discarded and a timer expires if no revival happens.

The per-timer revival state is cloned and hashed. Damage ranks, strict deadline,
pinned source/rank, immunity, resistance, stats and level gates are unchanged.
Existing colorful original art is reused. Gameplay version 141 excludes older-
rule replays; the tape container remains 9. Exact native death/registration event
priority, buff presentation on corpses and resurrection-specific helper/aura
refresh remain unverified; the existing status/timing adapter is retained.

Regressions cover all four ranks, posthumous hero damage, an inactive corpse,
early revival with no accumulated damage, all remaining pulses, cancellation
on a later death, expiry without revival, a dead creep source, and unchanged
removal for ordinary poison. A real death and buyback flow verifies preservation
through respawn, with exact snapshot replay. Tests also verify revival-flag hash
sensitivity and snapshot independence. The registration regression fails on the
old dead-source rejection and passes after this change.

Posthumous-retaliation validation passed: Venom Archer, content, base, spells,
abilities, replays, host, controls, tooltips, observations, attacks, Rime
Huntress, Nightveil and buybacks (14 modules), plus the native GotA build.
The buyback fixture now expects the already implemented reference cooldown,
recharge and spent-charge preservation; its affected checks passed on rerun.
Archive SHA-256 and embedded guide synchronization were verified. No reference
archive or extracted source is tracked.


## Shared retaliation deadline follow-up — gameplay 144

SB4 compares the shared target deadline with `now` using strict `>` for a
refresh. At equality or later it creates another one-second SA4 timer and stores
that timer's caster/rank. Both old and new timers read the newly extended target
deadline. The old port used `>=` and retained only one timer; even a later hit
before cleanup failed to extend the old timer's deadline.

Barbed Scales now preserves independent pulse phases, sources and ranks while
sharing the deadline. Each SA4 cleanup clears the shared deadline and all slow
helpers. Other timers remain registered until their own callbacks; a new hit
before one of those callbacks can extend the shared deadline again, allowing
that older timer to resume damage without restoring its removed helper.
Normal pre-deadline refresh still retains the first source/rank. Immunity and
future deaths retain their existing cancellation rules, including posthumous
creation and early revival. Sources may die without cancelling their timers.

Overdue retaliation callbacks run in scheduled order, with stable timer order
for equal ticks. They use GotA's current actor/immunity state and collected
combat model, not reconstructed historical state or native event ordering.
The existing 30ms quantization is retained. The A23U/V/W/X spellbook helpers
contain A23P/Q/R/S slows with the same B0EA buff. GotA represents active helpers
with one strongest nonstacking slow; historical cross-rank aura priority and
refresh/linger timing remain an explicit native-engine adapter. This correction
establishes script timer/deadline/cleanup behavior, not those engine details.

No hero stats, learned-rank damage tables, training gates, names or colorful
original icons change. Gameplay version 144 rejects older-rule replays; the
tape container remains 9. The reference archive and raw extracts stay ignored.

Regressions cover all four E ranks, hits before/at/after expiry, both orderings
of a boundary hit and pending callback, independent damage/source/phase,
nonstacking slow, shared cleanup, a new hit between cleanup callbacks, immunity,
and helper/deadline snapshot hashes. Existing posthumous/buyback tests remain.

Validation: Venom Archer, content, base, spells, abilities, replays, host,
controls, tooltips, observations, attacks, buybacks and Grove Sentinel passed
(13 modules), plus the native GotA build. The boundary regression failed before
the fix and passed afterward. The archive SHA-256, SB4/SA4 strict comparisons,
four-second GJI constant and embedded guide synchronization were verified.
No reference archive, raw export, source or artwork is tracked.


## Virulent Sting release-position follow-up — gameplay 147

A080 is native AEsh with three normal ranks. Its NightElfAbilityFunc entry
explicitly sets `Missilespeed=1200`, `MissileHoming=1` and `MissileArc=0.0`.
The normal object rows author 60/100/145 DPS, 40/60/80% movement/attack slow,
one-second poison intervals and 5.1-second duration. No normal-rank initial
damage is authored. R remains trainable at hero levels 6/11/16, with mana
125/175/250 and cooldowns 80/50/30 seconds.

The existing homing adapter now initializes the missile origin and position
from the caster when the 0.3s windup releases. Previously it retained the
cast-start position, so displacement during windup could shift the impact and
therefore the poison's whole schedule. Released missiles still follow their
selected living target independently of later caster displacement or death.

Poison remains impact-anchored: no initial nuke, first damage after one second,
five ordinary pulses, with the existing per-second slow recovery. The existing
adapter begins travel on the step after release. This fixes its planar launch
position; it does not establish historical native missile launch offsets,
substep/event ordering, rank/resource selection during windup, or every native
Shadow Strike buff exception. The 30ms timing and existing native interpretation
above remain explicit limits. Names, stats, damage tables, learning gates and
original colorful Virulent Sting art are unchanged. Gameplay version 147
rejects older-rule replays; the tape container remains 9.

The new regression fails on the previous cast-start launch point. For all three
R ranks it displaces the caster in both directions during windup, verifies no
early release or resource spending, checks the live origin and travel delay,
then confirms impact starts the poison without damage, correct initial slow,
the first one-second damage/recovery callback, persistence after caster movement
and death, and pending-cast snapshot/hash reproduction.

Release-position validation passed: Venom Archer, content, base, spells,
abilities, replays, host, controls, tooltips, observations, attacks, Ironbolt
and Veilbinder (13 modules), plus the native GotA build. The archive SHA-256,
A080's normal-rank damage/slow/interval/duration/learning fields, authored
homing metadata and embedded guide synchronization were verified. No reference
archive or extracted content is tracked.


## Repeatable object, script and live health-band audit

Run `python3 games/gods_of_the_arena/tools/audit_venom_archer_spells.py`.
The authoring tool verifies the reference archive SHA-256, compiles current
GotA content and isolated health-band probes, and performs **292 checks across
15 normal ranks**. It compares A09V/A1A3/A0MM/A080 rank gates and passive flags;
Q/R poison damage, slow, duration, mana, cooldown and range; Q's extra attack
damage/autocast flag; and R's unit cast point. A080's Cast field is not added
to the hero's cast point: it retains its established native poison-interval
interpretation. Unsupported normal-rank binary overrides fail for investigation;
A1A3's unused fifth-and-higher modifications are excluded.

Selected S84 expressions supply the 2.5-per-rank bonus, nonhero divisor,
strictly-greater health-band comparisons, successive multipliers and 0.35-second
bonus lifetime. SA4 supplies retaliation damage; GJI supplies the four-second
refresh deadline. A0MM supplies multiplicative magic resistance and the
A23S/P/Q/R helpers supply both retaliation slows at their respective ranks.

The compiled `venomBandBonus` adapter receives **160 live samples** across four
W ranks: heroes and creeps at full health and around each 80/60/40/20% boundary,
with whole life and 0.0001 HP deficits. Expected damage is calculated from the
selected script expressions, with flooring after nonhero scaling. Hero fixtures
use 1000 maximum HP and creep fixtures the existing 60-HP lane-creep maximum;
that fixture does not change creep balance or assert a reference creep port.

These probes check the health calculation directly, not projectile impact or
full native event dispatch. The tool does not prove poison pulse/refresh timing,
orb priority, missile behavior, cross-rank aura priority, native resistance
stacking order, the entire B61 dispatcher or immunity/dispel interactions.
Those functional tests and the limitations documented above remain necessary.
Selected expression matching is not a reference script interpreter, and the
tool does not authenticate every extracted record against the archive or
resolve arbitrary binary overrides.

Validation passed: 292 audit checks, the Venom Archer functional module and the
shared 482-check hero/stat/name/unlock audit. In-memory mutations exercised
36 mismatch rejections covering compiled fields, live samples, script values,
helper/resistance records, gates, missing spells and unsupported overrides.
Existing unused passive-rank modifications were correctly excluded. Reference
files were not modified. No gameplay rules, original colorful icons or replay
versions changed. The map, extracts and generated audit files remain ignored
and untracked.
