# Grove Sentinel: normal 6.78c protection support

The approved Druid Warden → Omniknight mapping now appears as **Grove
Sentinel**, keeping its stable enum ordinal and its own existing model and
portrait. Basic attacks are now melee. Player-facing spell names are Renewing
Burst, Runic Shelter, Withering Presence and Sanctuary Canopy.
The original port used gameplay 99; exact healing uses 118. The replay
container remains 9.

## Authoritative records and stats

Use the local archive and SHA-256 in `AGENTS.md`. Inspected records: Harf unit
balance, weapons, data, abilities and function metadata; A08N, A08V, A06A,
A0ER; the Purification_RawCode / EX3 / EY3 / EJ3 / EK3 normal script path;
MQI's damage-type dispatcher; and MHI's immunity predicate. Binary ability
modifications contain no further overrides for these four abilities.
No downloaded source, raw reference exports or reference artwork is tracked.

| Property | Source-derived value |
| --- | --- |
| Strength, primary | 20 + 2.65 per level |
| Agility | 15 + 1.75 per level |
| Intelligence | 17 + 1.8 per level |
| HP, levels 1 / 25 | 530 / 1727 |
| Mana, levels 1 / 25 | 221 / 780 |
| Level-one ordinary attack | 29 + 2d6 + 20 = 51–61, average 56 |
| Level-25 average ordinary attack | 119 |
| Base armor / level-one derived armor | 3 / 4.1 |
| Movement / melee attack range | 305 / 128 Warcraft units |
| Base attack time / attack point | 1.7 / 0.433 seconds, modified by agility |
| Cast point / turn rate | 0.5 seconds / 0.6 |
| Day / night sight | 1800 / 800 Warcraft units |
| Collision | 24 Warcraft units |
| Base HP / mana regeneration | Shared reference 0.25 / 0.01 per second, plus attributes |

Q/W/E ranks require hero levels **1/3/5/7**, R **6/11/16**. Players spend skill
points under the shared level-25 cap and XP table. Ability effects depend on
learned rank; hero levels do not automatically amplify spells.

## Four distinct abilities

| Slot / GotA name | DotA reference | Normal rank rules |
| --- | --- | --- |
| Q / Renewing Burst | Purification | Heals only one selected ally for 90/180/270/360; deals equal pure damage to enemies within 250 of that ally; 700 cast range; 100/120/140/160 mana; 10s cooldown |
| W / Runic Shelter | Repel | Grants spell immunity for 6/8/10/12s; 500 range; 50 mana; 14s cooldown; can target an ally, enemy or self; removes ordinary positive and negative buffs |
| E / Withering Presence | Degen Aura | Passive 7/14/21/28% movement and attack-speed reduction to enemies within 315, including unseen and spell-immune units |
| R / Sanctuary Canopy | Guardian Angel | Allied units within 600 gain 1000 armor and 25 HP/s regeneration for 5/6/7s; 125/175/250 mana; 150s cooldown |

All three active abilities use the 0.5-second unit cast point. Interruption
before release spends no mana and starts no cooldown. Costs and cooldowns
start when the spell releases, with timers continuing through death/buyback.

### The heal is not an area heal

A08N's Frost Armor object is a carrier. The script computes `90 * rank`,
sets only the selected patient's life, then enumerates enemies within 250.
The source deliberately heals only if the patient's life is greater than one;
that condition is preserved. A full-health patient can still trigger the
burst. The area filter excludes structures and does not require vision.
Allied creeps can be patients. Other allies in the area are not healed.

The script calls MQI mode 3: hero attack type with DAMAGE_TYPE_MAGIC. In this
context it bypasses armor and ordinary hero magic resistance, but spell
immunity still blocks it. GotA therefore tags the burst as pure damage and
separately checks immunity. It does not confuse pure damage with immunity
piercing. The carrier's tiny temporary armor/duration is not reproduced as a
separate player-facing buff.

### Immunity and dispelling

A08V is native Aams with no authored DataC absorption pool. Its first custom
buff B014 is explicitly recognized by the map's MHI immunity helper. This is
an immunity ward rather than an expendable magic-damage shield. Supporting
native inheritance is described in
[the Anti-Magic Shell engine notes](https://corepunch.github.io/open-realm/games/warcraft-3/anti-magic-shell/).

The implementation rejects ordinary unit-targeted spells against a warded
unit and rechecks at release. Area spells can be aimed at the ground, but
the ward prevents their damage and control on the protected unit. Ordinary
physical attacks continue to work. Physical cleave/bash, the universal slow
aura, self ultimates and the protection ultimate use explicit exceptions.
A ward can be put on an enemy; that enemy also receives immunity.

The initial dispel clears the modeled ordinary negative effects, frost armor,
rally buff, winter attack-speed boon, Cinderweaver's haste, and the guardian
armor/regeneration buff. Removing an absorption shield uses its existing
removal/explosion path. Persistent ability toggles and universal aura-derived
stats remain. Recasting onto an already immune unit is rejected.

A separate AnyUnitSpellTarget category now permits self, ally or enemy targets;
Grave Coil's existing OtherUnitSpellTarget still excludes its caster.

### Protection is armor and regeneration

A0ER's ANbr object gives **1000 armor** and **25 HP/s**. It is not a zero-damage
physical-invulnerability flag. On a target with no other armor, 61 physical
damage becomes one HP before other effects; smaller hits retain fractional
damage instead of being artificially forced to one HP per hit. Pure and
magical damage bypass this armor bonus.

The regeneration uses a fixed millisecond remainder so sub-HP tick amounts
accumulate correctly. Heroes and allied creeps receive independent durations;
leaving the caster or the caster dying does not remove an already applied
buff. Applying Runic Shelter removes the protection buff. Applying the
protection afterward works on the already warded unit, so both can coexist.
There is no direct 25-HP burst heal at cast time.

## Explicit native-engine limits and adapters

A06A delegates aura timing to Warcraft's native AOae machinery; the map does
not contain a scripted polling schedule. GotA uses a deterministic adapter:
an initial sample, then two-second tick-derived samples, with four-second
recipient retention after the last positive sample. This gives roughly two
to four seconds of linger after leaving a living provider. The phase and
exact historical acquisition/removal timing are **not verified** against the
original Warcraft runtime. Supporting evidence for native linger, rather than
a balance override, is in
[this contemporary aura discussion](https://www.hiveworkshop.com/threads/remove-aura-now.252394/).
Rank/radius/slow values come directly from the map. Multiple providers use the
strongest sampled rank. Universal slowing is not removed by the immunity ward.

The initial spell-immunity model covers the currently ported direct spells,
area damage/control and named exceptions. It is not an exhaustive Warcraft
classification of every passive, item effect, dispel, spell-block interaction,
invulnerability state, summon or later hero. Purgeability and interactions
outside the modeled buff list remain unverified. Historical native aura edge
geometry and cross-buff stacking also remain unverified. The reference item /
Scepter paths, attribute training and full damage-type/armor-type matrix are
separate migrations. Existing GotA creep health/armor outside the guardian
buff is unchanged. Timers quantize upward to the existing 30ms tick.

## Art, policies and validation

Four original colorful paintings and matching descriptions, CC0 provenance
and catalog entries are in art commit **6715648**. No reference artwork was
provided to generation. Ability color/size validation, file hashes and LFS
integrity checks pass. Broader art checks retain existing unrelated catalog
gaps, ignored oversized GLBs and missing Pillow for character verification.

The base and puller policies now use the selected-target heal, protective
ward, passive aura and self-cast team protection. Both published policy
mirrors match their game sources. Tooltips explain immunity, fixed regeneration
and the importance of protection order. Old generic area-heal/root fixtures
were updated because those behaviors are no longer this hero's abilities.

`test_grove_sentinel.nim` covers source stats, ranks, unlocks, selected-only
healing, the one-life condition, pure damage, immunity and dispels, self/enemy/
creep wards, area damage and control, physical pass-through, universal aura
slowing and linger, armor mitigation, regeneration, protection order, real
tick publication, expiry, clone state and replay hashes.

Validation passed: dedicated Grove Sentinel checks plus content, spells, base,
controls, progression, Frost Regent, Stormbound Knight, Duskwarden, Rime
Huntress, Ironbolt, Cinderweaver, replays, tooltips, leveling, drafts, abilities,
structures, observations, attacks, targets, host, effects and audio (24 modules
total). The native GotA executable also compiled successfully.

## Exact healing follow-up — gameplay 118

EK3 adds `90 × rank` to the selected patient's real `UNIT_STATE_LIFE`, provided
that life is greater than one. The earlier shared hero-healing helper cleared
fractional damage whenever the displayed HP reached maximum. That rounded a
patient at 909.5/1000 HP plus rank-one healing from the correct 999.5 to 1000.
The helper now preserves the fraction at integer equality and clears it only
when the integer addition exceeds maximum life. Intermediate addition uses
64-bit arithmetic. This is shared health arithmetic, so other hero healing
callers receive the same correction without changing their authored values.

Renewing Burst's creep path now clears a fractional deficit when overhealing
the patient. Its greater-than-one-life condition, selected-only healing,
pure area burst and immunity rules are unchanged. A patient at one HP or below
still receives no healing while the burst proceeds. Event records retain the
existing whole-HP representation; this does not introduce fractional event
payloads or copy a new native damage-event ordering model.

The public card and BASIC guide now show Grove Sentinel's current melee stats,
spell names, active/passive slots and rank gates. The obsolete group-heal and
rooting-ultimate claims have been removed. Existing original colorful icons
remain in use; no reference artwork, map archive or raw source is committed.

Follow-up validation: the new fractional-cap regression failed before the fix
and now passes at every Renewing Burst rank. It covers underhealing, integer
cap equality with a fractional deficit, genuine overhealing, creep cleanup,
the guarded no-heal burst and snapshot/hash reproduction. Grove Sentinel,
content, base, spells, abilities, replays, host, controls, tooltips, observations,
attacks, Duskwarden, Veilbinder, Frost Regent and Frost Warden passed (15 modules
total), plus the native GotA build. Archive hash, EK3's heal/guard, source unit
attributes, original icon paths and embedded guide synchronization were verified.


## Renewing Burst release-rank follow-up — gameplay 132

GU1 dispatches EK3 on EVENT_PLAYER_UNIT_SPELL_EFFECT. EK3 calculates
`90 * GetUnitAbilityLevel(caster, A08N)` at that moment, uses the amount for
the selected patient's healing, then passes it to EJ3 for nearby pure damage.
The old adapter froze that effect rank when the 0.5s windup began.

Renewing Burst now captures the learned rank when casting finishes, so a legal
upgrade during windup improves both healing and burst damage. The patient is
still the only healed ally; hero/creep healing caps, the greater-than-one-life
healing guard, 250-radius burst, pure-damage type and immunity checks remain
unchanged. Stats, ordinary rank tables, costs, cooldowns and unlock gates are
retained. The existing colorful original Renewing Burst icon is reused.

The scripted healing/damage rank is source-established. Mana payment still uses
GotA's shared cast-start specification; native carrier cost selection after
training mid-windup has not been runtime-verified. This follow-up does not claim
that separate engine behavior is reproduced. Gameplay version 132 excludes
older-rule replays; the tape container remains 9.

Regressions train into ranks 2/3/4 during windup with hero and creep patients.
They verify no effect before release, the correct uncapped hero healing amount,
capped creep healing, full pure damage against a magic-resistant enemy, exclusion
of an enemy outside the radius, no healing of nearby allies, no retroactive
damage after later training, and exact pending-cast restore/hash replay. The
new hero-healing regression fails before the fix and passes afterward.

Release-rank validation passed: Grove Sentinel, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Iron Guardian
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. No reference archive or extracted source is tracked.


## Protection regeneration cap follow-up — gameplay 143

The downloaded A0ER / ANbr row authors 1000 armor (DataB) and 25 HP/s
regeneration (DataC), with 5/6/7s normal-rank duration and 600 range. Those
values remain unchanged. The existing adapter accumulates the regeneration
on 30ms steps and grants whole HP when its credit reaches one HP.

The creep branch previously clamped displayed HP but retained fractional
damage even when a healing grant truly exceeded maximum life. A protected
creep displaying full HP could consequently retain a small injury indefinitely.
Sanctuary Canopy now clears that remainder on genuine overhealing, consistent
with the existing hero healing and direct creep-heal paths. If displayed HP
only reaches the maximum while actual life remains below it, the remaining
fraction is preserved until enough healing arrives.

This fixes the maximum-life cap while retaining the integer regeneration-pulse
adapter; it does not add substep continuous native regeneration or change its
credit phase. Damage, armor, spell durations, mana, cooldowns, hero stats and
unlock gates are unchanged. Existing colorful original art is reused. Gameplay
version 143 excludes older-rule replays; the tape container remains 9.

Regressions cast all three ultimate ranks on allied creeps at maximum HP with
0, 0.0001, 0.5 and 0.9999 HP deficits, plus larger injuries. They check the
first whole-HP grant, preservation of underhealing fractions, eventual exact
maximum life, and snapshot/hash reproduction. A real physical projectile hit
under the protection also leaves a small fractional injury that regeneration
fully repairs. The new fractional-cap regression fails before the fix and
passes afterward.

Regeneration-cap validation passed: Grove Sentinel, content, base, spells,
abilities, replays, host, controls, tooltips, observations, attacks, Frost
Regent and Veilbinder (13 modules), plus the native GotA build. The A0ER normal
regeneration ranks, archive SHA-256 and embedded guide synchronization were
verified. No reference archive or extracted source is tracked.


## Repeatable object, script and cast-outcome audit

Run `python3 games/gods_of_the_arena/tools/audit_grove_sentinel_spells.py`.
The authoring tool verifies the archive SHA-256, compiles current GotA content
and isolated real casts, and performs **131 checks across 15 normal ranks**.
It compares A08N/A08V/A06A/A0ER costs, cooldowns, ranges, cast points and gates,
the signed A06A movement/attack reductions, A08V immunity duration, and A0ER
armor, regeneration and duration. Normal-rank binary overrides are rejected
for investigation; the unused fourth ultimate rank is excluded.

For Renewing Burst it reads EK3's `90 * rank`, greater-than-one-life guard
and 250-radius enumeration, plus EJ3's MQI mode. Live casts verify the healing
amount and one-HP no-heal condition. Runic Shelter casts verify the applied
ward duration. Sanctuary Canopy casts protect a nearby allied creep, then
receive a physical projectile and regenerate for 600ms. The fixture begins at
30 of 60 HP, keeping both outcomes below the cap; it checks fractional damage
and whole-HP regeneration credit independently of ordinary simulation healing.

The projectile expectation uses GotA's existing positive-armor coefficient
0.06; the map's A0ER row supplies the 1000 armor, not that engine coefficient.
The regeneration probe verifies the existing whole-HP pulse adapter, not
continuous native regeneration. Strict matching of selected script expressions
is deliberately narrow. The tool does not authenticate every extracted file,
execute the full Warcraft script, prove native dispel/aura timing, or resolve
the complete damage/event matrix. Those limitations above remain in effect.

Validation passed: the 131 checks, the Grove Sentinel functional module and
the shared 482-check hero/stat/name/unlock audit. In-memory mutations exercised
32 mismatch rejections, including spell fields, live outcomes, script constants,
signed aura values, gates, missing spells and unsupported normal overrides;
an unused fourth-rank override was correctly excluded. The authoritative files
were not modified. No gameplay values, art or replay versions changed, and the
reference archive, extracts and generated audit output remain untracked.
