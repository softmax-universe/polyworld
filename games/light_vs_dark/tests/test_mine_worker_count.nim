## Gold deposit worker counts reflect active miners for the owning player only.
import trafficfixture

block goldDepositWorkerCountTracksActiveMiners:
  let w = trafficFixture(0, "open").world
  let mine = w.buildings[w.buildingIndex(FirstMineId)]
  doAssert mine.kind == GoldMineBuilding

  # No workers mining -> 0 (nothing displayed).
  doAssert w.mineWorkerCount(mine.id, 0) == 0
  doAssert w.mineWorkerCount(mine.id, -1) == 0

  # Spawn 3 friendly workers and 1 enemy worker and send them to the same mine.
  let
    p0a = w.spawnUnit(0, PeonUnit, tile2(10, 10))
    p0b = w.spawnUnit(0, PeonUnit, tile2(11, 10))
    p0c = w.spawnUnit(0, PeonUnit, tile2(12, 10))
    p1a = w.spawnUnit(1, PeonUnit, tile2(13, 10))

  doAssert w.applyHarvest(0, p0a, mine.id, 0)
  doAssert w.applyHarvest(0, p0b, mine.id, 0)
  doAssert w.applyHarvest(0, p0c, mine.id, 0)
  doAssert w.applyHarvest(1, p1a, mine.id, 0)

  # Only player 0's workers are counted for player 0; observer (-1) sees all 4.
  doAssert w.mineWorkerCount(mine.id, 0) == 3
  doAssert w.mineWorkerCount(mine.id, 1) == 1
  doAssert w.mineWorkerCount(mine.id, -1) == 4

  # Count stays steady as workers walk to the mine, enter it, carry gold back, and deposit.
  var sawInMine, sawDropGold, sawDeposit = false
  for tick in 0 ..< TickRate * 90:
    w.tickWorld(nil)
    doAssert w.mineWorkerCount(mine.id, 0) == 3
    for id in [p0a, p0b, p0c]:
      let st = w.units[w.unitIndex(id)].state
      if st == UnitInMine: sawInMine = true
      elif st == UnitToDropGold: sawDropGold = true
      elif st in {UnitDepositGold, UnitInHall}: sawDeposit = true
    if sawInMine and sawDropGold and sawDeposit:
      break
  doAssert sawInMine and sawDropGold and sawDeposit

  # Reassigning a worker off gold immediately decrements the count.
  var moved = false
  for tick in 0 ..< TickRate * 10:
    if w.units[w.unitIndex(p0c)].state notin {UnitInMine, UnitInHall}:
      doAssert w.applyMove(0, p0c, 20, 20)
      moved = true
      break
    w.tickWorld(nil)
  doAssert moved
  doAssert w.mineWorkerCount(mine.id, 0) == 2

  # Only a witnessed depletion can clear the player's count.
  discard w.spawnUnit(0, PeonUnit, tile2(56, 40))
  w.buildings[w.buildingIndex(mine.id)].goldLeft = 0
  w.rebuildVision()
  doAssert w.buildingVisible(0, mine)
  doAssert w.mineWorkerCount(mine.id, 0) == 0

echo "Mine worker count tests passed"
