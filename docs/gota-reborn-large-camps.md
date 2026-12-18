# Medium and large neutral camps — gameplay 187

Update: [gameplay 188](gota-reborn-neutral-passives.md) adds six neutral passive
abilities, including Clay Sentinel immunity, wolf criticals and four auras.

Medium and large ordinary camps previously used generic tier-based melee
actors. They now select the reference's five medium and five large pools,
using sixteen additional physical profiles. Together with the small-camp port,
all fourteen ordinary GotA camp locations now use source-based compositions
and physical creature profiles. This does not implement the complete neutral
spell/XP system or ancient camps.

## Source audit

Authority: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The checksum was verified, and fresh `scripts/war3map.j`, UnitBalance,
UnitWeapons, UnitAbilities and UnitData SLKs and NeutralUnitFunc were
byte-compared with the local research extracts. The archive's unit data is
flattened in those SLKs; the preceding archive audit found no `war3map.w3u`.
All sixteen units have empty upgrade lists in UnitBalance. Script references
include spawn/preload calls and `FD4`'s ability-stealing dispatch; that dispatch
adds copied abilities to the receiving hero, rather than altering these units'
base combat values. Creature passives and auras remain explicitly unported.
Raw extracts and the archive stay ignored and untracked.

Normal medium spawners `Y4O`–`Y7O` roll uniformly from five entries; large
spawners `Y1O`, `YOO`, `Y2O`, `Y3O` do the same. `XRO` is deliberately shared.

| Tier | Source routine | Unit IDs in spawn order | GotA composition |
|---|---|---|---|
| Medium | XNO | n026, n026 | 2 Clay Sentinels |
| Medium | XYO | nogm, nogm, nomg | 2 Crag Bruisers + Crag Mystic |
| Medium | XLO | nstl, nstl, nsat, nsat | 2 Briar Leeches + 2 Briar Tricksters |
| Medium | XMO | nwlg, nwlg, n00S | 2 Slate Wolves + Slate Alpha |
| Medium / large | XRO | ncen, ncnk | Horn Runner + Horn Colossus |
| Large | XJO | nfpc, nfpu | Bramble Mauler + Bramble Crusher |
| Large | XKO | nsth, nstl, nsat | Briar Overseer + Briar Leech + Briar Trickster |
| Large | Y0O | nowe, nowb, nowb | Gale Behemoth + 2 Gale Fledglings |
| Large | YIO | ndtr, ndtr, ndtw | 2 Ravine Hunters + Ravine Binder |

## Physical values

Distances and speeds below use Warcraft reference units. Attack intervals and
points are seconds, converted to the existing 30 ms tick with a single rounding
after speed modifiers. Defense is Heavy (`large`) for all sixteen; collision
radius is 24. Regeneration is 0.5 HP/s except Horn Colossus, Bramble Crusher and
Briar Overseer at 1 HP/s. Health uses `HP`; damage uses active base-plus-dice
fields rather than stale display columns. Bounties retain independent source
dice, including their non-uniform distributions.

| Creature / source ID | HP | Damage | Armor | Speed | Reach | Cycle / point | Attack category | Gold |
|---|---:|---:|---:|---:|---:|---|---|---:|
| Clay Sentinel / n026 | 800 | 29–33 | 4 | 270 | 100 | 1.35 / 0.3 | normal | 54–62 |
| Crag Bruiser / nogm | 850 | 24–27 | 1 | 270 | 100 | 1.35 / 0.3 | normal | 23–47 |
| Crag Mystic / nomg | 600 | 24–27 | 0 | 270 | 100 | 1.35 / 0.3 | normal | 43–61 |
| Briar Leech / nstl | 600 | 24–27 | 1 | 270 | 100 | 1.35 / 0.3 | normal | 27–33 |
| Briar Trickster / nsat | 240 | 7–10 | 0 | 300 | 600 | 1.8 / 0.3 | pierce | 15–17 |
| Slate Wolf / nwlg | 500 | 21–24 | 1 | 350 | 90 | 1.45 / 0.33 | pierce | 22–26 |
| Slate Alpha / n00S | 600 | 30–33 | 3 | 350 | 90 | 1.35 / 0.33 | normal | 37–45 |
| Horn Runner / ncen | 550 | 18–21 | 2 | 350 | 100 | 1.35 / 0.5 | normal | 20–24 |
| Horn Colossus / ncnk | 1100 | 49–55 | 4 | 320 | 100 | 1.65 / 0.3 | chaos | 66–78 |
| Bramble Mauler / nfpc | 950 | 39–44 | 5 | 320 | 100 | 1.35 / 0.3 | chaos | 60–70 |
| Bramble Crusher / nfpu | 1100 | 49–55 | 4 | 320 | 100 | 1.35 / 0.3 | chaos | 76–88 |
| Briar Overseer / nsth | 1100 | 49–55 | 0 | 290 | 100 | 1.35 / 0.3 | chaos | 97–111 |
| Gale Behemoth / nowe | 950 | 50–56 | 4 | 320 | 128 | 1.35 / 0.3 | chaos | 67–87 |
| Gale Fledgling / nowb | 350 | 20–25 | 2 | 300 | 128 | 1.35 / 0.3 | normal | 15–20 |
| Ravine Hunter / ndtr | 500 | 24–27 | 0 | 270 | 500 | 1.35 / 0.3 | pierce | 26–33 |
| Ravine Binder / ndtw | 1100 | 49–54 | 1 | 320 | 500 | 1.35 / 0.3 | pierce | 54–62 |

Briar Trickster, Ravine Hunter and Ravine Binder launch projectiles using their
source missile speed (1500, 1200 and 1200 respectively) and launch height. Slate
Wolf has a *melee* weapon with *pierce* damage; reach and delivery type are not
inferred from the damage category. Chaos attacks use the existing damage-class
matrix. The legacy leader tag does not double native health, damage or gold.

## Adapters and limits

GotA keeps its own camp locations, generated terrain and creature models.
The existing paired seed/minute roll now works for all three ordinary tiers;
source pool sizes are six/five/five. Mirrored camps that spawn in the same
minute receive the same composition. This remains a symmetry adapter: native
rolls are independent and their exact RNG call order is not reproduced.
Spawn blocking, stacking and placement continue through the existing system.
Manual legacy camp fixtures and the boss remain outside these pool selections.

A three-member return regression exposed guards blocking one another in a
narrow corridor while attempting to cross into their original home slots.
Ordinary groups now exchange home slots on entering return, using bounded
strict distance improvements in lifetime-ID order. This preserves the set of
original slots and leaves identity, health, controls and boss behavior alone.
It is a GotA formation adapter, not a claim about Warcraft formation ordering.

Experience still uses the old tier/leader adapter. Mana, creature spells,
spell immunity, critical strikes, auras, summons and attack modifiers are not
implemented by adding physical profiles. For example, Clay Sentinel's `ACmi`,
Slate Wolf's `ACct`, and Horn Colossus's `SCae,Awrs` remain separate work.
No claim is made that the base physical profile includes those effects.
Ancient camp pools are separate from the ordinary large pools and remain
unported. Native vision/acquisition/sleep behavior remains an adapter.

The selected pool is now named `poolVariant` and participates in state hashing.
Gameplay version is 187; replay container format remains 9.

## Validation

The dedicated profile suite checks the sixteen base profiles, bounded bounty
rolls, eight medium/large locations, mirrored groups, actual minute respawns,
snapshot repeatability, AI attack windups, melee categories, projectile travel,
and retained damage category after shooter removal. It also verifies the
1 HP/s regeneration path and health cap. Twenty minute-boundary rerolls
exercise every medium and large pool. Return-slot tests check original-slot
preservation, identity, health, controls and storage-order independence.
Small-camp regressions remain active.
The existing camp suite now expects species bounties and natural regeneration
rather than generic leader gold and zero regeneration. Related neutral, combat,
economy, replay/host and hero checks plus the native build cover shared behavior.
