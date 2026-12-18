# Frost Regent: first 6.78c hero adaptation

Frost Regent replaces the player-facing Lich identity and preserves its numeric
roster ordinal. The four original GotA icon files and the existing model preset
remain asset identifiers; neither the public hero name nor the new spell names
reuse their reference counterparts' names. Only this hero's individual kit was migrated in its hero-port commit. The
subsequent [shared leveling change](gota-reborn-leveling.md) raises all heroes to
level 25; the other nine retain their own existing stat tables.

## Verified reference inputs

The authoritative input is the local 6.78c map identified in `AGENTS.md`.
Relevant records are the Ulic unit balance, weapons, abilities and function
metadata; A07F, A08R, A053 and A05T ability rows; A091 for bounce damage; map misc
attribute/frost constants; and normal sacrifice/chain script paths. These files
remain ignored inspection inputs, never shipped assets or copied code.

| Property | Normal reference value |
| --- | --- |
| Strength / agility / intelligence | 18 / 15 / 18 |
| Growth per level | 1.55 / 2.00 / 3.25 |
| Starting HP / mana | 492 / 234 |
| Level cap | 25 |
| Movement speed | 315 WC units/s |
| Attack range / missile speed | 550 WC units / 900 WC units/s |
| Base attack interval / attack point | 1.7 s / 0.46 s, adjusted by agility |
| Normal level-one damage | 42–51, rolled per attack |
| Cast point / turn rate / collision radius | 0.4 s / 0.5 / 24 WC units |
| Day / night sight | 1800 / 800 WC units, six-minute phases |
| Natural base regeneration | 0.25 HP/s and 0.01 mana/s, plus map attribute bonuses |

Attribute fractions accumulate across levels. Derived stats use whole attribute
points: HP is 150 + 19 × strength; mana is 13 × intelligence; base armor includes
−1 + 0.14 × agility. Level-two HP is 511 and mana 273; level-25 HP is 1195 and
mana 1248 before items or attribute training. Primary intelligence contributes
to rolled physical attacks. The map's hero spell-damage multiplier is 0.75.

Distances convert at 128 WC units per terrain tile through `referenceunits.nim`.
Existing serialized world units remain 60000 per tile and motion bodies remain
Q16.16. Durations round up to 30 ms boundaries and movement/projectile steps
round to integer world units. This is deterministic quantization, not a claim
that every Warcraft timer runs on GotA's tick boundaries.

## Four active abilities

| Slot / new name | Independently implemented normal mechanics |
| --- | --- |
| Q — Winterburst | Selected enemy plus 200-unit splash. Primary total damage 125/200/275/350; neighboring enemies receive 75/100/125/150. Mana 125/150/170/190; cooldown 8 s; range 600. Movement and attack slow lasts 4 s. |
| W — Rime Mantle | Selected allied hero or lane creep, including self. Armor +3/5/7/9 for 40 s; mana 50; cooldown 5 s; range 800. Melee attackers receive 30% movement slow and 20 attack-speed reduction for 2 s on heroes or 3 s on creeps. |
| E — Soul Tithe | Consumes an allied lane creep at any positive health. Converts 15/30/45/60% of current health to mana, costing 25 mana. Cooldown 35/30/25/20 s; range 400. No kill gold or XP. This replaces the old generic third-slot effect with an active spell. |
| R — Endless Winter | Selected enemy launches a homing orb at 675 WC units/s. Damage 280/370/460 per hit; ten additional bounces (eleven possible impacts), a 600-unit search radius, visible living enemy targets, and a nominal 0.2 s bounce pause. May revisit earlier targets, excluding the immediately previous target. Costs 200/325/500 mana; cooldown 145/115/60 s; cast range 750. Frost slowing lasts 4 s. The initial tiny disable is quantized to one tick. |

Ordinary abilities unlock at 1/3/5/7. The ultimate unlocks at 6/11/16, rather
than the legacy 6/12/18. Every spell has one ordinary cooldown, with no legacy
three-charge system and no automatic hero-level spell-damage multiplier.

Mana and cooldowns start at release after the cast point. Movement, stopping,
a replacement cast, stun, silence or death can cancel a pending windup without
spending resources. Cast serials distinguish replacement commands on the same
tick. Already released missiles survive the caster's death. Cooldowns keep running
while dead and survive respawn or buyback.

Timed armor/slow state, pending releases, bounce state and fractional damage
remainders participate in cloning, restoration and replay hashing. Positive
armor uses the inherited Warcraft 0.06 factor; fractional mitigation accumulates
across hits. Full healing clears a remaining fractional health deficit. Legacy
hero damage rules stay in effect until each hero is migrated.

The reference BASIC policy now recognizes the new hero identity, uses the
selected-unit spell paths, protects itself with the mantle during combat, and
can choose a nearby allied creep for a worthwhile sacrifice. Its hosted copy
matches. Existing alternative policies have their hero symbol references
renamed; they have not all been retuned for the replacement kit.

## Validation and remaining scope

Focused checks cover rank tables, attribute boundaries, unlock gates, cast
cancellation, resource timing, primary/splash damage, eligible target categories,
armor retaliation, sacrifice rewards, chain travel/alternation/termination,
normal missile travel, fractional damage, six-minute sight changes, cloning and
hash state. Integration checks cover spells, controls with replay seeking,
drafting, progression, the reference policy, replay encoding and tower shots.
Replay gameplay version is 92; the replay container format remains 9.

This is the normal core kit, not complete Warcraft engine equivalence. Attribute
Bonus training, upgrade-item variants, autocast armor, dispels, spell immunity,
high-ground misses, illusion/ward exceptions and full attack-type interactions
await their shared systems. Global XP rewards, economy, creeps and items still use GotA's
current rules (shared XP thresholds now follow the map); porting this hero does not establish overall match balance.

Engine inheritance was cross-checked against
[Warcraft attack/armor contracts](https://saschb2b.github.io/open-work-work/docs/games/warcraft-3/attack-damage/)
and [attribute behavior discussion](https://www.reddit.com/r/WC3/comments/qldguz/).
Those explain inherited engine behavior; map-authored numbers come from the
local archive, and no later-patch hero values were substituted.
