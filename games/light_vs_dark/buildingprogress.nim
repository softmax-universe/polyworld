## The one timed job a building is running, as shown by its progress bars.
import chroma
import content, sim

type
  BuildingWork* = enum
    NoBuildingWork
    ConstructionWork
    TowerUpgradeWork
    ResearchWork
    TrainingWork

  BuildingProgress* = object
    work*: BuildingWork
    done*, total*: int32

const
  ConstructionBarColor* = rgbx(244, 217, 137, 255)
  CannonUpgradeBarColor* = rgbx(249, 170, 107, 255)
  TrainingBarColor* = rgbx(84, 214, 232, 255)
  ResearchBarColor* = rgbx(190, 132, 255, 255)

proc progress(work: BuildingWork, remaining, total: int32): BuildingProgress =
  ## Counts elapsed ticks, treating an instant job as already complete.
  let whole = max(total, 1'i32)
  BuildingProgress(work: work, total: whole,
    done: clamp(whole - remaining, 0'i32, whole))

proc buildingProgress*(building: Building): BuildingProgress =
  ## The simulation runs at most one of these jobs in a building at a time.
  if building.hp <= 0 or building.state == BuildingDying:
    return
  if building.state == BuildingUnderConstruction:
    return progress(ConstructionWork, building.buildTicks, building.buildTotal)
  if building.towerUpgradeTicks > 0:
    return progress(TowerUpgradeWork, building.towerUpgradeTicks,
      building.towerUpgradeTotal)
  if building.researchTicks > 0:
    return progress(ResearchWork, building.researchTicks,
      building.researchTotal)
  if building.queueLength > 0 and building.queue[0] > 0 and
      building.queueFunding[0] != TrainingWaiting:
    # Only the front of the queue trains; a blocked spawn stays full.
    let kind = UnitKind(building.queue[0] - 1)
    return progress(TrainingWork, building.trainTicks,
      unitOf(building.owner, kind).trainTicks)

proc progressBarColor*(building: Building, work: BuildingWork): ColorRGBX =
  ## Training and research get their own colours; building work stays gold.
  case work
  of TrainingWork: TrainingBarColor
  of ResearchWork: ResearchBarColor
  of TowerUpgradeWork:
    if building.towerUpgradeTarget == CannonTowerUpgrade: CannonUpgradeBarColor
    else: ConstructionBarColor
  of ConstructionWork, NoBuildingWork: ConstructionBarColor
