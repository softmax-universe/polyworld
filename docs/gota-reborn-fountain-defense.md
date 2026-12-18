# Wellspring base defenders — gameplay 183

Generated spawn areas healed heroes but had no fountain weapon or detector.
Each team now has a destructible Wellspring defender at its generated spawn
anchor. It fires the downloaded 6.78c fountain's rapid chaos attack and provides
its authored sight and true sight. This ports fountain defense, not the complete
fountain recovery system or additional heroes/items.

## Authoritative trace

The archive matches the SHA-256 in AGENTS.md. Freshly extracted UnitWeapons,
UnitBalance, UnitAbilities, NeutralUnitFunc, war3map.w3a and scripts/war3map.j
matched the saved extracts byte for byte. Sparse SLK cells were resolved against
row headers. The normal creation paths instantiate nfoh as ZQ for the Sentinel
and ndfl as B80 for the Scourge. Neither unit has a research upgrade in its
UnitBalance row. There is no unit override file in this archive.

| Source | Active value | Integration |
| --- | --- | --- |
| nfoh / ndfl HP | 50000 | 50000 maximum HP; do not use stale realHP=150000 |
| defType | fort | Existing fortified structure damage category |
| rangeN1 / acquire | 800 / 800 | 800-unit attack acquisition and retention range |
| cool1 | 0.15 seconds | Five 30ms simulation ticks |
| dmgplus1 / dice1 / sides1 | 189 / 1 / 10 | 190–199 damage per shot |
| atkType1 / weapTp1 | chaos / missile | Physical chaos attack with a homing projectile |
| UnitFunc Missilespeed | 1500 | 1500 reference units per second |
| launchZ | 60 | Fountain projectile origin above its generated ground anchor |
| sight / nsight | 1300 / 1300 | Same terrain-aware sight range by day and night |
| Atru Rng1 | 900 | True sight while the defender is alive |

The numeric armor column is omitted; GotA currently uses zero rather than
inheriting a lane tower's 20 armor. Atru has no binary override. These fountains
are not invulnerable objects. AntiTK_Building/NCO permit allied attacks on
non-ancient structures below a strict 10% life threshold, so a low-health
fountain can be denied under the existing structure-deny rule.

## Simulation and presentation

Fountains reuse the building/projectile machinery, with an explicit fountain
flag in hashes and snapshots and stable IDs 60/61. Their public observed object
kind is 7, distinct from lane towers (4), barracks (5) and neutrals (6). Object
sorting, death filtering and event identity recognize this type. Legacy and
structured tower-survival counters and the HUD exclude fountains. Lane waves,
objective protection, ancient exposure and the victory condition do not require
fountain destruction.

The weapon uses chaos/defense multipliers followed by ordinary armor, not the
siege weapon used by lane towers. Reload accrues independently of acquisition.
A new target exactly on the 800-unit boundary is eligible. Visibility and true
sight gate acquisition; fired shots retain the existing homing behavior. Allied
actors are never shot. Hostile ordinary neutral camps can be acquired even if
resting. A destroyed fountain stops shooting and detecting; in-flight missiles
keep their original source profile. It does not receive lane glyph protection
or backdoor healing, and its destruction receives no invented tower team gold
or last-hit bounty/XP. Native fountain XP remains unresolved; zero is the
current reward adapter rather than a newly verified native grant.

Player-facing selection uses Wellspring/FOUNTAIN, with its attack range and
minimum attack damage. The existing small-tower model and projectile art are
reused. Placement comes from the seeded generator, with no reference terrain
or art. Its foundation adds no occupied navigation cells: native pathing/model
footprints and exact collision are not newly reproduced.

## Remaining fountain differences

The existing spawn-room recovery rate/refill policy remains a separate adapter;
this change does not claim native ANre/ACnr/A0VL aura stacking, acquisition/loss
phases or recovery cessation after the provider dies. Script N1O/N0O/NIO also
has a 3.5-second, subtype-specific creature sweep in authored base rectangles;
that separate rule is not assigned to generic GotA actors without their native
type mapping. Ward damage/targeting awaits the ward combat port. Native AI target
priority, attack-event ordering and cast/turn behavior remain adapters to the
existing tower machinery. All current hero structure-target restrictions remain.

Gameplay 183 rejects previous-rule replays; container version 9 is unchanged.
The source archive and raw extracts stay ignored and untracked.

## Validation

The new suite covers generated symmetric defenders, IDs, objective exposure,
observed type, health, snapshots/hashes, cadence, both damage-die endpoints,
chaos impacts against five defenses, exact acquisition boundaries, projectile
speed, true sight, concealment, allies, resting neutrals, death, destruction
rewards and the strict building-deny rule. Existing event initialization now
includes two fountain actors, and a temporary-detection fixture explicitly
isolates itself from permanent spawn detection.

All 21 relevant modules pass: fountains, towers, backdoor, barracks siege,
tower economy, mechanics, events, reward events, hero-kill gold, team-kill gold,
replays, observations, host, structures, base, targets, portals, spells, camps,
neutral guards and match timing. The native client also builds.
