## Passive modifiers and scaled WC1 Fast travel speeds.
import fixxy, content

proc passiveUnitStats*(player: int32, kind: UnitKind,
    levels: array[ResearchKind, int32]): UnitStats =
  ## Applies completed upgrades, including WC1's two worker armor levels.
  result = unitOf(player, kind)
  let armorLevel =
    if kind == PeonUnit: min(WorkerArmorLevels, levels[RunedPlating])
    else: levels[RunedPlating]
  result.armorTenths += ResearchArmorPerTier * armorLevel * CombatStatScale
  if kind == ArcherUnit:
    result.piercingTenths += ArcherDamagePerTier * levels[KeenflightArrows] * CombatStatScale
  if kind in {SoldierUnit, KnightUnit, ClericUnit, MageUnit}:
    result.basicTenths += ResearchDamagePerTier * levels[TemperedEdges] * CombatStatScale
  if kind == SoldierUnit and levels[TemperedEdges] >= 2:
    result.basicTenths += SoldierTemperedEdgesTierTwoBonusTenths

proc passiveMoveSpeed*(player: int32, kind: UnitKind,
    levels: array[ResearchKind, int32], carrying = false): Fixed =
  ## Applies the shared movement boost to base, cargo and upgraded travel.
  fixed(unitMoveMilliTiles(kind, carrying, levels[WindrunnerTraining])) /
    1000'i32 * UnitMoveSpeedPercent / 100'i32 / TickRate

proc unitUpgradeKinds*(kind: UnitKind): seq[ResearchKind] =
  ## Lists the passive upgrades and spell unlocks that apply to this unit kind.
  case kind
  of PeonUnit, CatapultUnit, SummonUnit, SkeletonUnit, SpiderUnit:
    @[RunedPlating]
  of SoldierUnit:
    @[TemperedEdges, RunedPlating]
  of ArcherUnit:
    @[KeenflightArrows, RunedPlating]
  of KnightUnit:
    @[TemperedEdges, RunedPlating, WindrunnerTraining]
  of ClericUnit:
    @[TemperedEdges, RunedPlating,
      RaiseDeadResearch, DarkVisionResearch, FleshBindResearch]
  of MageUnit:
    @[TemperedEdges, RunedPlating,
      SpidersResearch, PoisonCloudResearch, DaemonResearch]

proc unitUpgradeApplies*(kind: UnitKind, research: ResearchKind): bool =
  ## Returns true when `research` affects or belongs to `kind`.
  research in unitUpgradeKinds(kind)
