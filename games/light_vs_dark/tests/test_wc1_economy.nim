import trafficfixture, constructionfixture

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
  result.mill = world.addFixtureBuilding(0, LumberMillBuilding, 15, 15)
  doAssert result.hall != NoEntity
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
  doAssert false, "The worker did not deliver its cargo"

proc startChopping(fixture: Fixture) =
  ## Uses the normal harvest order from a tile beside the tree.
  doAssert fixture.world.applyHarvest(0, fixture.worker.id, fixture.tree, 1)
  for tick in 0 ..< TickRate * 2:
    fixture.world.tickWorld(nil)
    if fixture.worker.state == UnitChopping:
      return
  doAssert false, "The worker did not start chopping"

proc livingHalls(world: World): int =
  ## Counts completed halls and unfinished living sites for player zero.
  for building in world.buildings:
    if building.owner == 0 and building.kind == TownHallBuilding and
        building.hp > 0 and building.state != BuildingDying:
      inc result

block lumberMillAcceptsOnlyWood:
  for wood in [false, true]:
    for append in [false, true]:
      let fixture = fixture()
      if wood:
        fixture.worker.carryWood = 100
      else:
        fixture.worker.carryGold = 100
      doAssert fixture.world.applyMove(0, fixture.worker.id, 18, 15)
      let before = Game(world: fixture.world).stateHash()
      doAssert fixture.world.canDeposit(
        0, fixture.worker.id, fixture.mill
      ) == wood
      doAssert fixture.world.applyDeposit(
        0, fixture.worker.id, fixture.mill, append
      ) == wood
      if not wood:
        doAssert Game(world: fixture.world).stateHash() == before,
          "Rejected mill deliveries must preserve cargo, movement and queues"
        doAssert fixture.world.applyDeposit(
          0, fixture.worker.id, fixture.hall
        )
      fixture.finishDelivery()
      doAssert fixture.worker.targetId ==
        (if wood: fixture.mill else: fixture.hall)
      doAssert fixture.world.players[0].goldGathered ==
        (if wood: 0 else: 100)
      doAssert fixture.world.players[0].woodGathered ==
        (if wood: 100 else: 0)

block switchingResourcesDiscardsCargoOnlyWhenWorkStarts:
  for toTree in [false, true]:
    for queued in [false, true]:
      let
        f = fixture()
        w = f.world
        worker = f.worker
        start = if toTree: tile2(20, 11) else: tile2(53, 40)
        target = if toTree: f.tree else: FirstMineId
        travelling = if toTree: UnitToTree else: UnitToMine
        working = if toTree: UnitChopping else: UnitInMine
        stock = (w.players[0].gold, w.players[0].wood)
      w.place(worker, start)
      if toTree: worker.carryGold = GoldPerTrip
      else: worker.carryWood = WoodPerTrip
      let cargo = (worker.carryGold, worker.carryWood)
      if queued:
        doAssert w.applyMove(0, worker.id, start.x, start.y)
      doAssert w.applyHarvest(0, worker.id, target, int32(toTree), append = queued)
      doAssert (worker.carryGold, worker.carryWood) == cargo
      if queued: doAssert worker.orderQueue.len == 1
      var walked = false
      for tick in 0 ..< TickRate * 10:
        w.tickWorld(nil)
        if worker.state == working: break
        doAssert (worker.carryGold, worker.carryWood) == cargo
        if worker.state == travelling and not walked:
          walked = true
          let stopped = w.clone()
          doAssert stopped.applyCancel(0, worker.id)
          stopped.tickWorld(nil)
          let idle = stopped.units[stopped.unitIndex(worker.id)]
          doAssert idle.state == UnitIdle and (idle.carryGold, idle.carryWood) == cargo
      doAssert walked and worker.state == working
      doAssert worker.carryWood == 0
      doAssert worker.carryGold == (if toTree: 0 else: GoldPerTrip)
      doAssert (w.players[0].gold, w.players[0].wood) == stock
      doAssert w.players[0].goldGathered == 0 and w.players[0].woodGathered == 0

block waitingForMineKeepsPartialWood:
  let
    w = trafficFixture(0, "miners").world
    first = w.spawnUnit(0, PeonUnit, tile2(56, 39))
    second = w.spawnUnit(0, PeonUnit, tile2(56, 41))
    worker = w.units[w.unitIndex(second)]
  doAssert w.applyHarvest(0, first, FirstMineId, 0)
  w.tickWorld(nil)
  doAssert w.units[w.unitIndex(first)].state == UnitInMine
  worker.carryWood = WoodPerChop
  doAssert w.applyHarvest(0, second, FirstMineId, 0)
  w.tickWorld(nil)
  doAssert worker.state == UnitToMine and worker.carryWood == WoodPerChop
  let depleted = w.clone()
  depleted.buildings[depleted.buildingIndex(FirstMineId)].goldLeft = 0
  depleted.tickWorld(nil)
  let waiting = depleted.units[depleted.unitIndex(second)]
  doAssert waiting.state == UnitIdle and waiting.carryWood == WoodPerChop
  for tick in 0 ..< MineTicks + 1:
    if worker.state == UnitInMine: break
    doAssert worker.carryWood == WoodPerChop
    w.tickWorld(nil)
  doAssert worker.state == UnitInMine and worker.carryWood == 0
  doAssert w.players[0].woodGathered == 0

block depletedTreeKeepsCarriedGold:
  let f = fixture()
  f.worker.carryGold = GoldPerTrip
  doAssert f.world.applyHarvest(0, f.worker.id, f.tree, 1)
  f.world.treeWood[f.tree] = 0
  f.world.tickWorld(nil)
  doAssert f.worker.state == UnitIdle and f.worker.carryGold == GoldPerTrip

block depositBeforeSwitchingSavesTheLoad:
  for toTree in [false, true]:
    let
      f = fixture()
      w = f.world
      worker = f.worker
      target = if toTree: f.tree else: FirstMineId
      depot = if toTree: f.hall else: f.mill
      travelling = if toTree: UnitToTree else: UnitToMine
    if toTree: worker.carryGold = GoldPerTrip
    else: worker.carryWood = WoodPerChop
    let cargo = (worker.carryGold.int64, worker.carryWood.int64)
    doAssert w.applyDeposit(0, worker.id, depot)
    doAssert w.applyHarvest(0, worker.id, target, int32(toTree), append = true)
    for tick in 0 ..< TickRate * 40:
      w.tickWorld(nil)
      if worker.state == travelling: break
    doAssert worker.state == travelling
    doAssert worker.carryGold == 0 and worker.carryWood == 0
    doAssert (w.players[0].goldGathered, w.players[0].woodGathered) == cargo

block choppingUsesFastReferenceTimingAndReturnsToCloserMill:
  let
    fixture = fixture()
    world = fixture.world
    worker = fixture.worker
    expectedChopTicks = wc1Ticks(50 * 30)
  doAssert ChopTicks == expectedChopTicks
  doAssert ChopSwingTicks == 36
  doAssert ChopSwingTicks * (WoodPerTrip div WoodPerChop) == ChopTicks
  doAssert world.nearestDropOff(0, worker.tile, true) == fixture.mill,
    "Automatic wood trips must prefer the closer mill"
  fixture.startChopping()
  let repeated = world.clone()
  for elapsed in 1 .. expectedChopTicks:
    doAssert repeated.applyHarvest(0, worker.id, fixture.tree, 1)
    world.tickWorld(nil)
    repeated.tickWorld(nil)
    doAssert Game(world: world).stateHash() ==
      Game(world: repeated).stateHash(),
      "Reissuing harvest every tick must neither accelerate nor interrupt a swing"
    let gathered = (elapsed div ChopSwingTicks) * WoodPerChop
    doAssert worker.carryWood == gathered
    doAssert world.treeWood[fixture.tree].int32 == WoodPerTree.int32 - gathered
    if elapsed < expectedChopTicks:
      doAssert worker.state == UnitChopping
    doAssert world.players[0].woodGathered == 0,
      "Chopping must not credit wood before a delivery"
  doAssert worker.carryWood == 100
  doAssert worker.state == UnitToDropWood
  doAssert worker.targetId == fixture.mill
  doAssert world.treeWood[fixture.tree] == 0
  doAssert world.blocker[fixture.tree] != TreeBlocker
  doAssert world.applyMove(0, worker.id, 10, 10, append = true)
  fixture.finishDelivery()
  doAssert world.players[0].woodGathered == 100
  for tick in 0 ..< TickRate * 20:
    world.tickWorld(nil)
    if worker.state == UnitIdle and worker.orderQueue.len == 0:
      break
  doAssert worker.tile == tile2(10, 10)
  doAssert world.players[0].woodGathered == 100

block interruptedSwingRequiresAFullRestart:
  for switchTree in [false, true]:
    let
      fixture = fixture()
      world = fixture.world
      worker = fixture.worker
      other = world.map.tileIndex(20, 16)
    world.treeWood[other] = WoodPerTree
    world.blocker[other] = TreeBlocker
    fixture.startChopping()
    for tick in 1 ..< 2 * ChopSwingTicks:
      world.tickWorld(nil)
    doAssert worker.carryWood == WoodPerChop
    if switchTree:
      doAssert world.applyHarvest(0, worker.id, other, 1)
    else:
      doAssert world.applyCancel(0, worker.id)
      doAssert world.applyHarvest(0, worker.id, fixture.tree, 1)
    world.tickWorld(nil) # Arrive beside the selected tree.
    doAssert worker.state == UnitChopping
    for tick in 1 ..< ChopSwingTicks:
      world.tickWorld(nil)
    doAssert worker.carryWood == WoodPerChop
    doAssert world.treeWood[fixture.tree].int32 == WoodPerTree.int32 - WoodPerChop
    doAssert world.treeWood[other] == WoodPerTree
    world.tickWorld(nil)
    doAssert worker.carryWood == 2 * WoodPerChop
    let lastTree = if switchTree: other else: fixture.tree
    doAssert world.map.tileIndex(worker.targetTile) == lastTree

block workerKeepsWoodWhenAnotherWorkerFellsTheTree:
  let
    fixture = fixture()
    world = fixture.world
    worker = fixture.worker
    nextTree = tile2(24, 15) # Outside the automatic three-tile spreading radius.
    nextIndex = world.map.tileIndex(nextTree)
    partialLoad = WoodPerTrip - 2 * WoodPerChop
  world.treeWood[fixture.tree] = int16(partialLoad + WoodPerChop)
  world.treeWood[nextIndex] = WoodPerTree
  world.blocker[nextIndex] = TreeBlocker
  fixture.startChopping()
  for tick in 0 ..< ChopTicks:
    world.tickWorld(nil)
    if worker.carryWood == partialLoad - WoodPerChop: break
  doAssert worker.carryWood == partialLoad - WoodPerChop

  # Start the other worker one tick behind the first. Both need a full
  # swing, so the other worker takes the last five wood just after ours.
  let
    otherId = world.spawnUnit(0, PeonUnit, tile2(20, 14))
    other = world.units[world.unitIndex(otherId)]
  other.carryWood = WoodPerTrip - WoodPerChop
  doAssert world.applyHarvest(0, otherId, fixture.tree, 1)
  for tick in 0 ..< ChopSwingTicks + 2:
    world.tickWorld(nil)
    if worker.targetTile == nextTree: break
  doAssert other.carryWood == WoodPerTrip and world.treeWood[fixture.tree] == 0
  doAssert worker.targetTile == nextTree and worker.carryWood == partialLoad
  doAssert worker.harvestCenter == tile2(20, 15)

  for tick in 0 ..< TickRate * 5:
    world.tickWorld(nil)
    if worker.state == UnitChopping: break
  doAssert worker.state == UnitChopping
  for tick in 1 .. 2 * ChopSwingTicks:
    world.tickWorld(nil)
    if tick == ChopSwingTicks:
      doAssert worker.carryWood == WoodPerTrip - WoodPerChop
  doAssert worker.state == UnitToDropWood and worker.carryWood == WoodPerTrip
  doAssert world.treeWood[nextIndex].int32 == WoodPerTree.int32 - 2 * WoodPerChop
  fixture.finishDelivery()
  doAssert world.players[0].woodGathered == 2 * WoodPerTrip

block lastTreeDeliversAResidualLoad:
  let fixture = fixture()
  let remainder = WoodPerChop - 1
  fixture.world.treeWood[fixture.tree] = remainder.int16
  fixture.startChopping()
  for tick in 0 ..< ChopSwingTicks:
    fixture.world.tickWorld(nil)
  doAssert fixture.worker.carryWood == remainder
  doAssert fixture.worker.state == UnitToDropWood
  fixture.finishDelivery()
  doAssert fixture.world.players[0].woodGathered == remainder

block miningReservesItsLoadBeforeTheTimedVisit:
  let
    world = trafficFixture(0, "miners").world
    workerId = world.spawnUnit(0, PeonUnit, tile2(56, 40))
    worker = world.units[world.unitIndex(workerId)]
    mineIndex = world.buildingIndex(FirstMineId)
    initialGold = world.buildings[mineIndex].goldLeft
    expectedMineTicks = wc1Ticks(80)
  doAssert MineTicks == expectedMineTicks
  doAssert world.applyHarvest(0, workerId, FirstMineId, 0)
  world.tickWorld(nil)
  doAssert worker.state == UnitInMine
  doAssert worker.carryGold == GoldPerTrip
  doAssert world.buildings[mineIndex].goldLeft == initialGold - GoldPerTrip
  for elapsed in 1 .. expectedMineTicks:
    world.tickWorld(nil)
    if elapsed < expectedMineTicks:
      doAssert worker.state == UnitInMine
      doAssert worker.carryGold == GoldPerTrip
      doAssert world.buildings[mineIndex].goldLeft == initialGold - GoldPerTrip
    doAssert world.players[0].goldGathered == 0
  doAssert worker.state == UnitToDropGold
  doAssert worker.carryGold == 100
  doAssert world.buildings[mineIndex].goldLeft == initialGold - 100
  doAssert world.buildings[mineIndex].minersInside == 0
  let fixture = Fixture(world: world, worker: worker)
  fixture.finishDelivery()
  doAssert world.players[0].goldGathered == 100

block minersWaitForExclusiveAccessAndConserveFiniteGold:
  let
    world = trafficFixture(0, "miners").world
    mineIndex = world.buildingIndex(FirstMineId)
    startingGold = world.players[0].gold
  world.buildings[mineIndex].goldLeft = 250
  var workers: seq[Unit]
  for location in [tile2(56, 39), tile2(56, 40), tile2(56, 41), tile2(57, 38)]:
    let id = world.spawnUnit(0, PeonUnit, location)
    workers.add world.units[world.unitIndex(id)]
    doAssert world.applyHarvest(0, id, FirstMineId, 0)
  world.tickWorld(nil)
  doAssert MinersPerMine == 1
  doAssert world.buildings[mineIndex].minersInside == 1
  doAssert world.buildings[mineIndex].goldLeft == 150
  # Simultaneous arrivals use the seeded draw, independent of spawn order.
  var firstMiner: Unit
  for worker in workers:
    doAssert worker.sourceId == FirstMineId
    if worker.state == UnitInMine:
      doAssert firstMiner == nil and worker.carryGold == 100
      firstMiner = worker
      continue
    doAssert worker.state == UnitToMine and worker.carryGold == 0
    doAssert world.unitVisible(0, worker),
      "Waiting workers remain outside and visible"
  doAssert firstMiner != nil
  doAssert world.players[0].goldGathered == 0
  let peer = world.clone()
  var
    previousInside = firstMiner.id
    loads = @[100'i32]
  for elapsed in 1 .. TickRate * 60:
    world.tickWorld(nil)
    peer.tickWorld(nil)
    doAssert Game(world: world).stateHash() == Game(world: peer).stateHash(),
      "Mine admission and waiting must be deterministic"
    var
      held = 0'i32
      insideCount = 0
      insideId = NoEntity
    for worker in workers:
      held += worker.carryGold
      if worker.state == UnitInMine:
        inc insideCount
        insideId = worker.id
        if insideId != previousInside:
          loads.add worker.carryGold
      elif worker.state == UnitToMine:
        doAssert worker.sourceId == FirstMineId and worker.carryGold == 0
    doAssert insideCount <= 1
    doAssert world.buildings[mineIndex].minersInside == insideCount
    if elapsed < MineTicks:
      doAssert firstMiner.state == UnitInMine
      for worker in workers:
        if worker != firstMiner:
          doAssert worker.state == UnitToMine and worker.carryGold == 0
    previousInside = insideId
    doAssert world.buildings[mineIndex].goldLeft + held +
      world.players[0].goldGathered == 250,
      "Gold must remain in the mine, reserved cargo, or credited stockpile"
    if world.players[0].goldGathered == 250:
      break
  doAssert loads == @[100'i32, 100, 50],
    "Waiting workers must enter in turn, including the final partial load"
  doAssert world.players[0].goldGathered == 250
  doAssert world.players[0].gold == startingGold + 250
  doAssert world.buildings[mineIndex].minersInside == 0
  for worker in workers: doAssert worker.carryGold == 0
  let emptyMine = Game(world: world).stateHash()
  doAssert not world.applyHarvest(0, workers[^1].id, FirstMineId, 0)
  doAssert Game(world: world).stateHash() == emptyMine
  for tick in 0 ..< MineTicks + DepositTicks: world.tickWorld(nil)
  doAssert world.players[0].goldGathered == 250
  doAssert world.buildings[mineIndex].goldLeft == 0

block missingHallFallsBackToMillForWoodButPreservesGold:
  for wood in [false, true]:
    let
      fixture = fixture()
      world = fixture.world
      hallIndex = world.buildingIndex(fixture.hall)
    world.buildings[hallIndex].state = BuildingDying
    world.buildings[hallIndex].hp = 0
    if wood: fixture.worker.carryWood = 100
    else: fixture.worker.carryGold = 100
    doAssert world.nearestDropOff(0, fixture.worker.tile, wood) ==
      (if wood: fixture.mill else: NoEntity)
    if wood:
      doAssert world.applyHarvest(0, fixture.worker.id, fixture.tree, 1)
      doAssert fixture.worker.targetId == fixture.mill
      fixture.finishDelivery()
      doAssert world.players[0].woodGathered == 100
    else:
      let before = Game(world: world).stateHash()
      doAssert not world.applyDeposit(0, fixture.worker.id, fixture.mill)
      doAssert Game(world: world).stateHash() == before
      doAssert fixture.worker.carryGold == 100
      doAssert world.players[0].goldGathered == 0

block aLivingHallAllowsAnotherHall:
  let
    fixture = fixture()
    world = fixture.world
    initialGold = world.players[0].gold
    initialWood = world.players[0].wood
    price = BuildingTable[TownHallBuilding]
  doAssert world.canFoundTownHall(0)
  doAssert world.canBuild(0, TownHallBuilding)
  doAssert world.canPlace(
    0, TownHallBuilding, 30, 30, fixture.worker.id
  )
  doAssert world.canQueueBuild(
    0, fixture.worker.id, TownHallBuilding.ord.int32, 30, 30
  )
  doAssert world.applyBuild(
    0, fixture.worker.id, TownHallBuilding.ord.int32, 30, 30
  )
  doAssert world.livingHalls() == 1
  doAssert world.players[0].gold == initialGold - price.gold
  doAssert world.players[0].wood == initialWood - price.wood
  let hall = world.awaitFoundation(0, TownHallBuilding, 30, 30)
  doAssert world.livingHalls() == 2
  doAssert world.players[0].gold == initialGold - price.gold
  doAssert world.players[0].wood == initialWood - price.wood
  doAssert world.canFoundTownHall(0)
  for tick in 0 ..< TickRate * 60:
    world.tickWorld(nil)
    if world.buildings[world.buildingIndex(hall)].state == BuildingComplete:
      break
  doAssert world.buildings[world.buildingIndex(hall)].state == BuildingComplete
  doAssert world.players[0].foodCap == 2 * price.foodProvided
  doAssert world.canTrain(hall, PeonUnit)
  doAssert world.nearestDropOff(0, tile2(30, 30), false) == hall
  doAssert world.nearestDropOff(0, tile2(30, 30), true) == hall

block additionalHallSitesAllowMoreConstructionAndBuilderChanges:
  let
    fixture = fixture()
    world = fixture.world
    secondWorker = world.spawnUnit(0, PeonUnit, tile2(29, 30))
  doAssert world.applyBuild(
    0, fixture.worker.id, TownHallBuilding.ord.int32, 30, 30
  )
  let
    site = world.awaitFoundation(0, TownHallBuilding, 30, 30)
    paidGold = world.players[0].gold
    paidWood = world.players[0].wood
  doAssert world.livingHalls() == 2
  doAssert world.canFoundTownHall(0)
  doAssert world.canBuild(0, TownHallBuilding)
  doAssert world.canQueueBuild(
    0, secondWorker, TownHallBuilding.ord.int32, 37, 30
  )
  doAssert world.applyCancel(0, fixture.worker.id)
  doAssert world.canQueueBuild(
    0, secondWorker, TownHallBuilding.ord.int32, 30, 30
  )
  doAssert world.applyBuild(
    0, secondWorker, TownHallBuilding.ord.int32, 30, 30
  )
  doAssert world.units[world.unitIndex(secondWorker)].targetId == site
  doAssert world.livingHalls() == 2
  doAssert world.players[0].gold == paidGold
  doAssert world.players[0].wood == paidWood

block aWorkerOnSiteStartsItsHallWhileAnotherWorkerTravels:
  let
    fixture = fixture()
    world = fixture.world
    secondWorker = world.spawnUnit(0, PeonUnit, tile2(36, 30))
    initialGold = world.players[0].gold
    initialWood = world.players[0].wood
    price = BuildingTable[TownHallBuilding]
  doAssert world.applyBuild(
    0, fixture.worker.id, TownHallBuilding.ord.int32, 30, 30, true
  )
  doAssert world.players[0].gold == initialGold
  doAssert world.players[0].wood == initialWood
  doAssert world.applyBuild(
    0, secondWorker, TownHallBuilding.ord.int32, 37, 30, true
  )
  world.tickWorld(nil)
  doAssert world.livingHalls() == 2 and world.tileOpen(30, 30) and
    not world.tileOpen(37, 30),
    "A worker already on site can start while the first builder is walking"
  doAssert world.players[0].gold == initialGold - price.gold
  doAssert world.players[0].wood == initialWood - price.wood
  discard world.awaitFoundation(0, TownHallBuilding, 30, 30)
  discard world.awaitFoundation(0, TownHallBuilding, 37, 30)
  doAssert world.livingHalls() == 3,
    "Both queued halls must start while the original Hall remains alive"
  doAssert fixture.worker.orderQueue.len == 0
  doAssert world.units[world.unitIndex(secondWorker)].orderQueue.len == 0
  doAssert world.players[0].gold == initialGold - 2 * price.gold
  doAssert world.players[0].wood == initialWood - 2 * price.wood

echo "WC1 harvest timing, wood depots and additional Town Halls passed"
