# GotA Reborn roster review

Generated from compiled gameplay version 168 and the HUD tooltip definitions. Reference names are research labels.

The approved roster has 15 heroes and 60 core abilities. This is a review snapshot of implemented values, not a new independent source verification. The [source audit](gota-reborn-hero-status.md) checks stats, names and unlocks; [per-hero notes](gota-reborn-hero-mappings.md) trace mechanics and limitations.

No items or Innate Potential training are included in hero stats. Skill ranks cost points; level gates do not train them automatically. Spell cards use hero level one. HUD measurements are rounded; exact simulation tick and coordinate fields are included separately. One tick is 30ms.

Regenerate from the project root:

```sh
nim c -r --hints:off -d:headless -o:tmp/gota-roster-review games/gods_of_the_arena/tools/export_hero_review.nim > docs/gota-reborn-roster-review.md
```

## Sven → Stormbound Knight

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Strength |
| Strength / growth | 23 / 2.7 |
| Agility / growth | 21 / 2 |
| Intelligence / growth | 14 / 1.3 |
| HP, levels 1 / 25 | 587 / 1803 |
| Mana, levels 1 / 25 | 182 / 585 |
| Average attack, levels 1 / 25 | 55 / 119 |
| Armor, level 1 | 1.94 |
| Attack before primary attribute | 30 + 0d3 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.6 |
| Basic projectile speed (reference units/s) | 0 |
| Movement (rounded reference units/s) | 295 |
| Base range (rounded reference units) | 128 |
| Movement per tick (simulation units) | 4148 |
| Base attack range (simulation units) | 60000 |
| Base attack interval / attack point (ms) | 1700 / 400 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Thunderbrand

Throws a homing hammer from your position when casting finishes, using the rank learned then. Later movement or upgrades do not change that hammer. On impact it damages and stuns enemies around its target. Keeps following a target that dies, so nearby survivors can still be hit. Does not hit structures. Stuns enemies: no movement or actions. Projectile travel adds to the impact delay.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 140 | 140 | 140 | 140 |
| Cooldown (ticks) | 500 | 500 | 500 | 500 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 281250 | 281250 | 281250 | 281250 |
| Blast radius | 2.19 tiles | 2.19 tiles | 2.19 tiles | 2.19 tiles |
| Enemy damage | 100 | 175 | 250 | 325 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 15s | 15s | 15s | 15s |
| Charge recharge | 15s | 15s | 15s | 15s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 4.69 tiles | 4.69 tiles | 4.69 tiles | 4.69 tiles |
| Stun | 2.01s | 2.01s | 2.01s | 2.01s |

### W — Sweeping Edge

Basic attacks splash other enemies in a circle ahead of you. Cleave ignores armor and excludes the primary victim and structures.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 140625 | 140625 | 140625 | 140625 |
| Attack damage splashed | 20% | 35% | 50% | 65% |
| Cleave radius | 2.34 tiles | 2.34 tiles | 2.34 tiles | 2.34 tiles |

### E — Rallying Cry

Grants nearby allies armor and movement speed for seven seconds. Includes you and allied creeps. Armor uses the rank learned when casting finishes.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 25 | 25 | 25 | 25 |
| Cooldown (ticks) | 1200 | 1000 | 800 | 600 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 433593 | 433593 | 433593 | 433593 |
| Duration (ticks) | 234 | 234 | 234 | 234 |
| Bonus armor | 4 | 8 | 12 | 16 |
| Movement speed | +12% | +12% | +12% | +12% |
| Ally radius | 7.23 tiles | 7.23 tiles | 7.23 tiles | 7.23 tiles |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 36s | 30s | 24s | 18s |
| Charge recharge | 36s | 30s | 24s | 18s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 7.23 tiles | 7.23 tiles | 7.23 tiles | 7.23 tiles |

### R — Titan's Might

Greatly increases base and primary-attribute attack damage for twenty-five seconds, after a brief activation delay. Bonus strength captures the learned rank when that delay ends; later training does not change the active bonus. Flat item damage is added afterward.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 100 | 150 | 200 |
| Cooldown (ticks) | 2667 | 2667 | 2667 |
| Cast windup (ticks) | 10 | 10 | 10 |
| Range (simulation units) | 0 | 0 | 0 |
| Duration (ticks) | 834 | 834 | 834 |
| Bonus base damage | 100% | 150% | 200% |
| Activation delay | 0.33s | 0.33s | 0.33s |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 80.01s | 80.01s | 80.01s |
| Charge recharge | 80.01s | 80.01s | 80.01s |
| Impact delay | 0.3s | 0.3s | 0.3s |

## Drow Ranger → Rime Huntress

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Agility |
| Strength / growth | 17 / 1.9 |
| Agility / growth | 26 / 1.9 |
| Intelligence / growth | 15 / 1.4 |
| HP, levels 1 / 25 | 473 / 1328 |
| Mana, levels 1 / 25 | 195 / 624 |
| Average attack, levels 1 / 25 | 49 / 94 |
| Armor, level 1 | 0.64 |
| Attack before primary attribute | 17 + 1d12 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.6 |
| Basic projectile speed (reference units/s) | 1250 |
| Movement (rounded reference units/s) | 300 |
| Base range (rounded reference units) | 625 |
| Movement per tick (simulation units) | 4219 |
| Base attack range (simulation units) | 292968 |
| Base attack interval / attack point (ms) | 1700 / 700 |
| Day / night sight (reference units) | 1800 / 1700 |

### Q — Rime Arrows

Fires an ordinary physical attack with a movement slow. Mana is spent when the arrow is fired, not when ordered. Left-click or Q selects a target; right-click the button toggles autocast. Uses ordinary attack windup and cadence.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 12 | 12 | 12 | 12 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 292968 | 292968 | 292968 | 292968 |
| Duration (ticks) | 50 | 50 | 50 | 50 |
| Movement slow | 11% | 24% | 37% | 60% |
| Hero duration | 1.5s | 1.5s | 1.5s | 1.5s |
| Creep duration | 7.02s | 7.02s | 7.02s | 7.02s |
| Attack range | 4.88 tiles | 4.88 tiles | 4.88 tiles | 4.88 tiles |

### W — Hushfield

Silences enemies in the selected area without dealing damage. It can be cast into fog; affected enemies cannot use abilities. Silences enemies: abilities are disabled.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 90 | 90 | 90 | 90 |
| Cooldown (ticks) | 434 | 434 | 434 | 434 |
| Cast windup (ticks) | 14 | 14 | 14 | 14 |
| Range (simulation units) | 421875 | 421875 | 421875 | 421875 |
| Duration (ticks) | 100 | 134 | 167 | 200 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 13.02s | 13.02s | 13.02s | 13.02s |
| Charge recharge | 13.02s | 13.02s | 13.02s | 13.02s |
| Impact delay | 0.42s | 0.42s | 0.42s | 0.42s |
| Cast range | 7.03 tiles | 7.03 tiles | 7.03 tiles | 7.03 tiles |
| Circle radius | 2.34 tiles | 2.34 tiles | 2.34 tiles | 2.34 tiles |
| Silence | 3s | 4.02s | 5.01s | 6s |

### E — Sureflight Chorus

Grants flat damage to allied ranged heroes across the map, based on your agility and rounded to a two-damage step. Toggle to include or exclude nearby ranged creeps; the hero aura remains active. Recalculates when Hushfield releases or creep support is toggled.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 421875 | 421875 | 421875 | 421875 |
| Agility converted | 16% | 20% | 24% | 28% |
| Creep radius | 7.03 tiles | 7.03 tiles | 7.03 tiles | 7.03 tiles |
| Hero support | Always active | Always active | Always active | Always active |
| Creep support | Toggle on or off | Toggle on or off | Toggle on or off | Toggle on or off |

### R — Solitary Aim

Grants agility while no enemy hero is within range. Unseen enemy heroes also suppress the bonus. Checks occur every tenth of a second, including while dead. Buyback preserves the last sampled agility bonus.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 |
| Range (simulation units) | 187500 | 187500 | 187500 |
| Bonus agility | 40 | 60 | 80 |
| Enemy radius | 3.12 tiles | 3.12 tiles | 3.12 tiles |

## Lina → Cinderweaver

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Intellect |
| Strength / growth | 18 / 1.5 |
| Agility / growth | 16 / 1.5 |
| Intelligence / growth | 27 / 3.2 |
| HP, levels 1 / 25 | 492 / 1176 |
| Mana, levels 1 / 25 | 351 / 1339 |
| Average attack, levels 1 / 25 | 49 / 125 |
| Armor, level 1 | 1.24 |
| Attack before primary attribute | 11 + 2d10 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.5 |
| Basic projectile speed (reference units/s) | 900 |
| Movement (rounded reference units/s) | 295 |
| Base range (rounded reference units) | 635 |
| Movement per tick (simulation units) | 4148 |
| Base attack range (simulation units) | 297656 |
| Base attack interval / attack point (ms) | 1700 / 750 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Emberwake

Launches a travelling wave that damages each enemy unit once. It starts ahead of you, continues through enemies, narrows as it travels, and does not damage buildings. Aiming nearby still sends it its full distance. Projectile travel adds to the impact delay.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 90 | 105 | 125 | 140 |
| Cooldown (ticks) | 284 | 284 | 284 | 284 |
| Cast windup (ticks) | 15 | 15 | 15 | 15 |
| Range (simulation units) | 375000 | 375000 | 375000 | 375000 |
| Maximum total damage | 99999 | 99999 | 99999 | 99999 |
| Wave travel | 6.25 tiles | 6.25 tiles | 6.25 tiles | 6.25 tiles |
| Starting offset | 2.15 tiles | 2.15 tiles | 2.15 tiles | 2.15 tiles |
| Starting radius | 2.15 tiles | 2.15 tiles | 2.15 tiles | 2.15 tiles |
| Ending radius | 1.17 tiles | 1.17 tiles | 1.17 tiles | 1.17 tiles |
| Enemy damage | 100 | 170 | 230 | 280 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 8.52s | 8.52s | 8.52s | 8.52s |
| Charge recharge | 8.52s | 8.52s | 8.52s | 8.52s |
| Impact delay | 0.45s | 0.45s | 0.45s | 0.45s |
| Cast range | 6.25 tiles | 6.25 tiles | 6.25 tiles | 6.25 tiles |

### W — Flare Pillar

Marks a fixed area, then damages and stuns enemies there half a second after release. Moving out avoids the eruption. It can be aimed into fog and does not affect buildings. Stuns enemies: no movement or actions.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 90 | 100 | 110 | 125 |
| Cooldown (ticks) | 234 | 234 | 234 | 234 |
| Cast windup (ticks) | 15 | 15 | 15 | 15 |
| Range (simulation units) | 281250 | 281250 | 281250 | 281250 |
| Enemy damage | 90 | 150 | 210 | 280 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 7.02s | 7.02s | 7.02s | 7.02s |
| Charge recharge | 7.02s | 7.02s | 7.02s | 7.02s |
| Impact delay | 0.96s | 0.96s | 0.96s | 0.96s |
| Cast range | 4.69 tiles | 4.69 tiles | 4.69 tiles | 4.69 tiles |
| Circle radius | 1.76 tiles | 1.76 tiles | 1.76 tiles | 1.76 tiles |
| Stun | 1.62s | 1.62s | 1.62s | 1.62s |

### E — Kindled Tempo

Successfully casting one of your combat abilities adds attack and movement speed, up to three stacks. Each cast refreshes all stacks for seven seconds. Hits, basic attacks and items do not trigger it.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 0 | 0 | 0 | 0 |
| Duration (ticks) | 234 | 234 | 234 | 234 |
| Attack speed per stack | +40% | +55% | +70% | +85% |
| Movement per stack | +4% | +5% | +6% | +7% |
| Duration | 7.02s | 7.02s | 7.02s | 7.02s |

### R — Sunfire Lance

Strikes one enemy with concentrated lightning a quarter-second after release. It does not bounce, stun or damage structures.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 280 | 420 | 680 |
| Cooldown (ticks) | 2334 | 2000 | 1667 |
| Cast windup (ticks) | 15 | 15 | 15 |
| Range (simulation units) | 281250 | 281250 | 281250 |
| Enemy damage | 450 | 675 | 950 |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 70.02s | 60s | 50.01s |
| Charge recharge | 70.02s | 60s | 50.01s |
| Impact delay | 0.72s | 0.72s | 0.72s |
| Cast range | 4.69 tiles | 4.69 tiles | 4.69 tiles |

## Omniknight → Grove Sentinel

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Strength |
| Strength / growth | 20 / 2.65 |
| Agility / growth | 15 / 1.75 |
| Intelligence / growth | 17 / 1.8 |
| HP, levels 1 / 25 | 530 / 1727 |
| Mana, levels 1 / 25 | 221 / 780 |
| Average attack, levels 1 / 25 | 56 / 119 |
| Armor, level 1 | 4.1 |
| Attack before primary attribute | 29 + 2d6 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.6 |
| Basic projectile speed (reference units/s) | 0 |
| Movement (rounded reference units/s) | 305 |
| Base range (rounded reference units) | 128 |
| Movement per tick (simulation units) | 4289 |
| Base attack range (simulation units) | 60000 |
| Base attack interval / attack point (ms) | 1700 / 433 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Renewing Burst

Heals only the selected ally and deals the same amount of pure damage to enemies within 250 reference units of that ally. Healing and damage use the rank learned when casting finishes. Full-health allies can still trigger the burst. The patient must have more than one health to receive healing. Cannot target spell-immune units. Heals allied heroes.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 100 | 120 | 140 | 160 |
| Cooldown (ticks) | 334 | 334 | 334 | 334 |
| Cast windup (ticks) | 17 | 17 | 17 | 17 |
| Range (simulation units) | 328125 | 328125 | 328125 | 328125 |
| Enemy damage | 90 | 180 | 270 | 360 |
| Healing | 90 HP | 180 HP | 270 HP | 360 HP |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 10.02s | 10.02s | 10.02s | 10.02s |
| Charge recharge | 10.02s | 10.02s | 10.02s | 10.02s |
| Impact delay | 0.51s | 0.51s | 0.51s | 0.51s |
| Cast range | 5.47 tiles | 5.47 tiles | 5.47 tiles | 5.47 tiles |

### W — Runic Shelter

Grants temporary spell immunity and removes ordinary positive and negative buffs. Can target allies, enemies or yourself. Apply Sanctuary Canopy afterward if you need both protections.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 50 | 50 | 50 | 50 |
| Cooldown (ticks) | 467 | 467 | 467 | 467 |
| Cast windup (ticks) | 17 | 17 | 17 | 17 |
| Range (simulation units) | 234375 | 234375 | 234375 | 234375 |
| Duration (ticks) | 200 | 267 | 334 | 400 |
| Duration | 6s | 8.01s | 10.02s | 12s |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 14.01s | 14.01s | 14.01s | 14.01s |
| Charge recharge | 14.01s | 14.01s | 14.01s | 14.01s |
| Impact delay | 0.51s | 0.51s | 0.51s | 0.51s |
| Cast range | 3.91 tiles | 3.91 tiles | 3.91 tiles | 3.91 tiles |

### E — Withering Presence

Slows nearby enemies' movement and attacks, including unseen or spell-immune units. The aura briefly lingers after leaving range.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 147656 | 147656 | 147656 | 147656 |
| Movement and attack slow | 7% | 14% | 21% | 28% |
| Radius | 2.46 tiles | 2.46 tiles | 2.46 tiles | 2.46 tiles |

### R — Sanctuary Canopy

Grants nearby allied units 1000 armor and 25 health per second, up to their maximum health. Physical attacks still deal small amounts of damage; pure and magical damage remain dangerous.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 125 | 175 | 250 |
| Cooldown (ticks) | 5000 | 5000 | 5000 |
| Cast windup (ticks) | 17 | 17 | 17 |
| Range (simulation units) | 281250 | 281250 | 281250 |
| Duration (ticks) | 167 | 200 | 234 |
| Bonus armor | 1000 | 1000 | 1000 |
| Regeneration | 25 HP/s | 25 HP/s | 25 HP/s |
| Duration | 5.01s | 6s | 7.02s |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 150s | 150s | 150s |
| Charge recharge | 150s | 150s | 150s |
| Impact delay | 0.51s | 0.51s | 0.51s |
| Cast range | 4.69 tiles | 4.69 tiles | 4.69 tiles |

## Phantom Assassin → Nightveil

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Agility |
| Strength / growth | 20 / 1.85 |
| Agility / growth | 23 / 3.15 |
| Intelligence / growth | 13 / 1 |
| HP, levels 1 / 25 | 530 / 1366 |
| Mana, levels 1 / 25 | 169 / 481 |
| Average attack, levels 1 / 25 | 47 / 122 |
| Armor, level 1 | 4.22 |
| Attack before primary attribute | 22 + 1d3 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.4 |
| Basic projectile speed (reference units/s) | 0 |
| Movement (rounded reference units/s) | 310 |
| Base range (rounded reference units) | 128 |
| Movement per tick (simulation units) | 4359 |
| Base attack range (simulation units) | 60000 |
| Base attack interval / attack point (ms) | 1700 / 300 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Numbing Shard

Hurls a homing shard from your position when casting finishes. Its damage and slow use the rank learned at launch, with full damage to creeps and half damage to heroes. It slows movement by 50%. It does not perform an attack, trigger critical hits or pierce spell immunity. Projectile travel adds to the impact delay.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 30 | 25 | 20 | 15 |
| Cooldown (ticks) | 267 | 267 | 267 | 267 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 562500 | 562500 | 562500 | 562500 |
| Duration (ticks) | 34 | 67 | 100 | 134 |
| Damage to heroes | 25 | 50 | 75 | 100 |
| Slow duration | 1.02s | 2.01s | 3s | 4.02s |
| Enemy damage | 50 | 100 | 150 | 200 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 8.01s | 8.01s | 8.01s | 8.01s |
| Charge recharge | 8.01s | 8.01s | 8.01s | 8.01s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 9.38 tiles | 9.38 tiles | 9.38 tiles | 9.38 tiles |

### W — Umbral Step

Teleports to an allied or enemy unit. Jumping to an enemy orders an attack and grants 100 attack speed for up to three seconds. Attacking another target, the fourth attack start, or either unit dying removes the boost. Allied jumps grant no boost.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 50 | 50 | 50 | 50 |
| Cooldown (ticks) | 467 | 367 | 267 | 167 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 468750 | 468750 | 468750 | 468750 |
| Duration (ticks) | 100 | 100 | 100 | 100 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 14.01s | 11.01s | 8.01s | 5.01s |
| Charge recharge | 14.01s | 11.01s | 8.01s | 5.01s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 7.81 tiles | 7.81 tiles | 7.81 tiles | 7.81 tiles |

### E — Mist Shroud

Can evade ordinary physical attacks. Hides your enemy minimap marker when no enemy hero is within 1625 reference units, with a 1.6-second transition delay. This does not prevent targeting or spell damage.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 761718 | 761718 | 761718 | 761718 |
| Nominal evasion | 20% | 25% | 30% | 40% |

### R — Fatal Flourish

Basic attacks against enemy units have a progressive 15% nominal chance to multiply total physical attack damage. Does not affect spells, buildings or allied denies.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 |
| Range (simulation units) | 0 | 0 | 0 |
| Nominal critical chance | 15% | 15% | 15% |
| Critical multiplier | 2.5x | 3.5x | 4.5x |

## Abaddon → Duskwarden

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Strength |
| Strength / growth | 23 / 2.7 |
| Agility / growth | 17 / 1.5 |
| Intelligence / growth | 21 / 2 |
| HP, levels 1 / 25 | 587 / 1803 |
| Mana, levels 1 / 25 | 273 / 897 |
| Average attack, levels 1 / 25 | 60 / 124 |
| Armor, level 1 | 2.38 |
| Attack before primary attribute | 30 + 2d6 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.5 |
| Basic projectile speed (reference units/s) | 0 |
| Movement (rounded reference units/s) | 310 |
| Base range (rounded reference units) | 128 |
| Movement per tick (simulation units) | 4359 |
| Base attack range (simulation units) | 60000 |
| Base attack interval / attack point (ms) | 1700 / 560 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Grave Coil

Heals an ally above one health; otherwise damages the selected unit, including an ally at one health or less. Then damages you. All amounts use the rank learned when casting finishes. The health cost ignores armor and resistance, can be shielded, and can kill you. Heals allied heroes.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 75 | 75 | 75 | 75 |
| Cooldown (ticks) | 167 | 167 | 167 | 167 |
| Cast windup (ticks) | 16 | 16 | 16 | 16 |
| Range (simulation units) | 375000 | 375000 | 375000 | 375000 |
| Self damage | 50 | 75 | 100 | 125 |
| Enemy damage | 100 | 150 | 200 | 250 |
| Healing | 100 HP | 150 HP | 200 HP | 250 HP |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 5.01s | 5.01s | 5.01s | 5.01s |
| Charge recharge | 5.01s | 5.01s | 5.01s | 5.01s |
| Impact delay | 0.48s | 0.48s | 0.48s | 0.48s |
| Cast range | 6.25 tiles | 6.25 tiles | 6.25 tiles | 6.25 tiles |

### W — Umbral Shell

Dispels negative effects and absorbs incoming damage for fifteen seconds. Bursts for its full capacity on overflow, expiry or replacement, damaging nearby visible enemies. Capacity captures the learned rank when casting finishes; later training does not change that shell.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 100 | 105 | 110 | 115 |
| Cooldown (ticks) | 400 | 334 | 267 | 200 |
| Cast windup (ticks) | 16 | 16 | 16 | 16 |
| Range (simulation units) | 234375 | 234375 | 234375 | 234375 |
| Duration (ticks) | 500 | 500 | 500 | 500 |
| Damage absorbed | 110 | 140 | 170 | 200 |
| Burst radius | 5.47 tiles | 5.47 tiles | 5.47 tiles | 5.47 tiles |
| Enemy damage | 110 | 140 | 170 | 200 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 12s | 10.02s | 8.01s | 6s |
| Charge recharge | 12s | 10.02s | 8.01s | 6s |
| Impact delay | 0.48s | 0.48s | 0.48s | 0.48s |
| Cast range | 3.91 tiles | 3.91 tiles | 3.91 tiles | 3.91 tiles |

### E — Winterbrand

Your attacks slow the victim's movement and attacks for 2.5 seconds. Attacking a marked enemy grants you or your allies movement and attack speed for 4.5 seconds.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 0 | 0 | 0 | 0 |
| Duration (ticks) | 150 | 150 | 150 | 150 |
| Victim slow | 5% | 10% | 15% | 20% |
| Bonus attack speed | 10% | 20% | 30% | 40% |
| Bonus movement | 15% | 15% | 15% | 15% |

### R — Reclaimed Time

Dispels negative effects and converts subsequent damage into healing. Automatic activation checks current health, including fractions, before the hit; that activation hit still lands.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 0 | 0 | 0 |
| Cooldown (ticks) | 2000 | 1667 | 1334 |
| Cast windup (ticks) | 0 | 0 | 0 |
| Range (simulation units) | 0 | 0 | 0 |
| Duration (ticks) | 100 | 134 | 167 |
| Duration | 3s | 4.02s | 5.01s |
| Automatic threshold | Below 400 HP | Below 400 HP | Below 400 HP |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 60s | 50.01s | 40.02s |
| Charge recharge | 60s | 50.01s | 40.02s |
| Impact delay | Instant | Instant | Instant |

## Sniper → Ironbolt

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Agility |
| Strength / growth | 16 / 1.7 |
| Agility / growth | 21 / 2.9 |
| Intelligence / growth | 15 / 2.6 |
| HP, levels 1 / 25 | 454 / 1214 |
| Mana, levels 1 / 25 | 195 / 1001 |
| Average attack, levels 1 / 25 | 39 / 108 |
| Armor, level 1 | 1.94 |
| Attack before primary attribute | 13 + 2d4 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.6 |
| Basic projectile speed (reference units/s) | 3000 |
| Movement (rounded reference units/s) | 290 |
| Base range (rounded reference units) | 550 |
| Movement per tick (simulation units) | 4078 |
| Base attack range (simulation units) | 257812 |
| Base attack interval / attack point (ms) | 1700 / 170 |
| Day / night sight (reference units) | 1800 / 1000 |

### Q — Splinter Rain

Starting 0.8 seconds after release, damages enemies nine times, once per second. Slows movement for two seconds on each pulse. Buildings take one third damage. Reveals the selected area.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 120 | 120 | 120 | 120 |
| Cooldown (ticks) | 500 | 500 | 500 | 500 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 843750 | 843750 | 843750 | 843750 |
| Duration (ticks) | 314 | 314 | 314 | 314 |
| Movement slow | 15% | 20% | 25% | 30% |
| Pulses | 9 | 9 | 9 | 9 |
| Enemy damage | 12 | 24 | 36 | 48 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 15s | 15s | 15s | 15s |
| Charge recharge | 15s | 15s | 15s | 15s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 14.06 tiles | 14.06 tiles | 14.06 tiles | 14.06 tiles |
| Circle radius | 3.32 tiles | 3.32 tiles | 3.32 tiles | 3.32 tiles |

### W — Vital Bolt

Basic attacks can deal bonus physical damage and briefly stun enemy units. The bonus and stun arrive with the bolt. Uses progressive proc chances.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 0 | 0 | 0 | 0 |
| Nominal chance | 40% | 40% | 40% | 40% |
| Enemy damage | 15 | 40 | 65 | 90 |

### E — Farwatch

Permanently extends basic attack range. Does not amplify spells.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 35156 | 70312 | 105468 | 140625 |
| Extra range | 0.59 tiles | 1.17 tiles | 1.76 tiles | 2.34 tiles |

### R — Final Verdict

A long, interruptible aim releases a homing bolt with magical damage and a brief stun. Reveals the target's surroundings while aiming. Moving before release cancels without spending mana. Stuns enemies: no movement or actions. Projectile travel adds to the impact delay.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 175 | 275 | 375 |
| Cooldown (ticks) | 667 | 500 | 334 |
| Cast windup (ticks) | 67 | 65 | 60 |
| Range (simulation units) | 937500 | 1171875 | 1406250 |
| Enemy damage | 355 | 505 | 655 |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 20.01s | 15s | 10.02s |
| Charge recharge | 20.01s | 15s | 10.02s |
| Impact delay | 2.01s | 1.95s | 1.8s |
| Cast range | 15.62 tiles | 19.53 tiles | 23.44 tiles |
| Stun | 0.03s | 0.03s | 0.03s |

## Lich → Frost Regent

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Intellect |
| Strength / growth | 18 / 1.55 |
| Agility / growth | 15 / 2 |
| Intelligence / growth | 18 / 3.25 |
| HP, levels 1 / 25 | 492 / 1195 |
| Mana, levels 1 / 25 | 234 / 1248 |
| Average attack, levels 1 / 25 | 46 / 124 |
| Armor, level 1 | 1.1 |
| Attack before primary attribute | 23 + 0d10 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.5 |
| Basic projectile speed (reference units/s) | 900 |
| Movement (rounded reference units/s) | 315 |
| Base range (rounded reference units) | 550 |
| Movement per tick (simulation units) | 4430 |
| Base attack range (simulation units) | 257812 |
| Base attack interval / attack point (ms) | 1700 / 460 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Winterburst

Damages the selected enemy and nearby enemies, slowing their movement and attacks for four seconds.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 125 | 150 | 170 | 190 |
| Cooldown (ticks) | 267 | 267 | 267 | 267 |
| Cast windup (ticks) | 14 | 14 | 14 | 14 |
| Range (simulation units) | 281250 | 281250 | 281250 | 281250 |
| Enemy damage | 125 | 200 | 275 | 350 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 8.01s | 8.01s | 8.01s | 8.01s |
| Charge recharge | 8.01s | 8.01s | 8.01s | 8.01s |
| Impact delay | 0.42s | 0.42s | 0.42s | 0.42s |
| Cast range | 4.69 tiles | 4.69 tiles | 4.69 tiles | 4.69 tiles |

### W — Rime Mantle

Adds armor for forty seconds. Melee attackers are chilled when they strike the protected unit.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 50 | 50 | 50 | 50 |
| Cooldown (ticks) | 167 | 167 | 167 | 167 |
| Cast windup (ticks) | 14 | 14 | 14 | 14 |
| Range (simulation units) | 375000 | 375000 | 375000 | 375000 |
| Bonus armor | 3 | 5 | 7 | 9 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 5.01s | 5.01s | 5.01s | 5.01s |
| Charge recharge | 5.01s | 5.01s | 5.01s | 5.01s |
| Impact delay | 0.42s | 0.42s | 0.42s | 0.42s |
| Cast range | 6.25 tiles | 6.25 tiles | 6.25 tiles | 6.25 tiles |

### E — Soul Tithe

Consumes an allied lane creep to recover mana from its actual remaining health, including fractional damage. Uses the rank learned when casting finishes. Grants no kill gold or experience. The caster must have more than one health; otherwise the mana cost is spent without sacrificing the creep.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 25 | 25 | 25 | 25 |
| Cooldown (ticks) | 1167 | 1000 | 834 | 667 |
| Cast windup (ticks) | 14 | 14 | 14 | 14 |
| Range (simulation units) | 187500 | 187500 | 187500 | 187500 |
| Health converted | 15% | 30% | 45% | 60% |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 35.01s | 30s | 25.02s | 20.01s |
| Charge recharge | 35.01s | 30s | 25.02s | 20.01s |
| Impact delay | 0.42s | 0.42s | 0.42s | 0.42s |
| Cast range | 3.12 tiles | 3.12 tiles | 3.12 tiles | 3.12 tiles |

### R — Endless Winter

Launches a slowing orb that damages an enemy, then bounces to another nearby visible enemy. Launch position and damage rank capture the caster’s state when casting finishes; later movement or training cannot change that orb. It briefly pauses between bounces and can revisit earlier targets.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 200 | 325 | 500 |
| Cooldown (ticks) | 4834 | 3834 | 2000 |
| Cast windup (ticks) | 14 | 14 | 14 |
| Range (simulation units) | 351562 | 351562 | 351562 |
| Additional bounces | 10 | 10 | 10 |
| Enemy damage | 280 | 370 | 460 |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 145.02s | 115.02s | 60s |
| Charge recharge | 145.02s | 115.02s | 60s |
| Impact delay | 0.42s | 0.42s | 0.42s |
| Cast range | 5.86 tiles | 5.86 tiles | 5.86 tiles |

## Dazzle → Veilbinder

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Intellect |
| Strength / growth | 16 / 1.85 |
| Agility / growth | 21 / 1.7 |
| Intelligence / growth | 27 / 3.4 |
| HP, levels 1 / 25 | 454 / 1290 |
| Mana, levels 1 / 25 | 351 / 1404 |
| Average attack, levels 1 / 25 | 50 / 131 |
| Armor, level 1 | 1.94 |
| Attack before primary attribute | 12 + 2d10 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.6 |
| Basic projectile speed (reference units/s) | 1200 |
| Movement (rounded reference units/s) | 305 |
| Base range (rounded reference units) | 500 |
| Movement per tick (simulation units) | 4289 |
| Base attack range (simulation units) | 234375 |
| Base attack interval / attack point (ms) | 1700 / 300 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Venom Thread

Starts with a 33% movement slow. Higher ranks add a 66% slow after one second; ranks three and four stun after two. Eight physical poison pulses follow. The visible bolt briefly interrupts on arrival, even if the poison has already ended. Projectile travel adds to the impact delay.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 100 | 115 | 130 | 145 |
| Cooldown (ticks) | 500 | 434 | 367 | 234 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 281250 | 281250 | 281250 | 281250 |
| Duration (ticks) | 267 | 300 | 334 | 334 |
| Physical damage per pulse | 8 | 16 | 24 | 32 |
| Poison pulses | 8 | 8 | 8 | 8 |
| Enemy damage | 8 | 16 | 24 | 32 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 15s | 13.02s | 11.01s | 7.02s |
| Charge recharge | 15s | 13.02s | 11.01s | 7.02s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 4.69 tiles | 4.69 tiles | 4.69 tiles | 4.69 tiles |

### W — Last Ember

For five seconds, incoming damage cannot lower the selected hero below one health. Can target yourself and spell-immune allied heroes. It does not heal.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 140 | 130 | 120 | 110 |
| Cooldown (ticks) | 2000 | 1500 | 1000 | 500 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 257812 | 328125 | 398437 | 468750 |
| Duration (ticks) | 167 | 167 | 167 | 167 |
| Duration | 5.01s | 5.01s | 5.01s | 5.01s |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 60s | 45s | 30s | 15s |
| Charge recharge | 60s | 45s | 30s | 15s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 4.3 tiles | 5.47 tiles | 6.64 tiles | 7.81 tiles |

### E — Mending Cascade

Always heals you, then the selected ally and a chain of visible nearby allies. Every healed unit damages enemies within 210 reference units, using physical damage. Clustered allies can damage the same enemy repeatedly. Healing, damage and patient count use the rank learned when casting finishes. Later patients prioritize injured heroes and compare current health, including fractions. Heals allied heroes.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 80 | 90 | 100 | 110 |
| Cooldown (ticks) | 400 | 334 | 267 | 200 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 421875 | 421875 | 421875 | 421875 |
| Other allies | 3 | 4 | 5 | 6 |
| Bounce distance | 3.91 tiles | 3.91 tiles | 3.91 tiles | 3.91 tiles |
| Damage radius | 1.64 tiles | 1.64 tiles | 1.64 tiles | 1.64 tiles |
| Enemy damage | 80 | 100 | 120 | 140 |
| Healing | 80 HP | 100 HP | 120 HP | 140 HP |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 12s | 10.02s | 8.01s | 6s |
| Charge recharge | 12s | 10.02s | 8.01s | 6s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 7.03 tiles | 7.03 tiles | 7.03 tiles | 7.03 tiles |

### R — Twilight Loom

Marks heroes in a 600-reference-unit radius at release. Allies gain armor and enemies lose armor, starting at one and changing by one each second. Duration uses the rank learned when casting finishes; later training does not extend it. Leaving the area does not remove it; later entrants are not marked. Reveals the area for five seconds.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 100 | 100 | 100 |
| Cooldown (ticks) | 1334 | 1334 | 1334 |
| Cast windup (ticks) | 10 | 10 | 10 |
| Range (simulation units) | 937500 | 937500 | 937500 |
| Duration (ticks) | 400 | 600 | 800 |
| Duration | 12s | 18s | 24s |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 40.02s | 40.02s | 40.02s |
| Charge recharge | 40.02s | 40.02s | 40.02s |
| Impact delay | 0.3s | 0.3s | 0.3s |
| Cast range | 15.62 tiles | 15.62 tiles | 15.62 tiles |
| Circle radius | 4.69 tiles | 4.69 tiles | 4.69 tiles |

## Ursa → Embermaw

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Agility |
| Strength / growth | 23 / 2.9 |
| Agility / growth | 18 / 2.1 |
| Intelligence / growth | 16 / 1.5 |
| HP, levels 1 / 25 | 587 / 1898 |
| Mana, levels 1 / 25 | 208 / 676 |
| Average attack, levels 1 / 25 | 47 / 97 |
| Armor, level 1 | 5.52 |
| Attack before primary attribute | 26 + 1d5 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.5 |
| Basic projectile speed (reference units/s) | 0 |
| Movement (rounded reference units/s) | 310 |
| Base range (rounded reference units) | 128 |
| Movement per tick (simulation units) | 4359 |
| Base attack range (simulation units) | 60000 |
| Base attack interval / attack point (ms) | 1700 / 300 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Faultbreaker

Damages enemy units around you and slows movement for four seconds. Does not slow attacks, stun or damage buildings. Spell immunity blocks damage and slow.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 75 | 75 | 75 | 75 |
| Cooldown (ticks) | 200 | 200 | 200 | 200 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 180468 | 180468 | 180468 | 180468 |
| Duration (ticks) | 134 | 134 | 134 | 134 |
| Movement slow | 25% | 35% | 45% | 55% |
| Radius | 3.01 tiles | 3.01 tiles | 3.01 tiles | 3.01 tiles |
| Enemy damage | 90 | 140 | 190 | 240 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 6s | 6s | 6s | 6s |
| Charge recharge | 6s | 6s | 6s | 6s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 3.01 tiles | 3.01 tiles | 3.01 tiles | 3.01 tiles |

### W — Ravager's Tempo

Grants 400 attack speed for up to fifteen seconds. Counts attack starts, including cancelled or missed attacks. The attack-start budget captures the rank learned when casting finishes; later training does not add charges. Recasting refreshes the effect. Total speed is capped at five times base speed.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 45 | 55 | 65 | 75 |
| Cooldown (ticks) | 334 | 334 | 334 | 334 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 0 | 0 | 0 | 0 |
| Duration (ticks) | 500 | 500 | 500 | 500 |
| Attack-start limit | 3 | 4 | 5 | 6 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 10.02s | 10.02s | 10.02s | 10.02s |
| Charge recharge | 10.02s | 10.02s | 10.02s | 10.02s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |

### E — Rending Scars

Every landed attack against an enemy unit deepens its scars, adding another stack of physical damage. Each victim has a separate counter; another hit refreshes the fifteen-second expiry. Does not affect buildings, allied denies or spells.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 0 | 0 | 0 | 0 |
| Duration (ticks) | 500 | 500 | 500 | 500 |
| Damage per stack | 15 | 20 | 25 | 30 |
| Enemy damage | 15 | 20 | 25 | 30 |

### R — Vital Furnace

For fifteen seconds, adds flat attack damage based on current health, polled every quarter second. While active, hero spell releases also update the bonus. Losing health lowers the bonus; healing raises it. This grants no damage reduction.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 0 | 0 | 0 |
| Cooldown (ticks) | 834 | 834 | 834 |
| Cast windup (ticks) | 0 | 0 | 0 |
| Range (simulation units) | 0 | 0 | 0 |
| Duration (ticks) | 500 | 500 | 500 |
| Current-health fraction | 5% | 6% | 7% |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 25.02s | 25.02s | 25.02s |
| Charge recharge | 25.02s | 25.02s | 25.02s |
| Impact delay | Instant | Instant | Instant |

## Axe → Iron Guardian

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Strength |
| Strength / growth | 25 / 2.5 |
| Agility / growth | 20 / 2.2 |
| Intelligence / growth | 18 / 1.6 |
| HP, levels 1 / 25 | 625 / 1765 |
| Mana, levels 1 / 25 | 234 / 728 |
| Average attack, levels 1 / 25 | 51 / 111 |
| Armor, level 1 | 1.8 |
| Attack before primary attribute | 23 + 1d5 |
| Base HP regeneration / second | 2 |
| Turn rate | 0.6 |
| Basic projectile speed (reference units/s) | 0 |
| Movement (rounded reference units/s) | 290 |
| Base range (rounded reference units) | 128 |
| Movement per tick (simulation units) | 4078 |
| Base attack range (simulation units) | 60000 |
| Base attack interval / attack point (ms) | 1700 / 500 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Iron Challenge

Forces enemy units within 300 reference units to attack you and grants 40 armor. Affects spell-immune enemies. Leaving the radius does not end the forced attack. Duration uses the rank learned when casting finishes.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 80 | 90 | 100 | 110 |
| Cooldown (ticks) | 334 | 334 | 334 | 334 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 140625 | 140625 | 140625 | 140625 |
| Duration (ticks) | 50 | 67 | 84 | 100 |
| Duration | 1.5s | 2.01s | 2.52s | 3s |
| Bonus armor | 40 | 40 | 40 | 40 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 10.02s | 10.02s | 10.02s | 10.02s |
| Charge recharge | 10.02s | 10.02s | 10.02s | 10.02s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 2.34 tiles | 2.34 tiles | 2.34 tiles | 2.34 tiles |

### W — Searing Grudge

Deals magical damage once per second and slows movement by 8%. The curse ends when its victim kills any unit, including a deny. You gain 8% movement speed per affected enemy, up to six enemies. The final pulse still deals damage when the slow ends. Damage and duration capture the rank learned at release; later upgrades do not change that curse.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 75 | 85 | 95 | 105 |
| Cooldown (ticks) | 667 | 500 | 334 | 167 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 421875 | 421875 | 421875 | 421875 |
| Duration (ticks) | 334 | 434 | 534 | 634 |
| Damage per second | 15 | 21 | 27 | 33 |
| Duration | 10.02s | 13.02s | 16.02s | 19.02s |
| Enemy damage | 15 | 21 | 27 | 33 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 20.01s | 15s | 10.02s | 5.01s |
| Charge recharge | 20.01s | 15s | 10.02s | 5.01s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 7.03 tiles | 7.03 tiles | 7.03 tiles | 7.03 tiles |

### E — Reprisal Whirl

When an enemy unit starts an attack against you, a uniform 17% roll can damage enemies within 300 reference units. Triggers on attack starts rather than damage, including attacks that later miss. Towers do not trigger it.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 19 | 17 | 15 | 14 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 140625 | 140625 | 140625 | 140625 |
| Internal cooldown | 0.57s | 0.51s | 0.45s | 0.42s |
| Enemy damage | 100 | 135 | 170 | 205 |

### R — Severing Verdict

Executes a unit at or below the health threshold, bypassing spell immunity and ordinary death prevention. Otherwise deals delayed magical damage. A threshold execution grants nearby allied heroes 25% movement speed for six seconds. Uses the rank learned when casting finishes. Does not reset its cooldown.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 120 | 160 | 200 |
| Cooldown (ticks) | 2500 | 2167 | 1834 |
| Cast windup (ticks) | 10 | 10 | 10 |
| Range (simulation units) | 70312 | 70312 | 70312 |
| Duration (ticks) | 200 | 200 | 200 |
| Execution threshold | 300 HP | 450 HP | 625 HP |
| Enemy damage | 150 | 250 | 300 |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 75s | 65.01s | 55.02s |
| Charge recharge | 75s | 65.01s | 55.02s |
| Impact delay | 0.57s | 0.57s | 0.57s |
| Cast range | 1.17 tiles | 1.17 tiles | 1.17 tiles |

## Viper → Venom Archer

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Agility |
| Strength / growth | 20 / 1.9 |
| Agility / growth | 21 / 2.5 |
| Intelligence / growth | 15 / 1.8 |
| HP, levels 1 / 25 | 530 / 1385 |
| Mana, levels 1 / 25 | 195 / 754 |
| Average attack, levels 1 / 25 | 45 / 105 |
| Armor, level 1 | 1.94 |
| Attack before primary attribute | 22 + 1d3 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.4 |
| Basic projectile speed (reference units/s) | 1200 |
| Movement (rounded reference units/s) | 285 |
| Base range (rounded reference units) | 575 |
| Movement per tick (simulation units) | 4008 |
| Base attack range (simulation units) | 269531 |
| Base attack interval / attack point (ms) | 1700 / 330 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Caustic Bolts

Adds one physical damage to an ordinary attack and poisons its target for two seconds, slowing movement and attacks. Mana is paid when fired. Right-click toggles autocast; a manual shot can reach 600 reference units. Poison does not stack with itself and can finish its victim. Repeated hits refresh it without delaying the next pulse. Uses ordinary attack windup and cadence.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 20 | 20 | 20 | 20 |
| Cooldown (ticks) | 134 | 100 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 281250 | 281250 | 281250 | 281250 |
| Duration (ticks) | 67 | 67 | 67 | 67 |
| Poison damage per second | 10 | 16 | 22 | 28 |
| Movement and attack slow | 10% | 20% | 30% | 40% |
| Orb cooldown | 4.02s | 3s | 0s | 0s |
| Enemy damage | 10 | 16 | 22 | 28 |
| Attack range | 4.69 tiles | 4.69 tiles | 4.69 tiles | 4.69 tiles |

### W — Withering Venom

Adds physical attack damage based on the target's health at attack start. Damage doubles at 80%, 60%, 40% and 20% remaining health. Non-heroes, including buildings, receive half the bonus. Each bonus is floored to whole damage and held briefly. Manually ordered Caustic Bolts recalculate it during the ordinary attack lock. An earlier bonus expiry can clear a newer bonus.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 0 | 0 | 0 | 0 |
| Duration (ticks) | 12 | 12 | 12 | 12 |
| Maximum hero bonus | 40 | 80 | 120 | 160 |
| Enemy damage | 2 | 5 | 7 | 10 |

### E — Barbed Scales

Enemy units that damage you become poisoned and slowed in movement and attack speed. Released damage can poison an already-dead attacker; an early revival receives the remaining pulses. Towers do not trigger it; spell-immune attackers are excluded. Also grants extra magic resistance, multiplying with ordinary hero resistance.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 0 | 0 | 0 | 0 |
| Duration (ticks) | 134 | 134 | 134 | 134 |
| Extra magic resistance | 10% | 15% | 20% | 25% |
| Retaliation damage per second | 10 | 15 | 20 | 25 |
| Enemy damage | 10 | 15 | 20 | 25 |

### R — Virulent Sting

A homing sting applies a five-pulse magical poison. Its movement and attack slow fades each second. Slow affects spell-immune units while the damage is blocked. Afflicted allied heroes below 25% health can be denied. Projectile travel adds to the impact delay.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 125 | 175 | 250 |
| Cooldown (ticks) | 2667 | 1667 | 1000 |
| Cast windup (ticks) | 10 | 10 | 10 |
| Range (simulation units) | 234375 | 234375 | 234375 |
| Duration (ticks) | 170 | 170 | 170 |
| Damage per second | 60 | 100 | 145 |
| Initial movement and attack slow | 40% | 60% | 80% |
| Enemy damage | 60 | 100 | 145 |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 80.01s | 50.01s | 30s |
| Charge recharge | 80.01s | 50.01s | 30s |
| Impact delay | 0.3s | 0.3s | 0.3s |
| Cast range | 3.91 tiles | 3.91 tiles | 3.91 tiles |

## Zeus → Stormcaller

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Intellect |
| Strength / growth | 19 / 2.3 |
| Agility / growth | 11 / 1.2 |
| Intelligence / growth | 20 / 2.7 |
| HP, levels 1 / 25 | 511 / 1556 |
| Mana, levels 1 / 25 | 260 / 1092 |
| Average attack, levels 1 / 25 | 45 / 109 |
| Armor, level 1 | 1.54 |
| Attack before primary attribute | 20 + 1d9 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.6 |
| Basic projectile speed (reference units/s) | 1100 |
| Movement (rounded reference units/s) | 295 |
| Base range (rounded reference units) | 350 |
| Movement per tick (simulation units) | 4148 |
| Base attack range (simulation units) | 164062 |
| Base attack interval / attack point (ms) | 1700 / 633 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Circuit Surge

Strikes the selected enemy, then jumps to nearby visible enemies within 500 reference units. Each enemy is hit once for full magical damage. Each jump takes a quarter second. Damage and target limit capture the learned rank when casting finishes.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 65 | 70 | 75 | 80 |
| Cooldown (ticks) | 59 | 59 | 59 | 59 |
| Cast windup (ticks) | 14 | 14 | 14 | 14 |
| Range (simulation units) | 328125 | 328125 | 328125 | 328125 |
| Maximum targets | 5 | 7 | 9 | 15 |
| Enemy damage | 85 | 100 | 115 | 145 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 1.77s | 1.77s | 1.77s | 1.77s |
| Charge recharge | 1.77s | 1.77s | 1.77s | 1.77s |
| Impact delay | 0.69s | 0.69s | 0.69s | 0.69s |
| Cast range | 5.47 tiles | 5.47 tiles | 5.47 tiles | 5.47 tiles |

### W — Skyfire Bolt

Calls down delayed magical lightning with a tiny stun carried by a fast homing strike. The strike follows moving targets; the damage lands on its separate quarter-second clock. Reveals a fixed 1000-reference-unit area around the target for three seconds. Damage captures the learned rank when casting finishes. Cannot target the ground.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 75 | 95 | 115 | 135 |
| Cooldown (ticks) | 200 | 200 | 200 | 200 |
| Cast windup (ticks) | 14 | 14 | 14 | 14 |
| Range (simulation units) | 328125 | 328125 | 328125 | 328125 |
| Enemy damage | 100 | 175 | 275 | 350 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 6s | 6s | 6s | 6s |
| Charge recharge | 6s | 6s | 6s | 6s |
| Impact delay | 0.69s | 0.69s | 0.69s | 0.69s |
| Cast range | 5.47 tiles | 5.47 tiles | 5.47 tiles | 5.47 tiles |

### E — Stormfield

Each successful spell release shocks living enemy units within 1025 reference units, including those in fog. Deals a percentage of current life as magical damage. Buildings are excluded.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 480468 | 480468 | 480468 | 480468 |
| Current health damage | 5% | 7% | 9% | 11% |

### R — Tempest Reckoning

Strikes all living enemy heroes across the arena, revealing a fixed area around each for three seconds. Damage captures the learned rank when casting finishes. Does not damage creeps or buildings. Magical damage is blocked by spell immunity.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 225 | 325 | 450 |
| Cooldown (ticks) | 3000 | 3000 | 3000 |
| Cast windup (ticks) | 14 | 14 | 14 |
| Range (simulation units) | 0 | 0 | 0 |
| Enemy damage | 225 | 350 | 475 |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 90s | 90s | 90s |
| Charge recharge | 90s | 90s | 90s |
| Impact delay | 0.69s | 0.69s | 0.69s |

## Crystal Maiden → Frost Warden

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Intellect |
| Strength / growth | 16 / 1.7 |
| Agility / growth | 16 / 1.6 |
| Intelligence / growth | 21 / 2.9 |
| HP, levels 1 / 25 | 454 / 1214 |
| Mana, levels 1 / 25 | 273 / 1170 |
| Average attack, levels 1 / 25 | 41 / 110 |
| Armor, level 1 | 1.24 |
| Attack before primary attribute | 15 + 2d4 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.5 |
| Basic projectile speed (reference units/s) | 900 |
| Movement (rounded reference units/s) | 280 |
| Base range (rounded reference units) | 600 |
| Movement per tick (simulation units) | 3938 |
| Base attack range (simulation units) | 281250 |
| Base attack interval / attack point (ms) | 1700 / 550 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Glacial Bloom

Blasts enemies within 400 reference units for magical damage, slowing movement by 30% and attacks by 20%. Damage and slow duration use the rank learned when casting finishes. May be cast into fog.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 100 | 120 | 140 | 160 |
| Cooldown (ticks) | 500 | 500 | 500 | 500 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 328125 | 328125 | 328125 | 328125 |
| Duration (ticks) | 117 | 134 | 150 | 167 |
| Slow duration | 3.51s | 4.02s | 4.5s | 5.01s |
| Enemy damage | 100 | 150 | 200 | 250 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 15s | 15s | 15s | 15s |
| Charge recharge | 15s | 15s | 15s | 15s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 5.47 tiles | 5.47 tiles | 5.47 tiles | 5.47 tiles |
| Circle radius | 3.12 tiles | 3.12 tiles | 3.12 tiles | 3.12 tiles |

### W — Rime Prison

Prevents movement and ordinary attacks while dealing 70 magical damage per second. The victim can still cast spells. Regular creeps are bound for ten seconds.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 115 | 125 | 140 | 150 |
| Cooldown (ticks) | 334 | 334 | 334 | 334 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 234375 | 234375 | 234375 | 234375 |
| Duration (ticks) | 50 | 67 | 84 | 100 |
| Hero duration | 1.5s | 2.01s | 2.52s | 3s |
| Enemy damage | 70 | 70 | 70 | 70 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 10.02s | 10.02s | 10.02s | 10.02s |
| Charge recharge | 10.02s | 10.02s | 10.02s | 10.02s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 3.91 tiles | 3.91 tiles | 3.91 tiles | 3.91 tiles |

### E — Winterwell

Allied heroes gain flat mana regeneration across the arena. You gain a second equal amount in quarter-second pulses. Multiple auras use the strongest rank.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 0 | 0 | 0 | 0 |
| Cooldown (ticks) | 0 | 0 | 0 | 0 |
| Cast windup (ticks) | 0 | 0 | 0 | 0 |
| Range (simulation units) | 46874531 | 46874531 | 46874531 | 46874531 |
| Duration (ticks) | 67 | 67 | 67 | 67 |
| Allied mana per second | 1 | 1.5 | 2 | 2.5 |

### R — Shatterstorm

Channels repeated random icy explosions around you. Each explosion damages enemies within 255 reference units using the rank learned when channeling starts; later upgrades do not change it. Enemies within 710 are slowed by 30% movement and 20% attack speed. Moving, stopping, recasting, stun, silence or death ends the channel. Ending it refreshes the nearby slow once without another explosion.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 200 | 400 | 600 |
| Cooldown (ticks) | 5000 | 4000 | 3000 |
| Cast windup (ticks) | 10 | 10 | 10 |
| Range (simulation units) | 332812 | 332812 | 332812 |
| Duration (ticks) | 234 | 234 | 234 |
| Damage per explosion | 105 | 170 | 250 |
| Enemy damage | 105 | 170 | 250 |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 150s | 120s | 90s |
| Charge recharge | 150s | 120s | 90s |
| Impact delay | 0.3s | 0.3s | 0.3s |
| Cast range | 5.55 tiles | 5.55 tiles | 5.55 tiles |

## Lion → Hexcaster

| Hero stat | Implemented value |
| --- | --- |
| Primary attribute | Intellect |
| Strength / growth | 16 / 1.7 |
| Agility / growth | 15 / 1.5 |
| Intelligence / growth | 22 / 3 |
| HP, levels 1 / 25 | 454 / 1214 |
| Mana, levels 1 / 25 | 286 / 1222 |
| Average attack, levels 1 / 25 | 45 / 117 |
| Armor, level 1 | 1.1 |
| Attack before primary attribute | 19 + 1d7 |
| Base HP regeneration / second | 0.25 |
| Turn rate | 0.5 |
| Basic projectile speed (reference units/s) | 900 |
| Movement (rounded reference units/s) | 290 |
| Base range (rounded reference units) | 600 |
| Movement per tick (simulation units) | 4078 |
| Base attack range (simulation units) | 281250 |
| Base attack interval / attack point (ms) | 1700 / 430 |
| Day / night sight (reference units) | 1800 / 800 |

### Q — Riftspikes

Sends spikes 700 reference units in a fixed direction, sampling 150-radius circles every 100 units. Each enemy is lifted for 0.52s, takes magical damage on landing, then is stunned. Unit orders follow the direction target until release; ground orders keep their chosen point. The released wave keeps its direction. Damage and landing stun use the rank learned at release; later upgrades do not change them. A victim revived before landing still takes the pending hit. May be cast into fog.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 100 | 120 | 145 | 170 |
| Cooldown (ticks) | 400 | 400 | 400 | 400 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 234375 | 234375 | 234375 | 234375 |
| Duration (ticks) | 18 | 18 | 18 | 18 |
| Landing stun | 0.51s | 1.02s | 1.5s | 2.01s |
| Enemy damage | 60 | 130 | 200 | 260 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 12s | 12s | 12s | 12s |
| Charge recharge | 12s | 12s | 12s | 12s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 3.91 tiles | 3.91 tiles | 3.91 tiles | 3.91 tiles |
| Circle radius | 1.17 tiles | 1.17 tiles | 1.17 tiles | 1.17 tiles |

### W — Critter Curse

Disables attacks, spells, items and evasion while replacing base movement speed with 100 reference units per second. Armor, magic resistance and supported auras remain. Can be dispelled.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 125 | 150 | 175 | 200 |
| Cooldown (ticks) | 500 | 500 | 500 | 500 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 234375 | 234375 | 234375 | 234375 |
| Duration (ticks) | 59 | 84 | 109 | 134 |
| Duration | 1.77s | 2.52s | 3.27s | 4.02s |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 15s | 15s | 15s | 15s |
| Charge recharge | 15s | 15s | 15s | 15s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 3.91 tiles | 3.91 tiles | 3.91 tiles | 3.91 tiles |

### E — Aether Leech

Drains mana in quarter-second pulses. The tether ends beyond 1200 reference units or when interrupted. Can hold excess siphoned mana temporarily; excess decays after channeling.

| Setting | Rank 1 | Rank 2 | Rank 3 | Rank 4 |
| --- | --- | --- | --- | --- |
| Required hero level | 1 | 3 | 5 | 7 |
| Mana cost | 10 | 10 | 10 | 10 |
| Cooldown (ticks) | 667 | 500 | 334 | 167 |
| Cast windup (ticks) | 10 | 10 | 10 | 10 |
| Range (simulation units) | 398437 | 398437 | 398437 | 398437 |
| Duration (ticks) | 134 | 134 | 134 | 134 |
| Mana drained per second | 20 | 40 | 60 | 120 |
| Max charges | 1 | 1 | 1 | 1 |
| Cast cooldown | 20.01s | 15s | 10.02s | 5.01s |
| Charge recharge | 20.01s | 15s | 10.02s | 5.01s |
| Impact delay | 0.3s | 0.3s | 0.3s | 0.3s |
| Cast range | 6.64 tiles | 6.64 tiles | 6.64 tiles | 6.64 tiles |

### R — Soul Rupture

Deals a large magical burst after a quarter-second effect delay. Spell immunity blocks it. This kit does not gain permanent damage from kills.

| Setting | Rank 1 | Rank 2 | Rank 3 |
| --- | --- | --- | --- |
| Required hero level | 6 | 11 | 16 |
| Mana cost | 200 | 420 | 650 |
| Cooldown (ticks) | 5334 | 3334 | 1334 |
| Cast windup (ticks) | 10 | 10 | 10 |
| Range (simulation units) | 421875 | 421875 | 421875 |
| Enemy damage | 600 | 725 | 850 |
| Max charges | 1 | 1 | 1 |
| Cast cooldown | 160.02s | 100.02s | 40.02s |
| Charge recharge | 160.02s | 100.02s | 40.02s |
| Impact delay | 0.57s | 0.57s | 0.57s |
| Cast range | 7.03 tiles | 7.03 tiles | 7.03 tiles |
