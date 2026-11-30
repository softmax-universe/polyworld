## Passive modifiers and WC1 Fast travel speeds; casting belongs to the simulation.
import fixxy, content

proc passiveUnitStats*(player: int32, kind: UnitKind,
    levels: array[ResearchKind, int32]): UnitStats =
  ## Applies completed upgrades, including WC1's two worker armor levels.
  result = unitOf(player, kind)
  let armorLevel =
    if kind == PeonUnit: min(WorkerArmorLevels, levels[RunedPlating])
    else: levels[RunedPlating]
  result.armor += ResearchArmorPerTier * armorLevel
  if kind == ArcherUnit:
    result.piercing += ResearchDamagePerTier * levels[KeenflightArrows]
  if kind in {SoldierUnit, KnightUnit, ClericUnit, MageUnit}:
    result.basic += ResearchDamagePerTier * levels[TemperedEdges]

proc passiveMoveSpeed*(player: int32, kind: UnitKind,
    levels: array[ResearchKind, int32], carrying = false): Fixed =
  ## Preserves measured travel speeds without rounding to whole step ticks.
  fixed(unitMoveMilliTiles(kind, carrying, levels[WindrunnerTraining])) /
    1000'i32 / TickRate
