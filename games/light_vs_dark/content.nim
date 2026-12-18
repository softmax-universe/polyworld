## Light vs Dark static game content: units, buildings, tech, and economy.
##
## Every value here is an integer constant folded into `contentHash`, so a
## balance change makes older replays fail at load with a named error instead
## of diverging silently at some later tick.

import
  fixxy,
  polyworld/[cli, hashes]

## Match shape

const
  DefaultMapSize* = 90'i32
    ## Baseline tile side length for a two-player match.
  DefaultSpawnDistance* = 45'i32
    ## Minimum distance between starting bases with compact map defaults.
  TickRate* = SharedTickRate
    ## Simulation ticks per second.
  LiveMatchSpeedNumerator* = 6'i32
  LiveMatchSpeedDenominator* = 5'i32
  DecisionTicks* = 1'i32
    ## Ticks between overlord decisions. One decision per simulation tick.
  VisionTicks* = 1'i32
    ## Ticks between vision rebuilds. Must divide `DecisionTicks` so that a
    ## decision never observes stale vision.
  DefaultSeconds* = 1_200'i32
    ## Twenty minutes, the default match length.
  DefaultSeed* = 2026'i32
  DefaultPlayerCount* = 2
  FactionCount* = 2
    ## Number of appearance presets in the character roster.
  MovingRiderRulesVersion = 3'i32
    ## Replay compatibility for mounted pursuit, attacks and contact slows.
  LightPlayer* = 0'i32
  DarkPlayer* = 1'i32

static:
  doAssert DecisionTicks mod VisionTicks == 0,
    "vision must be rebuilt on every decision tick"

const Wc1FastTicksPerSecond* = 50'i32
  ## Original DOS Fast scheduler: two centiseconds per simulation update.
  ## Original reference counts and remaining limits are in docs/research.md.

func wc1Ticks*(frames: int32): int32 =
  ## Converts WC1 counts to simulation ticks, rounding up by less than a tick.
  (frames * TickRate + Wc1FastTicksPerSecond - 1) div Wc1FastTicksPerSecond

## Tiles
##
## A tile coordinate is the authoritative spatial unit: units stand on tiles,
## structures cover square blocks of them, and nothing in the simulation ever
## holds a position finer than this.

type
  Tile2* = object
    x*, y*: int16

proc tile2*(x, y: int32): Tile2 =
  ## Builds one tile coordinate from wider integers.
  Tile2(x: int16(x), y: int16(y))

proc chebyshev*(first, second: Tile2): int32 =
  ## Returns the king-move distance between two tiles.
  max(abs(int32(first.x) - int32(second.x)),
      abs(int32(first.y) - int32(second.y)))

## Entity identifiers
##
## The kind of an entity is derivable from its identifier range, so every
## command validator can reject a malformed identifier with one comparison
## before it touches an array. Identifiers are never reused within a match.

const
  NoEntity* = 0'i32
  FirstMineId* = 10'i32
  LastMineId* = 999_999'i32
  FirstBuildingId* = 1_000_000'i32
  LastBuildingId* = 999_999_999'i32
  FirstUnitId* = 1_000_000_000'i32
  LastUnitId* = int32.high - 1

proc isMineId*(id: int32): bool =
  ## Returns whether an identifier names a neutral gold mine.
  id >= FirstMineId and id <= LastMineId

proc isPlayerBuildingId*(id: int32): bool =
  ## Returns whether an identifier names a structure a player built or owns.
  id >= FirstBuildingId and id <= LastBuildingId

proc isBuildingId*(id: int32): bool =
  ## Returns whether an identifier names any structure, mines included.
  id.isMineId or id.isPlayerBuildingId

proc isUnitId*(id: int32): bool =
  ## Returns whether an identifier names a mobile unit.
  id >= FirstUnitId and id <= LastUnitId

## Kinds

type
  UnitKind* = enum
    PeonUnit, SoldierUnit, ArcherUnit, MageUnit,
    KnightUnit, CatapultUnit, ClericUnit, SummonUnit, SkeletonUnit, SpiderUnit
      ## Ordinals 0-3 stay peon/soldier/archer/mage so existing BASIC
      ## scripts keep reading the same `obsSub` values.

  BuildingKind* = enum
    TownHallBuilding, FarmBuilding, BarracksBuilding,
    LumberMillBuilding, TowerBuilding,
    StablesBuilding, ChurchBuilding, BlacksmithBuilding,
    GoldMineBuilding
      ## Neutral and never buildable. Listed last so the buildable kinds
      ## form the prefix `TownHallBuilding .. BlacksmithBuilding`.
  TowerUpgrade* = enum
    NoTowerUpgrade, GuardTowerUpgrade, CannonTowerUpgrade

const
  BuildableHigh* = BlacksmithBuilding
    ## Highest kind an overlord may pass to `build`.

type
  ResearchKind* = enum
    KeenflightArrows, TemperedEdges, RunedPlating, WindrunnerTraining,
    RaiseDeadResearch, DarkVisionResearch, FleshBindResearch,
    SpidersResearch, PoisonCloudResearch, DaemonResearch
  ResearchStats* = object
    gold*, wood*, ticks*: int32
  SpellKind* = enum
    RaiseDeadSpell, DarkVisionSpell, FleshBindSpell,
    SpidersSpell, PoisonCloudSpell, DaemonSpell
  SpellStats* = object
    mana*, rangeTiles*: int32
    caster*: UnitKind
    research*: ResearchKind

const
  MaxResearchLevel* = 2'i32
  ResearchDamagePerTier* = 2'i32
  ArcherDamagePerTier* = 1'i32
  SoldierTemperedEdgesTierTwoBonusTenths* = 78'i32
  ResearchArmorPerTier* = 2'i32
  BuildingArmorLevels* = 2'i32
  CavalryResearchLevels* = 2'i32
  ResearchFrames: array[ResearchKind, int32] = [
    1400'i32, 1200, 1200, 1400, 1200, 1200, 1200, 1400, 1400, 2800]
    ## Durations expressed in WC1 Fast frames.
    ## Both equipment tiers share their category's duration.

proc researchBuilding*(kind: ResearchKind): BuildingKind =
  ## Returns the producer for an upgrade or independent spell unlock.
  case kind
  of KeenflightArrows: LumberMillBuilding
  of TemperedEdges, RunedPlating: BlacksmithBuilding
  of WindrunnerTraining: StablesBuilding
  of RaiseDeadResearch, DarkVisionResearch, FleshBindResearch,
      SpidersResearch, PoisonCloudResearch, DaemonResearch:
    ChurchBuilding

proc researchName*(kind: ResearchKind): string =
  ## Names the shared passive upgrades and Orc spell research.
  case kind
  of KeenflightArrows: "Keenflight Arrows"
  of TemperedEdges: "Tempered Edges"
  of RunedPlating: "Runed Plating"
  of WindrunnerTraining: "Windrunner Training"
  of RaiseDeadResearch: "Raise Dead"
  of DarkVisionResearch: "Dark Vision"
  of FleshBindResearch: "Flesh Bind"
  of SpidersResearch: "Summon Spiders"
  of PoisonCloudResearch: "Poison Cloud"
  of DaemonResearch: "Summon Daemon"

proc researchMaxLevel*(kind: ResearchKind): int32 =
  ## Cavalry has two speed upgrades; spells are independent one-time unlocks.
  if kind >= RaiseDeadResearch: 1'i32
  elif kind == WindrunnerTraining: CavalryResearchLevels
  else: MaxResearchLevel

proc researchStats*(kind: ResearchKind, level: int32): ResearchStats =
  ## Category duration and target-tier prices, without campaign or faction gates.
  if level notin 1'i32 .. researchMaxLevel(kind): return
  result.ticks = wc1Ticks(ResearchFrames[kind])
  if kind >= RaiseDeadResearch:
    const Prices = [750'i32, 1_500, 750, 6_000, 1_500, 8_000]
    result.gold = Prices[kind.ord - RaiseDeadResearch.ord]
  else:
    result.gold = 750 * level

proc isCaster*(kind: UnitKind): bool =
  ## All players use the same caster spellbooks, with Flesh Bind healing.
  kind in {ClericUnit, MageUnit}

proc isRanged*(kind: UnitKind): bool =
  ## Identifies units whose ordinary attacks launch projectiles.
  kind in {ArcherUnit, MageUnit, ClericUnit, SummonUnit, CatapultUnit}

proc canAttackOnMove*(kind: UnitKind): bool =
  ## Riders swing in passing; ranged units pause to fire.
  kind == KnightUnit or kind.isRanged

const CatapultWindupTicks* = (4 * TickRate + 4) div 5
  ## The Fire animation releases at 0.8 seconds, rounded up to a tick.

func attackWindupTicks*(kind: UnitKind): int32 =
  ## Simulation time from starting the swing to contact or projectile release.
  case kind
  of PeonUnit, SoldierUnit, SkeletonUnit: 8
  of ArcherUnit, MageUnit, ClericUnit, SummonUnit: 9
  of KnightUnit: 6
  of SpiderUnit: 5
  of CatapultUnit: CatapultWindupTicks

proc isSummon*(kind: UnitKind): bool =
  ## Conjured units have magic decay and never consume food.
  kind in {SummonUnit, SkeletonUnit, SpiderUnit}

proc isTrainable*(kind: UnitKind): bool =
  ## Summons are created by spells instead of production queues.
  not kind.isSummon

proc spellCaster*(kind: SpellKind): UnitKind =
  ## Maps Necrolyte spells to Clerics and Warlock spells to Mages.
  if kind <= FleshBindSpell: ClericUnit else: MageUnit

proc spellResearch*(kind: SpellKind): ResearchKind =
  ## Returns the independent unlock required by a spell.
  ResearchKind(RaiseDeadResearch.ord + kind.ord)

proc spellName*(kind: SpellKind): string =
  ## Uses the same player-facing name for research and casting.
  researchName(kind.spellResearch)

const
  RaiseDeadManaPerCorpse* = 70'i32
  FleshBindManaScale* = 10'i32
  FleshBindManaPerHpTenths* = 3'i32
  FleshBindMaxHeal* = 25'i32
  FleshBindCooldownTicks* = 7'i32
  FleshBindTargetCooldownTicks* = TickRate div 2
  FleshBindEffectTicks* = TickRate div 2

proc fleshBindManaCost*(hp: int32): int32 =
  ## Charge whole mana only for restored health, rounding each cast upward.
  if hp <= 0: 0'i32
  else: (hp * FleshBindManaPerHpTenths + FleshBindManaScale - 1) div FleshBindManaScale

proc fleshBindAffordableHp*(mana: int32): int32 =
  ## Maximum health affordable at the fractional per-HP price.
  if mana <= 0: 0'i32 else: mana * FleshBindManaScale div FleshBindManaPerHpTenths

proc spellMana*(kind: SpellKind): int32 =
  ## Summons pay per creature; Flesh Bind reports the minimum whole-mana charge.
  let Costs: array[SpellKind, int32] = [RaiseDeadManaPerCorpse, 50, fleshBindManaCost(1), 60, 50, 255]
  Costs[kind]

proc spellStats*(kind: SpellKind): SpellStats =
  ## Returns costs, caster, unlock and targeting range without world state.
  const Ranges: array[SpellKind, int32] = [6'i32, 0, 8, 0, 9, 0]
  SpellStats(mana: kind.spellMana, rangeTiles: Ranges[kind],
    caster: kind.spellCaster, research: kind.spellResearch)

type
  Footprint* = tuple[width, depth: int32]

  UnitStats* = object
    gold*, wood*: int32
    trainTicks*: int32
    hp*: int32
    armorTenths*: int32
    piercingTenths*: int32
      ## Always applied; ignores armor.
    basicTenths*: int32
      ## Reduced by the target's armor, never below zero.
    splash*: int32
      ## Piercing damage inside a catapult stone's blast radius.
    missPercent*: int32
      ## Chance the swing does nothing. Zero on catapults.
    cooldownTicks*: int32
    rangeTiles*: int32
    sightTiles*: int32
    stepTicks*: int32
      ## Ticks to cross one orthogonal tile. Diagonals cost 181/128 of this.
    food*: int32
    trainedAt*: BuildingKind
    requires*: set[BuildingKind]

  BuildingStats* = object
    gold*, wood*: int32
    buildTicks*: int32
    hp*: int32
    sightTiles*: int32
    footprint*: Footprint
      ## Occupied width and depth in tiles at half the authored model scale.
    foodProvided*: int32
    damage*, cooldownTicks*, rangeTiles*: int32
      ## Zero for everything that is not a tower.
    dropOffGold*, dropOffWood*: bool
    requires*: set[BuildingKind]
  TowerUpgradeStats* = object
    gold*, wood*, ticks*: int32
    hp*, armor*, basic*, piercing*, splashDivisor*: int32
    damage*, splash*, cooldownTicks*, rangeTiles*, minRangeTiles*: int32
      ## Damage and splash are maximum values before target armor and rolls.
    requires*: set[BuildingKind]

## Unit table
##
## All players share one set of costs, production times and combat stats. Reference
## durations use the same Fast calibration as the rest of the WC1 economy.

const
  AttackMissPercent* = 20'i32
  SoldierSwordReach* = 0.70'fx
    ## Center-to-center reach against units. Building attacks use their footprint.
  SpeedStepTicks* = 10'i32
    ## Legacy whole-step metadata; walking uses measured WC1 Fast speeds.
  SlowStepTicks* = 16'i32
    ## Legacy whole-step metadata; actual movement uses unitMoveRating.
  WorkerMoveRating* = 8'i32
  WorkerLoadedMoveRating* = 7'i32
  InfantryMoveRating* = 7'i32
    ## Published WC1 ranking; ratings are not a linear travel-speed scale.
  ArcherMoveRating* = 8'i32
  ArcherSightTiles = 7'i32
  CavalryMoveRating* = 8'i32
  CatapultMoveRating* = 4'i32
  CatapultMinRangeTiles* = 4'i32
    ## Catapults cannot fire within half their eight-tile maximum range.
  CatapultSplashRadius* = 1.20'fx
    ## Distance in tiles from the exact landing point to the edge of the blast.
  CatapultDodgeRadius* = CatapultSplashRadius * 1.20'fx
    ## Allow for crowd pressure when choosing where to finish a dodge.
  WorkerArmorLevels* = 2'i32
  WorkerRepairHp* = 8'i32
  WorkerRepairGold* = 1'i32
  WorkerRepairWood* = 1'i32
    ## Original WC1 repairs restore up to eight HP for one of each resource.
  WorkerRepairTicks* = TickRate
    ## LvD cadence; original WC1's animation-gated interval is unverified.
  ConstructionInterruptTicks* = 5 * TickRate div 2
    ## Each damaging enemy hit buys 2.5 seconds without construction.

const CombatStatScale* = 10'i32
  ## Unit armor and damage use tenths. Resources and health use whole points.

const BaseUnits: array[UnitKind, UnitStats] = [
  PeonUnit: UnitStats(
    gold: 400, wood: 0, trainTicks: wc1Ticks(750),
    # LvD workers can fight on command with a weak, unupgraded melee attack.
    hp: 40, armorTenths: 0, piercingTenths: 15, basicTenths: 15, splash: 0,
    missPercent: 0, cooldownTicks: wc1Ticks(75),
    rangeTiles: 1, sightTiles: ArcherSightTiles, stepTicks: SpeedStepTicks, food: 1,
    trainedAt: TownHallBuilding, requires: {}
  ),
  SoldierUnit: UnitStats(
    gold: 400, wood: 0, trainTicks: wc1Ticks(600),
    hp: 60, armorTenths: 20, piercingTenths: 10, basicTenths: 90, splash: 0,
    missPercent: AttackMissPercent, cooldownTicks: wc1Ticks(40),
    rangeTiles: 1, sightTiles: 5, stepTicks: SpeedStepTicks, food: 1,
    trainedAt: BarracksBuilding, requires: {}
  ),
  ArcherUnit: UnitStats(
    gold: 450, wood: 50, trainTicks: wc1Ticks(700),
    hp: 54, armorTenths: 10, piercingTenths: 45, basicTenths: 0, splash: 0,
    missPercent: AttackMissPercent, cooldownTicks: wc1Ticks(60),
    rangeTiles: 4, sightTiles: ArcherSightTiles, stepTicks: SpeedStepTicks, food: 1,
    trainedAt: BarracksBuilding, requires: {LumberMillBuilding}
  ),
  MageUnit: UnitStats(
    gold: 1500, wood: 0, trainTicks: wc1Ticks(1800),
    hp: 40, armorTenths: 0, piercingTenths: 60, basicTenths: 0, splash: 0,
    missPercent: AttackMissPercent, cooldownTicks: wc1Ticks(60),
    rangeTiles: 2, sightTiles: 6, stepTicks: SpeedStepTicks, food: 1,
    trainedAt: ChurchBuilding, requires: {}
  ),
  KnightUnit: UnitStats(
    gold: 850, wood: 0, trainTicks: wc1Ticks(800),
    hp: 90, armorTenths: 55, piercingTenths: 11, basicTenths: 153, splash: 0,
    missPercent: AttackMissPercent, cooldownTicks: wc1Ticks(40),
    rangeTiles: 1, sightTiles: 6, stepTicks: SpeedStepTicks, food: 1,
    trainedAt: BarracksBuilding,
    requires: {StablesBuilding, BlacksmithBuilding}
  ),
  CatapultUnit: UnitStats(
    gold: 900, wood: 200, trainTicks: wc1Ticks(1000),
    hp: 120, armorTenths: 0, piercingTenths: 0, basicTenths: 2550, splash: 63,
    missPercent: 0, cooldownTicks: wc1Ticks(320),
    rangeTiles: 8, sightTiles: 10, stepTicks: SlowStepTicks, food: 1,
    trainedAt: BarracksBuilding,
    requires: {BlacksmithBuilding, LumberMillBuilding}
  ),
  ClericUnit: UnitStats(
    gold: 700, wood: 0, trainTicks: wc1Ticks(800),
    hp: 40, armorTenths: 0, piercingTenths: 60, basicTenths: 0, splash: 0,
    missPercent: AttackMissPercent, cooldownTicks: wc1Ticks(50),
    rangeTiles: 2, sightTiles: 6, stepTicks: SpeedStepTicks, food: 1,
    trainedAt: ChurchBuilding, requires: {}
  ),
  SummonUnit: UnitStats(
    gold: 0, wood: 0, trainTicks: 0,
    hp: 660, armorTenths: 40, piercingTenths: 0, basicTenths: 1000, splash: 0,
    missPercent: AttackMissPercent, cooldownTicks: 22,
    rangeTiles: 2, sightTiles: 8, stepTicks: SpeedStepTicks, food: 0,
    trainedAt: ChurchBuilding, requires: {}
  ),
  SkeletonUnit: UnitStats(
    gold: 0, wood: 0, trainTicks: 0,
    hp: 65, armorTenths: 50, piercingTenths: 90, basicTenths: 40, splash: 0,
    missPercent: AttackMissPercent, cooldownTicks: wc1Ticks(55),
    rangeTiles: 1, sightTiles: 5, stepTicks: SpeedStepTicks, food: 0,
    trainedAt: ChurchBuilding, requires: {}
  ),
  SpiderUnit: UnitStats(
    gold: 0, wood: 0, trainTicks: 0,
    hp: 40, armorTenths: 0, piercingTenths: 70, basicTenths: 30, splash: 0,
    missPercent: AttackMissPercent, cooldownTicks: wc1Ticks(25),
    rangeTiles: 1, sightTiles: 5, stepTicks: SpeedStepTicks, food: 0,
    trainedAt: ChurchBuilding, requires: {}
  )
]

# Preserve the existing table layout for the content hash and tools.
const UnitTable*: array[FactionCount, array[UnitKind, UnitStats]] = [
  BaseUnits,
  BaseUnits
]

proc unitOf*(player: int32, kind: UnitKind): UnitStats {.inline.} =
  ## Every player slot uses the same base stats for each unit kind.
  BaseUnits[kind]

proc mitigatedDamageTenths*(basic, piercing, armor: int32): int32 =
  ## Piercing ignores armor. Armor can absorb all of the basic damage.
  piercing + max(0'i32, basic - armor)

proc attackDamageTenths*(stats: UnitStats, armorTenths: int32): int32 =
  mitigatedDamageTenths(stats.basicTenths, stats.piercingTenths, armorTenths)

proc combatStatLabel*(tenths: int32): string =
  ## Shows fractional values without adding a decimal to whole numbers.
  result = $(tenths div CombatStatScale)
  let fraction = tenths mod CombatStatScale
  if fraction != 0:
    result.add "." & $fraction

## Building table

const BuildingTable*: array[BuildingKind, BuildingStats] = [
  # WC1 values, with custom Town Hall cost/food and WC2-style defensive Towers.
  TownHallBuilding: BuildingStats(
    gold: 2000, wood: 1200, buildTicks: wc1Ticks(1000),
    hp: 2500, sightTiles: 6, footprint: (4, 3), foodProvided: 10,
    dropOffGold: true, dropOffWood: true, requires: {}
  ),
  FarmBuilding: BuildingStats(
    gold: 500, wood: 300, buildTicks: wc1Ticks(1000),
    hp: 400, sightTiles: 3, footprint: (2, 2), foodProvided: 4,
    requires: {}
  ),
  BarracksBuilding: BuildingStats(
    gold: 600, wood: 500, buildTicks: wc1Ticks(1500),
    hp: 800, sightTiles: 4, footprint: (3, 3), foodProvided: 0,
    requires: {}
  ),
  LumberMillBuilding: BuildingStats(
    gold: 600, wood: 500, buildTicks: wc1Ticks(1500),
    hp: 600, sightTiles: 4, footprint: (2, 2), foodProvided: 0,
    dropOffWood: true, requires: {}
  ),
  TowerBuilding: BuildingStats(
    gold: 550, wood: 200, buildTicks: 15 * TickRate,
    hp: 200, sightTiles: 9, footprint: (2, 2), foodProvided: 0,
    requires: {}
  ),
  StablesBuilding: BuildingStats(
    gold: 1200, wood: 400, buildTicks: wc1Ticks(3000),
    hp: 500, sightTiles: 4, footprint: (3, 2), foodProvided: 0,
    requires: {BarracksBuilding}
  ),
  ChurchBuilding: BuildingStats(
    gold: 800, wood: 500, buildTicks: wc1Ticks(2000),
    hp: 700, sightTiles: 4, footprint: (3, 3), foodProvided: 0,
    requires: {BarracksBuilding}
  ),
  BlacksmithBuilding: BuildingStats(
    gold: 1100, wood: 400, buildTicks: wc1Ticks(3000),
    hp: 800, sightTiles: 4, footprint: (2, 3), foodProvided: 0,
    requires: {BarracksBuilding}
  ),
  GoldMineBuilding: BuildingStats(
    gold: 0, wood: 0, buildTicks: 0,
    hp: 2000, sightTiles: 0, footprint: (3, 3), foodProvided: 0,
    requires: {}
  )
]

proc towerUpgradeName*(kind: TowerUpgrade): string =
  ## Names the base tower or its exclusive defensive path.
  case kind
  of NoTowerUpgrade: "Tower"
  of GuardTowerUpgrade: "Guard Tower"
  of CannonTowerUpgrade: "Cannon Tower"

proc towerUpgradeStats*(kind: TowerUpgrade): TowerUpgradeStats =
  ## Uses WC2 costs and weapons with LvD durability and timings.
  case kind
  of NoTowerUpgrade:
    result = TowerUpgradeStats(hp: BuildingTable[TowerBuilding].hp, armor: 20)
  of GuardTowerUpgrade:
    result = TowerUpgradeStats(gold: 500, wood: 150, ticks: 30 * TickRate,
      hp: 286, armor: 20, basic: 4, piercing: 12,
      damage: 16, cooldownTicks: 32, rangeTiles: 6,
      requires: {LumberMillBuilding})
  of CannonTowerUpgrade:
    result = TowerUpgradeStats(gold: 1000, wood: 300, ticks: 40 * TickRate,
      hp: 387, armor: 20, basic: 50, piercing: 0, splashDivisor: 3,
      damage: 50, splash: 16, cooldownTicks: 5 * TickRate,
      rangeTiles: 7, minRangeTiles: 2, requires: {BlacksmithBuilding})

## Spellcasting and summoning rules are shared by all players.
const
  CasterMaxMana* = 255'i32
  CasterStartingMana* = 85'i32
  CasterManaRegenTicks* = wc1Ticks(40)
  WarlockManaRegenTicks* = CasterManaRegenTicks * 2
  CasterAttackManaCost* = 5'i32
  SpellWindupTicks* = 8'i32
    ## Active spells complete after a third of a simulation second.
  CasterMoveRating* = 6'i32
  SummonDecayTicks* = wc1Ticks(45)
  SummonDecayDamage* = 5'i32
  SkeletonMoveRating* = 5'i32
  SpiderMoveRating* = 10'i32
  DarkVisionRadius* = 2'i32
  CorpseDelayTicks* =
    (3 * TickRate * LiveMatchSpeedNumerator + LiveMatchSpeedDenominator - 1) div
      LiveMatchSpeedDenominator
  CorpseTicks* =
    (28 * TickRate * LiveMatchSpeedNumerator + LiveMatchSpeedDenominator - 1) div
      LiveMatchSpeedDenominator
    ## Matches the strategy guide's approximate seconds at normal live speed.
  PoisonCloudRadius* = 1'i32
  PoisonCloudDamage* = 1'i32
  PoisonCloudIntervalTicks* = TickRate div 4
  PoisonCloudDurationTicks* = TickRate * 10
  PoisonCloudCooldownTicks* = TickRate * 4
    ## LvD effect tuning; WC1's cloud damage and duration remain unverified.

proc casterManaRegenInterval*(kind: UnitKind): int32 =
  if kind == MageUnit: WarlockManaRegenTicks else: CasterManaRegenTicks

proc unitMoveRating*(kind: UnitKind, carrying = false): int32 =
  ## Returns the unit's walking rating for every player.
  case kind
  of PeonUnit:
    if carrying: WorkerLoadedMoveRating else: WorkerMoveRating
  of SoldierUnit, SummonUnit: InfantryMoveRating
  of ArcherUnit: ArcherMoveRating
  of KnightUnit: CavalryMoveRating
  of CatapultUnit: CatapultMoveRating
  of ClericUnit, MageUnit: CasterMoveRating
  of SkeletonUnit: SkeletonMoveRating
  of SpiderUnit: SpiderMoveRating

proc canDodgeCatapultShots*(kind: UnitKind): bool =
  ## Units in the catapult's movement tier or slower never attempt a dodge.
  unitMoveRating(kind) > CatapultMoveRating

const
  UnitMoveSpeedPercent* = 120'i32
    ## LvD travel speed relative to the WC1 Fast reference rates below.
  Wc1FastMoveMilliTiles*: array[UnitKind, int32] = [
    PeonUnit: 1224'i32,
    SoldierUnit: 1046'i32,
    ArcherUnit: 1224'i32,
    MageUnit: 874'i32,
    KnightUnit: 1224'i32,
    CatapultUnit: 562'i32,
    ClericUnit: 874'i32,
    SummonUnit: 1121'i32,
    SkeletonUnit: 747'i32,
    SpiderUnit: 1629'i32
  ]
    ## WC1 Fast calibration in thousandths of tiles per second.
    ## Counterpart mapping and remaining estimates are in docs/research.md.
  CavalryBaseMoveMilliTiles = (Wc1FastMoveMilliTiles[ArcherUnit] * 120 + 50) div 100
  CavalryMoveMilliTiles*: array[3, int32] = [CavalryBaseMoveMilliTiles,
    CavalryBaseMoveMilliTiles + 155, CavalryBaseMoveMilliTiles + 405]
    ## LvD preserves the WC1 speed increments between cavalry tiers.
  LoadedWorkerMoveMilliTiles* = 1046'i32
    ## Loaded workers use the Grunt pace; exact loaded travel is unmeasured.

proc unitMoveMilliTiles*(kind: UnitKind, carrying = false,
    cavalryLevel = 0'i32): int32 =
  ## Returns top speed before applying LvD's shared movement multiplier.
  if kind == PeonUnit and carrying: LoadedWorkerMoveMilliTiles
  elif kind == KnightUnit:
    CavalryMoveMilliTiles[clamp(cavalryLevel, 0'i32, CavalryResearchLevels)]
  elif kind == ArcherUnit or kind.isCaster: Wc1FastMoveMilliTiles[SoldierUnit]
  elif kind == SummonUnit: (Wc1FastMoveMilliTiles[SummonUnit] * 80 + 50) div 100
  elif kind == SpiderUnit: 1900'i32
  else: Wc1FastMoveMilliTiles[kind]

proc maxMana*(kind: UnitKind): int32 =
  ## Casters replenish mana; summons spend their initial magic over time.
  if kind.isCaster or kind.isSummon: CasterMaxMana else: 0'i32

## Economy

const
  StartingGold* = 1000'i32
  StartingWood* = 400'i32
  StartingPeons* = 5'i32
  GoldPerTrip* = 100'i32
  MineTicks* = wc1Ticks(80)
    ## Original entry timer, shared by mines and resource deliveries.
  MinersPerMine* = 1'i32
    ## One worker mines inside; other workers wait outside until it exits.
  TownHallMineRadius* = 5'i32
    ## Exclusion radius from the mine center to Town Hall footprint tile centers.
  GeneratedMineGap* = 5'i32
    ## Open space around mines when generating terrain and starting bases.
  WoodPerTrip* = 100'i32
  ChopTicks* = wc1Ticks(50 * 30)
    ## Fifty work cycles at the reported 30-frame worker chop cadence.
    ## This is a derived Fast calibration; animation timing is not recovered.
  WoodPerChop* = 5'i32
  ChopSwingTicks* = ChopTicks div (WoodPerTrip div WoodPerChop)
    ## Each downstroke takes a full swing, including after a new order.
  WoodPerTree* = 100'i16
    ## A full tree supplies one worker load.
  DepositTicks* = wc1Ticks(80)
  MainMineGold* = 45_000'i32
  ExpansionMineGold* = 25_000'i32
  FoodCapMax* = 300'i32
  UnitsPerPlayer* = 300'i32
  DeathTicks* = 36'i32
    ## Ticks a corpse lingers before the unit is removed.
  RubbleTicks* = 48'i32

proc inMineExclusion*(x, y: int32, mineOrigin: Tile2,
    mineSize: Footprint): bool =
  ## Tests a tile center against the inclusive circular Town Hall exclusion.
  let
    dx = 2 * x.int64 + 1 - (2 * mineOrigin.x.int64 + mineSize.width)
    dy = 2 * y.int64 + 1 - (2 * mineOrigin.y.int64 + mineSize.depth)
    radius = 2 * TownHallMineRadius.int64
  if abs(dx) > radius or abs(dy) > radius:
    return false
  dx * dx + dy * dy <= radius * radius

## Movement and pathing

const
  OrthogonalCost* = 128'i32
  DiagonalCost* = 181'i32
    ## 181/128 is 1.4141, within 0.0001 of the square root of two.
  ShoveAfterTicks* = 5'i32
  SwapAfterTicks* = 10'i32
  RepathAfterTicks* = 36'i32
  AbandonAfterTicks* = 120'i32
  RepathCooldownTicks* = 60'i32
  ShortPathCooldownTicks* = 6'i32
  SoldierContactRiderSpeedPercent* = 50'i32
  SoldierContactSlowTicks* = 2 * TickRate
  AcquireStagger* = 3'i32
    ## Ticks between target sweeps for one idle unit. Sweeping every unit
    ## every tick is quadratic and dominates the simulation; an eighth of a
    ## second of reaction delay is invisible next to any attack cooldown.
  TowerStagger* = 2'i32
  MaxPathExpansions* = 3000
  PathBudgetPerPlayerTick* = 10
    ## Each player can start this many route searches per simulation tick.
  FieldsPerPlayer* = 8
  OccupiedTilePenalty* = 256'i32

proc diagonalStepTicks*(stepTicks: int32): int32 =
  ## Returns the tick cost of one diagonal step for a unit speed.
  int32((int64(stepTicks) * DiagonalCost + OrthogonalCost div 2) div
    OrthogonalCost)

## Pose the simulation publishes. Graphics maps it to clip names.

type
  AnimationSlot* = enum
    RunAnimation, IdleAnimation, DeathAnimation,
    AttackAnimation, AttackAlternateAnimation, VictoryAnimation

## Content fingerprint

proc contentHash*(): uint64 =
  ## Hashes every tuning value that can change how a match plays out.
  var hash = HashySeed
  hash.addHashy(MovingRiderRulesVersion)
  hash.addHashy(DefaultMapSize)
  hash.addHashy(TickRate)
  hash.addHashy(DecisionTicks)
  hash.addHashy(VisionTicks)
  hash.addHashy(MaxResearchLevel)
  hash.addHashy(ResearchDamagePerTier)
  hash.addHashy(ArcherDamagePerTier)
  hash.addHashy(SoldierTemperedEdgesTierTwoBonusTenths)
  hash.addHashy(ResearchArmorPerTier)
  hash.addHashy(int32(SoldierSwordReach))
  hash.addHashy(BuildingArmorLevels)
  hash.addHashy(CavalryResearchLevels)
  hash.addHashy(SpeedStepTicks)
  hash.addHashy(UnitMoveSpeedPercent)
  hash.addHashy(CatapultMinRangeTiles)
  hash.addHashy(int32(CatapultSplashRadius))
  hash.addHashy(int32(CatapultDodgeRadius))
  for kind in UnitKind:
    hash.addHashy(attackWindupTicks(kind))
    hash.addHashy(unitMoveRating(kind))
    hash.addHashy(unitMoveRating(kind, carrying = true))
    hash.addHashy(canDodgeCatapultShots(kind))
    hash.addHashy(unitMoveMilliTiles(kind))
    hash.addHashy(unitMoveMilliTiles(kind, carrying = true))
  for level in 1'i32 .. CavalryResearchLevels:
    hash.addHashy(unitMoveMilliTiles(KnightUnit, cavalryLevel = level))
  for kind in ResearchKind:
    hash.addHashy(kind.ord.int32)
    hash.addHashy(researchBuilding(kind).ord.int32)
    hash.addHashy(researchMaxLevel(kind))
    for level in 1'i32 .. researchMaxLevel(kind):
      let stats = researchStats(kind, level)
      hash.addHashy(stats.gold)
      hash.addHashy(stats.wood)
      hash.addHashy(stats.ticks)
  for spell in SpellKind:
    let stats = spellStats(spell)
    hash.addHashy(spell.ord.int32)
    hash.addHashy(stats.mana)
    hash.addHashy(stats.rangeTiles)
    hash.addHashy(stats.caster.ord.int32)
    hash.addHashy(stats.research.ord.int32)
  for player in 0 ..< FactionCount:
    for kind in UnitKind:
      let stats = UnitTable[player][kind]
      hash.addHashy(int32(player))
      hash.addHashy(int32(kind.ord))
      hash.addHashy(stats.gold)
      hash.addHashy(stats.wood)
      hash.addHashy(stats.trainTicks)
      hash.addHashy(stats.hp)
      hash.addHashy(stats.armorTenths)
      hash.addHashy(stats.piercingTenths)
      hash.addHashy(stats.basicTenths)
      hash.addHashy(stats.splash)
      hash.addHashy(stats.missPercent)
      hash.addHashy(stats.cooldownTicks)
      hash.addHashy(stats.rangeTiles)
      hash.addHashy(stats.sightTiles)
      hash.addHashy(stats.stepTicks)
      hash.addHashy(stats.food)
      hash.addHashy(int32(stats.trainedAt.ord))
      for required in BuildingKind:
        hash.addHashy(required in stats.requires)
  for kind in BuildingKind:
    let stats = BuildingTable[kind]
    hash.addHashy(int32(kind.ord))
    hash.addHashy(stats.gold)
    hash.addHashy(stats.wood)
    hash.addHashy(stats.buildTicks)
    hash.addHashy(stats.hp)
    hash.addHashy(stats.sightTiles)
    hash.addHashy(stats.footprint.width)
    hash.addHashy(stats.footprint.depth)
    hash.addHashy(stats.foodProvided)
    hash.addHashy(stats.damage)
    hash.addHashy(stats.cooldownTicks)
    hash.addHashy(stats.rangeTiles)
    hash.addHashy(stats.dropOffGold)
    hash.addHashy(stats.dropOffWood)
    for required in BuildingKind:
      hash.addHashy(required in stats.requires)
  for kind in TowerUpgrade:
    let stats = towerUpgradeStats(kind)
    hash.addHashy(kind.ord.int32)
    for value in [stats.gold, stats.wood, stats.ticks, stats.hp, stats.armor,
        stats.basic, stats.piercing, stats.splashDivisor, stats.damage,
        stats.splash, stats.cooldownTicks, stats.rangeTiles, stats.minRangeTiles]:
      hash.addHashy(value)
    for required in BuildingKind:
      hash.addHashy(required in stats.requires)
  for value in [
    Wc1FastTicksPerSecond,
    StartingGold, StartingWood, StartingPeons, GoldPerTrip, MineTicks,
    MinersPerMine, TownHallMineRadius, GeneratedMineGap,
    WoodPerTrip, ChopTicks, WoodPerChop,
    ChopSwingTicks, int32(WoodPerTree),
    DepositTicks,
    MainMineGold, ExpansionMineGold, FoodCapMax, UnitsPerPlayer, DeathTicks,
    RubbleTicks, OrthogonalCost, DiagonalCost, ShoveAfterTicks,
    SwapAfterTicks, RepathAfterTicks, AbandonAfterTicks,
    RepathCooldownTicks, ShortPathCooldownTicks, PathBudgetPerPlayerTick,
    OccupiedTilePenalty,
    AttackMissPercent, WorkerMoveRating, WorkerLoadedMoveRating,
    InfantryMoveRating, WorkerArmorLevels, WorkerRepairHp,
    WorkerRepairGold, WorkerRepairWood, WorkerRepairTicks, ConstructionInterruptTicks,
    CasterMaxMana, CasterStartingMana, CasterManaRegenTicks, WarlockManaRegenTicks,
    CasterAttackManaCost, SpellWindupTicks, CasterMoveRating, SummonDecayTicks, SummonDecayDamage,
    SkeletonMoveRating, SpiderMoveRating, RaiseDeadManaPerCorpse,
    SoldierContactRiderSpeedPercent, SoldierContactSlowTicks,
    FleshBindManaScale, FleshBindManaPerHpTenths, FleshBindMaxHeal,
    FleshBindCooldownTicks, FleshBindTargetCooldownTicks, FleshBindEffectTicks,
    DarkVisionRadius,
    CorpseDelayTicks, CorpseTicks, PoisonCloudRadius, PoisonCloudDamage,
    PoisonCloudIntervalTicks, PoisonCloudDurationTicks, PoisonCloudCooldownTicks
  ]:
    hash.addHashy(value)
  uint64(hash)
