# Embermaw: normal 6.78c health-scaling melee carry

The approved Berserker → Ursa mapping now appears as **Embermaw**, with
Faultbreaker, Ravager's Tempo, Rending Scars and Vital Furnace. Stable hero and
ability enum ordinals, model and portrait remain compatible. The core port used
gameplay 102; spell-effect refresh uses 119. Replay container remains 9. All
fifteen approved hero core kits have since been ported.

## Reference authority

The authority is the ignored local `DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
Trace Huth's unit balance, weapons, data and hero ability list; A03Y (AHtc),
A1P9 (ANcl), ANic and A0LC (Absk), reconciled against binary modifications;
JB3/JC3/JD3, JE3/JG3/JH3, OB1, B61 and NN[0..8] in the script; and helpers
A1N3/A1N6/A1N5/A1N7 plus A17F/G/H/C/D/E/J/I/L. The only A0LC binary
modifications are extra rank-four fields, not normal three-rank ultimate values.
A1N3 is a one-rank +400% speed helper; unused higher columns do not define
normal Overpower ranks. The old A059 carrier is not the learned A1P9 ability.
No map archive, extracted source or reference artwork is committed.

| Property | Source-derived value |
| --- | --- |
| Strength | 23 + 2.9 per level |
| Agility, primary | 18 + 2.1 per level |
| Intelligence | 16 + 1.5 per level |
| HP, levels 1 / 25 | 587 / 1898 |
| Mana, levels 1 / 25 | 208 / 676 |
| Physical attack, level 1 | 26 + 1d5 + 18 = 45–49, average 47 |
| Average physical attack, level 25 | 97 |
| Base armor / level-one derived armor | 4 / 5.52 |
| Movement / attack range | 310 / 128 Warcraft units |
| Base attack time / attack point | 1.7 / 0.3 seconds, modified by agility |
| Cast point / turn rate | 0.3 seconds / 0.5 |
| Sight, day / night; collision | 1800 / 800; 24 Warcraft units |
| Base HP / mana regeneration | Shared 0.25 / 0.01 per second, plus attributes |

Q/W/E ranks become eligible at 1/3/5/7, R at 6/11/16, spending skill points
under the shared level-25 cap. Agility improves ordinary attack damage and
speed; hero levels do not automatically amplify spell damage. E is passive.

## Abilities

| Slot / GotA name | DotA reference | Normal ranks |
| --- | --- | --- |
| Q / Faultbreaker | Earthshock | Self-centered 385-radius magical burst, 90/140/190/240 damage; 25/35/45/55% movement slow for 4s; 75 mana; 6s cooldown; 0.3s cast point |
| W / Ravager's Tempo | Overpower | +400 attack speed; 3/4/5/6 attack-start budget, captured at release; maximum 15s; 45/55/65/75 mana; 10s cooldown; 0.3s cast point |
| E / Rending Scars | Fury Swipes | Landed attacks add 15/20/25/30 physical damage per accumulated stack on that victim; each hit refreshes the 15s expiry |
| R / Vital Furnace | Enrage | Adds floor(5/6/7% of current health) as flat attack damage, polled every 0.25s; 15s duration; 25s cooldown; zero mana; instant Berserk carrier |

### Ground shock

A03Y's normal rank table supplies radius, damage, duration and movement slow.
There is no authored attack-speed slow. It damages enemy heroes/creeps in range
at release, respects hero magic resistance, and spell immunity blocks damage
and slow. It does not affect buildings, leap, stun or carry modern shard rules.
Ordinary dispels clear the movement slow. No simulation terrain is imported.

### Attack-start budget and native speed cap

JC3 adds A1N3 and starts a 15s timer. JB3 counts EVENT_PLAYER_UNIT_ATTACKED,
including attack starts that later miss or are cancelled. The counter removes
the helper at 2 + captured ability rank. Recasting after the 10s cooldown
replaces the previous timer/budget; remaining old and new budgets do not add.
Death and supported ordinary dispels remove the effect. Switching targets
consumes the same budget rather than cancelling it outright.

The adapter snapshots the speed boost for a swing that has already started,
so the final budgeted attack can finish at boosted speed even as its last
charge is consumed. Exact native cancellation/animation event ordering remains
unverified. Attack timing clamps total speed, including agility, to 20–500% of
base; otherwise +400 plus agility would incorrectly exceed the old engine cap.
The map supplies A1N3's +400 value; the inherited engine cap has supporting
[contemporary Warcraft documentation](https://www.hiveworkshop.com/threads/units-max-attack-speed.233620/).

### Native Incinerate adapter

ANic supplies a 15-second hero/creep duration and 15/20/25/30 added damage per
stack. The adapter advances a per-caster/per-target counter after a successful
weapon hit, adding the accumulated bonus to that physical impact. Misses,
spells, buildings, allied denies and returning neutral camps add no scars.
Armor reduces the combined physical hit; spell immunity does not remove the
physical bonus. Changing victims preserves the previous victim's counter until
expiry. Existing stacks use the currently learned rank on the next hit.

The ledger survives caster death, is pruned on victim death/expiry, and is
cloned/hashed for replays. Native duplicate-caster sharing, exact Incinerate
orb priority with future item modifiers, native dispel exceptions and corpse
removal presentation remain unverified. GotA keeps independent caster ledgers;
normal team drafts allow only one of this hero on each team. The native
Incinerate implementation is engine behavior, not JASS source in the map;
the map's fields remain authoritative, while the ledger is our adapter.

### Current health is polled, not frozen

JE3 reads current learned rank and current life every quarter second and calls
B61 with the floored bonus. B61 writes only NN[0] through NN[8], confirmed as
1/2/4/8/16/32/64/128/256 flat-damage helpers. The adapter retains the low nine
bits even for extreme custom HP values; normal level-25 values are far below
that boundary. Fractional damage remainder is included when deriving current
life. The adapter keeps the first bonus on the first 0.25s callback rather than at
activation; same-event trigger registration behavior is noted below.
Healing raises it and damage lowers it on subsequent callbacks. Death, expiry
or the supported dispel path clears the bonus. It is flat attack damage,
including against buildings, not spell amplification or damage reduction.
There is no modern damage-resistance ultimate in this port.

## Artwork, tests and integration

Four original full-color 128×128 RGBA paintings live in `polyworld_art/abilities`
under `faultbreaker`, `ravager_tempo`, `rending_scars` and `vital_furnace`, with
matching descriptions, CC0 provenance and manifest hashes. Art commit
`4b243b8` is pushed. Scoped dimensions/color, visual contact sheet, manifest
hashes and LFS checks pass; the pre-existing catalog mismatch set is unchanged.

`test_embermaw.nim` covers stats, ranks/gates, radial damage/resistance/immunity,
slow duration, per-target stacks, expiry/refresh, misses, clone/hash isolation,
quarter-second health/rank polling, fractional life, attack-start budgets,
speed cap, refresh, dispel and death. Related roster, combat, bot, replay, host,
UI and native build checks run before committing. Older generic tests now use
explicit armor offsets or source-derived mitigation expectations because there
is no longer an unported unarmored hero to use as a dummy. Long attack tests
account for natural regeneration. No production test-only mitigation switch
was introduced.

The broader art validators still report pre-existing unregistered catalog files,
oversized ignored temporary GLBs and missing Pillow. Scoped new-art checks pass.

Validation completed: 28 relevant test modules and the native GotA build pass.
The shared slow-stacking and animation model, native orb priority and special
visibility/corpse interactions still have the engine-parity limits noted above.

## Global spell-effect follow-up — gameplay 119

JG3 registers JE3 for a 0.25s timer, caster death and global
`EVENT_PLAYER_UNIT_SPELL_EFFECT` through TFI. In the event callback, the
caster/target checks guard removal by a recognized purge, not the ordinary
recalculation branch. Therefore other units' spell effects can re-read the
active hero's current life and learned rank between timer callbacks. The old
adapter only recalculated on the quarter-second timer.

A shared value calculation now serves the timer and supported hero release
paths. Own, allied and enemy releases update every active Vital Furnace;
Sureflight Chorus's ability toggle also dispatches that event. Neither path
changes the independent millisecond timer phase, remaining duration, authored
5/6/7% formula, flooring or nine-bit helper adapter. Cancelled casts and arrow-
autocast mode switches are not successful spell effects and do not refresh it.
No new state is needed; the damage value, phase and duration already clone/hash.

Event handling is adapted to GotA's collected combat pipeline: refresh occurs
after resources are committed and before the triggering spell's instant effects
resolve. Native ordering relative to other damage/heal handlers has not been
measured. New Vital Furnace activation remains zero until its first quarter-
second tick; whether a newly registered JE3 participates in that same native
dispatch is unresolved. At gameplay 119, item/manual-arrow events were not routed here; potion
activation is bridged in the gameplay-149 follow-up below. Hidden helper-unit casts are not synthesized as additional
global native spell events. This is a source-backed global-event condition
within the supported release paths, not exact Warcraft callback-order parity.

The reference card, tooltip and BASIC guide explain the extra refresh and keep
Embermaw's distinct names, stats and 1/3/5/7 versus 6/11/16 gates. Existing
original colorful icons remain in use; no raw map, exports or reference art
is committed.

Follow-up validation: the global-event regression failed on the timer-only
implementation and passes after the change. All three ultimate ranks cover
own, allied and enemy spell releases, fractional life, phase/duration retention
and snapshot/hash reproduction. Additional checks cover distant enemy ability
toggles, autocast-mode exclusion and cancelled windups. Embermaw, Rime Huntress,
content, base, spells, abilities, replays, host, controls, tooltips, observations,
attacks and Grove Sentinel passed (13 modules total), as did the native GotA
build. The final distance check passed a dedicated rerun. Archive hash, JG3's
global registration, Huth attributes, original icon paths, displayed names and
embedded guide synchronization were verified. Reference inputs remain untracked.


## Tempo release-rank follow-up — gameplay 135

JC3 runs at EVENT_PLAYER_UNIT_SPELL_EFFECT and reads the caster's learned A1P9
rank into the trigger. JB3 reads that saved rank and removes the speed helpers
after `2 + rank` attack-start events. The old port captured rank at the beginning
of the 0.3s windup, losing a charge after a legal mid-windup upgrade.

Ravager's Tempo now captures its budget at release: 3/4/5/6 attack starts.
Learning a rank during windup improves that cast; training afterward cannot add
charges. The +400 attack speed, fifteen-second lifetime, canceled/missed-start
counting, final-swing speed adapter, recast replacement and speed cap are
unchanged. Stats, normal rank values and level gates are retained, with the
existing colorful original icon.

This establishes the scripted budget rank. Mana payment still uses the shared
cast-start specification; native cost selection after mid-windup training is
not runtime-verified. Gameplay version 135 excludes older-rule replays; the tape
container remains 9. Existing native attack-event ordering limits still apply.

The regression casts the actual ability, trains into ranks 2/3/4 during windup,
then trains again after release when possible. Real combat ticks consume every
attack start, with canceled swings still counting, and verify boosted timing
through the final charge and exact budget exhaustion. Pending-cast restore
reproduces the full combat hash. The budget regression fails on the old snapshot
and passes with release-time capture.

Release-budget validation passed: Embermaw, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Stormcaller
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. No reference archive or extracted source is tracked.


## Potion spell-effect bridge — gameplay 149

JG3 subscribes JE3 to global `EVENT_PLAYER_UNIT_SPELL_EFFECT`, not merely the
active hero's own learned abilities. JE3's ordinary branch samples current
life and learned A0LC rank and applies `floor(life × (0.04 + 0.01 × rank))`
through B61. The existing nine-bit helper adapter, fractional-life sampling,
5/6/7% normal ranks and independent quarter-second timer are unchanged.

GotA now bridges successful Health Potion, Vitality Elixir, Mana Elixir,
Mana Potion and Poison Potion activations into that existing global refresh.
Self, allied and enemy users all qualify without a distance restriction. The
notification occurs only after validation succeeds and before the supported
item's heal, restoration or strike, matching GotA's existing hero-release
ordering adapter. Starting a recovery potion notifies once; its later recovery
ticks are not additional spell-effect activations. Rejected uses do not refresh.
This does not alter potion effects, prices, recovery or cooldown rules, and
those GotA items are not asserted to be numerical ports of reference items.

The active ultimate's remaining duration and quarter-second phase are preserved;
no extra state is introduced. The native JASS global subscription and formula
are source facts. Translating these existing GotA consumable activations to
that event, before their supported effects, is an explicit event integration
adapter; exact Warcraft item ability/event priority has not been measured.
Portal starts are bridged in the gameplay-152 follow-up below. Native scroll
balance/channel details, manual-arrow events and hidden helper casts remain
separate work. No new purge ability is introduced by these potions.

Hero stats, 1/3/5/7 and 6/11/16 gates, spell names, normal-rank values and the
existing original colorful icons remain unchanged. Gameplay version 149 rejects
older-rule replays; tape container remains 9. Reference files stay ignored.

The new regression fails before the bridge and passes afterward. It covers
all three R ranks, five consumables and own/allied/enemy users, fractional life,
pre-heal bonus sampling, unchanged phase/duration, actual item consumption and
snapshot/hash reproduction. Invalid slots, empty slots, full health/mana,
missing poison-strike targets and potion cooldowns do not notify the effect.

Potion-bridge validation passed: Embermaw, potions, content, base, spells,
abilities, replays, host, controls, tooltips, observations, attacks and Rime
Huntress (13 modules), plus the native GotA build. The potion integration test
had outdated flat-regeneration assumptions; it now compares a cloned match
without recovery potions, preserving exact potion-total assertions independently
of attribute regeneration. Its BASIC replay probe casts once so the normal
windup completes instead of repeatedly cancelling it. These are test-only
expectation/fixture corrections, not regeneration or cast-rule changes.
The archive SHA-256, JG3/JE3 registration/formula/purge branch and embedded guide
synchronization were verified. No reference map or extracted content is tracked.


## Self-cast immunity eligibility follow-up — gameplay 150

The map's A03Y is native AHtc, a caster-centered ground shock. A1P9 is an
instant/no-unit-target ANcl carrier whose JC3 path adds the attack-speed helper
to the caster. A0LC is native Absk, the instant self-buff carrier for JG3.
These casting carriers are distinct from Q's enemy damage/slow recipients.
Their normal values, helpers and learning gates remain as traced above.

GotA's self-target input adapter previously passed the caster through the same
immunity test used for a hostile unit target. This rejected all three active
spells while Embermaw had Grove Sentinel's immunity ward, both at command time
and if the ward arrived during a windup. The eligibility check now permits
Faultbreaker, Ravager's Tempo and Vital Furnace through caster immunity.
Ordinary action restrictions, windup cancellation and resource payment remain.

This does not add Faultbreaker to the list of damage effects that pierce
immunity. Enemy immunity still blocks its magical damage and movement slow;
ordinary enemies in range still receive both. Self buffs keep their existing
normal durations, ranks and helpers, and casting does not remove the ward.
The shared helper also retains the pre-existing Stormcaller/Frost Warden
self-cast exceptions, without changing either kit's effect rules.

This is a correction to GotA's native-carrier eligibility adapter, not a new
measurement of historical Warcraft event priority, purge ordering, hidden buff
exceptions or activation while other disables apply. Existing timing and native
helper limitations above remain. Stats, spell names, 1/3/5/7 versus 6/11/16
unlock gates and colorful original icons are unchanged. Gameplay version 150
rejects older-rule replays; tape container remains 9.

The new regression fails on the old immunity gate. It covers every rank of all
three self-casts while protected, a ward arriving during Q/W windup, no premature
mana payment, correct cooldowns and buff budgets, enemy immunity/range retention,
ultimate quarter-second damage sampling, taunt rejection and snapshot/hash replay.

Immunity-eligibility validation passed: Embermaw, Grove Sentinel, content,
base, spells, abilities, replays, host, controls, tooltips, observations,
attacks, Stormcaller and Frost Warden (14 modules), plus the native GotA build.
Archive SHA-256, carrier rows, JC3/TQI helper assignment and embedded guide
synchronization were verified. The reference archive and raw extracts remain
ignored and untracked.


## Portal-start spell-effect bridge — gameplay 152

The map registers ZTO for global `EVENT_PLAYER_UNIT_SPELL_EFFECT`; ZTO calls
E3O, which dispatches the A1R5/A231 teleport carriers to E1O/E2O. Those handlers
start a timer and register endcast interruption for the channel. JG3 separately
subscribes JE3's active current-health damage calculation to the same global
spell-effect event. The teleport's timer completion is not a second such event.

GotA now notifies the existing Vital Furnace refresh when a Portal Scroll start
passes validation, immediately before scroll consumption and channel setup.
Own, allied and enemy users qualify globally. A rejected use does not notify;
stopping or completing an already-started channel does not notify again. Normal
quarter-second samples still continue throughout channeling, with their phase
and remaining ultimate duration unchanged. No additional state is needed.

This completes the supported Portal Scroll activation bridge for Embermaw's
scripted global listener. Portal Scroll retains GotA's established landing,
channel, item, mana and cooldown rules; native scroll balance and every item/
ability event-priority interaction remain separate engine/item migration work.
The source facts are the event registrations, teleport dispatch/start paths and
JE3 formula; their translation to GotA's supported portal activation is an event
integration adapter. Hidden helper casts and manual-arrow dispatch remain out
of scope. Stats, 1/3/5/7 versus 6/11/16 gates, names, rank tables and existing
colorful original ability paintings are unchanged. Gameplay version 152 rejects
older-rule replays; the tape container remains 9.

The new start regression fails without the notification. It covers all three
R ranks and self/allied/enemy channel starts, fractional current life, unchanged
phase/duration, consumption, cancellation, actual full-channel completion,
rejected slots/items/cooldowns/points/anchors, and snapshot/hash reproduction.

Portal-bridge validation passed: Embermaw, portals, potions, content, base,
spells, abilities, replays, host, controls, tooltips, observations and attacks
(13 modules), plus the native GotA build. Archive SHA-256, ZTO/E3O/E1O/E2O
registration/start paths, JG3's global subscription and embedded guide mirror
were verified. The native completion path moves the unit without another cast;
E0O adds no spell effect. No reference archive or raw extracted content is tracked.


## Repeatable object, helper, script and live-value audit

Run `python3 games/gods_of_the_arena/tools/audit_embermaw_spells.py`.
The authoring tool verifies the reference archive SHA-256, compiles current
GotA content and isolated combat probes, and performs **220 checks across
15 normal ranks**. It compares A03Y/A1P9/ANic/A0LC costs, cooldowns, cast points,
rank gates, passive flags, shock damage/radius/slow/duration, Incinerate damage
and duration, tempo bonus/budget/lifetime, and normal ultimate values.
Unsupported normal-rank binary overrides fail for investigation. A1N3's unused
higher columns and A0LC's unrelated fourth-rank modifications are excluded.

The selected script expressions supply JB3's attack-start budget, JC3's lifetime,
JE3's current-health coefficient and JG3's authored quarter-second interval.
The nine NN initialization entries are decoded to their ability IDs and each
one-rank helper's flat damage is checked against its binary weight. This checks
the selected helper records and linkage, not arbitrary execution of B61.

Real tempo and ultimate casts verify stored duration and tempo budget. The
exported scar adapter is called twice at every passive rank to check its first
two stack bonuses before ordinary armor mitigation. For each ultimate rank,
18 health/remainder combinations probe the compiled health-sampling path after
a quarter-second interval: **54 live damage samples** total. These include
fractional values around flooring boundaries and custom high-health values
that exercise the existing low-nine-bit helper adapter. Expected damage sums
the source helper weights selected by the source-derived floored coefficient.

Fixtures advance only the isolated spell or mechanic paths, excluding ordinary
combat/regeneration and unrelated lifetime updates. They verify values, not
exact native timer phase, Incinerate/orb behavior, attack event ordering, dispel
priority or the full global spell-event subscription. Dedicated functional
tests and the engine limitations documented above remain necessary. The tool
also does not authenticate every extracted file against the archive or resolve
arbitrary binary overrides.

Validation passed: all 220 checks, the Embermaw functional module and the shared
482-check hero/stat/name/unlock audit. In-memory mutations exercised 33 mismatch
rejections covering compiled fields, budgets, scars, live health samples,
script constants, helpers, gates, missing spells and unsupported overrides.
Existing unused helper/ultimate-rank modifications were correctly excluded.
Reference files were not modified. No gameplay rules, original colorful icons
or replay versions changed. The map, extracts and generated audit artifacts
remain ignored and untracked.
