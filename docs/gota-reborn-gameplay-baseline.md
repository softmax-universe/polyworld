# GotA Reborn gameplay baseline: Warcraft DotA 6.78c

This is a rule audit and implementation order, not a balance patch. It compares
branch `gota-reborn` at `bd08cb8e` with the locally downloaded Warcraft map labeled
6.78c. The reference archive and all extracted files remain in ignored `tmp/`.
No reference scripts, descriptions, models or terrain are included here.

The reference mode is normal 5v5. Easy mode, random-pick bonuses, special modes,
hero abilities and item exceptions must not silently alter the baseline.

## Source-of-truth policy

The downloaded 6.78c map is authoritative for all reference numbers and mechanics.
Trace normal-mode script execution together with object data, upgrade effects,
inheritance and relevant Warcraft engine defaults. External sources below are
historical context and cross-checks only. They cannot override the map or fill
an unresolved value without map/engine verification. Any discrepancy remains
explicitly unresolved until traced. Proposed GotA choices, such as a diagnostic
match limit, remain separate from reference rules.

Subsequent implementation notes: [Frost Regent](gota-reborn-frost-regent.md) and
[shared leveling](gota-reborn-leveling.md). The table below records the audit at
the revision named above.

## Highest-impact differences

| System | Current GotA | 6.78c baseline / proposed direction | Why it matters |
| --- | --- | --- | --- |
| Match end | Ancient/god destruction, with a default 20-minute battle limit | Ancient destruction is the ordinary victory condition; a duration cap belongs to the simulation harness | A forced short match hides the late-game economy and rewards early pressure differently |
| Damage model | Unit, building and god hit handlers subtract raw damage; no shared armor/type matrix | Armor plus attack/defense categories, including fortified structures and different creep attack types | HP alone does not describe how hard an objective is to kill |
| Lane tower HP | T1/T2/T3: 1900 / 2600 / 3900; guards also use T3 stats | T1/T2/T3/T4: 1300 / 1600 / 1600 / 1600 | Current inner towers have far more raw HP, despite weaker shots |
| Tower armor and attacks | No armor mitigation; damage 36 / 48 / 60; 1.02-second attack interval; range 9 / 9.5 / 10 tiles | Armor 20 / 20 / 25 / 30; normal base attack rolls 100–120 / 120–140 / 122–182 / 122–182; range 700 WC units = 5.46875 tiles; T1 interval 1 s, others 0.95 s in this map's active weapon data | Current towers threaten a much larger area but hit much less hard |
| God / ancient | 400 HP, raw damage after guard protection is removed | Scourge ancient table has 4250 HP, 15 armor and 3 HP/s regeneration; reconcile Sentinel inheritance before treating both sides as fully resolved | The exposed final objective currently dies extremely quickly |
| Day/night | Fixed sight profiles; no gameplay day/night cycle | Six-minute day, six-minute night, starting at dawn; use separate day/night vision | Night should change routes, safety and gank opportunities |
| Starting and passive gold | 150 starting gold; no periodic passive-gold grant found | Normal full 5v5 picked hero: 603 gold; passive income 1 gold every 0.8 s = 75/min | Item timing cannot match while the income and price scales differ |
| Death gold | No standard death-gold deduction in the reviewed hero-death path | Ordinary death loses up to 30 × level from unreliable gold | Death changes economic tempo as well as time off the map |
| Respawn | About 9.03 s initially, doubles with total deaths, capped at 300 s | Ordinary reference path starts at 4 × hero level seconds, with explicit ability/item/mode modifiers | Repeated early deaths currently create increasingly long removal regardless of hero level |
| Buyback | 100 × total deaths gold; no cooldown | Level/time cost, Warcraft shop rounding described below, 360-second cooldown | Current repeated buybacks and death-count cost produce a different defense economy |
| Hero progression | Max level 20; next-level XP = 100 + 75 × (level − 1) | Max level 25 and the reference XP progression | Hero timing must be reconciled with new creep rewards and item costs |
| Barracks outcome | Each surviving barracks creates a complete wave; destroyed barracks reduce that team's spawns | Waves continue after barracks destruction; destroying enemy melee/ranged barracks strengthens the corresponding attacking creeps | Current barracks behavior changes who loses wave pressure |

The first-wave probe confirmed **48 lane creeps total**, or **6 melee + 2 ranged
per team per lane**. This is not just a misleading constant name: there are two
barracks in every lane and each currently emits 3 melee + 1 ranged.

Tower attack rolls above are derived from active weapon dice, not the stale
`mindmg` / `avgdmg` display columns. The map's `realHP` fields also disagree with
its actual `HP` fields for several units and must not be used as the baseline.
The easy-mode upgrade reduces tower HP/damage; it is excluded here.

## Match clock and buyback details

Define game time 0:00 as the start of ordinary lane waves, independently of
hero selection and preparation. All wave, passive-income, day/night and upgrade
schedules should read that same clock. Keep the exact 30 ms GotA simulation step;
periodic rules should use elapsed-millisecond deadlines to avoid rounding drift
(for example, 0.8 s is not an integer number of 30 ms ticks).

The reference's ordinary buyback expression uses level L and whole elapsed
minutes m:

- Nominal cost: `100 + 1.5 × L² + 15 × m`.
- The Warcraft implementation selects shop index
  `clamp(floor(nominal / 50), 0, 59)`.
- Shop index i costs `50 × (i + 1)` gold, so the selection goes to the **next**
  50-gold bucket, even when the expression is already an exact multiple of 50.
- Consequently level 6 at minute 10 selects 350 gold; level 20 at minute 40
  selects 1350 gold. The shop caps at 3000 gold.
- Buyback cooldown is 360 seconds. Its ordinary path spends reliable gold first.
- Do not add the later 6.79 unreliable-income lockout or its next-death penalty.

For match length, there is no single duration number to copy. Lane pressure,
farming, item progression, death timers and objective resistance produce the
length. Recommended harness policy: allow a much longer configurable diagnostic
limit (e.g. 90 minutes), record timeouts separately, and measure actual wins.
Ninety minutes is a proposed testing limit, not a rule from DotA.

## Lane-creep specification to implement next

These are normal starting creeps before timed upgrades or barracks advantages.
WC distances convert by **128 WC units = one GotA tile**. Simulation/world
serialization still uses its existing integer scale; movement bodies convert to
Q16.16 tile coordinates. The audit found `WorldScale = 60000`, so conversion must
use the helpers rather than assume serialized world positions are raw Q16.16.

| Property | Current GotA melee / ranged | Reference melee | Reference ranged |
| --- | --- | --- | --- |
| Starting wave per team per lane | 6 melee + 2 ranged across two barracks | 3 | 1 |
| Wave schedule | First after 30-second preparation, then 667 ticks = 20.01 s | At match 0:00, then every 30 s | Same wave |
| HP | 60 / 60 | 550 | 300 |
| Base damage roll | Fixed 28 / 28 | 19–23 | 21–26 |
| Attack interval | 44 ticks = 1.32 s, both | 1 s | 1 s |
| Attack point | 19 ticks = 0.57 s, both | 0.467 s | Sentinel 0.50 s, Scourge 0.53 s in the unit tables |
| Movement | 2.2 tiles/s, both | 325 WC/s = 2.5390625 tiles/s | Same |
| Attack range | 0.9 / 4 tiles | 100 WC = 0.78125 tiles | 500 WC = 3.90625 tiles |
| Armor | No mitigation | 2, unarmored category | 0 base, unarmored category; confirm inherited defaults |
| Attack type | Raw damage; ranged visual style is called MagicAttack | Normal | Piercing, not spell damage |
| Ranged projectile | Damage occurs at swing impact; visual effect is not a travelling damage projectile | Melee impact | 900 WC/s = 7.03125 tiles/s; confirm homing/inherited fields |
| Regeneration | No lane-creep regeneration found | 0.5 HP/s | 2 HP/s |
| Last-hit gold | 15 / 15 | 38–48 | 43–53 |
| XP | 15 / 15, with 15% of the pool reserved for an eligible last hitter | Resolve WC engine XP table with level 3 and map XP overrides | Resolve level 2 likewise |
| Sight (day / night) | 5 / 5 tiles, both | 850 / 800 WC units | 850 / 800 WC units |

Additional creep mechanics:

- **Siege:** absent in GotA. The reference spawns siege on every seventh wave;
  normal siege unit tables specify 550 HP, speed 325, damage 35–46, base interval
  2.7 s and range 690. Other siege variants and secondary weapons exist; follow
  the spawn branch and weapon selection before finalizing empowered siege.
- **Timed stat upgrades:** absent in GotA. Reference registers a 450-second
  recurring upgrade event. Normal melee upgrade effects add 10 HP and 1 attack
  damage per level; ranged effects add 10 HP and 2 attack damage. Check initial
  research levels and whether the engine updates already spawned units.
- **Growing wave counts:** absent in GotA. The local script registers melee-count
  increments at 999 / 1999 / 2999 seconds and a ranged-count increment at 2699 s.
  Published histories describe slightly different effective wave timestamps.
  Resolve game-clock offsets and first affected wave before claiming exact
  17:30 / 34:00 / 50:30 or 45:30 behavior.
- **Barracks:** model melee and ranged as separate types, and upgrade the enemy
  lane's appropriate creep type when each falls. All-barracks loss activates mega
  pressure. It must not simply stop a defending team's lane waves.
- **XP and denies:** GotA already permits explicit allied-creep attacks below
  half HP. Its reward path does not yet reproduce reference deny-XP rules; it
  also gives a special last-hit XP share. Resolve these alongside last-hit gold,
  XP radius and melee/ranged rewards.
- **Aggro:** GotA has target selection, attack orders, leash behavior for
  neutrals, and pathing. Exact hero-attack creep aggro, tower retargeting, pull
  interaction, high-ground miss and collision behavior need separate checks.

## Recommended implementation order

1. Establish a shared match clock, explicit structure/unit damage categories,
   armor and typed creep/building stats. Set target tower HP, range, attacks and
   ancient durability together. Keep our map and seed generation.
2. Implement the starting lane wave as one wave per lane (3 melee + 1 ranged),
   30-second cadence, converted movement, distinct HP/damage/armor/attack timing,
   ranged projectile travel, and rewards. Treat this as a coherent first lane
   baseline rather than changing one scalar against the old combat rules.
3. Reconcile starting/passive gold, reliable/unreliable pools, item costs, death
   losses, level-based respawn, and the six-minute buyback rule. Integrate these
   with item and hero progression; changing gold alone would distort the shop.
4. Add day/night vision, siege cadence, stat and count growth, barracks upgrades,
   deny-XP rules, and later the verified jungle schedule and objectives.
5. Compare controlled lanes and affected hero matchups. Measure first contact,
   creep-vs-creep time to kill, tower exposure, objective survival, first tower
   time, income/XP per minute, and actual match completion. Only then tune hero
   mappings. Reuse one simulator build for balance runs and avoid full suites
   for numeric tuning.

Backdoor protection, fortification, tower denies, Roshan, runes, teleport access,
shops/couriers, attribute growth and hero/item exceptions remain feature gaps to
review. Their exact 6.78c parameters are not established by this audit. Generic
names or a portal mechanic do not establish matching behavior.

## Evidence and verification

Current values were read from `sim.nim`, `content.nim`, `timing.nim` and
`src/polyworld/configs.nim`. One headless simulator build confirmed the initial
wave composition, tower and creep stats, 2.2-tile/s movement and 1.32-second creep
attack interval. The probe and log stay in ignored `tmp/map-scale/`.

Reference evidence is from local UnitBalance/UnitWeapons/UpgradeData tables,
unit function metadata, map misc constants, and read-only tracing of normal-mode
spawn, buyback, day/night and death routines. No map script was executed. These
are static findings; no live Warcraft runtime equivalence test has been run.
In particular, inheritance, engine defaults, script modifiers and mode branches
remain relevant to the unresolved rows above.

Historical cross-checks:

- [6.79 patch history](https://liquipedia.net/dota2/Archive%3AVersion_6.79)
  establishes that the six-minute day/night and 603 starting gold predate 6.79's
  four-minute cycle and 625-gold start.
- [Classic buyback history](https://www.dotawiki.de/index.php?title=Buyback)
  identifies the six-minute cooldown introduced in 6.78. Its current article
  includes later changes; those are not baseline values.
- [Classic gold history](https://www.dotawiki.de/index.php?title=Gold)
  corroborates the old passive-income interval and distinguishes 6.79 changes.
- [Lane-creep history](https://liquipedia.net/dota2/Lane_Creeps/Changelogs)
  corroborates the 6.78 siege-health change and records later quantity changes;
  it does not settle this Warcraft map's exact first affected wave.
