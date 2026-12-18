# River Guardian ground combat — gameplay 180

Update: [gameplay 193](gota-reborn-boss-slam.md) adds the boss area attack
with copied damage, slowing and timing. [Gameplay 194](gota-reborn-boss-bash.md)
adds the passive bash. [Gameplay 195](gota-reborn-boss-spell-block.md) adds
spell absorption with explicit native-engine adapters.

The boss used generic creep movement, reach and windup, and received full magic
spell damage. Its ground combat now uses the downloaded 6.78c boss's authored
profile. This is one encounter feature; it introduces no heroes or items.

## Source verification

The archive matches the SHA-256 recorded in AGENTS.md. Freshly extracted
UnitWeapons, UnitBalance, UnitAbilities, AbilityData, war3map.w3a and
scripts/war3map.j matched the existing extracts byte for byte. Sparse SLK cells
were resolved against their row headers, including the active attack fields.

| Map field | Value | GotA behavior |
| --- | --- | --- |
| n00L UnitBalance.spd | 270 | 270 reference units/s before effects |
| n00L UnitWeapons.rangeN1 | 200 | Ground melee reach 200 reference units |
| n00L UnitWeapons.dmgpt1 | 0.3 | First impact after 300ms at base attack speed |
| n00L UnitWeapons.cool1 | 1 | One-second base attack cycle |
| n00L UnitWeapons.dmgplus1/dice1/sides1 | 64 / 1 / 1 | Existing fixed 65 ground damage confirmed |
| n00L UnitAbilities.abilList | Includes A0PW | Boss receives the passive resistance |
| A0PW code / DataB1 | AIsr / 0.75 | Removes 75% of magic spell damage |

There are no A0PW binary ability overrides. The inherited AIsr field is damage
reduction, rather than a multiplier of incoming damage. Supporting engine-field
context: [Warcraft ability real-level fields](https://github.com/warcraft-iii/lib-enum/blob/master/abilityreallevelfield.lua)
identifies isr2 as DAMAGE_REDUCTION; the numerical value comes from this map.
The archive's native 700-range air weapon is separate and is not assigned to
GotA's ground-navigation actors.

## Integration

Movement uses the existing tile conversion (128 reference units per tile),
slows, buffs, hex override and movement limits. Boss attack duration and attack
point apply attack speed to authored milliseconds before rounding up once to
30ms simulation ticks. Ordinary lane and neutral timings are preserved.
The neutral AI now checks the boss-specific reach when deciding to walk or hit.
The selection panel reports this ground profile and the boss attack animation
aligns its strike and recovery with the simulation timers.

Magic spell damage passes through the existing defense-class row, ethereal
multiplier and the 25% remaining boss multiplier, retaining fractional HP.
Physical attacks, physical abilities, pure damage and execution do not receive
this resistance. It does not grant spell immunity or suppress spell controls.
Existing armor/growth, regeneration, rewards, generated pit and leash remain.

Spell shield (ANss), bash (A14B), clap (ACtc), authored acquisition/vision and
native AI/targeting eligibility remain separate gaps. In particular, inherited
spell-block trigger rules and native ability autocast decisions are not claimed
as ported. Hero/Spells defense matrix rows remain the existing documented engine
adapters. The boss profile adds no persistent state. Gameplay version 180
rejects previous-rule replays; the tape container remains version 9.

## Validation

The new regression module exercises real magic/pure/physical impacts, fractional
poison pulses, ethereal multiplication, spell immunity, base and modified attack
timing, movement/hex conversion and the neutral AI hitting at 150 reference
units after 300ms. Thirteen modules pass: boss combat, boss progression, camps, mechanics, attacks,
damage matrix, extended effects, events, reward events, replays, observations,
host and movement. The native client builds. Reference files remain ignored.

The movement suite had stale fixtures predating hero ports: a 125ms half-turn
expectation and a swordsman passive assumed to heal immediately. The unchanged
baseline reproduced the turn failure. The corrected regressions check the
ported swordsman's six-step/180ms half-turn and a real Renewing Burst released
before planning/commit, in both actor storage orders. No hero mechanics were
changed to satisfy those fixtures.
