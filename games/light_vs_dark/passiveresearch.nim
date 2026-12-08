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
    result.piercingTenths += ResearchDamagePerTier * levels[KeenflightArrows] * CombatStatScale
  if kind in {SoldierUnit, KnightUnit, ClericUnit, MageUnit}:
    result.basicTenths += ResearchDamagePerTier * levels[TemperedEdges] * CombatStatScale
  if kind == SoldierUnit and levels[TemperedEdges] >= 2:
    result.basicTenths += SoldierTemperedEdgesTierTwoBonusTenths

proc passiveMoveSpeed*(player: int32, kind: UnitKind,
    levels: array[ResearchKind, int32], carrying = false): Fixed =
  ## Applies the shared movement boost to base, cargo and upgraded travel.
  fixed(unitMoveMilliTiles(kind, carrying, levels[WindrunnerTraining])) /
    1000'i32 * UnitMoveSpeedPercent / 100'i32 / TickRate
