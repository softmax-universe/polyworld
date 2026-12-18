## Queued construction waits, adoption, capacity, and resource previews.
import constructionfixture, trafficfixture, ../[controls, replays]

proc buildingWorld(): World =
  ## Creates an open arena with ample construction resources.
  result = trafficFixture(0, "open").world
  result.players[0].gold = 10000
  result.players[0].wood = 10000

proc peon(w: World, x = 20'i32, y = 20'i32): Unit =
  ## Adds a builder away from the starting halls.
  let id = w.spawnUnit(0, PeonUnit, tile2(x, y))
  w.units[w.unitIndex(id)]

proc plan(w: World, unit: Unit, x, y: int32): bool =
  ## Issues a Shift-build for a farm.
  w.applyBuild(0, unit.id, FarmBuilding.ord.int32, x, y, append = true)

proc inFarmRange(unit: Unit, origin: Tile2): bool =
  constructionInRange(Building(origin: origin,
    footprint: BuildingTable[FarmBuilding].footprint), unit)

proc waitForSite(w: World, worker: Unit, origin: Tile2): Building =
  ## Waits for commitment and verifies which worker actually reached the site.
  for tick in 0 ..< 60 * TickRate:
    for site in w.buildings:
      if site.kind == FarmBuilding and site.origin == origin and site.hp > 0:
        doAssert site.builderId == worker.id and constructionInRange(site, worker)
        return site
    w.tickWorld(nil)
  doAssert false, "Builder never founded the planned farm"

proc finishConstruction(w: World, id: int32) =
  ## Finishes a real construction job within its remaining active duration.
  let limit = w.buildings[w.buildingIndex(id)].buildTicks + TickRate * 20
  for tick in 0 ..< limit:
    if w.buildings[w.buildingIndex(id)].state == BuildingComplete:
      return
    w.tickWorld(nil)
  doAssert w.buildings[w.buildingIndex(id)].state == BuildingComplete

block wc1DurabilityFollowsStartingAndConstructedBuildings:
  for (kind, health) in [
    (TownHallBuilding, 2500'i32),
    (StablesBuilding, 500'i32),
    (BlacksmithBuilding, 800'i32)
  ]:
    let
      w = buildingWorld()
      unit = w.peon(40, 30)
    for building in w.buildings:
      if building.kind == TownHallBuilding:
        doAssert building.hp == 2500 and building.maxHp == 2500
        if kind == TownHallBuilding and building.owner == 0:
          w.damageEntity(building.id, building.hp)
    if kind in {StablesBuilding, BlacksmithBuilding}:
      doAssert w.applyBuild(0, unit.id, BarracksBuilding.ord.int32, 40, 30)
      w.finishConstruction(unit.targetId)
    w.place(unit, tile2(40, 34))
    doAssert w.applyBuild(0, unit.id, kind.ord.int32, 40, 34)
    let id = unit.targetId
    var index = w.buildingIndex(id)
    doAssert w.buildings[index].hp == 1
    doAssert w.buildings[index].maxHp == health
    for tick in 0 ..< w.buildings[index].buildTotal div 2:
      w.tickWorld(nil)
    index = w.buildingIndex(id)
    doAssert w.buildings[index].state == BuildingUnderConstruction
    doAssert w.buildings[index].hp > 1 and w.buildings[index].hp < health
    doAssert w.buildings[index].maxHp == health
    w.finishConstruction(id)
    index = w.buildingIndex(id)
    doAssert w.buildings[index].hp == health
    doAssert w.buildings[index].maxHp == health
    w.damageEntity(id, health - 1)
    doAssert w.buildings[index].hp == 1
    doAssert w.buildings[index].state == BuildingComplete
    doAssert w.buildings[index].maxHp == health
    w.damageEntity(id, 1)
    doAssert w.buildings[index].state == BuildingDying

block constructionDamagePersists:
  let
    w = buildingWorld()
    worker = w.peon(40, 30)
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord.int32, 40, 30)
  let
    id = worker.targetId
    index = w.buildingIndex(id)
    maxHp = w.buildings[index].maxHp
    total = w.buildings[index].buildTotal
    undamaged = w.clone()
  var damage = 0'i32
  for elapsed in 0 ..< total:
    if elapsed in [total div 2, total - 1]:
      doAssert w.buildings[index].state == BuildingUnderConstruction
      let hit = maxHp div 4
      w.damageEntity(id, hit, 1)
      damage += hit
      # Compare the buildings at equal construction progress.
      for _ in 1 ..< ConstructionInterruptTicks:
        w.tickWorld(nil)
        doAssert w.buildings[index].buildTicks == undamaged.buildings[index].buildTicks
    w.tickWorld(nil)
    undamaged.tickWorld(nil)
    doAssert w.buildings[index].hp == undamaged.buildings[index].hp - damage
  doAssert w.buildings[index].state == BuildingComplete
  doAssert w.buildings[index].hp == maxHp div 2
  doAssert w.canRepair(0, worker.id, id)

block temporaryOccupancyWaitsButStaticObstructionsSkip:
  let
    w = buildingWorld()
    unit = w.peon()
    buildingsBefore = w.buildings.len
  doAssert w.plan(unit, 24, 20)
  w.diplomacy = initDiplomacy(2, DiplomacySettings(teams: @[0'i32, 0'i32]))
  let blockerId = w.spawnUnit(1, PeonUnit, tile2(24, 20))
  let blocker = w.units[w.unitIndex(blockerId)]
  for tick in 0 ..< TickRate * 5: w.tickWorld(nil)
  doAssert unit.inFarmRange(tile2(24, 20))
  doAssert w.buildings.len == buildingsBefore
  w.place(blocker, tile2(24, 24))
  discard w.waitForSite(unit, tile2(24, 20))
  doAssert w.buildings.len == buildingsBefore + 1
  doAssert unit.orderQueue.len == 0
  doAssert w.applyCancel(0, unit.id)
  let
    gold = w.players[0].gold
    wood = w.players[0].wood
  doAssert w.applyMove(0, unit.id, 21, 20)
  doAssert w.plan(unit, 28, 20)
  doAssert w.applyMove(0, unit.id, 16, 20, append = true)
  w.blocker[w.map.tileIndex(28, 20)] = TreeBlocker
  for tick in 0 ..< TickRate * 20: w.tickWorld(nil)
  doAssert w.buildings.len == buildingsBefore + 1
  doAssert unit.orderQueue.len == 0 and unit.tile == tile2(16, 20)
  doAssert w.players[0].gold == gold and w.players[0].wood == wood

block queueCapacityOverlapAndThirdCoordinateHash:
  let
    w = buildingWorld()
    unit = w.peon(12, 12)
    other = w.peon(14, 12)
  doAssert w.applyMove(0, unit.id, 15, 12)
  doAssert w.plan(unit, 20, 20)
  doAssert not w.plan(other, 21, 20)
  let hashBefore = Game(world: w).stateHash()
  inc unit.orderQueue[0].third
  doAssert Game(world: w).stateHash() != hashBefore
  dec unit.orderQueue[0].third
  for index in 1 ..< MaxUnitOrders:
    doAssert w.plan(unit, 4 + (index.int32 mod 16) * 3,
      24 + (index.int32 div 16) * 3)
  doAssert unit.orderQueue.len == MaxUnitOrders
  doAssert not w.plan(unit, 54, 54)
  doAssert not w.applyMove(0, unit.id, -1, -1)
  doAssert unit.orderQueue.len == MaxUnitOrders
  doAssert w.applyCancel(0, unit.id)
  doAssert unit.orderQueue.len == 0

block queuedBuilderAdoptsStalledSiteWithoutPayingAgain:
  let
    w = buildingWorld()
    unit = w.peon()
    replacement = w.peon(20, 24)
  doAssert w.applyBuild(0, unit.id, FarmBuilding.ord.int32, 24, 20)
  doAssert not w.plan(replacement, 24, 20)
  let site = w.buildingIndex(w.waitForSite(unit, tile2(24, 20)).id)
  # Once in UnitBuilding, non-append move/work orders cannot pull the worker off.
  doAssert unit.state == UnitBuilding
  doAssert not w.applyMove(0, unit.id, 18, 20)
  doAssert not w.applyAttackMove(0, unit.id, 18, 20)
  doAssert not w.applyBuild(0, unit.id, FarmBuilding.ord.int32, 30, 20, append = false)
  # Shift-queued (append = true) orders still queue behind the active build.
  doAssert w.applyMove(0, unit.id, 18, 20, append = true)
  doAssert unit.state == UnitBuilding and unit.orderQueue.len == 1
  # Explicit Cancel Build pops the worker out while leaving the unfinished site standing.
  doAssert w.applyCancel(0, unit.id)
  doAssert unit.state == UnitIdle and w.buildings[site].state == BuildingUnderConstruction
  w.players[0].gold = 0
  w.players[0].wood = 0
  let buildingsBefore = w.buildings.len
  doAssert w.plan(replacement, 24, 20)
  for tick in 0 ..< TickRate * 30:
    w.tickWorld(nil)
    if w.buildings[site].state == BuildingComplete: break
  doAssert w.buildings[site].state == BuildingComplete
  doAssert w.buildings.len == buildingsBefore
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0

block unseenFoundationDoesNotCancelAnOpponentsGhostAtADistance:
  for append in [false, true]:
    let
      w = buildingWorld()
      origin = tile2(41, 30)
      distant = w.peon(17, 30)
      nearbyId = w.spawnUnit(1, PeonUnit, tile2(43, 30))
      cost = BuildingTable[FarmBuilding]
      startGold = w.players[0].gold
      startWood = w.players[0].wood
    w.rebuildVision()
    doAssert not w.visible(0, origin)
    if append:
      doAssert w.applyMove(0, distant.id, 19, 30)
    doAssert w.applyBuild(0, distant.id, FarmBuilding.ord.int32, origin.x, origin.y,
      append = append)
    w.players[1].gold = 0
    w.players[1].wood = cost.wood
    doAssert w.applyBuild(1, nearbyId, FarmBuilding.ord.int32, origin.x, origin.y,
      append = true)
    doAssert w.units[w.unitIndex(nearbyId)].hasBuildPlan
    w.players[1].gold = cost.gold
    w.tickWorld(nil)
    let siteId = w.units[w.unitIndex(nearbyId)].targetId
    doAssert w.hasBuilding(siteId) and not w.buildingVisible(0, w.buildings[w.buildingIndex(siteId)])

    var travelledUnderFog = false
    for tick in 0 ..< 40 * TickRate:
      w.tickWorld(nil)
      if not w.buildingVisible(0, w.buildings[w.buildingIndex(siteId)]):
        doAssert distant.hasBuildPlan or distant.orderQueue.len > 0,
          "A hidden enemy foundation cannot remove an active or queued ghost"
        if distant.hasBuildPlan and distant.tile.x > 20:
          travelledUnderFog = true
      if distant.orderFailed: break
    doAssert travelledUnderFog and distant.orderFailed and not distant.hasBuildPlan
    doAssert w.players[0].gold == startGold and w.players[0].wood == startWood

block alliesRevealBlockedPlansBeforeTheWorkerArrives:
  let
    w = newWorld(openTrafficMap(3), 10000, DiplomacySettings(teams: @[0'i32, 1, 0]))
    worker = w.peon(17, 32)
    buildingSite = tile2(37, 35)
    unitSite = tile2(49, 26)
    clearSite = tile2(24, 42)
    destination = tile2(26, 45)
    enemyBuilding = w.addFixtureBuilding(1, BarracksBuilding, 38, 35)
    enemy = w.spawnUnit(1, PeonUnit, tile2(50, 27))
    ally = w.spawnUnit(2, PeonUnit, tile2(20, 52))
    scout = w.units[w.unitIndex(ally)]
    before = w.buildings.len
    price = BuildingTable[FarmBuilding]
  w.players[0].gold = price.gold
  w.players[0].wood = price.wood
  w.rebuildVision()
  doAssert not w.buildingVisible(0, w.buildings[w.buildingIndex(enemyBuilding)])
  doAssert not w.unitVisible(0, w.units[w.unitIndex(enemy)])
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, buildingSite.x, buildingSite.y)
  doAssert w.plan(worker, unitSite.x, unitSite.y)
  doAssert w.plan(worker, clearSite.x, clearSite.y)
  doAssert w.applyMove(0, worker.id, destination.x, destination.y, append = true)
  for tick in 0 ..< TickRate:
    w.tickWorld(nil)
    doAssert worker.hasBuildPlan and worker.targetTile == buildingSite
    doAssert worker.orderQueue.len == 3
    doAssert w.players[0].gold == 0 and w.players[0].wood == 0

  # Only the allied scout sees the enemy on the last tile of the queued farm.
  w.place(scout, tile2(55, 27))
  w.tickWorld(nil)
  doAssert w.unitVisible(0, w.units[w.unitIndex(enemy)])
  doAssert worker.hasBuildPlan and worker.targetTile == buildingSite
  doAssert worker.orderQueue.len == 2
  doAssert worker.orderQueue[0].kind == ActionBuild and
    tile2(worker.orderQueue[0].second, worker.orderQueue[0].third) == clearSite
  doAssert worker.orderQueue[1].kind == ActionMove
  doAssert not w.plan(worker, unitSite.x, unitSite.y)

  # Seeing the far edge of the Barracks reveals the entire building, even
  # though every tile of the overlapping farm is still outside current sight.
  w.place(scout, tile2(47, 35))
  w.tickWorld(nil)
  doAssert w.buildingVisible(0, w.buildings[w.buildingIndex(enemyBuilding)])
  doAssert not w.visible(0, 38, 35) and not w.visible(0, 38, 36)
  doAssert not worker.inFarmRange(buildingSite)
  for ghost in worker.plannedBuilds:
    doAssert tile2(ghost.second, ghost.third) == clearSite
  doAssert not w.plan(worker, buildingSite.x, buildingSite.y)
  doAssert w.buildings.len == before
  # The revealed site frees the budget for the next unblocked plan.
  let site = w.waitForSite(worker, clearSite)
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  w.finishConstruction(site.id)
  for tick in 0 ..< 30 * TickRate:
    if worker.tile == destination and worker.state == UnitIdle: break
    w.tickWorld(nil)
  doAssert worker.tile == destination and worker.state == UnitIdle

block anEnemyLeavingUnseenNeverCancelsTheGhost:
  let
    w = buildingWorld()
    worker = w.peon(17, 30)
    origin = tile2(37, 30)
    scout = w.peon(35, 30)
  w.rebuildVision()
  doAssert w.visible(0, origin)
  w.place(scout, tile2(19, 21))
  let
    enemy = w.spawnUnit(1, PeonUnit, origin)
    blocker = w.units[w.unitIndex(enemy)]
    before = w.buildings.len
    startGold = w.players[0].gold
    startWood = w.players[0].wood
  w.rebuildVision()
  doAssert w.explored(0, origin.x, origin.y) and not w.unitVisible(0, blocker)
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, origin.x, origin.y)
  w.tickWorld(nil)
  doAssert worker.hasBuildPlan and not w.unitVisible(0, blocker)
  w.place(blocker, tile2(47, 40))
  for tick in 0 ..< TickRate:
    w.tickWorld(nil)
    doAssert worker.hasBuildPlan and w.buildings.len == before
  discard w.waitForSite(worker, origin)
  doAssert w.players[0].gold == startGold - BuildingTable[FarmBuilding].gold
  doAssert w.players[0].wood == startWood - BuildingTable[FarmBuilding].wood

block arrivalCannotRevealOrBuildOverAnOccludedBuilding:
  var map = openTrafficMap()
  for y in 27'i32 .. 34:
    map.heights[map.tileIndex(37, y)] = 100
  let
    w = newWorld(map, 10000)
    worker = w.peon(36, 30)
    origin = tile2(37, 30)
    enemy = w.addFixtureBuilding(1, FarmBuilding, 38, 30)
    price = BuildingTable[FarmBuilding]
    before = w.buildings.len
  w.players[0].gold = price.gold
  w.players[0].wood = price.wood
  w.rebuildVision()
  doAssert worker.inFarmRange(origin) and w.visible(0, origin)
  doAssert not w.buildingVisible(0, w.buildings[w.buildingIndex(enemy)])
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, origin.x, origin.y)
  for tick in 0 ..< TickRate:
    w.tickWorld(nil)
    doAssert worker.hasBuildPlan and w.buildings.len == before
    doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  discard w.spawnUnit(0, PeonUnit, tile2(45, 30))
  w.tickWorld(nil)
  doAssert w.buildingVisible(0, w.buildings[w.buildingIndex(enemy)])
  doAssert not worker.hasBuildPlan and w.buildings.len == before
  doAssert w.players[0].gold == price.gold and w.players[0].wood == price.wood

block humanDirectProductionBudgetIgnoresDeferredConstruction:
  let
    w = buildingWorld()
    game = Game(world: w)
    unit = w.peon()
    farm = BuildingTable[FarmBuilding]
  var hallId = NoEntity
  for building in w.buildings:
    if building.owner == 0 and building.kind == TownHallBuilding:
      hallId = building.id
  w.players[0].gold = farm.gold
  w.players[0].wood = farm.wood
  w.players[0].foodUsed = 1
  w.players[0].foodCap = 5
  clearPlayerCommands()
  queueBuild(0, unit.id, FarmBuilding.ord.int32, 24, 20, append = true)
  queueBuild(0, unit.id, FarmBuilding.ord.int32, 32, 20, append = true)
  game.flushPlayerCommands()
  doAssert unit.hasBuildPlan and unit.orderQueue.len == 1
  doAssert w.purchaseShortfall(0, farm.gold, farm.wood) ==
    (0'i64, 0'i64)
  doAssert w.selectedProducer(0, [hallId], PeonUnit) == hallId
  doAssert w.queueSelectedTrain(0, [hallId], PeonUnit)
  doAssert w.selectedProducer(0, [hallId], PeonUnit) == NoEntity
  clearPlayerCommands()

block consecutiveDeferredBuildingsPayAtTheFoundation:
  for shiftFirst in [false, true]:
    let
      w = buildingWorld()
      worker = w.peon()
      price = BuildingTable[FarmBuilding]
      sites = [tile2(32, 20), tile2(44, 20), tile2(48, 30)]
      before = w.buildings.len
    w.players[0].gold = 3 * price.gold
    w.players[0].wood = 3 * price.wood
    doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, sites[0].x, sites[0].y, shiftFirst)
    doAssert worker.hasBuildPlan and worker.orderQueue.len == 0
    let initialBalance = if shiftFirst: 3'i32 else: 2'i32
    doAssert w.players[0].gold == initialBalance * price.gold
    doAssert w.players[0].wood == initialBalance * price.wood
    for origin in sites[1 .. ^1]:
      doAssert w.plan(worker, origin.x, origin.y)
    for index, origin in sites:
      let remaining = sites.high.int32 - index.int32
      doAssert worker.hasBuildPlan and worker.targetTile == origin
      doAssert worker.orderQueue.len == remaining
      doAssert not worker.inFarmRange(origin) and w.tileOpen(origin)
      doAssert w.buildings.len == before + index
      let balanceBeforeArrival = if index == 0 and not shiftFirst:
        remaining else: remaining + 1
      doAssert w.players[0].gold == balanceBeforeArrival * price.gold
      doAssert w.players[0].wood == balanceBeforeArrival * price.wood
      let
        foundation = w.waitForSite(worker, origin)
        site = w.buildingIndex(foundation.id)
        ticksLeft = foundation.buildTicks
      for tick in 0 ..< ticksLeft - 1:
        w.tickWorld(nil)
        doAssert w.buildings[site].state == BuildingUnderConstruction
        doAssert w.players[0].gold == remaining * price.gold
        doAssert w.players[0].wood == remaining * price.wood
      w.tickWorld(nil)
      doAssert w.buildings[site].state == BuildingComplete
    doAssert w.players[0].gold == 0 and w.players[0].wood == 0

block mixedQueueKeepsItsMovementOrdersAndPaysOnArrival:
  let
    w = buildingWorld()
    worker = w.peon()
    price = BuildingTable[FarmBuilding]
    first = tile2(32, 20)
    waypoint = tile2(33, 27)
    second = tile2(42, 28)
    before = w.buildings.len
  w.players[0].gold = price.gold * 2
  w.players[0].wood = price.wood * 2
  doAssert w.applyMove(0, worker.id, 24, 20)
  doAssert w.applyMove(0, worker.id, 24, 24, append = true)
  doAssert w.plan(worker, first.x, first.y)
  doAssert worker.state == UnitMoving and worker.goal == tile2(24, 20)
  doAssert worker.orderQueue.len == 2 and worker.orderQueue[0].kind == ActionMove
  doAssert w.players[0].gold == 2 * price.gold and w.players[0].wood == 2 * price.wood
  doAssert w.applyMove(0, worker.id, waypoint.x, waypoint.y, append = true)
  doAssert w.plan(worker, second.x, second.y)
  doAssert w.players[0].gold == 2 * price.gold and w.players[0].wood == 2 * price.wood
  let site = w.waitForSite(worker, first)
  doAssert w.players[0].gold == price.gold and w.players[0].wood == price.wood
  w.finishConstruction(site.id)
  doAssert w.players[0].gold == price.gold and w.players[0].wood == price.wood
  doAssert w.buildings.len == before + 1 and w.tileOpen(second)
  var visitedWaypoint = false
  for tick in 0 ..< TickRate * 60:
    w.tickWorld(nil)
    if worker.tile == waypoint: visitedWaypoint = true
    if w.buildings.len == before + 2: break
  doAssert visitedWaypoint and w.buildings.len == before + 2
  doAssert w.buildings[^1].origin == second
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0

block spottingABlockerRemovesAnUnpaidPlanWhileHarvesting:
  let
    w = buildingWorld()
    worker = w.peon()
    scout = w.peon(20, 32)
    enemy = w.spawnUnit(1, SoldierUnit, tile2(40, 36))
    tree = w.map.tileIndex(23, 20)
    barracks = BuildingTable[BarracksBuilding]
  w.blocker[tree] = TreeBlocker
  w.treeWood[tree] = WoodPerTree
  w.players[0].gold = barracks.gold
  w.players[0].wood = barracks.wood
  w.rebuildVision()
  doAssert not w.visible(0, 40, 36)
  doAssert w.applyHarvest(0, worker.id, tree, 1)
  doAssert w.applyBuild(0, worker.id, BarracksBuilding.ord, 39, 35, append = true)
  doAssert w.plan(worker, 30, 36)
  doAssert worker.state == UnitToTree and worker.orderQueue.len == 2
  doAssert w.players[0].gold == barracks.gold and w.players[0].wood == barracks.wood
  w.place(scout, tile2(44, 36))
  w.rebuildVision()
  doAssert w.unitVisible(0, w.units[w.unitIndex(enemy)])
  w.tickWorld(nil)
  doAssert worker.state in {UnitToTree, UnitChopping} and worker.orderQueue.len == 1
  doAssert worker.orderQueue[0].first == FarmBuilding.ord
  doAssert w.players[0].gold == barracks.gold and w.players[0].wood == barracks.wood

block unfundedSuccessorDoesNotChargeDuringTravel:
  let
    w = buildingWorld()
    worker = w.peon()
    origin = tile2(32, 20)
    price = BuildingTable[FarmBuilding]
  w.players[0].gold = 2 * price.gold
  w.players[0].wood = 2 * price.wood - 1
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 20, 20)
  let
    first = worker.targetId
    before = w.buildings.len
  doAssert w.plan(worker, origin.x, origin.y)
  w.finishConstruction(first)
  w.tickWorld(nil)
  doAssert worker.hasBuildPlan and worker.targetTile == origin
  doAssert w.players[0].gold == price.gold and w.players[0].wood == price.wood - 1
  inc w.players[0].wood
  w.tickWorld(nil)
  doAssert not worker.inFarmRange(origin)
  doAssert w.buildings.len == before and w.tileOpen(origin)
  doAssert w.players[0].gold == price.gold and w.players[0].wood == price.wood
  let site = w.waitForSite(worker, origin)
  doAssert site.state == BuildingUnderConstruction and not w.tileOpen(origin)
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  doAssert w.applyCancel(0, site.id)
  doAssert w.players[0].gold == price.gold and w.players[0].wood == price.wood
  doAssert not w.applyCancel(0, site.id)

block discardedOrdersOnlyRefundPrepaidConstruction:
  for directFirst in [false, true]:
    for killed in [false, true]:
      let
        w = buildingWorld()
        worker = w.peon()
        before = w.buildings.len
        price = BuildingTable[FarmBuilding]
      if not directFirst: doAssert w.applyMove(0, worker.id, 22, 20)
      doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 32, 20,
        append = not directFirst)
      doAssert w.plan(worker, 40, 20)
      let paid = int32(directFirst)
      doAssert w.players[0].gold == 10000 - paid * price.gold
      doAssert w.players[0].wood == 10000 - paid * price.wood
      if killed:
        w.damageEntity(worker.id, worker.hp)
      else:
        doAssert w.applyCancel(0, worker.id)
      doAssert w.players[0].gold == 10000 and w.players[0].wood == 10000
      for tick in 0 ..< TickRate * 20: w.tickWorld(nil)
      doAssert w.buildings.len == before and w.tileOpen(32, 20) and w.tileOpen(40, 20)
      doAssert w.players[0].gold == 10000 and w.players[0].wood == 10000

block replacingAPrepaidPlanChargesOnlyTheNewBuilding:
  let
    w = buildingWorld()
    worker = w.peon()
    farm = BuildingTable[FarmBuilding]
    barracks = BuildingTable[BarracksBuilding]
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 32, 20)
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 32, 20)
  doAssert w.players[0].gold == 10000 - farm.gold and w.players[0].wood == 10000 - farm.wood
  doAssert w.applyBuild(0, worker.id, BarracksBuilding.ord, 39, 20)
  doAssert w.players[0].gold == 10000 - barracks.gold and w.players[0].wood == 10000 - barracks.wood
  doAssert w.applyMove(0, worker.id, 18, 20)
  doAssert w.players[0].gold == 10000 and w.players[0].wood == 10000

block unfundedWorkersTravelAndCompeteForOneBudget:
  let
    w = buildingWorld()
    first = w.peon()
    second = w.peon(20, 25)
    sites = [tile2(32, 20), tile2(32, 25)]
    price = BuildingTable[FarmBuilding]
    before = w.buildings.len
  w.players[0].gold = 0
  w.players[0].wood = 0
  doAssert w.plan(first, 32, 20)
  doAssert w.plan(second, 32, 25)
  doAssert w.applyMove(0, second.id, 36, 25, append = true)
  for tick in 0 ..< 60 * TickRate:
    if first.inFarmRange(sites[0]) and second.inFarmRange(sites[1]): break
    doAssert w.buildings.len == before
    w.tickWorld(nil)
  doAssert first.inFarmRange(sites[0]) and second.inFarmRange(sites[1])
  let changed = w.clone()
  changed.units[changed.unitIndex(first.id)].pendingBuildKind = BarracksBuilding
  doAssert Game(world: changed).stateHash() != Game(world: w).stateHash(),
    "Waiting workers with different planned buildings must hash differently"
  # Gold alone cannot commit a site or cause a partial withdrawal.
  w.players[0].gold = price.gold
  w.players[0].wood = price.wood - 1
  for tick in 0 ..< TickRate:
    w.tickWorld(nil)
    doAssert w.buildings.len == before
    doAssert w.players[0].gold == price.gold and w.players[0].wood == price.wood - 1
  inc w.players[0].wood
  w.tickWorld(nil)
  doAssert w.buildings.len == before + 1
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  doAssert w.tileOpen(sites[0]) xor w.tileOpen(sites[1])
  w.players[0].gold = price.gold
  w.players[0].wood = price.wood
  w.tickWorld(nil)
  doAssert w.buildings.len == before + 2
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  doAssert not w.tileOpen(sites[0]) and not w.tileOpen(sites[1])
  for tick in 0 ..< price.buildTicks + 30 * TickRate:
    w.tickWorld(nil)
    if second.tile == tile2(36, 25) and second.state == UnitIdle: break
  doAssert second.tile == tile2(36, 25) and second.state == UnitIdle

block friendlyUnitsStepAsideForBuildingFoundation:
  let
    w = buildingWorld()
    worker = w.peon(20, 20)
    origin = tile2(26, 20)
    soldierId = w.spawnUnit(0, SoldierUnit, tile2(26, 20))
    archerId = w.spawnUnit(0, ArcherUnit, tile2(27, 21))
  # Can place a Tower even while own military units stand on the footprint.
  doAssert w.applyBuild(0, worker.id, TowerBuilding.ord.int32, origin.x, origin.y)
  var founded = false
  for tick in 0 ..< 60 * TickRate:
    for site in w.buildings:
      if site.kind == TowerBuilding and site.origin == origin and
          site.state == BuildingUnderConstruction:
        founded = true
        break
    if founded: break
    w.tickWorld(nil)
  doAssert founded, "Own military units must step aside so the Tower can be built"
  let soldier = w.units[w.unitIndex(soldierId)]
  let archer = w.units[w.unitIndex(archerId)]
  doAssert not covers(origin, BuildingTable[TowerBuilding].footprint,
    soldier.tile.x.int32, soldier.tile.y.int32)
  doAssert not covers(origin, BuildingTable[TowerBuilding].footprint,
    archer.tile.x.int32, archer.tile.y.int32)

echo "Build queue tests passed."
