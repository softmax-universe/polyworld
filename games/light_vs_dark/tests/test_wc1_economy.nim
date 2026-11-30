import trafficfixture

type Fixture = object
  world: World
  worker: Unit
  hall, mill, tree: int32

proc fixture(): Fixture =
  ## Places a mill closer to a worker's tree than the starting Town Hall.
  let world = trafficFixture(0, "open").world
  result.world = world
  world.players[0].gold = 10000
  world.players[0].wood = 10000
  let workerId = world.spawnUnit(0, PeonUnit, tile2(19, 15))
  result.worker = world.units[world.unitIndex(workerId)]
  for building in world.buildings:
    if building.owner == 0 and building.kind == TownHallBuilding:
      result.hall = building.id
  doAssert world.applyBuild(
    0, workerId, LumberMillBuilding.ord.int32, 15, 15
  )
  for building in world.buildings.mitems:
    if building.owner == 0 and building.kind == LumberMillBuilding:
      result.mill = building.id
      building.state = BuildingComplete
      building.hp = building.maxHp
  doAssert result.hall != NoEntity and result.mill != NoEntity
  doAssert world.applyCancel(0, workerId)
  result.tree = world.map.tileIndex(20, 15)
  world.treeWood[result.tree] = WoodPerTree
  world.blocker[result.tree] = TreeBlocker
  world.rebuildVision()

proc finishDelivery(fixture: Fixture) =
  ## Runs normal walking and unloading until the worker's cargo is credited.
  for tick in 0 ..< TickRate * 60:
    fixture.world.tickWorld(nil)
    if fixture.worker.carryWood == 0 and fixture.worker.carryGold == 0:
      return
  doAssert false, "The worker did not deliver its cargo to the Town Hall"

proc livingHalls(world: World): int =
  ## Counts completed halls and unfinished living replacements for player zero.
  for building in world.buildings:
    if building.owner == 0 and building.kind == TownHallBuilding and
        building.hp > 0 and building.state != BuildingDying:
      inc result

block lumberMillRejectsBothResourcesWithoutChangingOrders:
  for wood in [false, true]:
    for append in [false, true]:
      let fixture = fixture()
      if wood:
        fixture.worker.carryWood = 100
      else:
        fixture.worker.carryGold = 100
      doAssert fixture.world.applyMove(0, fixture.worker.id, 18, 15)
      let before = Game(world: fixture.world).stateHash()
      doAssert not fixture.world.canDeposit(
        0, fixture.worker.id, fixture.mill
      )
      doAssert not fixture.world.applyDeposit(
        0, fixture.worker.id, fixture.mill, append
      )
      doAssert Game(world: fixture.world).stateHash() == before,
        "Rejected mill deliveries must preserve cargo, movement and queues"
      doAssert fixture.world.applyDeposit(
        0, fixture.worker.id, fixture.hall
      )
      fixture.finishDelivery()
      doAssert fixture.world.players[0].goldGathered ==
        (if wood: 0 else: 100)
      doAssert fixture.world.players[0].woodGathered ==
        (if wood: 100 else: 0)

block fullTreeTakesTwentyTwoAndAHalfSecondsAndReturnsToHall:
  let
    fixture = fixture()
    world = fixture.world
    worker = fixture.worker
  doAssert world.nearestDropOff(0, worker.tile, true) == fixture.hall,
    "The closer mill must never be selected as a wood depot"
  doAssert world.applyHarvest(0, worker.id, fixture.tree, 1)
  for tick in 0 ..< TickRate * 2:
    world.tickWorld(nil)
    if worker.state == UnitChopping:
      break
  doAssert worker.state == UnitChopping
  let control = world.clone()
  for elapsed in 1 .. TickRate * 45 div 2:
    world.tickWorld(nil)
    control.tickWorld(nil)
    doAssert Game(world: world).stateHash() ==
      Game(world: control).stateHash(),
      "Harvest timing must remain deterministic through a cloned state"
    if elapsed < TickRate * 45 div 2:
      doAssert worker.state == UnitChopping
      doAssert worker.carryWood == 0
      doAssert world.treeWood[fixture.tree] == 100
    doAssert world.players[0].woodGathered == 0,
      "Chopping must not credit wood before a delivery"
  doAssert worker.carryWood == 100
  doAssert worker.state == UnitToDropWood
  doAssert worker.targetId == fixture.hall
  doAssert world.treeWood[fixture.tree] == 0
  doAssert world.blocker[fixture.tree] != TreeBlocker
  doAssert world.applyMove(0, worker.id, 10, 10, append = true)
  fixture.finishDelivery()
  doAssert world.players[0].woodGathered == 100
  for tick in 0 ..< TickRate * 20:
    world.tickWorld(nil)
    if worker.state == UnitIdle:
      break
  doAssert worker.tile == tile2(10, 10)
  doAssert world.players[0].woodGathered == 100

block miningTakesOneAndAQuarterSeconds:
  let
    world = trafficFixture(0, "miners").world
    workerId = world.spawnUnit(0, PeonUnit, tile2(56, 40))
    worker = world.units[world.unitIndex(workerId)]
    mineIndex = world.buildingIndex(FirstMineId)
    initialGold = world.buildings[mineIndex].goldLeft
  doAssert world.applyHarvest(0, workerId, FirstMineId, 0)
  world.tickWorld(nil)
  doAssert worker.state == UnitInMine
  for elapsed in 1 .. TickRate * 5 div 4:
    world.tickWorld(nil)
    if elapsed < TickRate * 5 div 4:
      doAssert worker.state == UnitInMine
      doAssert worker.carryGold == 0
      doAssert world.buildings[mineIndex].goldLeft == initialGold
    doAssert world.players[0].goldGathered == 0
  doAssert worker.state == UnitToDropGold
  doAssert worker.carryGold == 100
  doAssert world.buildings[mineIndex].goldLeft == initialGold - 100
  doAssert world.buildings[mineIndex].minersInside == 0
  let fixture = Fixture(world: world, worker: worker)
  fixture.finishDelivery()
  doAssert world.players[0].goldGathered == 100

block missingHallDoesNotFallBackToMillOrLoseCargo:
  let
    fixture = fixture()
    world = fixture.world
    hallIndex = world.buildingIndex(fixture.hall)
  world.buildings[hallIndex].state = BuildingDying
  world.buildings[hallIndex].hp = 0
  fixture.worker.carryWood = 100
  doAssert world.nearestDropOff(0, fixture.worker.tile, true) == NoEntity
  doAssert world.applyHarvest(0, fixture.worker.id, fixture.tree, 1)
  doAssert fixture.worker.carryWood == 100
  doAssert world.players[0].woodGathered == 0
  doAssert fixture.worker.state == UnitIdle
  doAssert fixture.worker.orderFailed

block aLivingHallPreventsAnotherHall:
  let
    fixture = fixture()
    world = fixture.world
    before = Game(world: world).stateHash()
  doAssert not world.canFoundTownHall(0)
  doAssert not world.canBuild(0, TownHallBuilding)
  doAssert not world.canPlace(
    0, TownHallBuilding, 30, 30, fixture.worker.id
  )
  doAssert not world.canQueueBuild(
    0, fixture.worker.id, TownHallBuilding.ord.int32, 30, 30
  )
  for append in [false, true]:
    doAssert not world.applyBuild(
      0, fixture.worker.id, TownHallBuilding.ord.int32, 30, 30, append
    )
  doAssert Game(world: world).stateHash() == before,
    "Town Hall refusals must not charge resources or change queued orders"

block aReplacementSitePreventsDuplicatesAndCanChangeBuilders:
  let
    fixture = fixture()
    world = fixture.world
    secondWorker = world.spawnUnit(0, PeonUnit, tile2(29, 30))
  world.damageEntity(fixture.hall, 100000)
  doAssert world.livingHalls() == 0
  doAssert world.canFoundTownHall(0)
  doAssert world.canBuild(0, TownHallBuilding)
  doAssert world.canPlace(
    0, TownHallBuilding, 30, 30, fixture.worker.id
  )
  doAssert world.applyBuild(
    0, fixture.worker.id, TownHallBuilding.ord.int32, 30, 30
  )
  let
    replacement = world.buildings[^1].id
    paidGold = world.players[0].gold
    paidWood = world.players[0].wood
    before = Game(world: world).stateHash()
  doAssert world.livingHalls() == 1
  doAssert not world.canFoundTownHall(0)
  doAssert not world.canBuild(0, TownHallBuilding)
  doAssert not world.canQueueBuild(
    0, secondWorker, TownHallBuilding.ord.int32, 37, 30
  )
  for append in [false, true]:
    doAssert not world.applyBuild(
      0, secondWorker, TownHallBuilding.ord.int32, 37, 30, append
    )
  doAssert Game(world: world).stateHash() == before
  doAssert world.applyCancel(0, fixture.worker.id)
  doAssert world.canQueueBuild(
    0, secondWorker, TownHallBuilding.ord.int32, 30, 30
  )
  doAssert world.applyBuild(
    0, secondWorker, TownHallBuilding.ord.int32, 30, 30
  )
  doAssert world.units[world.unitIndex(secondWorker)].targetId == replacement
  doAssert world.livingHalls() == 1
  doAssert world.players[0].gold == paidGold
  doAssert world.players[0].wood == paidWood

block competingQueuedReplacementsAreRevalidatedBeforeStarting:
  let
    fixture = fixture()
    world = fixture.world
    secondWorker = world.spawnUnit(0, PeonUnit, tile2(36, 30))
  world.damageEntity(fixture.hall, 100000)
  let
    initialGold = world.players[0].gold
    initialWood = world.players[0].wood
    price = BuildingTable[TownHallBuilding]
  doAssert world.applyBuild(
    0, fixture.worker.id, TownHallBuilding.ord.int32, 30, 30, true
  )
  doAssert world.applyBuild(
    0, secondWorker, TownHallBuilding.ord.int32, 37, 30, true
  )
  doAssert world.livingHalls() == 0
  for tick in 0 ..< 10:
    world.tickWorld(nil)
    doAssert world.livingHalls() == 1,
      "Queued replacement plans must never start two living Town Halls"
  doAssert world.units[world.unitIndex(secondWorker)].orderQueue.len == 0
  doAssert world.players[0].gold == initialGold - price.gold
  doAssert world.players[0].wood == initialWood - price.wood

echo "WC1 loads, harvest timing and Town Hall-only delivery passed"
