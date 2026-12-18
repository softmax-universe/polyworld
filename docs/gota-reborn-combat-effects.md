# Combat classes and extended effects

## Damage classes — gameplay 175

`combat.nim` implements all eight defense categories (hero, unarmored,
fortified, light, medium, heavy, legacy normal and divine) and seven attack
categories (hero, normal, piercing, siege, magic, chaos and spells). Explicit
`CombatProfile` values on heroes and creeps carry attack class, defense class
and numeric base armor. Profiles are checkpointed and hashed. The original
positive/negative numeric armor curves are retained.

Authority is `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
Its `war3mapMisc.txt` authors all eight columns for Normal, Pierce, Siege,
Magic and Chaos. The module rearranges those rows to the stable GotA enum
order; no damage database or source archive is committed. Heavy and light
are the editor names for the `large` and `small` object-data strings.

The inherited Hero row retains GotA's existing hero/fortified multipliers and
uses the conventional engine adapter for the added columns. The Spells row
retains GotA's 75% hero and 100% ordinary-unit behavior, with a 5% divine
adapter. **Neither complete inherited row is verified against the original
Warcraft runtime.** The archive has no `Units/MiscGame.txt`, `Units/MiscData.txt`
or `UI/MiscData.txt` entries. Supporting engine implementations disagree on
spell inheritance; they cannot establish the missing 6.78c engine defaults.
These are explicit adapters, not newly verified map values.

Lane melee/ranged creeps remain unarmored (`esen`, `edry`). Siege creeps now
use fortified defense, reflecting the siege-engine archetype (`emow`). Echoes
use hero defense. The boss `n00L` is Heavy and has Chaos attacks, directly
verified in `UnitBalance.slk` and `UnitWeapons.slk`; its existing authored
numeric armor progression remains. Generated ordinary camps currently use a
Heavy archetype, matching the inspected kobold/centaur/golem records, rather
than pretending each generated member has a complete reference-unit identity.
Specific imported archetype assignments can use explicit profiles, including
Medium and Light; exact neutral camp rosters remain separate work.

Magical ability damage now routes through the target's defense category;
physical ability damage uses numeric armor without basic-attack multipliers;
pure ability damage bypasses both. Basic attacks use the complete matrix and
numeric armor. Individual spell-immunity exceptions remain in the existing
ability gates.

Validation includes all 56 attack/defense combinations through live projectiles,
source-authored matrix landmarks, positive/negative armor, default actor
classification, independent snapshots and hash sensitivity, plus affected
combat, camps, siege, economy, replay and event modules.

## Extended unit effects — gameplay 176

`statuses.nim` and the simulator now provide the missing reusable engine states:

| State | Implemented policy |
| --- | --- |
| Disarm | Prevents new attacks while preserving movement and casting. Existing projectiles still resolve. |
| Sleep | Blocks movement, attacks and casting; cancels supported channels; actual damage wakes the target after an optional protected opening interval. |
| Cyclone | Disables the unit, prevents targeting and incoming damage, then restores availability on expiry. Presentation lifts the visible unit by one tile. |
| Banishment | Disables and hides the unit, prevents targeting/damage and removes its ordinary vision contribution until expiry. This is a hidden-unit state, distinct from Warcraft's ethereal Banish ability. |
| Ethereal | Disarms and rejects ordinary physical hits while permitting movement/casting. Magical spell damage is amplified by the map-authored 1.40 ethereal modifier. Magic-category basic attacks can hit it. |
| Physical immunity | Blocks physical basic attacks and physical ability damage; pure/magical spell damage remains valid. This is separate from armor. |
| Spell immunity | Connects to the existing source-traced ability exception gates; ordinary negative effects reject immune targets unless their caller explicitly bypasses immunity. |
| Invisibility | Has a configurable fade, supports detection and is broken by modeled attack/cast paths. Works on heroes and creeps. |
| Forced movement | Uses deterministic integer interpolation, interrupts supported channels, blocks commands during travel and sweeps through navigation/building collision in quarter-tile steps. It stops at an obstacle. |

Existing stuns, roots, silences, hexes, taunts, periodic damage and hero-specific
slows retain their existing implementations. The new states are engine support
for ability implementations; this commit does **not** add heroes, items or
invent additional spells for the existing roster. Their timers, source IDs,
removal rules, fade delay and opening protection are explicit caller parameters.
No duration or cooldown from an unrelated ability is guessed.

### Application and removal

- `applyEffect(target, effect, duration, ...)` supports attribution, positive vs
  negative classification, basic/strong/undispellable removal rules, opening
  protection, fade time and explicit immunity bypass. Reapplications retain
  the later expiration. Invalid applications do not cancel existing actions.
- `dispelEffects(target, BasicDispel/StrongDispel, ...)` filters positive and
  negative effects independently. Stuns and existing hex transformation require
  the strong path; ordinary roots/silences use the basic path. Unremovable
  generic effects survive both. The helper also connects to the existing
  modeled positive/negative hero buffs and shield-removal behavior.
- `applyForcedMovement(target, destination, duration, ...)` accepts a caller's
  destination/time, validates map bounds, and stops at blocked terrain/occupancy.
  `ignoreTerrain` skips the swept line restriction but still requires valid
  walkable sampled tiles; it is not a license to leave a unit inside a wall.
- `effectTicks` exposes authoritative remaining time. Generic effect application,
  natural expiry, dispels and forced-movement start/end have typed replay events.
  State and movement endpoints participate in snapshots and hashes; gameplay
  version 176 rejects older-rule replay clients.

### Reference evidence and limits

The downloaded object data contains `AUsl` sleep implementations and `Acyc`
cyclones. Its `AHbn` descriptions distinguish the ethereal state, inability to
attack, retained spellcasting and increased spell damage. The Pugna descriptions
specify 40% increased spell damage; `war3mapMisc.txt` authors the corresponding
1.40 modifier. These establish the capabilities, not one universal duration or
universal dispel rule. Ability-specific sleep transfer, cyclone targeting,
bans, aura persistence, interruption exceptions and stacked modifier priority
still belong to each calling ability's source trace.

Grove Sentinel's protection **correctly remains +1000 armor and regeneration**:
A0ER/ANbr explicitly authors those values. The earlier conversational audit
calling its lack of absolute immunity a gap was inaccurate. Generic physical
immunity is available independently; it does not replace that spell.

These additions are independently implemented, parameterized engine policies.
They are not a claim of complete Warcraft runtime equivalence. The inherited
Hero/Spells matrix rows, exact neutral roster assignments, all native immunity
exceptions and every spell's dispel classification still require verification.
Cosmetic cyclone height is a GotA presentation choice. No new icons are needed
because no new player-facing ability was added.

### Validation

Dedicated tests cover incoming hits and actual casts, sleep opening protection
and wakeup, untargetability and expiry, ethereal amplification, physical/spell
immunity, disarm allowing casting, removal strength/polarity, fade/detection,
channel interruption, refresh rules, exact movement endpoints, swept building
collision, disabled-unit immobility and snapshot/hash replay. The hero regression
checks also exposed stale fixtures based on old 60-HP creeps/15-gold bounties and
unmitigated physical damage. Those expectations now use current creep health,
healing amounts, bounty rolls and fractional armor mitigation; cap tests remain
cap tests by starting patients near their actual maximum health.

Validation passed: 26 relevant modules (the damage matrix, extended effects,
controls, attacks, events, replays, observations, host, camps, mechanics,
team-kill economy and all fifteen reference hero kits), plus the native client
build. No rendered multiplayer playthrough or live Warcraft comparison was
performed.
