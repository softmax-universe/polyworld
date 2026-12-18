# Cinderweaver: normal 6.78c fire caster

The approved Arcanist → Lina mapping now appears as **Cinderweaver**, keeping
Arcanist's stable enum ordinal and its own existing model and portrait.
Four stable ability IDs now display Emberwake, Flare Pillar, Kindled Tempo
and Sunfire Lance. The core port used gameplay version 98; the wave-budget
follow-up uses 110. The tape container remains 9.

## Authoritative records

The local archive and SHA-256 are identified in `AGENTS.md`. Records traced:
H004 unit balance, weapons, data, abilities and function metadata; A01F, A027,
A18X and A01P; the AU3/B13/B23/B33/B43 normal passive script path; and twelve
hidden Ablo helpers A18Y/A18Z/A19J, A19I/A19H/A19G, A19K/A19E/A19D,
A19L/A196/A195. Their numeric fields were reconciled with binary ability
modifications. A18X has only higher-level Eev1 overrides at ranks 5–8, outside
the normal four-rank kit. The active abilities and twelve helpers have no
additional binary overrides. Reference source and imagery remain untracked.

| Property | Source-derived implementation |
| --- | --- |
| Strength | 18 + 1.5 per level |
| Agility | 16 + 1.5 per level |
| Intelligence, primary | 27 + 3.2 per level |
| HP, levels 1 / 25 | 492 / 1176 |
| Mana, levels 1 / 25 | 351 / 1339 |
| Level-one ordinary attack | 11 + 2d10 + 27 = 40–58; average 49 |
| Base armor / level-one derived armor | 0 / 1.24 |
| Movement / attack range | 295 / 635 Warcraft units |
| Base attack time / attack point | 1.7 / 0.75 seconds, modified by agility and haste |
| Cast point / turn rate | 0.45 seconds / 0.5 |
| Attack projectile speed | 900 Warcraft units/second |
| Day / night sight | 1800 / 800 Warcraft units |
| Collision | 24 Warcraft units |
| Base HP / mana regeneration | Shared reference 0.25 / 0.01 per second, plus attributes |

Normal skill ranks require hero levels **1/3/5/7**, the ultimate **6/11/16**.
Players spend skill points. Ordinary spells scale with their learned rank,
not automatically with hero level. The shared level-25 cap, XP progression
and attribute-derived physical attacks apply.

## Four distinct abilities

| Slot / new name | DotA reference | Normal rank values |
| --- | --- | --- |
| Q / Emberwake | Dragon Slave | 100/170/230/280 magical damage; 90/105/125/140 mana; 8.5s cooldown; 800 cast range; 1200 wave speed; 275 starting radius, 150 ending radius, 800 travelling distance; 99,999 total nominal damage per wave |
| W / Flare Pillar | Light Strike Array | 90/150/210/280 magical damage; 90/100/110/125 mana; 7s cooldown; 600 cast range; 225 radius; 0.5s delay after release; 1.6s stun at all ranks |
| E / Kindled Tempo | Fiery Soul | Per-stack attack speed 40/55/70/85%, movement 4/5/6/7%; at most three stacks; seven-second shared refresh duration |
| R / Sunfire Lance | Laguna Blade | 450/675/950 magical damage; 280/420/680 mana; 70/60/50s cooldown; 600 cast range; one selected enemy, without bounces or stun |

### Wave travel and damage

A01F is native AOsh, with an authored 800 travelling distance distinct from
its cast range and area radii. The wave uses a swept circle that narrows as it
moves, passes through enemies and records each victim once. Units entering its
path can be hit; a unit already hit cannot take a second hit by following it.
Allies and structures are excluded. Casts aimed nearby still travel their full
distance. Released waves survive caster death. Victim IDs clone independently
and contribute to replay hashes.

The native Shockwave launch offset uses the initial radius: 275 ahead of the
caster, then 800 of travel, ending 1075 ahead. The endpoint's 150 radius extends
nominal reach to 1225, with unit collision extending edge contact. GotA uses
its actual target body radius, falling back to reference-sized radii in bare
fixtures. The source's 800 is not replaced with another patch's distance.
Supporting native engine measurements and model are documented in
[the Shockwave engine notes](https://saschb2b.github.io/open-work-work/docs/games/warcraft-3/shockwave/).
This supports interpreting map fields; it does not supply the hero's balance.

### Authored wave damage ceiling

A01F's inherited `AbilityData` record sets DataB to **99999 at all four
normal ranks**, with no binary overrides. Each released wave now has its own
99,999 nominal damage budget. New eligible victims in a simulation step share
up to the remaining budget equally. Damage is accounted before resistance,
shields and other mitigation; these do not refund capacity. Allies, dead units,
structures and spell-immune victims do not spend it. Previously hit victims
cannot spend it again. Exhausting the budget leaves the wave's travel intact.

The budget ledger survives caster death, clones with the spell and contributes
to replay hashes. Damage shares retain 1/10,000 HP precision. Actor IDs resolve
the tiny indivisible remainder deterministically; this ordering is a GotA
choice. Separate casts have independent budgets.

The linked Shockwave engine notes measured shared fractional damage under a
cap in retail **1.29.2**, using 0.1-second damage batches. This is supporting
engine context, not a historical 1.26/6.78c runtime verification. GotA retains
its existing **30ms swept collision batches**. Exact historical batch cadence,
victim ordering and callback behavior remain unverified; the implemented
budget adapter must not be described as complete native runtime parity.

### Delayed area and targeted burst

W releases after the 0.45-second unit cast point and erupts 0.5 seconds later.
It captures the point, not the original target's future position. Enemy units
occupying the area at impact take damage and stun. The point can be aimed into
fog. A released eruption survives caster death; interruption before release
spends no mana, starts no cooldown and grants no passive stack.

R is native AOcl with DataB=1, so it hits only the selected unit. It is not a
homing attack projectile and its visual missile speed does not create a
range-dependent flight time. The implementation uses the inherited quarter-
second native Chain Lightning damage delay after release. Passive activation,
mana and cooldown occur at release; damage arrives later, even if the caster
dies. Supporting engine behavior is described in
[this Chain Lightning timing probe](https://www.hiveworkshop.com/threads/non-projectile-unit-targeted-damaging-ability-with-no-side-effects.346689/).

### Passive helper transitions

Only successful Q, W and R spell effects trigger the passive. Orders, cancelled
casts, hits, basic attacks, and item uses do not add stacks. A cast refreshes
the whole selected buff to seven seconds; the stacks have no independent expiry.
The normal three-stack caps are attack speed **120/165/210/255%**, movement
**12/15/18/21%**. Attack speed changes cadence and attack point, not attack
strength or spell damage. Movement continues to respect the shared 100–522
reference speed limits.

The script identifies prior stacks by rank-specific buff IDs. If the passive
rank changes while an old-rank buff remains, the next cast starts the new rank
at one stack instead of carrying over those stacks. Expiry also returns the
next cast to one stack. Death and respawn clear the temporary buff.

## Integration and known limits

The port also fixes the due-release observation boundary. Bot decisions and
unit planning run before spell release in the same tick. Pending casts now
remain observably busy on that boundary, preventing a replacement order or
movement before the release phase. Both BASIC observation APIs use the same
helper. The base and puller policies use the new cast timings and targeted
ultimate; their published mirrors are synchronized. The puller's published
copy was stale and now also includes the source policy's existing timing fixes.
Fire effects/sounds match Emberwake's new theme.

Four original full-color icon paintings, descriptions, CC0 provenance and
asset hashes are in art commit **402f06f**. No reference artwork was imported.
The four new icons pass ability color/size checks and LFS integrity checks.
Broader art checks retain existing unrelated catalog gaps, ignored oversized
GLBs, and missing Pillow for character-source verification.

Historical Warcraft runtime parity is not asserted for every native edge case.
Wave collision/launch interpretation and native damage staging have supporting
engine evidence but have not been replayed in the historical Warcraft runtime.
W currently uses center-in-radius area membership. Native organic/mechanical
and other Warcraft target-category exceptions are not fully represented. Generic
invisibility, illusions, evasion, spell immunity, positive dispels, full native
buff-stacking exceptions, item/Scepter upgrades and attribute training remain
separate engine/roster migrations. The original terrain and assets are not used.
All timings quantize upward to the existing 30ms simulation tick.

`test_cinderweaver.nim` covers exact stats and rank tables, skill gates,
wave travel/taper, moving victims and hit-once behavior, delayed occupants,
interruption, stack/rank transitions, expiry, single-target delayed damage,
caster death, clone isolation, real tick publication and state hashes.

Original core-port validation passed: dedicated Cinderweaver checks plus content, spells, base,
controls, progression, Frost Regent, Stormbound Knight, Duskwarden, Rime
Huntress, Ironbolt, replays, tooltips, leveling, drafts, abilities, structures,
observations, attacks, targets, host, effects and audio (23 modules total).
The native GotA executable also compiled successfully. Older generic fixtures
now use a still-unported spell where their purpose is testing legacy projectile
behavior; cast/range assertions for the new hero are tested independently.

## Gameplay 110 follow-up validation

The dedicated regression first demonstrated that the previous implementation
exceeded the map's cap. It now checks all four ranks, exact aggregate damage,
fractional sharing, later victim batches, exhausted waves, allied/dead/immune
exclusions, mitigation accounting, storage-order independence, caster death,
independent casts, snapshots and budget-sensitive hashes. The public reference
card and BASIC guide now show Cinderweaver's current names, stats, learned-rank
damage and 1/3/5/7 versus 6/11/16 gates, using the existing original color art.

Follow-up validation passed: Cinderweaver, content, base, spells, abilities,
replays, structures, observations, host, controls and tooltips (11 modules),
plus a native GotA build. The embedded guide matches its source Markdown;
all four reference-card ability images exist. The authoritative archive hash
still matches `AGENTS.md`, and no map archives or raw extracts are tracked.


## Emberwake release-aim follow-up — gameplay 148

A01F uses native AOsh. Its normal-rank rows supply 800 cast range and travel,
275 initial radius, 150 final radius, damage 100/170/230/280 and a 99,999 nominal
damage ceiling. These authored values and the existing Shockwave interpretation
above are unchanged. Normal skills retain levels 1/3/5/7; R retains 6/11/16.

The point-cast adapter previously retained a cast-start direction while moving
the wave origin to the caster at release. If the caster was displaced during
windup, the wave could travel past a different ground point than the one selected.
It now preserves the selected ground point separately from the extended wave
endpoint, then derives the release ray from the caster's actual release position.
Clicking a unit still chooses a fixed ground point; moving that unit does not
turn Emberwake into a homing spell. Once released, its ray/origin stay fixed.

The selected point clones/restores and participates in replay hashes, including
a valid point at world origin. The existing coincident-point direction fallback
is retained. This corrects GotA's point-aim geometry; no live historical client
measurement of zero-vector direction, native animation/launch offsets, substep
motion or exact event ordering is newly claimed. The existing tapered sweep,
275-unit starting offset, 800 travel, collision adapter, damage budget, original
colorful icon, stats, costs, cooldowns, names and learned-rank gates are retained.
Gameplay version 148 rejects older-rule replays; tape container remains 9.

The new displacement regression fails on the old frozen ray. At all four Q
ranks and selected points at/away from world origin, it verifies no early release,
resource payment or passive stack, the corrected release ray/endpoint, damage
on the new ray and no damage on the old one, no tracking of the originally
clicked unit, caster-death persistence, independent cloned aim hashes and exact
pending-cast snapshot reproduction.

Release-aim validation passed: Cinderweaver, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks, Hexcaster and Venom
Archer (13 modules), plus the native GotA build. The archive SHA-256, A01F's
normal-rank wave values and embedded guide synchronization were verified.
The reference archive and raw extracted content remain ignored and untracked.


## Repeatable spell and passive-helper audit

Run from the repository root:

```sh
python3 games/gods_of_the_arena/tools/audit_cinderweaver_spells.py
```

This adds **143 checks** across all fifteen normal skill ranks. The tool uses
the hash-pinned map archive and ignored extracted records, compiles current
Cinderweaver spell tables, then compares active mana costs, cooldowns, ranges,
cast windups, damage and all four skills' unlocks with A01F/A027/A18X/A01P.
H004's UnitWeapons castpt supplies the unit cast point. Emberwake's nominal
wave cap is checked against A01F DataB; Flare Pillar's extra delay and stun use
A027 DataC and HeroDur. Seconds round upward to the existing 30ms grid and
ranges retain the existing 128-reference-units-per-tile conversion.

The passive checks compare each rank's per-stack attack/movement percentages
at one, two and three stacks with the twelve Ablo helpers selected by AU3/B13.
Each helper's HeroDur also checks the shared refresh duration. This checks
40/55/70/85% attack speed, 4/5/6/7% movement per stack and seven-second duration
without treating the unused AEev carrier's evasion fields as passive values.
The carrier's binary Eev1 rows 5–8 remain outside its normal four-rank kit.
There are no normal-rank binary overrides on the checked records; new ones
cause an explicit failure requiring reconciliation. Unused extended rows do
not replace normal values.

This checks compiled content and selected object fields, not every scripted
or native rule. AU3 helper transitions, spell-effect subscription, stack caps,
rank changes, wave geometry/budget allocation, interruption and native damage
ordering remain covered by the source traces and functional tests above. It
does not authenticate each extracted file against the archive or resolve
arbitrary unit binary overrides. No new reference art or raw exports are
committed. Intermediate source, binaries, JSON and per-auditor compiler caches
remain in ignored project tmp directories.

Validation includes sixteen in-memory negative checks for active/passive field
drift, missing spells, changed helper values, wrong caster cast points and
unsupported normal helper overrides. An irrelevant extended passive row is
accepted. Reference files are never modified by these checks. No gameplay
values, spell names, icons or replay version change in this verification work.

The Cinderweaver functional test passes, as do all 143 new checks, Frost Regent's
92 checks and the general 482-check roster audit. Running the three auditors
concurrently exposed their shared Nim cache for temporary programs all named
dump. Each auditor now uses its own ignored scratch compiler cache; concurrent
validation passes after that fix. The compiler-cache correction is committed
separately from the new Cinderweaver audit.
