# Travelling neutral wave attack — gameplay 191

Update: [gameplay 192](gota-reborn-unit-mana.md) adds siphoning and current/max
mana queries for the four ported neutral resource profiles.

Briar Overseer now casts Fault Surge, a travelling ground spell based on its
normal-map ACsh ability. Previously its port had only physical attacks and its
health-regeneration aura. The wave can damage several enemies along a fixed
line, hits each actor once, and continues after its caster dies.

## Authority

Source: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The checksum was verified. Fresh script, ability binary, UnitBalance,
UnitWeapons, UnitAbilities, AbilityData and NeutralAbilityFunc/Strings extracts
were byte-compared with the local research copies. Fresh ability bytes match
the audited binary parse; ACsh has no overrides. The archive and raw exports
remain ignored and untracked.

Normal large camp XKO creates `nsth,nstl,nsat` for EO (Player 12). UnitAbilities
nsth contains `ACsh,ACua`; the preceding passive port covers ACua separately.
ACsh is a one-level AOsh object. The unit has no upgrades; its other script
references include preloading and the ability-stealing dispatch, rather than
normal creature stat changes.

| Rule | Active map field | Port |
|---|---|---:|
| Damage | ACsh DataA1 | 125 magical |
| Damage cap | DataB1 | 99999 |
| Cast range | Rng1 | 700 reference units |
| Travel distance | DataC1 | 800 reference units |
| Initial / final radius | Area1 / DataD1 | 180 / 200 reference units |
| Projectile speed | NeutralAbilityFunc ACsh Missilespeed | 1050 reference units/sec |
| Cost / cooldown | Cost1 / Cool1 | 100 mana / 8 seconds |
| Cast point / backswing | nsth UnitWeapons castpt / castbsw | 0.5 / 1.2 seconds |
| Initial / maximum mana | nsth UnitBalance mana0 / manaN | 600 / 600 |

Stale `realM=500` is not used. No regenMana value is authored in this row, so no
unverified inherited base rate is added. The existing neutral mana aura can
restore this newly supported resource pool. Existing +4 HP/sec aura behavior
is unchanged.

## Casting, collision and damage

The existing neutral caster framework chooses the closest visible eligible
hostile ground actor within 700 units, breaking equal-distance ties by lifetime
ID. Its point is locked during windup. Release builds a direction from the
caster's current position toward that point; it does not home on a dodging
victim. A zero-length aim uses facing, then a forward fallback. Admission,
interruptions, mana commitment, cooldown and recovery follow the previous
neutral spell framework. The longer backswing comes from this unit's data.

The projectile advances independently of its source. It starts travelling on
the tick after release, moves at the authored speed, and clamps its final step
to 800 units. At 30 ms ticks it completes in 26 travel steps. Current target
positions are checked against each swept step, avoiding gaps between samples.
The radius interpolates from 180 to 200 along the path. Hit identities prevent
repeated damage while a victim remains inside the moving head.

Eligible victims are hostile heroes and lane actors, including mechanical
siege creeps. Friendly neutral actors, wards, airborne, untargetable and
spell-immune targets are excluded. A released area projectile can hit concealed
or unseen targets. Magical damage follows the existing spell-defense and
resistance pipeline rather than the basic-attack class matrix. Immunity is
checked again during queued hit resolution.

The source ID, locked path, travel progress, previous/current position, hit IDs
and remaining damage cap participate in snapshots and canonical hashes. No
living source lookup is required for the projectile's damage. Gameplay version
is 191; replay container format remains 9.

Own purple effects show a conservative maximum-width capsule during windup
and a moving ground ring/glow after release. No reference meshes, textures,
names or icons are imported.

## Explicit adapters and remaining gaps

The map supplies spell/object numbers while native AOsh implements projectile
internals. Swept planar target-center collision and projection-based linear
radius interpolation are GotA geometry choices, not a recovered native engine
algorithm. Endpoint circles are part of this model; consequently the head's
800-unit travel distance differs from its outer damage reach. Native collision
sizes, launch offsets, exact contact ordering, terrain/height interactions and
engine spell-target exceptions remain unverified.

The raw damage cap is allocated before mitigation in along-path/lifetime-ID
contact order; exact native cap allocation is unresolved. The authored cap is
far above ordinary 5v5 wave contacts. The projectile is removed if its budget
is exhausted; no native visual-tail parity is claimed. Structures remain
outside the current neutral-spell victim model. Native building eligibility and
special damage rules are not newly reproduced here.

Nearest-visible-target selection, sampled visibility, point locking and
backswing cancellation remain explicit AI/ordering adapters. Other neutral
spells, mana-drain interoperability, XP and ancient camps remain separate work.

## Validation

The dedicated suite checks map constants, swept interior and radius boundaries,
actual speed and final travel step, one hit per actor, magical hero mitigation,
friendly/ward/immunity exclusions, range exhaustion, budget/contact ordering,
actual AI windup and mana/cooldown/recovery, locked aim and dodging, retained
travel after source removal, hash sensitivity and snapshot replay. Related
neutral, combat, event, host/replay and hero suites plus a native build cover
shared behavior and presentation.
