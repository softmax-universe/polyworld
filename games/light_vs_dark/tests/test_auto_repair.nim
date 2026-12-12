## Idle workers automatically repair nearby damaged friendly buildings in range.
import constructionfixture, trafficfixture

proc fixture(): World =
  result = trafficFixture(0, "open").world
  result.players[0].gold = 500
  result.players[0].wood = 500

block idleWorkerAutoRepairsDamagedBuildingInRange:
  let
    w = fixture()
    farm = w.addFixtureBuilding(0, FarmBuilding, 18, 18)
    worker = w.spawnUnit(0, PeonUnit, tile2(22, 18))
  w.buildings[w.buildingIndex(farm)].hp = w.buildings[w.buildingIndex(farm)].maxHp - 40

  for tick in 0 ..< TickRate * 20:
    w.tickWorld(nil)
    if w.buildings[w.buildingIndex(farm)].hp == w.buildings[w.buildingIndex(farm)].maxHp and
        w.units[w.unitIndex(worker)].state == UnitIdle:
      break

  doAssert w.buildings[w.buildingIndex(farm)].hp == w.buildings[w.buildingIndex(farm)].maxHp
  doAssert w.units[w.unitIndex(worker)].state == UnitIdle

block idleWorkerIgnoresOutOfRangeEnemyHoldPositionAndUnaffordableRepairs:
  let
    w = fixture()
    farm = w.addFixtureBuilding(0, FarmBuilding, 18, 18)
    enemyFarm = w.addFixtureBuilding(1, FarmBuilding, 32, 18)
    farWorker = w.spawnUnit(0, PeonUnit, tile2(30, 30))
    holdWorker = w.spawnUnit(0, PeonUnit, tile2(21, 18))
    nearEnemyWorker = w.spawnUnit(0, PeonUnit, tile2(35, 18))
  w.buildings[w.buildingIndex(farm)].hp = w.buildings[w.buildingIndex(farm)].maxHp - 40
  w.buildings[w.buildingIndex(enemyFarm)].hp = w.buildings[w.buildingIndex(enemyFarm)].maxHp - 40
  doAssert w.applyHoldPosition(0, holdWorker, true)

  for tick in 0 ..< TickRate * 3:
    w.tickWorld(nil)

  doAssert w.units[w.unitIndex(farWorker)].state == UnitIdle
  doAssert w.units[w.unitIndex(holdWorker)].state == UnitIdle
  doAssert w.units[w.unitIndex(nearEnemyWorker)].state == UnitIdle
  doAssert w.buildings[w.buildingIndex(farm)].hp == w.buildings[w.buildingIndex(farm)].maxHp - 40
  doAssert w.buildings[w.buildingIndex(enemyFarm)].hp == w.buildings[w.buildingIndex(enemyFarm)].maxHp - 40

  # Without repair resources, an idle worker in range stays idle instead of looping.
  let brokeWorker = w.spawnUnit(0, PeonUnit, tile2(22, 18))
  w.players[0].gold = 0
  w.players[0].wood = 0
  for tick in 0 ..< TickRate * 2:
    w.tickWorld(nil)
  doAssert w.units[w.unitIndex(brokeWorker)].state == UnitIdle

echo "Idle worker auto-repair tests passed"
