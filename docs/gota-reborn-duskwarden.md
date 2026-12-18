# Duskwarden: normal 6.78c protective melee kit

The existing Death Knight is now displayed as **Duskwarden**, using the approved
Abaddon mapping. The hero enum remains ordinal 5; existing own character and
portrait assets remain in use. Its four ability IDs retain their ordinals,
with new player-facing names and original icons.

## Authority and stats

The local 6.78c archive identified by `AGENTS.md` remains the direct source.
The inspected unit is `Udea`; the normal abilities are A0I3, A0MF, A0MG and
A0NS. Object SLK data, binary ability modifications and the normal script paths
were reconciled. No reference archive, extracted source, terrain or art is
tracked in Git.

| Property | Source-derived implementation |
| --- | --- |
| Primary attribute | Strength |
| Strength / growth | 23 / 2.7 per level |
| Agility / growth | 17 / 1.5 per level |
| Intelligence / growth | 21 / 2.0 per level |
| Level-one HP / mana | 587 / 273 |
| Level-25 HP / mana, without items or training | 1803 / 897 |
| Level-one attack | 30 + 2d6 + 23 strength = 55–65, average 60 |
| Base attack time / attack point | 1.7 / 0.56 seconds, modified by attack speed |
| Base movement | 310 Warcraft units/second |
| Attack range / collision | 128 / 24 Warcraft units |
| Cast point / turn-rate scalar | 0.452 seconds / 0.5 |
| Base armor field / derived level-one armor | 1 / 2.38 |
| Day / night sight | 1800 / 800 Warcraft units |
| Base HP / mana regeneration | 0.25 / 0.01 per second, plus attribute regeneration |

The attack-roll path now supports the authored number of dice rather than
assuming one die. That change originally left other heroes on their prior attack
rolls; their subsequent individual ports supply their own authored dice. Coordinates still use one terrain tile per 128 Warcraft units and the
existing Q16.16 tile simulation adapter.

All normal skill ranks become eligible at hero levels **1/3/5/7**. The ultimate
becomes eligible at **6/11/16**. Players spend banked skill points; unlocks are
not automatic upgrades. Hero levels increase attributes and ordinary attack
damage, without generic spell amplification. The shared level cap remains 25.

## Ability rules

| Slot / new name | Normal ranks and costs |
| --- | --- |
| Q / Grave Coil | 100/150/200/250 healing to allies above one HP, magical damage otherwise; 50/75/100/125 separate self damage; 75 mana; 5-second cooldown; 800 range; cannot target self |
| W / Umbral Shell | 110/140/170/200 damage absorption and full-capacity explosion damage; 100/105/110/115 mana; 12/10/8/6-second cooldown; 500 cast range; 15-second lifetime; 700 explosion search radius |
| E / Winterbrand | Passive; victim movement and attack slow of 5/10/15/20% for 2.5 seconds; attackers receive 10/20/30/40% attack speed and 15% movement for 4.5 seconds |
| R / Reclaimed Time | Dispels negative effects and converts subsequent damage into healing for 3/4/5 seconds; no mana cost; 60/50/40-second cooldown; instant manual activation, plus the scripted automatic trigger |

### Grave Coil

A0I3 targets both sides but excludes the caster. Its script computes the self
hit as `25 + 25 * rank` and doubles that amount for healing or enemy damage.
Healing can affect friendly creeps as well as heroes. The self hit uses the
script's distinct armor/resistance-ignoring damage combination. It can consume
an existing shell, become healing during Reclaimed Time, or kill the caster.
A self kill does not award an opposing hero a kill or killer gold in GotA.
Cast interruption before the release point spends no mana and starts no
cooldown. The source applies the target effect without a travelling projectile.

### Umbral Shell

A0MF supplies targeting, lifetime, costs and cooldowns. The normal script sets
absorption to 110/140/170/200. Damage absorption occurs after armor/resistance.
The script's overflow comparison is strict: damage equal to the remaining
capacity exhausts it without immediately bursting; the next positive hit or
lifetime expiry bursts it. Applying another shell first bursts the old one.

The explosion always uses the original full rank capacity, even after partial
absorption. The script searches **700** units and filters for visible enemies;
A0MJ supplies 110/140/170/200 damage. Its separate forked-lightning UI area of
200 is not the scripted search radius. Allies and structures are excluded.
Application dispels the currently modeled negative effects: stuns, roots,
silences, frost slow and Winterbrand's victim mark. Positive buffs remain.

### Winterbrand

A0MG inherits native Apoi behavior: the actual attack impact applies the victim
mark. A0MH supplies the attacker's bloodlust-style bonus and 4.5-second duration.
The script grants that bonus at attack start, including to allies attacking an
already marked enemy. A canceled attack can therefore grant the attacker buff
without applying a fresh victim mark. Duskwarden's own learned passive also
grants the attacker buff against enemy structures; structures receive no unit
poison mark. Friendly denies do not grant or refresh that buff.

The map also authors **0.01 damage/second** in the native poison field. That
small amount is retained through fractional damage rather than discarded.
The native one-second pulse and same-source phase preservation are inheritance,
with [engine behavior notes](https://saschb2b.github.io/open-work-work/docs/games/warcraft-3/poison-attacks/)
and [Blizzard's poison description](https://classic.hiveworkshop.com/war3/basics/spellbasics.shtml)
as supporting context. Poison is nonlethal. Millisecond phase is advanced on
GotA ticks; refreshing the same source preserves it. Attack-speed modifiers
combine with agility and frost slow; movement percentages combine additively
with rally, frost and Winterbrand effects.

### Reclaimed Time

A0NS and its normal script path supply these older **3/4/5-second** durations;
this does not substitute a later game's 4/5/6-second table. The upgraded A1DA
variant is outside this normal-kit port. The active trigger offsets incoming
damage twice, giving net healing. An active ultimate bypasses shell absorption,
so the shell is preserved until its own expiry or replacement.

Automatic activation uses a strict current-life check **below 400**, with a
separate cooldown flag. It does not predict post-hit life. Warcraft's
EVENT_UNIT_DAMAGED exposes post-mitigation damage before subtracting life;
see [the engine event discussion](https://www.hiveworkshop.com/threads/geteventdamage-and-getwidgetlife-attempt-at-fix.296718/).
The activation branch sets the active flag without offsetting that triggering
hit. Accordingly, the first hit still lands; later hits heal. A large lethal
hit from above the threshold does not trigger a modern predictive save.
The automatic path cleanses modeled disables, interrupts pending spell windup,
and starts the same rank cooldown even if no manual command was possible.

## Integration and validation

The unit planner works on copies. Attack-start bonuses update the planned
attacker; victim marks apply to the published unit during actual hit resolution.
Creep shield timers run before planning, so an expired shell cannot be restored
by publishing an old copy. Damage reactions and shell explosions run through
the deterministic combat path. Sub-HP damage is carried in queued hits; the
same support also preserves fractional cleave damage for Stormbound Knight.
New buff state clones independently and participates in replay hashes.
Hero death/respawn clears these buffs, while reference cooldowns remain intact.

The base bot uses Coil on an injured ally or enemy, shields itself in combat,
and saves manual Reclaimed Time for injury. It skips the passive. Human input
cannot arm the passive. Hover cards describe health cost, shield capacity,
passive bonuses, duration, eligibility and the automatic threshold. The hosted
base policy mirror matches the game policy source.

The four current ability icons are original full-color 128x128 fantasy paintings,
published in `polyworld_art` commit `8e45952`. They replace the initial neutral
icons from `a64d78f`. Current prompts and finishing provenance are recorded in
`abilities/reborn_color_provenance.md`; the initial notice is retained as
history. The color paintings pass dimension, substantive-color and matching-
description checks and were visually reviewed at icon size. All nine new asset records and four LFS pointers were verified;
`git lfs fsck` passed. The broader art checkout still has its pre-existing
inventory discrepancies, oversized ignored temporary GLBs and missing Pillow
for CharGen checks. The inventory discrepancy is unchanged against HEAD.

Validation covers Duskwarden, content, spell input/resources, controls,
progression, base bot, both previously ported heroes, replays, tooltips, shared
leveling, drafts and item/ability integration, plus a native client build.
The dedicated test includes real melee attacks, real ally attack-start buffs,
and real creep shield expiry across the planning/publishing boundary.
The original port used gameplay replay version **95**; the tape container
remains version 9. The fractional-threshold follow-up below uses version 111.

## Limits of the current engine

This is the normal kit within GotA's present unit/item model, not a bit-exact
Warcraft runtime. Durations use the 30ms clock; HP fractions use 1/10000 HP;
cast/turn animation timing uses GotA's renderer and steering. Only supported
status effects are dispelled. Exact spell-immunity exceptions, spell block,
illusions, special Warcraft target categories, native callback ordering across
overlapping damage reactions, upgraded-item variants and sub-one-HP engine
death quirks remain shared engine limits. Attribute Bonus training and reference
items remain separate work. All fifteen approved hero core kits have since
been ported; this does not establish overall match-balance or creep parity.

## Fractional threshold follow-up — gameplay 111

The normal MU3 damage-event branch compares `UNIT_STATE_LIFE < 400` before
subtracting the triggering hit. It uses real current life, rather than a whole
HP display value. GotA stores this as `hp - damageRemainder / 10000`.
The automatic threshold now includes that remainder: 400.0000 does not
activate, while 399.9999 does. A hit that first crosses below the threshold
still waits for a later damage event; cooldown and the triggering-hit behavior
are unchanged. This corrects an adapter precision bug, without new numbers.

The public hero card and BASIC guide now show the current Duskwarden name,
original colorful icons, stat progression, spell ranks, costs and unlock gates.
The obsolete guide claim that Grave Coil roots its target has been removed.
Reference archives and extracted data remain ignored and untracked.

Validation: the new threshold regression failed before the fix and now passes
for all three ultimate ranks, strict boundary samples, subsequent healing,
cooldown blocking, fractional damage crossing the threshold, and snapshot/hash
reproduction. The dedicated Duskwarden checks plus content, base, spells,
abilities, replays, leveling, attacks, host, controls and tooltips all passed
(11 modules total), as did the native GotA build. The archive hash, four card
icon paths and embedded guide synchronization were verified.

## Grave Coil boundary follow-up — gameplay 122

MY3's target branch explicitly requires both an allied target and real
`UNIT_STATE_LIFE > 1` before adding `2 × (25 + 25 × rank)` life. Its `else`
branch applies the same amount as magical damage, including when that target
is allied at one HP or less. The previous port healed all allies regardless
of this condition. Grave Coil now uses fractional current life for the branch:
**1.0000 HP takes damage; 1.0001 HP receives healing**. Last Ember's floor can
prevent the harmful branch from killing the patient; it does not grant a heal.
The separate caster health cost still applies in either case.

The shared hit path recognizes this specific allied ability-damage exception.
It permits the scripted creep hit and sends friendly hero/creep deaths through
the current deny accounting, without an ordinary kill bounty, killer XP or an
enemy team kill. The exception does not grant new basic-attack deny orders and
excludes the caster's separate self hit. This uses GotA's existing deny/economy
adapter; it does not establish historical deny-XP-sharing parity.

The ally-creep healing branch also clears fractional deficits on overhealing,
matching its capped life addition. Source rank values, costs, range, cast point,
resource timing and cooldowns remain unchanged. MY3's zero-delay timer for the
self hit stays adapted to the existing collected combat phase; exact native
reentrancy, ally-death event ordering and shield-removal exceptions are not
asserted as bit-identical.

The card, tooltip and BASIC guide explicitly describe the dangerous one-HP
case. Existing original colorful icons remain in use. The authoritative map
and raw extracts remain ignored and untracked.

Follow-up validation: the new allied-boundary/creep-cap regression failed
before the fix and passes for every normal Q rank. Checks cover hero/creep
patients at 1.0000 versus 1.0001 HP, friendly-death rewards/team scores, Last
Ember protection, unchanged caster mana/health costs, unchanged basic-attack
deny restrictions and snapshot/hash reproduction. Duskwarden, content, base,
spells, abilities, replays, host, controls, tooltips, observations, attacks,
targets, progression, Venom Archer, Veilbinder, Grove Sentinel and Iron Guardian
passed (17 modules total), plus the native GotA build. Archive hash, MY3's
ally/life branch, source Udea attributes, original icon paths and embedded guide
synchronization were verified. No reference archive or raw extracts are tracked.


## Coil/shell release-rank follow-up — gameplay 133

MY3 runs at spell effect and calculates `25 + 25 × learned A0I3 rank` for the
self hit, with twice that amount for the selected target's healing or damage.
MN3 likewise reads A0MF rank at spell effect, selects 110/140/170/200 capacity,
and stores both capacity and rank on the shield trigger. Its later explosion
uses the stored rank through the MK3/MJ3 helper path. The old adapter froze
these effect ranks when the 0.452s windup began.

Grave Coil and Umbral Shell now capture learned effect rank at release. A legal
upgrade during windup improves Coil's healing/damage and its self-cost together,
or increases Shell's capacity and eventual explosion. Later training cannot
strengthen the existing shield. Coil's ally-life branch, separate self-damage
adapter, healing caps, shell lifetime, strict overflow check, dispel and visible
enemy burst rules remain unchanged. Stats, normal rank values and unlock gates
are retained; the existing colorful original icons are reused.

Coil's mana and cooldown are rank-independent. Shell's mana payment and cooldown
still use the shared cast-start specification; the native carrier's resource
selection after training mid-windup is not runtime-verified. This establishes
the scripted effect ranks, not that separate engine behavior. Gameplay version
133 excludes older-rule replays; the tape container remains 9.

Regressions train into ranks 2/3/4 during casting. Coil checks ally healing,
enemy damage, the matching self-cost, no early effects, and untouched alternate
recipients. Shell checks release capacity/rank, a later upgrade, unchanged
capacity through fifteen seconds, and full-capacity damage on expiry against
two enemies. Every scenario reproduces exact hashes after pending-cast restore.
The new self-cost regression fails on the old snapshot and passes afterward.

Release-rank validation passed: Duskwarden, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Grove Sentinel
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. No reference archive or extracted source is tracked.


## Winterbrand structure attack-start follow-up — gameplay 153

N13 accepts an attack event when the attacker has learned A0MG, regardless of
whether the victim is already marked. NO3 reads that learned rank and, when the
victim is an enemy, orders the A0MH helper to buff the attacker. Neither path
excludes structures. The victim's ability to receive A0MG's unit poison is a
separate rule; the bloodlust order targets the attacker, not the building.

The old attack-start adapter recognized only hero/creep victims and returned
before granting Duskwarden's boon against buildings or keeps. It now recognizes
valid living enemy towers, barracks and keeps for this learned-passive branch.
The existing A0MH values remain **10/20/30/40% attack speed**, **15% movement**
and **4.5 seconds**. The boon needs no landed hit and survives cancelling the
swing. Friendly or invalid targets do not grant or refresh it, while an existing
boon keeps its remaining duration. Attackers without A0MG do not borrow a boon
from a structure. Normal unit marking and marked-unit ally support are unchanged.

This uses GotA's existing immediate attack-start/Bloodlust buff adapter. Native
helper-cast ordering, immunity/stacking exceptions and special unit categories
remain the limitations described above. Hero stats, spell names, rank gates,
normal damage tables and colorful original icons are unchanged. Gameplay
version 153 rejects older-rule replays; the tape container remains 9.

The new structure regression fails before the fix. Every E rank covers towers,
barracks and keeps, exact boon rank/duration, attack/movement speed, no resource
or impact requirement, no friendly/invalid refresh, no unlearned ally bonus,
natural expiry and snapshot/hash reproduction. A real match starts and cancels
an attack against an exposed enemy tower before damage, retaining the boon;
dead structures do not grant it.

Structure-boon validation passed: Duskwarden, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks, towers and structures
(13 modules), plus the native GotA build. The old tower fixture assumed zero
hero armor; it now explicitly offsets the seeded hero's armor so its existing
range/reload/projectile assertions remain independent of reference mitigation.
No tower damage or hero armor rule changed. Archive SHA-256, N13/NO3/WP1,
A0MH's normal-rank boon fields and embedded guide synchronization were verified.
No reference archive or extracted content is tracked.


## Independent attack-start support rank — gameplay 154

N13 admits an attack-start event when its victim has B066 or its attacker has
learned A0MG. NO3 reads the attacker's learned rank. If positive, it saves that
rank in the **victim's slot 203**, before testing whether the victim is an enemy.
Otherwise it loads slot 203 for the A0MH support buff. This saved integer is
separate from A0MG's native poison/slow rank and duration.

GotA previously borrowed the poison rank for allied support. It now keeps a
per-target rank ledger updated by Duskwarden's attack starts. For example, an
existing rank-one mark can still slow at rank one after Duskwarden trains rank
two, starts another attack and cancels it; allies attacking that marked unit
receive the saved rank-two support buff. A friendly deny start can also update
the ledger, but grants Duskwarden no boon. A saved rank alone grants no buff:
an attacker without A0MG still needs an enemy victim with a current mark.
The existing structure attack-start support remains intact.

The ledger lives outside published actor buffers, preserving attack events
through the plan/publish pipeline. It follows stable GotA planning order rather
than claiming historical Warcraft simultaneous-event priority. Native slot 203
is tied to the unit handle: ordinary mark expiry, death and hero revival do not
clear it. GotA retains records across those states and discards a creep's record
when that actor is actually removed. The map's NTI removal wrapper likewise
flushes unit bookkeeping before RemoveUnit. This does not add new resurrection
or target-category mechanics.

Snapshot/restore explicitly copies the ledger. Hashes include sorted target IDs
and values, independent of table insertion order. Poison damage/slow, support
values and duration, other spells, stats, rank gates, original names and colorful
icons are unchanged. Existing Bloodlust ordering/immunity/priority adapters
remain. Gameplay version 154 rejects older-rule replays; tape container remains 9.

The new cancelled-start regression fails on the old poison-rank substitution.
It covers hero/creep victims, rank upgrades into 2/3/4, unchanged poison rank,
friendly-deny writes, actual skill training and allied attack starts, no support
from an unmarked stored rank, canonical hashes, independent copies, death/buyback,
creep-record removal and snapshot reproduction through real simulation ticks.
The original synthetic mark fixture now includes its preceding attack-start
record, matching the source event sequence.

Validation: all 15 relevant headless/replay-event modules passed (Duskwarden,
content, base, spells, abilities, replays, host, controls, tooltips, observations,
attacks, creeps, camps, Rime Huntress and buybacks). The native GotA client
compiled successfully. The reference archive SHA-256 was rechecked, and the
archive/readable extracts remain ignored and untracked.


## Grave Coil self-cost ordering — gameplay 159

MY3 performs its selected patient's heal or direct magical hit synchronously,
then saves the self-cost and calls `TimerStart(t,0,false,function MX3)`. MX3
later applies that saved cost to the caster. The script therefore separates
the patient effect from the deferred cost; the patient's actor ID cannot make
the cost happen first.

In GotA's collected-hit path, both damaging branches previously entered the
same hit list and were sorted first by target ID. A lower-ID caster could pay
the cost before its patient took damage. The comparator now places only Coil's
self-hit in a deferred phase after ordinary collected impacts, retaining the
existing deterministic ordering within each phase. Direct, uncollected casts
already execute the patient effect before their self-hit and are unchanged.
There is no added simulation tick or new persistent state.

The distinction matters for damage reactions. The regression gives the caster
a 110-point shell and 425 HP, and the patient an almost exhausted rank-four
shell. The patient hit bursts its shell first, exhausting the caster's shield
and lowering the caster below 400 HP. The later cost then activates Reclaimed
Time's existing pre-hit guard. Sorting the cost first instead spends part of
the shield while HP is still at least 400, leaving that activation absent.
This example exercises GotA's existing instantaneous shell-reaction adapter.

This is an explicit zero-timer integration adapter within the simultaneous
combat model: ordinary impacts then deferred Coil costs on the same 30ms step.
It establishes the script's patient-before-cost dependency, not identical
historical timer dispatch relative to every other native event. Simultaneous
unrelated hits and multiple deferred costs keep GotA's established tie order;
death/reward batching is unchanged.

Damage/healing, release-rank capture, 75 mana cost, five-second cooldown, 800
range, 0.452s cast point, one-HP ally branch, skill gates, stats, names and
colorful original icons are unchanged. Gameplay version 159 excludes old-rule
replays; tape container remains 9.

The order regression fails on the old comparator. It covers all four ranks,
both team/actor-ID orders, lethal/nonlethal hits and exact event order, plus
the nested-shield/automatic-ultimate interaction and pending-cast snapshot/hash
reproduction.


Ordering validation passed: Duskwarden, attacks, spells, abilities, content,
base, replays, host, controls, tooltips, observations, buybacks, Veilbinder,
reward events and denies (15 modules), plus the native GotA build. The deny
fixture now waits for actual HP loss rather than projectile release, and its
nonlethal case uses explicit armor buffs instead of obsolete pre-port hero
damage assumptions. Those are test-fixture corrections, not deny-rule changes.
Archive SHA-256, MY3/MX3's direct patient effect and zero timer, and embedded
guide synchronization were verified. Reference archive/extracts remain ignored
and untracked.


## Umbral Shell across hero death and revival — gameplay 167

MN3 saves the shell caster, patient handle, learned rank and absorption pool
on an independent trigger. It registers only the patient's damage event and a
15-second timer; it has no death listener. ML3's timer branch retrieves the
saved patient and calls MK3 at its current location, regardless of patient or
caster life. A dead patient's independent timer is therefore not cancelled by
ordinary hero death cleanup. These are direct normal-map script observations.

GotA previously reset all DuskStatus fields on hero death and again on respawn.
Both transitions now clear temporary Winterbrand and Reclaimed Time state while
retaining the shell's caster, rank, remaining absorption and remaining lifetime.
Existing corpse cooldown/status updates keep advancing that lifetime. Buyback
or the ordinary respawn branch neither refills its absorption nor restarts it.
An unconsumed shell expires once at its current patient location, including a
corpse, using its saved rank's full explosion damage. Caster death does not
cancel that expiry. The shell is consumed before burst damage as before.

This is a hero-lifecycle correction. Ordinary lethal overflow still bursts a
shell through the existing damage path before death. Explicit execution cleanse,
native dispel/damage reentrancy, removed creep handles and exact historical
callback ordering retain their existing adapters and are not newly verified
by this change. This does not remove those execution-specific limitations.
The original stats, distinct spell names, damage/capacity ranks, costs,
cooldowns, 1/3/5/7 and 6/11/16 gates and colorful original icons remain unchanged.
Gameplay 167 rejects older-rule replays; the tape container remains 9. Existing
DuskStatus cloning/hashing already includes all retained fields.

The regression fails on the former death reset. It covers all four shell ranks
with partly consumed pools, real hero death cleanup, remaining dead, buyback,
and the ordinary respawn branch (with its death deadline advanced by the fixture).
It verifies unchanged capacity and remaining lifetime, no early corpse burst,
full-rank damage on expiry even after caster death, one explosion only and exact
snapshot/hash reproduction. No reference map or artwork is imported.

Validation passed: Duskwarden, Iron Guardian, Frost Regent, Veilbinder, Nightveil,
buybacks, replays, base policies, BASIC host, controls, observations, attacks,
content and spells (14 modules), plus the native client build. The source
audit authenticated the archive hash and passed all 482 roster/stat/name/unlock
checks. The archive and raw reference extracts remain ignored and untracked.


## Repeatable object, helper, script and release audit

Run `python3 games/gods_of_the_arena/tools/audit_duskwarden_spells.py`.
The authoring tool verifies the archive SHA-256, compiles current GotA content
and isolated spell releases, and performs **143 checks across 15 normal ranks**.
It compares A0I3/A0MF/A0MG/A0NS costs, cooldowns, cast points, ranges and gates,
plus A0MH's attacker attack/movement bonuses and duration. Normal-rank binary
overrides on these carriers and A0MH/A0MJ are rejected for investigation;
the unused fourth ultimate rank is excluded.

The selected script expressions are MY3's self-cost and healing multiplier,
MN3's four shell capacities and timer lifetime, and MU3's normal ultimate
duration and cooldown expressions. The compiled shell damage is also compared
with A0MJ's normal forked-lightning damage. The ultimate's 0.01-second native
carrier duration is deliberately not substituted for its scripted 3/4/5 seconds.

Real casts at every active rank verify selected-ally Coil healing and separate
caster self-damage, Shell's stored rank/absorption/lifetime, and the ultimate's
applied lifetime. Fixtures advance only spell release, avoiding unrelated
regeneration, attacks or status expiry. They supplement the dedicated functional
tests covering damage reactions, ordering, poison and hero lifecycle behavior.

This is a narrow audit of selected expressions and outcomes, not a Warcraft
script interpreter or proof of native runtime parity. It does not authenticate
every extracted file against the archive, resolve arbitrary overrides, establish
native poison timing or prove the full damage/dispelling/event matrix. Existing
engine adapters and unresolved interactions described above remain unchanged.

Validation passed: all 143 checks, the Duskwarden functional module and the
shared 482-check hero/stat/name/unlock audit. In-memory mutations exercised
34 mismatch rejections covering compiled fields, release outcomes, script
constants, helper records, gates, missing spells and unsupported overrides.
An unused fourth-rank ultimate override was correctly excluded. No authoritative
file was modified. No gameplay rules, art or replay versions changed; the map,
extracted records and generated audit files remain ignored and untracked.
