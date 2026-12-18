# Boss spell absorption — gameplay 195

The River Guardian now has **Rune Carapace**, absorbing one eligible hostile
unit-targeted cast and then recharging for 15 seconds. This adds the missing
spell-block component alongside its physical profile, growth, area slam and
passive bash. It does not claim complete encounter or Warcraft engine parity.

## Numeric authority

Source: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The hash was checked. AbilityData, UnitAbilities, war3map.w3a and the readable
script were freshly extracted and byte-compared with the prior audit.

| Source field | Active value | Port |
| --- | --- | --- |
| n00L abilList | Includes ANss | Boss has spell absorption |
| ANss code / levels | ANss / 1 | One native spell-shield rank |
| ANss Cool1 | 15 | 500 ticks at 30 ms/tick |
| ANss BuffID1 | BNss | No reference visual imported |
| ANss targs1 | `_` | Native eligibility is not explicitly listed |

ANss has no binary overrides and no direct numeric-ID reference in the readable
script. The archive delegates interception to the native engine. The official
[Warcraft item description](https://classic.battle.net/war3/basics/heroitemspermanent.shtml)
supports the concept of blocking a hostile spell and distinguishes physical
skills. Its ordinary item cooldown is not used: this map explicitly authors
15 seconds. Exact native eligibility and interception phase remain unresolved.

## Explicit GotA integration choices

The adapter intercepts at a successfully completed hero cast's release. It
uses the current target-kind metadata: hostile EnemyUnit, OtherUnit and AnyUnit
casts can be absorbed. Point/area/self casts, passive abilities and attack
modifiers do not consume it. A unit-selected direction for a point spell still
counts as a point spell. Eligibility follows the spell carrier rather than its
damage type: Venom Thread's physical poison damage does not turn its targeted
spell into a physical skill. This is an explicit policy for the supported
catalog, not a recovered native exception list; future physical-skill carriers
need an explicit eligibility review.

Normal validation happens first. Rejected targets and interrupted windups do
not spend protection; this includes failed visibility and immunity checks.
The caster pays mana, a charge and cooldown on an absorbed release. Ordinary cast reactions
remain active, including Sunfire Lance's caster attack/movement buff and
Stormfield's independently authored area pulse. The
interception then suppresses the whole cast payload: projectiles, target
controls, on-release poison slowing, bounce starts, channels and secondary
area effects. Suppressing the whole payload of a targeted area spell, rather
than preserving its splash, is an adapter, not a verified native rule.

The next eligible release passes while recharging. A release exactly at the
deadline can consume protection again. Silence and dispels do not remove the
innate passive. Its deadline continues while the camp returns/rests; a newly
spawned boss starts ready. Simultaneous casts retain the existing cast-list
release order: one consumes protection, and another can pass in the same tick.
Native projectile-impact timing, per-spell exceptions, script-versus-native
ordering and simultaneous-release priorities have not been runtime-verified.

A blue ring flashes for 300 ms after absorption, and selecting the boss shows
readiness or remaining whole seconds. The new typed SpellAbsorbed event records
the attacking caster, boss target, intercepted hero ability and old/new shield
deadlines. Spell release and mana-change events remain present. The deadline
is copied by snapshots and included in the authoritative hash. Gameplay is
195; replay container version stays 9. Archives, extracts and assets stay out
of git; the generated map is unchanged.

## Validation

The new suite exercises costs, charge/cooldown spending, suppression across
13 targeted hero/slot combinations, control/poison cleanup, exact cooldown
boundaries, interruptions, invalid mana-drain/immunity targets, area and attack
exclusions, ordinary-unit exclusion, silence, dispels, same-tick releases,
Lina-counterpart cast reactions, snapshot replay and hash sensitivity. The
existing boss-resistance fixture now explicitly starts with absorption on
cooldown so it continues to measure resistance rather than shield eligibility.
Related boss, combat, targeting, event, replay/host and hero suites plus the
native game build cover shared casting and presentation paths.

Unresolved encounter work includes exact native boss AI/reset behavior and
later drops. [Gameplay 196](gota-reborn-hero-kill-xp.md) adds shared hero-kill XP with
inherited default awards, the script supplement and documented engine limits.
