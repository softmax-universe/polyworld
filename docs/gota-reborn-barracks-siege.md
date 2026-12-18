# Barracks siege rules — gameplay 178

Melee and ranged barracks now use the downloaded map's health, armor, ordinary
regeneration and native-style last-hit bounty. This closes the base-siege gap
where both GotA halls had 950 HP, 15 armor, no ordinary regeneration and a flat
75-gold reward.

| Property | Melee barracks | Ranged barracks |
| --- | ---: | ---: |
| Maximum HP | 1500 | 1500 |
| Armor | 15 | 5 |
| Ordinary regeneration | 2.5 HP/s, always | 2.5 HP/s, always |
| Last-hit bounty | 350 + 2d10 = 352–370 | 350 + 2d10 = 352–370 |
| Tower-style team grant | None | None |

## Direct reference trace

Authority is `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The archive hash was rechecked. Fresh `Units/UnitBalance.slk` and
`scripts/war3map.j` extractions match the existing research copies byte-for-byte;
`war3map.w3u` is absent. An independent raw-SLK cell read confirmed the seven
active fields below for all four objects, rather than relying on descriptive
text or the preliminary JSON export.

- Melee: `eaom` and `usep`. Active `HP=1500`, `def=15`,
  `regenHP=2.5`, `regenType=always`, `bountyplus=350`, `bountydice=2`,
  `bountysides=10`.
- Ranged: `eaoe` and `utod`. Same values except `def=5`.
- Normal initialization creates `I50/I60/I70` as `eaom` and
  `I80/I90/IA0` as `eaoe` around script lines 7026–7031. The other faction's
  `BP0/BQ0/BU0` use `usep`, while `C00/CI0/C10` use `utod` around 7251–7256.
  The misleading stock `uslh` row is not the active ranged-barracks object.
- The corresponding death events are registered around 88687–88720.
  `WEO/WGO/WZO` and `WMO/WSO/WRO` clear the ranged flags; `WWO/WYO/WKO`
  and `WQO/X0O/X1O` clear melee flags. Their callbacks around 21674–21733
  update progression flags and replay records; they do not call the tower
  team-gold helper `LQI` or add a reliable-gold grant.
- Normal initialization enables native bounties for team owners near line
  7840. The native-style barracks bounty therefore goes to the direct hostile
  hero's wallet without increasing the map's separate reliable ledger `EB0`.
  Native engine RNG ordering remains a GotA adaptation, as in the tower port.

## Simulation integration

Generated barracks retain their paired melee/ranged identities and positions.
Both now spawn with 1500 HP. `buildingArmor` supplies the appropriate 15/5 value
to the existing structure damage path; tower and guard armor are preserved.
Barracks destruction still empowers enemy creeps of the matching type and
releases occupied tiles using the existing progression/navigation paths.

Ordinary regeneration runs independently of backdoor restoration and
fortification. It does not revive dead barracks, exceed maximum health or bank
healing while full. Its timer uses battle time, excluding draft/preparation.
The deterministic whole-HP accumulator is derived from the battle clock:
`floor(t × 2.5) - floor(previous_t × 2.5)` for consecutive 30 ms ticks.
It adds exactly 15 HP over six seconds. This whole-HP phase is an explicit
adapter to GotA's existing integer structure life, not a measured native
regeneration pulse interval. Sub-HP native life may differ by less than one HP.

Bounties use two independent 1..10 draws from the existing seeded match RNG.
They update the wallet, GoldMetric, floating rewards and linked replay events
once per destruction. They do not increase reliable gold or pay unrelated
teammates. Creep/tower last hits receive no invented player-owner attribution.
The old direct structure XP award remains provisional and unchanged.

No terrain, source art or raw archive/export is added to git. The seeded map
generator and existing barracks-progression rules remain in use. The gameplay
version advances to 178; the replay container remains version 9.

## Validation

Dedicated tests check generated hall pairing on both teams, armor through
actual attacks, equal health, exact regeneration totals, caps/death exclusions,
battle-clock offsets, tower exclusion, source-derived bounty dice across 101
seeds per type/team, unreliable balances, no team grants, repeated-impact
protection and checkpoint replay. A real simulation tick demonstrates ordinary
regeneration even when backdoor's permanent-damage floor prevents restoration.
Related siege, waves, reward, denial, replay and host checks are run before
committing; old fixed-950-HP and fixed-75-gold fixtures are updated to the new
source-derived rules.

Validation passed: barracks siege, creeps, lanes, typed events, reward events,
tower economy, replays, denies, attacks, gods, mechanics, backdoor defense,
observations, host and artifacts (15 modules), plus the native client build.
No live Warcraft runtime comparison was performed.
