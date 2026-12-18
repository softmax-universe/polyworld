# Targetable vision wards — gameplay 184

Detected wards used to disappear when an enemy hero walked within 150 reference
units. They had no combat actor, HP or attack target. Deployed Watch and Reveal
Wards now create stationary actors: detection makes them attackable, and attacks
must remove their authored health. Detection or proximity alone never kills one.
This ports an existing vision mechanic, rather than introducing new items.

## Authoritative data

The archive matches the SHA-256 in AGENTS.md. Fresh UnitBalance, UnitAbilities,
AbilityData, war3map.w3a and scripts/war3map.j extractions matched the saved
extracts byte for byte. The active sparse SLK cells were checked directly.

| Property | Observer reference o004 / Watch Ward | Sentry reference oeye / Reveal Ward |
| --- | --- | --- |
| HP | 200 | 200 |
| Defense category | medium | medium |
| Regeneration | none | none |
| Day/night sight | 1600 / 1600 | 70 / 70 |
| Timed life | 360 seconds, A02X | 180 seconds, AIsw |
| Detection | none | Adt1, 800 units |
| Collision | 16 reference units | 16 reference units |

A02X/AIsw inherit Aeye and summon those exact unit IDs. Adt1, A02X and AIsw have
no binary overrides. Their range/lifetime values are not replaced by later
versions. This corrects the old 950-unit Reveal Ward detection adapter and its
missing natural sight. Both units carry the Ward type and A04R/A12G/Aeth helpers.
The numeric armor field is omitted; GotA uses zero alongside the medium category.

ONO/OXO handle the reference's ward summon restrictions and cosmetic marker.
The source also has an explicit HQO/HUO ward-damage exception for a particular
item ability. Those placement/item exceptions are not generalized into ordinary
hero spell targeting in this change.

## Actors, damage and visibility

A Ward vision record references a stationary Footman-backed actor with a unique
ID from the common dynamic actor allocator. Its public object kind is 8; it is
not classified as a lane creep, hero or building. Health, body, armor profile,
visibility and IDs participate in snapshots and hashes. Placement emits a spawn
event. Basic attacks use the normal weapon/medium-defense matrix; for example,
hero attacks deal 100% and piercing or magic attack types deal 75% before numeric
armor. Ward classification is not treated as immunity to magic *basic attacks*.
Current hero spell targeting, area effects, controls, dispels and forced movement
exclude these actors through the shared ward classification checks. No spell
points, movement commands or attack AI are attached to a ward.

The invisibility marker persists for its timed life and cannot be dispelled.
Enemy targeting and rendering require actual visibility plus detection; team
members and omniscient views retain access. Reveal Ward normal sight and true
sight remain separate. The actor contributes no ordinary lane-creep vision,
regeneration, timed upgrades, neutral proximity aggro, backdoor-opening presence
or aura-receiving eligibility. It is excluded from the lane-creep spawn count.

Wards are fixed collision participants and retain their exact placement anchor,
avoiding repeated world/tile conversion drift. Death or expiry removes the
vision/detection record and actor. Cleanup runs after combat as well as before
planning, so dead records cannot continue detecting or blocking camp spawns.
Expiry is removal, not a combat kill or a lane-creep reward. Existing corpse
removal event vocabulary is reused. Replay container 9 remains unchanged;
gameplay 184 rejects older-rule recordings.

## Explicit adapters and remaining work

Placement still uses the existing at-hero item command; the source's 500-unit
point-placement command, placement regions, two-charge shop packaging, mana
cost and stock rules are separate item/placement work. Do not read this port as
completion of those mechanics. Native ward bounty/XP defaults and special item
damage exceptions remain unresolved; the current zero-reward adapter is retained
instead of awarding ordinary lane-creep gold or XP. Ownership remains team based.

Visuals reuse a half-size, stationary existing creep model as a statuette plus
the existing Watch/Reveal Ward map label. No original ward art is imported. The
selection panel identifies a vision ward and reports zero movement/attack output.
Zero-ID Ward records remain available for existing synthetic vision fixtures;
normal item deployments always create linked combat actors.

## Validation

The new suite covers both deployments, IDs and classification, exact timed life,
concealment, deliberate attacks after detection, medium armor for hero/piercing/
magic attacks, spell/control/displacement rejection, exact detection boundaries,
death removing detection, a real hero attack through the full tick pipeline,
no proximity deletion, stationary collision, absence
of lane regeneration, expiry cleanup and snapshot/hash repeatability. The older
mechanics fixture now expects detection to leave a ward alive.

Thirty-two relevant modules pass: wards, mechanics, attacks, extended effects,
events, reward events, replays, observations, host, structures, camps, neutral
guards, fountains, movement, controls, backdoor, creeps and all fifteen hero spell suites. The
native client builds. Reference files remain ignored and untracked.
