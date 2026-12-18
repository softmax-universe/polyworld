## Enemy hits force the active builder outside and pause the paid foundation.
import std/unittest
import trafficfixture
import ../constructionpresentation

const PauseTicks = 5 * TickRate div 2

proc activeSite(): tuple[w: World, worker: Unit, site: int] =
  result.w = trafficFixture(0, "open").world
  let w = result.w
  w.players[0].gold = BuildingTable[FarmBuilding].gold
  w.players[0].wood = BuildingTable[FarmBuilding].wood
  let id = w.spawnUnit(0, PeonUnit, tile2(40, 30))
  result.worker = w.units[w.unitIndex(id)]
  doAssert w.applyBuild(0, id, FarmBuilding.ord.int32, 40, 30)
  result.site = w.buildings.high
  for _ in 0 ..< 2 * TickRate: w.tickWorld(nil)
  doAssert result.worker.state == UnitBuilding
  doAssert result.worker.constructionSiteId == w.buildings[result.site].id
  doAssert w.buildings[result.site].hp > 1

suite "Construction under attack":
  test "losing 1 HP to an enemy ejects the worker for 2.5 seconds":
    let
      (w, worker, site) = activeSite()
      before = w.buildings[site]
    require w.constructionPresentation(worker).active
    require w.applyMove(0, worker.id, 35, 30, append = true)
    w.damageEntity(before.id, 1, attacker = 1)
    check not w.constructionPresentation(worker).active
    check w.buildings[site].hp == before.hp - 1
    check worker.constructionSiteId == NoEntity
    check w.tileOpen(worker.tile)
    check adjacentToFootprint(before.origin, before.footprint, worker.tile.x, worker.tile.y)
    check not worker.isConstructionLocked
    for _ in 1 ..< PauseTicks:
      w.tickWorld(nil)
      check not worker.isConstructionLocked
      check w.buildings[site].buildTicks == before.buildTicks
      check w.buildings[site].hp == before.hp - 1
    w.tickWorld(nil)
    check worker.state == UnitBuilding
    check w.constructionPresentation(worker).active
    check w.buildings[site].buildTicks == before.buildTicks - 1
    check w.players[0].gold == 0 and w.players[0].wood == 0
    for _ in 1 ..< before.buildTicks: w.tickWorld(nil)
    check w.buildings[site].state == BuildingComplete
    w.tickWorld(nil)
    check worker.state == UnitMoving
    check worker.goal == tile2(35, 30)

  test "another hit restarts the pause and replacement orders cannot bypass it":
    let
      (w, worker, site) = activeSite()
      before = w.buildings[site]
      replacement = w.spawnUnit(0, PeonUnit, tile2(42, 30))
    w.damageEntity(before.id, 1, attacker = 1)
    for _ in 0 ..< TickRate: w.tickWorld(nil)
    w.damageEntity(before.id, 1, attacker = 1)
    require w.applyMove(0, worker.id, 34, 30)
    for _ in 1 ..< PauseTicks:
      require w.applyBuild(0, replacement, FarmBuilding.ord.int32, 40, 30)
      check not w.units[w.unitIndex(replacement)].isConstructionLocked
      w.tickWorld(nil)
      check w.buildings[site].buildTicks == before.buildTicks
    w.tickWorld(nil)
    check w.units[w.unitIndex(replacement)].state == UnitBuilding
    check w.buildings[site].builderId == replacement
    check w.buildings[site].buildTicks < before.buildTicks
    check worker.state != UnitBuilding

  test "a sealed foundation waits for a safe exit without building":
    let
      (w, worker, site) = activeSite()
      before = w.buildings[site]
    for y in 29'i32 .. 30 + before.footprint.depth:
      for x in 39'i32 .. 40 + before.footprint.width:
        if adjacentToFootprint(before.origin, before.footprint, x, y):
          w.blocker[w.map.tileIndex(x, y)] = TreeBlocker
    w.damageEntity(before.id, 1, attacker = 1)
    w.tickWorld(nil)
    check not worker.isConstructionLocked
    check worker.constructionSiteId == before.id
    check w.buildings[site].buildTicks == before.buildTicks
    w.blocker[w.map.tileIndex(39, 30)] = NoEntity
    w.tickWorld(nil)
    check worker.constructionSiteId == NoEntity
    check worker.tile == tile2(39, 30)
    check not worker.isConstructionLocked

  test "clones retain the interruption and peers hash its expiry":
    let (w, _, site) = activeSite()
    w.damageEntity(w.buildings[site].id, 1, attacker = 1)
    let copy = w.clone()
    check Game(world: w).stateHash() == Game(world: copy).stateHash()
    inc copy.buildings[site].constructionResumeTick
    check Game(world: w).stateHash() != Game(world: copy).stateHash()

  test "a soldier attacking the foundation interrupts the builder on impact":
    let
      (w, worker, site) = activeSite()
      soldier = w.spawnUnit(1, SoldierUnit, tile2(42, 30))
      workerHp = worker.hp
    w.rebuildVision()
    require w.applyAttack(1, soldier, w.buildings[site].id)
    for _ in 0 ..< TickRate * 5:
      w.tickWorld(nil)
      if w.damageEvents.len > 0: break
      check worker.state == UnitBuilding
    require w.damageEvents.len > 0
    check worker.hp == workerHp
    check w.buildings[site].state == BuildingUnderConstruction
    check not worker.isConstructionLocked
    check worker.constructionSiteId == NoEntity
    check w.tileOpen(worker.tile)

  test "zero damage and friendly splash leave the worker in place":
    let
      (w, worker, site) = activeSite()
      before = w.buildings[site]
    w.damageEntity(before.id, 0, attacker = 1)
    w.damageEntity(before.id, 1, attacker = 0, friendlyFire = true)
    check w.buildings[site].hp == before.hp - 1
    w.tickWorld(nil)
    check worker.state == UnitBuilding
    check worker.constructionSiteId == before.id
    check w.buildings[site].buildTicks == before.buildTicks - 1
