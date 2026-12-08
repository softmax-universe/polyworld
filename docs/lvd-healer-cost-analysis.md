# LvD: archers plus Necrolyte versus extra archers

Historical study using the old 3-mana-per-HP healing. The
[five-archers-plus-healer buff](lvd-healer-five-to-seven-buff.md) changes the
current healing price and cooldown; the results below remain the old baseline.

7,936 simulated battles: 3,968 with current +2 arrow upgrades and 3,968 with the
isolated +1-per-tier variant. Baseline engine revision is `c418bbd`; the +1
checkout differs only in the archer research damage formula. Game balance is
unchanged. There are 32 seed/side assignments per direct-duel cell and 16 per
common-opponent cell.

## Answer

**One fresh Necrolyte is generally a worse combat purchase than more archers.
Fully charged Necrolytes can pay off, particularly as an attacking group with
auto-heal, but this is conditional synergy rather than an automatic army-wide
multiplier.** Healing restores finite health and keeps units firing; it does not
multiply damage or scale its output with the number of archers.

With the proposed **+1 arrow upgrades at tech 2**, these are mixed-army wins
against the named archer-only opponent. Necrolytes attack-move with Auto Heal
on; research and the Sanctum are already available:

| Mixed army | Archer-only opponent | Fresh 85 mana | Full 255 mana |
|---|---|---:|---:|
| 16 archers + 1 Necrolyte | 17 archers | 13/32 (41%) | 30/32 (94%) |
| 16 archers + 1 Necrolyte | 18 archers | 0/32 (0%) | 7/32 (22%) |
| 16 archers + 5 Necrolytes | 23 archers, exact equal unit cost | 0/32 (0%) | 25/32 (78%) |
| 16 archers + 1 Necrolyte, including first unlock | 26 archers, exact equal total cost | 0/32 (0%) | 0/32 (0%) |

The single-healer result lies between one and two extra archers when charged;
there is no literal 1.4-archer purchase. The exact-cost bulk comparison is the
stronger evidence: five freshly trained Necrolytes lose every direct duel to
seven extra archers at both army sizes, every tier and under both arrow rules.
Five full-mana, attacking Necrolytes with sixteen archers win 30/32, 29/32 and
25/32 at tech 0/1/2 under +1 arrows. Under current +2 arrows they win 30/32,
25/32 and 19/32. This benefit depends on an existing unlock and stored mana.

The same five full healers, held behind the army with Hold Fire, win only 1/32,
0/32 and 0/32 at the larger army size with +1 arrows. They restore more health
but give up their own damage. Auto Heal has a separate cooldown and can operate
without replacing attacks or orders, so a "healing-only" caster is not
necessarily the strongest use of this unit.

## Cost accounting

One archer costs **450 gold + 50 wood = 500** at the study's 1:1 resource value.
One Necrolyte costs **700 gold = 1.4 archer prices**:

- 16 archers + 1 Necrolyte cost 8,700; 17 archers cost 8,500 and 18 cost 9,000.
  The first opponent underspends by 200 and the second overspends by 300.
- Five Necrolytes cost 3,500, exactly seven archers. Therefore 16+5 versus 23
  compares 11,500 resource purchase budgets exactly.
- Flesh Bind costs **3,000 gold** and the Sanctum costs **800 gold + 500 wood**.
  Assuming the Barracks already exists for archer production, the first healer,
  building and healing unlock cost 5,000 combined resources: **ten archers**.
  Thus 16+1 including first unlock versus 26 archers is exactly 13,000 each.
- Both sides have equal equipment tiers; equipment research, the shared archer
  production buildings, farms, training time, and worker opportunity cost are
  outside these budgets. Spell unlock costs are sunk except in the +10 case.

## What limits the healing

Flesh Bind heals up to **25 HP per second**, but costs **3 mana per HP**.
Necrolytes start with 85 mana and cap at 255. That buys about 28 or 85 total HP
before regeneration. Regeneration is one mana per 20 ticks at 24 ticks/second:
**1.2 mana/s, or 0.4 HP/s** of sustainable healing if no mana is spent attacking.
Basic attacks also cost five mana. Healing range is eight tiles and automatic
healing does not follow wounded units by itself.

At +1 tech 2 in the larger direct duel, an attacking fresh healer restores
about 34 HP, while a full healer restores about 88 HP. Five full attacking
healers restore about 441 HP in the equal-cost bulk matchup, versus about 172
HP for five fresh healers. A held support healer can restore about 97 HP, but
its lost offensive contribution makes the result worse. These HP totals include
self-healing and are observed restorations, not hypothetical capacity.

Reaching 255 from the fresh 85 mana requires about **142 idle seconds** without
spending mana. The full-mana scenarios represent an older caster or an army
that has prepared between fights, not a freshly trained reinforcement. Instant
kills cannot be healed after death. Multiple healers draw from separate mana
pools and choose patients sequentially; they do not multiply each other's
healing or exceed a patient's maximum health.

The attacking heal-off control confirms healing is responsible for the charged
bulk advantage: sixteen archers plus five full Necrolytes fall from **25/32 wins
to 0/32** against twenty-three archers when Auto Heal is disabled under +1 tech-2
arrows. Under current +2 tech-2 arrows they fall from **19/32 to 0/32**. Their
composition, starting mana, attack policy and opponent remain the same. Fresh
casters win zero in both versions of that bulk control. Thus the charged result
is more than merely adding a stronger basic-attack unit.

## Other opponents and limitations

The common-opponent control uses tech 2, sixteen base archers, the same 21
soldiers / 10 riders / 7 catapults for each purchase alternative, and eight seeds
with both side assignments. Archer kiting, catapult dodging and minimum-range
penetration remain active. In these trials the healer does not establish a
consistent advantage over extra archers. Against the exposed catapults every
variant wins and the healer restores zero HP, so healing is unused. Many soldier
matches end in pursuit timeouts; those are not wins.

These are fixed open-field, fresh-army engagements and do not measure the value
of recovering surviving units across several encounters. Different focus fire,
terrain, army composition or an existing nearly full healer can change the
purchase decision. In particular the bulk full-mana result does not prove that
five healers are the optimal ratio for every army.

## Method and checks

- Direct cases: n=8 and n=16 archers, tiers 0/1/2, 85/255 starting mana, both
  owners and sixteen seeds. The opponent buys n+1, n+2 or n+10 archers, or
  n+7 against n+5 healers. Battles stop on elimination or at 180 seconds.
- Both sides' archers use the earlier kiting and siege-penetration controller.
  Healers start three tiles behind their archer line. "attack" uses ordinary
  attack-move with healing on; "support" holds fire and follows three tiles
  behind the friendly archer centroid every 12 ticks. Their slower travel and
  real healing range still apply. Auto Raise and other spells are disabled.
- The full mana pool is set only for the explicit charged scenario. All mana
  consumption, regeneration, healing, attacks, misses and projectiles use the
  authoritative engine. Healing totals come from observed mana consumption,
  subtracting the cost of actual caster projectile launches.
- Matched "off" controls keep the support caster but disable healing. A focused
  attacking heal-off control covers n=16, tech 2 and the +2/+7 comparisons.
- `nim check` passed for both tools. The game's Flesh Bind regression passed for
  automatic/manual healing, mana, teams, orders and snapshots. All simulations
  assert that measured healing mana is nonnegative and divisible by three.
  Reports reject duplicate trials, mixed upgrade rules and incorrect group
  sample counts, and assert zero healing when Auto Heal is disabled.

Reproduce the current-balance run:

```sh
nim c -d:headless --nimcache:tmp/healer-current-cache --out:tmp/healer tools/lvd/healer_cost_analysis.nim
tmp/healer tmp/lvd-analysis/healer-current.csv 16
tmp/healer tmp/lvd-analysis/healer-current-off.csv 16 --heal-off-only
tmp/healer tmp/lvd-analysis/healer-current-attack-off.csv 16 --attack-heal-off-only
nim r tools/lvd/healer_cost_report.nim tmp/lvd-analysis/healer-current.csv tmp/lvd-analysis/healer-current-off.csv tmp/lvd-analysis/healer-current-attack-off.csv
```

Repeat in the isolated +1 arrow checkout, copying the current benchmark and
using its own `--nimcache` and output paths. All source and raw CSVs are retained
in the ignored local experiment workspace; no game balance change is released.

## Proposed +1 arrow rules: complete results

3968 battles; archer upgrade bonus 10 tenths per tier.

Cells show **wins/losses/timeouts** for side A. Draws are separate if present. Mean healed HP includes healing to the caster.

### Direct duels: support, 85 starting mana

| Base archers n | Healers | Extra archers bought instead | Tech 0 W/L/T | Tech 1 W/L/T | Tech 2 W/L/T | Mean healed HP at tech 2 |
|---:|---:|---:|---:|---:|---:|---:|
| 8 | 1 | 1 | 4/28/0 | 2/30/0 | 6/26/0 | 41.6 |
| 8 | 1 | 2 | 0/32/0 | 0/32/0 | 0/32/0 | 38.5 |
| 8 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 189.9 |
| 8 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 35.0 |
| 16 | 1 | 1 | 6/26/0 | 6/26/0 | 9/23/0 | 43.8 |
| 16 | 1 | 2 | 0/32/0 | 0/32/0 | 0/32/0 | 41.5 |
| 16 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 199.9 |
| 16 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 37.1 |

### Direct duels: support, 255 starting mana

| Base archers n | Healers | Extra archers bought instead | Tech 0 W/L/T | Tech 1 W/L/T | Tech 2 W/L/T | Mean healed HP at tech 2 |
|---:|---:|---:|---:|---:|---:|---:|
| 8 | 1 | 1 | 22/10/0 | 24/8/0 | 22/10/0 | 95.8 |
| 8 | 1 | 2 | 0/32/0 | 0/32/0 | 1/31/0 | 94.7 |
| 8 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 477.3 |
| 8 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 89.0 |
| 16 | 1 | 1 | 20/12/0 | 23/9/0 | 22/10/0 | 96.7 |
| 16 | 1 | 2 | 3/29/0 | 2/30/0 | 1/31/0 | 97.0 |
| 16 | 5 | 7 | 1/31/0 | 0/32/0 | 0/32/0 | 487.2 |
| 16 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 91.3 |

### Direct duels: attack, 85 starting mana

| Base archers n | Healers | Extra archers bought instead | Tech 0 W/L/T | Tech 1 W/L/T | Tech 2 W/L/T | Mean healed HP at tech 2 |
|---:|---:|---:|---:|---:|---:|---:|
| 8 | 1 | 1 | 19/13/0 | 12/20/0 | 14/18/0 | 34.1 |
| 8 | 1 | 2 | 0/32/0 | 0/32/0 | 0/32/0 | 33.9 |
| 8 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 172.2 |
| 8 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 33.1 |
| 16 | 1 | 1 | 13/19/0 | 16/16/0 | 13/19/0 | 33.7 |
| 16 | 1 | 2 | 2/30/0 | 0/32/0 | 0/32/0 | 33.5 |
| 16 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 171.8 |
| 16 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 33.2 |

### Direct duels: attack, 255 starting mana

| Base archers n | Healers | Extra archers bought instead | Tech 0 W/L/T | Tech 1 W/L/T | Tech 2 W/L/T | Mean healed HP at tech 2 |
|---:|---:|---:|---:|---:|---:|---:|
| 8 | 1 | 1 | 31/1/0 | 31/1/0 | 30/2/0 | 88.1 |
| 8 | 1 | 2 | 6/26/0 | 8/24/0 | 5/27/0 | 88.1 |
| 8 | 5 | 7 | 19/13/0 | 13/19/0 | 13/19/0 | 434.4 |
| 8 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 87.1 |
| 16 | 1 | 1 | 31/1/0 | 30/2/0 | 30/2/0 | 87.6 |
| 16 | 1 | 2 | 9/23/0 | 8/24/0 | 7/25/0 | 87.6 |
| 16 | 5 | 7 | 30/2/0 | 29/3/0 | 25/7/0 | 441.2 |
| 16 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 87.2 |

### Isolate healing: one support healer vs n+2 archers

| n | Mana | Tech | Auto-heal on W/L/T | Auto-heal off W/L/T |
|---:|---:|---:|---:|---:|
| 8 | 85 | 0 | 0/32/0 | 0/32/0 |
| 8 | 85 | 1 | 0/32/0 | 0/32/0 |
| 8 | 85 | 2 | 0/32/0 | 0/32/0 |
| 8 | 255 | 0 | 0/32/0 | 0/32/0 |
| 8 | 255 | 1 | 0/32/0 | 0/32/0 |
| 8 | 255 | 2 | 1/31/0 | 0/32/0 |
| 16 | 85 | 0 | 0/32/0 | 0/32/0 |
| 16 | 85 | 1 | 0/32/0 | 0/32/0 |
| 16 | 85 | 2 | 0/32/0 | 0/32/0 |
| 16 | 255 | 0 | 3/29/0 | 0/32/0 |
| 16 | 255 | 1 | 2/30/0 | 0/32/0 |
| 16 | 255 | 2 | 1/31/0 | 0/32/0 |

### Isolate healing while attacking: tech 2, n=16

| Healers | Extra archers instead | Mana | Auto-heal on W/L/T | Auto-heal off W/L/T |
|---:|---:|---:|---:|---:|
| 1 | 2 | 85 | 0/32/0 | 1/31/0 |
| 1 | 2 | 255 | 7/25/0 | 1/31/0 |
| 5 | 7 | 85 | 0/32/0 | 0/32/0 |
| 5 | 7 | 255 | 25/7/0 | 0/32/0 |

### Common opponents: tech 2, n=16

| Opponent | Starting mana | 16 archers + support healer | 16 archers + attacking healer | 17 archers | 18 archers | Mean HP healed, support |
|---|---:|---:|---:|---:|---:|---:|
| SoldierUnit | 85 | 3/0/13 | 5/0/11 | 5/0/11 | 4/0/12 | 29.9 |
| SoldierUnit | 255 | 4/0/12 | 6/0/10 | 5/0/11 | 4/0/12 | 39.6 |
| KnightUnit | 85 | 16/0/0 | 14/0/2 | 16/0/0 | 16/0/0 | 38.6 |
| KnightUnit | 255 | 16/0/0 | 15/0/1 | 16/0/0 | 16/0/0 | 92.9 |
| CatapultUnit | 85 | 16/0/0 | 16/0/0 | 16/0/0 | 16/0/0 | 0.0 |
| CatapultUnit | 255 | 16/0/0 | 16/0/0 | 16/0/0 | 16/0/0 | 0.0 |

## Current +2 arrow rules: complete results

3968 battles; archer upgrade bonus 20 tenths per tier.

Cells show **wins/losses/timeouts** for side A. Draws are separate if present. Mean healed HP includes healing to the caster.

### Direct duels: support, 85 starting mana

| Base archers n | Healers | Extra archers bought instead | Tech 0 W/L/T | Tech 1 W/L/T | Tech 2 W/L/T | Mean healed HP at tech 2 |
|---:|---:|---:|---:|---:|---:|---:|
| 8 | 1 | 1 | 4/28/0 | 6/26/0 | 4/28/0 | 38.9 |
| 8 | 1 | 2 | 0/32/0 | 0/32/0 | 0/32/0 | 37.2 |
| 8 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 182.2 |
| 8 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 34.1 |
| 16 | 1 | 1 | 6/26/0 | 9/23/0 | 5/27/0 | 40.8 |
| 16 | 1 | 2 | 0/32/0 | 0/32/0 | 1/31/0 | 39.2 |
| 16 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 189.9 |
| 16 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 36.1 |

### Direct duels: support, 255 starting mana

| Base archers n | Healers | Extra archers bought instead | Tech 0 W/L/T | Tech 1 W/L/T | Tech 2 W/L/T | Mean healed HP at tech 2 |
|---:|---:|---:|---:|---:|---:|---:|
| 8 | 1 | 1 | 22/10/0 | 22/10/0 | 16/16/0 | 93.7 |
| 8 | 1 | 2 | 0/32/0 | 1/31/0 | 1/31/0 | 92.1 |
| 8 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 464.2 |
| 8 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 88.2 |
| 16 | 1 | 1 | 20/12/0 | 22/10/0 | 14/18/0 | 94.5 |
| 16 | 1 | 2 | 3/29/0 | 1/31/0 | 4/28/0 | 93.8 |
| 16 | 5 | 7 | 1/31/0 | 0/32/0 | 1/31/0 | 472.4 |
| 16 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 90.2 |

### Direct duels: attack, 85 starting mana

| Base archers n | Healers | Extra archers bought instead | Tech 0 W/L/T | Tech 1 W/L/T | Tech 2 W/L/T | Mean healed HP at tech 2 |
|---:|---:|---:|---:|---:|---:|---:|
| 8 | 1 | 1 | 19/13/0 | 14/18/0 | 8/24/0 | 33.8 |
| 8 | 1 | 2 | 0/32/0 | 0/32/0 | 0/32/0 | 33.8 |
| 8 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 171.2 |
| 8 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 33.1 |
| 16 | 1 | 1 | 13/19/0 | 13/19/0 | 11/21/0 | 33.5 |
| 16 | 1 | 2 | 2/30/0 | 0/32/0 | 1/31/0 | 33.3 |
| 16 | 5 | 7 | 0/32/0 | 0/32/0 | 0/32/0 | 169.4 |
| 16 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 33.0 |

### Direct duels: attack, 255 starting mana

| Base archers n | Healers | Extra archers bought instead | Tech 0 W/L/T | Tech 1 W/L/T | Tech 2 W/L/T | Mean healed HP at tech 2 |
|---:|---:|---:|---:|---:|---:|---:|
| 8 | 1 | 1 | 31/1/0 | 30/2/0 | 27/5/0 | 87.8 |
| 8 | 1 | 2 | 6/26/0 | 5/27/0 | 6/26/0 | 87.8 |
| 8 | 5 | 7 | 19/13/0 | 13/19/0 | 10/22/0 | 439.0 |
| 8 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 87.0 |
| 16 | 1 | 1 | 31/1/0 | 30/2/0 | 23/9/0 | 87.3 |
| 16 | 1 | 2 | 9/23/0 | 7/25/0 | 9/23/0 | 87.4 |
| 16 | 5 | 7 | 30/2/0 | 25/7/0 | 19/13/0 | 440.5 |
| 16 | 1 | 10 | 0/32/0 | 0/32/0 | 0/32/0 | 87.0 |

### Isolate healing: one support healer vs n+2 archers

| n | Mana | Tech | Auto-heal on W/L/T | Auto-heal off W/L/T |
|---:|---:|---:|---:|---:|
| 8 | 85 | 0 | 0/32/0 | 0/32/0 |
| 8 | 85 | 1 | 0/32/0 | 0/32/0 |
| 8 | 85 | 2 | 0/32/0 | 0/32/0 |
| 8 | 255 | 0 | 0/32/0 | 0/32/0 |
| 8 | 255 | 1 | 1/31/0 | 0/32/0 |
| 8 | 255 | 2 | 1/31/0 | 0/32/0 |
| 16 | 85 | 0 | 0/32/0 | 0/32/0 |
| 16 | 85 | 1 | 0/32/0 | 0/32/0 |
| 16 | 85 | 2 | 1/31/0 | 0/32/0 |
| 16 | 255 | 0 | 3/29/0 | 0/32/0 |
| 16 | 255 | 1 | 1/31/0 | 0/32/0 |
| 16 | 255 | 2 | 4/28/0 | 0/32/0 |

### Isolate healing while attacking: tech 2, n=16

| Healers | Extra archers instead | Mana | Auto-heal on W/L/T | Auto-heal off W/L/T |
|---:|---:|---:|---:|---:|
| 1 | 2 | 85 | 1/31/0 | 1/31/0 |
| 1 | 2 | 255 | 9/23/0 | 1/31/0 |
| 5 | 7 | 85 | 0/32/0 | 0/32/0 |
| 5 | 7 | 255 | 19/13/0 | 0/32/0 |

### Common opponents: tech 2, n=16

| Opponent | Starting mana | 16 archers + support healer | 16 archers + attacking healer | 17 archers | 18 archers | Mean HP healed, support |
|---|---:|---:|---:|---:|---:|---:|
| SoldierUnit | 85 | 8/0/8 | 5/0/11 | 7/0/9 | 13/0/3 | 15.4 |
| SoldierUnit | 255 | 9/0/7 | 6/0/10 | 7/0/9 | 13/0/3 | 26.9 |
| KnightUnit | 85 | 16/0/0 | 16/0/0 | 16/0/0 | 16/0/0 | 38.2 |
| KnightUnit | 255 | 16/0/0 | 14/0/2 | 16/0/0 | 16/0/0 | 92.4 |
| CatapultUnit | 85 | 16/0/0 | 16/0/0 | 16/0/0 | 16/0/0 | 0.0 |
| CatapultUnit | 255 | 16/0/0 | 16/0/0 | 16/0/0 | 16/0/0 | 0.0 |
