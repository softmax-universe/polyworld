# Structure sight and detection — gameplay 185

Structures used tower weapon range as normal sight range: ordinary towers and
barracks saw only 700 reference units, with no day/night variation. Towers and
ancients also lacked their native detectors. Structures now use their own
source-backed observer profiles, independently of attack range.

## Authoritative trace

The downloaded archive matches the SHA-256 in AGENTS.md. Fresh UnitBalance,
UnitAbilities, AbilityData, UpgradeData, HumanAbilityFunc, war3map.w3a and
scripts/war3map.j extracts matched the saved copies byte for byte. Active sparse
SLK cells were checked directly, rather than editor display columns.

| Structure | Reference rows | Day sight | Night sight | True sight |
| --- | --- | ---: | ---: | ---: |
| All tower tiers, including ancient guards | e00R/e011/e00S/e019; u00M/u00D/u00N/u00T | 1900 | 800 | 900, Adts |
| Both barracks types | eaom/eaoe; usep/utod | 900 | 600 | None |
| Both ancients | etol; unpl | 1800 | 1800 | 900, Atru |
| Fountains, retained from the previous port | nfoh; ndfl | 1300 | 1300 | 900, Atru |

Distances are Warcraft units; the existing conversion remains 128 units per
terrain tile. Adts and Atru author Rng1=900 and have no binary ability overrides.
The map's HumanAbilityFunc Adts entry explicitly clears Requires, so its tower
detection does not wait for the original Warcraft Magic Sentry research. R004,
the tower research entry, modifies attack and HP rather than sight. The map
also contains a hidden Atru helper construction routine; it does not justify a
second, larger sight or detector radius.

Normal startup resets time of day to 6 and uses SetTimeOfDayScale(0.625) over
the map's DayLength=450, producing a 720-second full cycle. This port shares
GotA's existing six-minute day/six-minute night battle clock. It does not use
the earlier selection-phase 0.5 scale as the normal match rule.

## Integration

buildingSightRange separates observers from weapons. A shared isNight query
keeps hero and building profiles on the same battle clock, excluding draft and
preparation. The six-minute boundary is exact at the existing 30ms step. The
vision cache key includes each building's current range, so stationary observers
still rebuild when night begins or ends.

Structures and ancients use exact reference ranges in the existing terrain ray
system. Ancients no longer round 1800 units down to fourteen tiles (1792 units).
Existing terrain occlusion and eye-height adapters remain; no reference terrain,
models, flying-vision rules or native cliff algorithms are imported.

Alive towers/guards/fountains and ancients supply team detection within 900
units, even when a structure is currently protected from attack. Barracks do not.
Death removes the detector through the same living-state check. Detection does
not grant normal vision or remove the invisibility buff: a concealed hero or ward
still needs normal team visibility to become targetable. Another allied observer
may supply that sight, including at night beyond a tower's own 800-unit sight.
Tower weapon range remains 700; broader sight/detection does not create longer
shots or modify existing homing missiles.

There is no new persistent simulation state or helper actor. Existing team-shared
detection and terrain-ray rules are the adapters; exact Warcraft helper ownership,
revealer acquisition phases and geometry remain unmeasured. Gameplay 185 rejects
older-rule recordings; replay container 9 is unchanged. Reference files remain
ignored and untracked.

## Validation

The new suite checks every tier and guard profile, both halls, fountain and
ancient values, exact dusk/dawn boundaries with opening offsets, exact detector
edges, team ownership, protected versus destroyed structures, concealed heroes,
separation of sight/detection/weapon range, visible and targetable wards, actual
ray visibility shrinking at dusk, cache reuse, dawn restoration and snapshot
restoration. It also verifies that destroying the only observer clears vision.

All sixteen relevant modules pass: structure vision, towers, fountains, wards,
mechanics, events, observations, structures, host, replays, targets, movement,
lighting, Nightveil, Stormcaller and extended effects. The native client builds.
