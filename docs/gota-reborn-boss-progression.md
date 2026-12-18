# River Guardian progression — gameplay 172

The neutral boss previously stayed at 7500 HP, 65 base damage and three armor
for the entire match. It now follows the ordinary 6.78c map's timed research
and self-armor progression. This closes the static late-game objective gap;
it does not port missing heroes, items, boss abilities or additional drops.

## Source trace

The downloaded map and SHA-256 in AGENTS.md remain authoritative. The archive
hash was rechecked. Freshly extracted UpgradeData.slk, AbilityData.slk,
war3map.w3a and scripts/war3map.j matched the existing extracts byte for byte.
The archive has no war3map.w3q or war3map.w3u override file.

- UnitBalance's n00L row has 7500 HP, 20 HP/s regeneration, three armor and
  the R00F upgrade. The existing GotA boss uses its 65 base attack value.
- The ordinary startup path registers F40 every 300 seconds. RO1 reads its
  callback count, applies R00F to the living boss owner and sets A142 to
  callback count plus one. The count continues while no living boss is present.
- R00F has ten levels. Its active rhpx effect supplies 500 HP per level and
  ratx supplies ten base attack damage per level. Its unused effect columns
  are not extra active bonuses.
- VGO adds A142 at initial creation. A142 is a self-only AHAd armor helper.
  Its first three values are 0.5/1/1.5; binary Had1 overrides reconcile the
  misleading fourth SLK cell and later levels to the 0.5-through-5 series.
  The unoverridden ninth level uses the SLK's 4.5 tail value.
- R71 reapplies the current research and helper level on respawn, so a boss
  does not restart its difficulty at zero after being killed.

| Elapsed battle time | Research | Maximum HP | Base attack | Total armor |
| --- | --- | --- | --- | --- |
| Opening | 0 | 7500 | 65 | 3.5 |
| 5 minutes | 1 | 8000 | 75 | 4 |
| 15 minutes | 3 | 9000 | 95 | 5 |
| 45 minutes | 9 | 12000 | 155 | 8 |
| 50 minutes onward | 10 | 12500 | 165 | 8 |

Armor retains the last authored helper level (ten); HP and damage retain
R00F's tenth research level. Attempts to set helper levels beyond its authored
table are not interpreted as invented additional armor. Exact historical
SetUnitAbilityLevel behavior above the table remains unmeasured.

## Integration and adapters

The existing Footman.upgrades field carries the boss's research level and
already participates in actor publication, snapshots and hashes. Elapsed time
uses the common battle clock, excluding draft and preparation. A level change
updates living bosses before ordinary planning, damage and regeneration.
Missed updates catch up directly to the elapsed level. Dead bosses stay dead;
newly spawned actors begin at their elapsed maximum life and damage.

For a living boss, the health upgrade preserves absolute missing HP and its
fractional damage remainder, matching GotA's existing live lane-upgrade adapter.
This is an explicit current-life adjustment policy, not a measured claim about
Warcraft's native research/health-event ordering. The self armor is applied
immediately through the existing fixed-point physical mitigation path; native
aura acquisition phase and complete damage/armor categories remain separate.

Existing 20 HP/s regeneration, ten-minute respawn, leash/navigation, team reward,
revival relic and seeded pit placement are unchanged. The fixed base attack
adapter is retained; this does not newly reproduce every native attack die or
boss attack-type interaction. Spell blocking, reactive boss abilities, later
encounter rewards and the full original encounter remain future work.

Gameplay version 172 rejects older-rule replays; the tape container remains 9.
No new persistent state or imported terrain/art is introduced.

## Validation

New regressions cover every five-minute boundary, both authored caps, repeated
updates, fractional injury preservation, elapsed-time catch-up, dead/ordinary
creep exclusions, draft/preparation offsets, actual physical projectile damage,
generated-map initial spawning, late respawn, independent snapshots and hashes.
The long respawn fixture explicitly increases its configured match budget so
the ordinary 20-minute diagnostic limit does not stop the test early.

All eleven relevant modules pass: boss progression, camps, mechanics, attacks,
events, reward events, hero-kill gold, replays, observations, host and content.
The native GotA client also builds. Reference archive, raw extracts and fresh
verification copies remain ignored and untracked.
