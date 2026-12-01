## Queued construction waits, adoption, capacity, and resource previews.
import trafficfixture, ../controls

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
  ## Appends a farm without starting construction immediately.
  w.applyBuild(0, unit.id, FarmBuilding.ord.int32, x, y, append = true)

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
  let blocker = w.peon(24, 20)
  for tick in 0 ..< TickRate: w.tickWorld(nil)
  doAssert unit.state == UnitIdle and unit.orderQueue.len == 1
  doAssert w.buildings.len == buildingsBefore
  w.place(blocker, tile2(24, 24))
  w.tickWorld(nil)
  doAssert w.buildings.len == buildingsBefore + 1
  doAssert unit.orderQueue.len == 0
  doAssert w.applyCancel(0, unit.id)
  doAssert w.plan(unit, 28, 20)
  doAssert w.applyMove(0, unit.id, 16, 20, append = true)
  w.blocker[w.map.tileIndex(28, 20)] = TreeBlocker
  w.players[0].gold = 0
  w.players[0].wood = 0
  for tick in 0 ..< TickRate * 10: w.tickWorld(nil)
  doAssert w.buildings.len == buildingsBefore + 1
  doAssert unit.orderQueue.len == 0 and unit.tile == tile2(16, 20)

block queueCapacityOverlapAndThirdCoordinateHash:
  let
    w = buildingWorld()
    unit = w.peon(12, 12)
    other = w.peon(14, 12)
  doAssert w.plan(unit, 20, 20)
  doAssert not w.plan(other, 21, 20)
  let hashBefore = Game(world: w).stateHash()
  inc unit.orderQueue[0].third
  doAssert Game(world: w).stateHash() != hashBefore
  dec unit.orderQueue[0].third
  for index in 1 ..< MaxUnitOrders:
    doAssert w.plan(unit, 20 + (index.int32 mod 8) * 4,
      20 + (index.int32 div 8) * 4)
  doAssert unit.orderQueue.len == MaxUnitOrders
  doAssert not w.plan(unit, 20, 40)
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
  let site = w.buildingIndex(unit.targetId)
  doAssert w.applyCancel(0, unit.id)
  w.players[0].gold = 0
  w.players[0].wood = 0
  let buildingsBefore = w.buildings.len
  doAssert w.plan(replacement, 24, 20)
  doAssert replacement.state == UnitIdle
  for tick in 0 ..< TickRate * 30:
    w.tickWorld(nil)
    if w.buildings[site].state == BuildingComplete: break
  doAssert w.buildings[site].state == BuildingComplete
  doAssert w.buildings.len == buildingsBefore
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0

block pendingPlansDoNotReserveProductionResources:
  let
    w = buildingWorld()
    unit = w.peon()
    stats = unitOf(0, PeonUnit)
  var hallId = NoEntity
  for building in w.buildings:
    if building.owner == 0 and building.kind == TownHallBuilding:
      hallId = building.id
  w.players[0].gold = stats.gold
  w.players[0].wood = stats.wood
  w.players[0].foodUsed = 1
  w.players[0].foodCap = 5
  clearPlayerCommands()
  doAssert w.selectedProducer(0, [hallId], PeonUnit) == hallId
  queueBuild(0, unit.id, FarmBuilding.ord.int32, 24, 20, append = true)
  doAssert w.selectedProducer(0, [hallId], PeonUnit) == hallId
  clearPlayerCommands()
  queueBuild(0, unit.id, FarmBuilding.ord.int32, 24, 20)
  doAssert w.selectedProducer(0, [hallId], PeonUnit) == NoEntity
  clearPlayerCommands()

echo "Build queue tests passed."
