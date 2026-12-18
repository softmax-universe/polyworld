# Ordinary neutral passives — gameplay 188

Update: [gameplay 189](gota-reborn-neutral-spells.md) adds two close-range
neutral spells with mana, windup, recovery and cooldowns.

The ordinary camp compositions now have a first source-based passive layer:
permanent spell immunity, critical strikes, and four friendly auras. These
change jungle clearing and pulling substantially beyond the preceding base
physical profiles. Active neutral spells, mana and species XP remain separate.

## Authority

Source: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The checksum was verified. Fresh `war3map.w3a`, UnitAbilities, AbilityData and
UnitBalance SLKs, Neutral/HumanAbilityStrings and `scripts/war3map.j` were
byte-compared with our local research extracts. A fresh binary w3a parse found
no overrides for ACmi, ACct, SCae, ACua or A0G1. A193's overrides concern level
four only; its flattened object has one level and the normal camp uses rank
one. Functional rules are implemented independently; raw files remain ignored.

| GotA creature | Source unit / ability | Ported rule |
|---|---|---|
| Clay Sentinel | n026 / ACmi (Amim) | Permanent spell immunity through the existing immunity policy; magical weapon attacks are blocked, ordinary physical attacks still work. |
| Slate Wolf | nwlg / ACct (AOcr) | 20% chance of 2× ordinary attack damage. |
| Slate Alpha | n00S / ACct, A0G1 (AOac) | Same critical strike, plus 30% attack damage aura affecting melee and ranged allies and self. |
| Horn Colossus | ncnk / SCae (AOae) | 15% attack speed aura affecting allies and self. |
| Briar Overseer | nsth / ACua (AUau) | +4 HP/sec regeneration aura affecting non-ancient allies and self. |
| Gale Behemoth | nowe / A193 (AHad) | +3 armor aura affecting allies and self, with four-second non-hero duration. |

All four aura rows specify 900 reference-unit radius. Their source strings
confirm the selected bonuses; no movement bonus is introduced for SCae or
ACua. A0G1 DataB/DataC enable both melee and ranged recipients. ACua excludes
ancients; UnitBalance identifies n00L as ancient. Normal spawners create these
units for EO, initialized to Player(12). The boss is also created for Player(12).
Thus ordinary neutral ownership, rather than GotA's navigation-side Team, is
the relevant friendship relationship. Current owned lane units and heroes do
not receive these neutral auras. Acquisition, terrain and models stay GotA's.

## Implementation and adapters

The aura pass samples living sources at the start of each simulation tick.
Different aura categories coexist; duplicate copies of the same aura take the
maximum bonus rather than adding. Positive auras work on spell-immune guards.
They are not stored as removable spell effects. Death and range exit remove
the three auras with unresolved inherited linger timing on the next sample;
this is an explicit timing adapter, not a verified native expiry schedule.
The authored A193 four-second duration is retained, rounded up to 30 ms ticks.
Exact engine aura sampling phase remains unresolved.

Aura attack speed modifies both attack interval and damage point before the
existing single rounding. Armor joins ordinary physical mitigation. Regeneration
uses the existing fractional cadence, adds to base regeneration, and caps at
maximum HP. Base rolled attack damage receives the 30% bonus; fractional damage
survives mitigation and ranged projectile travel even after shooter removal.
Critical damage multiplies the resulting attack, including bonus attack damage.

ACct supplies 20% and 2×, but not the engine's PRD coefficient, initialization or
random-stream order. The port uses independent deterministic seeded 20% rolls.
This reproduces chance and multiplier, not native streak behavior. No claim of
full critical-strike engine parity is made. The permanent immunity is species
behavior, so dispels do not remove it; the existing physical and explicitly
immunity-piercing ability rules remain applicable. Unsourced generic control
commands retain their existing bypass semantics; spell control uses its ability
identifier and checks immunity.

Neutral aura state and projectile fractional damage participate in canonical
hashes and snapshots. Gameplay version increases to 188; container format stays
9. No new reference terrain, icons, names or assets are imported.

## Validation

The dedicated suite checks permanent immunity and dispels, magical versus
physical attacks, spell controls, aura self-inclusion, neutral ownership,
duplicate non-stacking, the exact radius and outside boundary, source death,
armor linger expiry, ancient exclusion, attack timing and armor mitigation.
Seeded critical rolls must produce both outcomes and replay identically.
Damage aura fractions and an actual boosted ranged launch are checked through
the queued hit path after shooter removal, including hash sensitivity;
live tick-loop regeneration and snapshot/hash replay cover the new state.
Existing camp profile tests now include innate self buffs and possible criticals.
Related combat, camps, economy, host/replay and hero suites and a native build
cover shared paths. Other neutral active/passive abilities remain unported.
