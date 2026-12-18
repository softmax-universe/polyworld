# Boss area slam — gameplay 193

Follow-up: [gameplay 194](gota-reborn-boss-bash.md) adds passive bash. The
remaining-kit statements below describe the original gameplay 193 slice.

The boss previously had its authored physical profile, regeneration and timed
growth but no active area attack. It now casts Arena Tremor, applying the
reference boss's area damage and movement/attack slowing. This does not finish
the boss's complete kit: bash and spell block remain separate work.

## Authority

Source: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The checksum was verified. Fresh script, ability binary, AbilityData,
UnitAbilities, UnitWeapons, UnitBalance and NeutralAbilityStrings extracts were
byte-compared with local research copies. Fresh ability bytes match the audited
binary parse; ACtc has no overrides. Reference archives and raw files remain
ignored and untracked.

Normal boss unit n00L carries `A0K2,ANss,A0PW,A14B,ACtc,A1YM`. ACtc is a
one-level native ACtc object, not the ordinary large-camp A0WZ spell. The readable
script has no direct ACtc-ID override. Boss creation/progression and the existing
own generated pit are unchanged.

| Rule | Active map field | Port |
|---|---|---:|
| Damage | ACtc DataA1 | 70 magical |
| Radius | Area1 | 250 reference units |
| Cooldown | Cool1 | 6 seconds |
| Movement / attack slow | DataC1 / DataD1 | 50% / 50 percentage points |
| Hero duration | HeroDur1 | 2 seconds |
| Ordinary-unit duration | Dur1 | 4 seconds |
| Cast point / backswing | n00L castpt / castbsw | 0.47 / 0.56 seconds |

No Cost1 is authored. The existing boss resource profile has no ported mana
pool, and this slice introduces no mana requirement or invented pool from
stale realM=600. A zero-cost release emits a spell event without a spurious
mana-change event. Exact inherited cost/resource defaults are not represented
as newly recovered engine data.

## Behavior

Actor-level spell dispatch now selects the boss's spell independently of its
ordinary neutral species field. It uses the existing cast framework, copied
unit timing, cooldown, interruption and recovery behavior. The boss can start
only while its camp is fighting; return/reset, stun, silence, hex, forced
movement and disabled states cancel windup. A root alone permits casting.
Enemies can dodge out of the area during the cast point. Once admitted, the
area is released even if fewer targets remain at impact.

The hit affects eligible hostile ground heroes and lane units, including
mechanical siege actors. Friendly neutrals, wards, airborne/untargetable actors
and spell-immune victims are excluded. Damage follows the shared magical
resistance/defense pipeline. The hero and ordinary-unit slow durations use
separate source fields and round up to the 30 ms tick.

A dedicated slow timer preserves the existing ordinary clap timer. Their
magnitudes feed the common additive movement/attack modifier model; repeated
boss slams refresh rather than multiply the same timer. If one effect expires,
the remaining effect keeps working. Basic/strong dispels and existing negative
buff-removal paths clear the slow, and hero life-state resets remove it.
Native cross-buff stacking details have not been newly verified; this is the
same modifier algebra used by the rest of GotA.

Own red area effects show the cast/release radius, and the unit panel shows
"Arena Tremor" during windup. No reference art or player-facing spell name is
imported. The new timers participate in hashes and snapshots. Gameplay version
is 193; replay container version remains 9.

## Explicit cast-choice adapter

The map's ability row supplies no target-count threshold; native cast choice
is engine behavior. GotA requires **three visible eligible enemies** in radius
at admission. This is a deliberate AI policy, not a verified native threshold.
It counts damage-eligible heroes and lane actors, excluding friendly neutral
units, wards and immune units. Exact native AI priorities, sampling phase,
facing and automatic backswing cancellation remain unresolved.

Bash, spell block, later boss drops and exact native pit/reset behavior remain
outside this feature. Physical health, damage, armor growth, rewards and own
map generation retain their previous implementations.

## Validation

The new suite checks actor dispatch, cast admission, zero-mana operation,
damage mitigation, hero/creep durations, mechanical eligibility, friendly/ward
and immunity exclusions, cooldown/recovery, radius dodging, stun/silence/return
interruption, weaker slow persistence, dispel, hash sensitivity and snapshot
replay. Existing physical boss and progression suites remain active. Related
neutral, combat, event, replay/host and hero suites plus the native build cover
the shared dispatch and slow paths.
