# Small neutral camp combat — gameplay 186

Update: [gameplay 187](gota-reborn-large-camps.md) extends physical profiles to
medium and large camps and renames the shared selection field `poolVariant`.

The largest remaining ordinary-jungle mismatch was the generic camp actor:
small camps used one or two tier-scaled melee units rather than the reference
creature groups. This change ports six small-camp compositions and the ten
physical creature profiles they use. Medium, large and ancient compositions
and creature spell kits remain separate work.

## Authority

Source: local `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The archive checksum was verified and fresh extracts of `scripts/war3map.j`,
`Units/UnitBalance.slk`, `UnitWeapons.slk`, `UnitData.slk`, `UnitAbilities.slk`,
`war3map.w3a` and the six race/campaign UnitFunc files were byte-compared with
our local research copies. The archive has no `war3map.w3u` unit override file.
No archive, raw extracts, terrain or reference assets are committed.

Normal small spawners `Y8O` and `Y9O` select `GetRandomInt(1,6)` and dispatch
respectively to `XUO`, `XQO`, `XPO`, `XSO`, `XTO` or `XGO`. These functions
create the following units for neutral owner `EO`:

| Pool | Reference IDs, in spawn order | GotA composition |
|---|---|---|
| XUO | ngh1, npfl, npfl | Mist Stalker + 2 Ash Hounds |
| XQO | nftb, nftb, nkol | 2 Thicket Skirmishers + Burrow Marshal |
| XPO | ngns × 3 | 3 Fen Skulkers |
| XSO | nkol, nkob × 3, nkot | Burrow Marshal + 3 Burrow Scavengers + Burrow Digger |
| XTO | nftb, nftb, nfsh | 2 Thicket Skirmishers + Thicket Keeper |
| XGO | n0HW, n0HX, n0HW | 2 Cliff Scouts + Cliff Tempest |

## Physical profiles

Numbers below are Warcraft reference units and seconds, converted through the
existing one-terrain-tile scale and 30 ms simulation tick. Durations round up
once after attack-speed modifiers. All ten have 24-unit collision radius and
0.5 HP/s regeneration; source `large` defense maps to GotA Heavy armor.
Sparse zero armor cells resolve to zero. Attack damage comes from active
`dmgplus1 + dice1 × [1,sides1]`, not stale `mindmg1`/`maxdmg1` display columns;
health comes from `HP`, not `realHP`.

| GotA creature | HP | Damage | Armor / class | Speed | Range | Cycle / point | Missile speed | Gold |
|---|---:|---:|---|---:|---:|---|---:|---:|
| Mist Stalker | 500 | 30–35 | 1 Medium | 320 | 400 | 1 / .3 | 900 | 30–40 |
| Ash Hound | 400 | 14–15 | 1 Heavy | 350 | 100 | 1.5 / .4 | melee | 20–23 |
| Thicket Skirmisher | 500 | 28–37 | 1 Medium | 270 | 500 | 1.6 / .3 | 1200 | 22–26 |
| Burrow Marshal | 400 | 24–27 | 0 Heavy | 330 | 100 | 1.35 / .38 | melee | 23–29 |
| Fen Skulker | 370 | 28–36 | 1 Medium | 270 | 500 | 1.6 / .4 | 1500 | 21–29 |
| Burrow Scavenger | 240 | 10–11 | 0 Heavy | 270 | 100 | 1.35 / .38 | melee | 7–9 |
| Burrow Digger | 325 | 14–15 | 1 Medium | 270 | 100 | 1.35 / .38 | melee | 17–19 |
| Thicket Keeper | 450 | 25–32 | 0 Medium | 290 | 600 | 1.8 / .3 | 900 | 21–25 |
| Cliff Scout | 400 | 28–37 | 1 Medium | 280 | 300 | 1.6 / .3 | 1200 | 24–27 |
| Cliff Tempest | 550 | 30–37 | 2 Medium | 310 | 450 | 1.6 / .3 | 1200 | 34–37 |

Ranged attacks use Pierce; melee attacks use Normal. Gold uses the source's
base plus independent bounty dice, retaining its non-uniform distribution.
The old leader tag no longer doubles native HP, damage or bounty. Projectiles
retain their speed and weapon category after their attacker is removed.
Own creature models remain visual proxies; native names are implementation
references only.

## Explicit adapters and remaining gaps

GotA retains its own six small-camp locations and seed-generated geometry.
A deterministic pair/seed/minute roll gives mirrored camps the same pool when
spawned in the same minute; the reference rolls independently. Spawning still
uses GotA's existing minute boundary, blocking and placement rules. Pool changes
occur only on successful spawns, including stacked groups. The source's exact
RNG call order and spawn offsets are not reproduced.

Experience still uses the existing tier/leader award. Species-specific XP,
mana pools, passive/active abilities and auras, native acquisition/vision,
sleep behavior and movement-type differences are not implemented here. For
example, source `ngh1`, `n0HW` and `n0HX` use hover movement while GotA retains
ground navigation. Ability rows include `A0XD`, `S007`, `ACvs`, `Anh1,A2AF`
and `ACcl`; base physical stats do not imply those effects are active.
No claim of complete jungle parity is made.

The camp species, selected composition and projectile snapshots participate in
canonical state hashes. Gameplay version increases to 186; replay container
format stays at 9.

## Validation

`test_small_camps` checks all ten profiles, bounty dice and endpoints, the six
small locations, mirrored selections, actual minute respawns and deterministic
snapshot reruns. Live AI fixtures check melee impact timing, ranged flight and
armor-category damage even after the shooter is removed. An injured actor
checks regeneration and the health cap. The camp suite accepts authored group
sizes while preserving legacy fixture behavior. Related combat, economy,
neutral, replay/host and hero suites plus a native build cover shared changes.
