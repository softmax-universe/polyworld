# Boss passive bash — gameplay 194

Follow-up: [gameplay 195](gota-reborn-boss-spell-block.md) adds spell absorption.
The remaining-gap statements below describe gameplay 194.

The River Guardian now has **Titan Impact**, a passive attack rider. This fills
the encounter's missing attack-based disable, alongside the previously ported
area slam. It adds no hero or item.

## Reference trace

The sole numeric authority is `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The hash was verified, then AbilityData, UnitAbilities, war3map.w3a and the
script were freshly extracted and byte-compared with the previous audit.
The boss n00L carries A14B. Its active SLK row and matching binary audit show:

| Field | Map value | Port |
| --- | --- | --- |
| code / levels | AHbh / 1 | One passive rank |
| DataA1 | 15 | 15% chance |
| DataC1 | 50 | 50 bonus damage |
| HeroDur1 / Dur1 | 1.65 / 1.65 | 55 simulation ticks for either victim type |
| targs1 | ground | Living ground heroes and ordinary lane units |

A14B has no binary overrides and no direct numeric-ID reference in the readable
script. It does not acquire an invented mana pool, cast point or cooldown.
The map archive, raw extracts and imported assets remain outside git.

## Integration and explicit adapters

Only an accepted boss basic attack can roll the passive. The shared hit
pipeline checks evasion first, applies the primary damage, and then rolls for a
surviving victim. Misses, dead/hidden/airborne actors, protected sleepers,
physical immunity, ethereality, wards and friendly neutral actors cannot
trigger it. Silence does not suppress the passive. Structures do not enter
this unit-hit path.

A success adds a separate magical damage event using GotA's existing spell
resistance/defense arithmetic and then applies the stun. The stun stops the
victim's swing and interrupts channels through the shared control system. A
spell-immune victim receives the physical stun but no magical bonus damage.
The official [Warcraft spell categories](https://classic.battle.net/war3/basics/spellbasics.shtml)
identify bash as a physical ability that affects spell-immune units; supporting
[engine discussion](https://us.forums.blizzard.com/en/warcraft3/t/ptr-version-203-feedback-by-saulapeman-week-2/36351)
distinguishes melee bash's magical damage from its physical stun. These support
engine interpretation, not the map's numerical values.

Three limitations are explicit:

- Probability uses independent uniform rolls, matching the existing neutral
  critical adapter. Native PRD coefficients and initialization are unresolved.
- The bonus uses the shared spell-defense row, including its documented 75%
  hero adapter. Exact native attack-type/damage-type interaction and ordering
  against lethal primary hits have not been runtime-verified. GotA rolls only
  when the primary hit leaves the target alive.
- Same-tick attacks retain GotA's deterministic combat batching. A newly
  applied stun does not retract another actor's already collected attack.

Repeated stuns keep the later expiration. Basic dispels preserve the stun;
strong dispels remove it. A lethal bonus enters the existing death/reward
pipeline and does not write a stun onto a corpse. Release, damage and stun
events use the neutral ability namespace, without interpreting its ordinal as
a hero spell. Existing RNG and control state already clone and hash; no new
persistent state is required. Gameplay is 194, replay container remains 9.

Spell block, exact boss AI/reset behavior and later drops remain gaps. The
source/native reconciliation for hero-kill XP also remains unresolved.

## Verification

The new boss-bash suite covers source values, deterministic success/failure,
hero mitigation, armor separation, lane-unit damage, spell immunity on both
actor types, invalid targets, evasion without a second RNG draw, non-boss
exclusion, silence, lethal primary/bonus hits, dispel strength, stun refresh
and repeated snapshot/restored RNG sequences. Related boss, neutral, combat,
control, event, movement, replay and host suites plus the native game build
cover the shared hit/control paths. No live Warcraft runtime comparison was
performed.
