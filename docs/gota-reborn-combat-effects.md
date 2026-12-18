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
