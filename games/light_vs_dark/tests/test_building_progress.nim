## Building progress bars read one job straight from simulation state.
import ../[buildingprogress, content, sim]

proc building(kind = BarracksBuilding): Building =
  Building(id: FirstBuildingId, owner: 0, kind: kind, hp: 100, maxHp: 100,
    state: BuildingComplete)

block idleAndDead:
  doAssert building().buildingProgress().work == NoBuildingWork
  var dead = building()
  dead.queue[0] = uint8(SoldierUnit.ord + 1)
  dead.queueLength = 1
  dead.hp = 0
  doAssert dead.buildingProgress().work == NoBuildingWork
  dead.hp = 100
  dead.state = BuildingDying
  doAssert dead.buildingProgress().work == NoBuildingWork
echo "Idle, destroyed and dying buildings show no job"

block training:
  let total = unitOf(0, SoldierUnit).trainTicks
  doAssert total > 2
  var barracks = building()
  barracks.queue[0] = uint8(SoldierUnit.ord + 1)
  barracks.queue[1] = uint8(ArcherUnit.ord + 1)
  barracks.queueLength = 2
  barracks.trainTicks = total
  var job = barracks.buildingProgress()
  doAssert job.work == TrainingWork
  doAssert job.done == 0 and job.total == total
  barracks.trainTicks = total - 2
  job = barracks.buildingProgress()
  doAssert job.done == 2 and job.total == total
  # A finished unit waiting for a free tile keeps a full bar.
  barracks.trainTicks = 0
  job = barracks.buildingProgress()
  doAssert job.done == total and job.total == total
  doAssert barracks.progressBarColor(job.work) == TrainingBarColor
echo "Training reports the front of the queue against its full training time"

block research:
  var smithy = building()
  smithy.researchTicks = 30
  smithy.researchTotal = 120
  let job = smithy.buildingProgress()
  doAssert job.work == ResearchWork
  doAssert job.done == 90 and job.total == 120
  doAssert smithy.progressBarColor(job.work) == ResearchBarColor
  doAssert ResearchBarColor != TrainingBarColor
echo "Research has its own colour, distinct from training"

block constructionAndTowers:
  var site = building()
  site.state = BuildingUnderConstruction
  site.buildTicks = 40
  site.buildTotal = 100
  # A queue cannot run on a site; construction is the only job shown.
  site.queue[0] = uint8(SoldierUnit.ord + 1)
  site.queueLength = 1
  var job = site.buildingProgress()
  doAssert job.work == ConstructionWork
  doAssert job.done == 60 and job.total == 100
  doAssert site.progressBarColor(job.work) == ConstructionBarColor
  var tower = building(TowerBuilding)
  tower.towerUpgradeTicks = 10
  tower.towerUpgradeTotal = 50
  tower.towerUpgradeTarget = CannonTowerUpgrade
  job = tower.buildingProgress()
  doAssert job.work == TowerUpgradeWork
  doAssert job.done == 40 and job.total == 50
  doAssert tower.progressBarColor(job.work) == CannonUpgradeBarColor
echo "Construction and tower upgrades keep their existing bars"

block instantJobs:
  var barracks = building()
  barracks.researchTicks = 1
  barracks.researchTotal = 0
  let job = barracks.buildingProgress()
  doAssert job.total == 1 and job.done == 0
echo "A zero-length job never divides by zero"
