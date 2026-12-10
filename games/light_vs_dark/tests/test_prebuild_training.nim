## Production orders survive the transition from blueprint to finished building.
import constructionfixture, trafficfixture

proc workerAt(w: World, x, y: int32): Unit =
  let id = w.spawnUnit(0, PeonUnit, tile2(x, y))
  w.units[w.unitIndex(id)]

proc hallFor(w: World, player: int32): int32 =
  for structure in w.buildings:
    if structure.owner == player and structure.kind == TownHallBuilding:
      return structure.id
  doAssert false, "Missing Town Hall"

proc planAt(worker: Unit, x, y: int32): UnitOrder =
  for order in worker.plannedBuilds:
    if order.second == x and order.third == y:
      return order
  doAssert false, "Missing production blueprint"

proc tickTogether(w, snapshot: World) =
  w.tickWorld(nil)
  snapshot.tickWorld(nil)
  doAssert Game(world: snapshot).stateHash() == Game(world: w).stateHash()

block blueprintKeepsItsTrainingQueueAndRepeatThroughConstruction:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(20, 20)
    barracks = BuildingTable[BarracksBuilding]
    soldier = unitOf(0, SoldierUnit)
    archer = unitOf(0, ArcherUnit)
    peon = unitOf(0, PeonUnit)
    hall = w.hallFor(0)
    foodBefore = w.players[0].foodUsed
    rally = tile2(40, 24)
    updatedRally = tile2(42, 22)
  discard w.addFixtureBuilding(0, LumberMillBuilding, 16, 20)
  w.players[0].gold = 0
  w.players[0].wood = 0
  w.players[0].foodCap = foodBefore
  doAssert w.applyBuild(0, worker.id, BarracksBuilding.ord, 32, 20, append = true)
  let id = worker.planAt(32, 20).buildId
  doAssert id.isPlayerBuildingId and w.buildingIndex(id) < 0
  doAssert w.ghostProducer(id).id == id and w.tileOpen(32, 20)
  doAssert w.productionSite(id).queueLength == 0
  doAssert not w.applyTrain(0, id, SoldierUnit.ord)
  doAssert not w.applyTrain(0, id, PeonUnit.ord, deferred = true)
  doAssert not w.applyTrain(1, id, SoldierUnit.ord, deferred = true)
  doAssert not w.applyRepeatTraining(1, id, true)
  doAssert w.applyTrain(0, id, SoldierUnit.ord, deferred = true)
  doAssert w.applyTrain(0, id, SoldierUnit.ord, deferred = true)
  doAssert w.applyRepeatTraining(0, id, true)
  doAssert not w.applyClearRally(0, id)
  doAssert not w.applySetRally(0, id, -1, rally.y)
  doAssert not w.applySetRally(1, id, rally.x, rally.y)
  doAssert w.applySetRally(0, id, rally.x, rally.y)
  doAssert not w.applyClearRally(1, id)
  let
    ghost = w.productionSite(id)
    firstTicket = ghost.queueTickets[0]
    removedTicket = ghost.queueTickets[1]
  doAssert firstTicket > 0 and removedTicket > firstTicket
  doAssert ghost.repeatTraining and ghost.queueLength == 2
  doAssert ghost.hasRally and ghost.rally == rally and ghost.rallyKind == RallyMove
  doAssert ghost.queueFunding[0] == TrainingWaiting and ghost.trainTicks == 0
  doAssert not w.applyCancelTraining(1, id, removedTicket)
  doAssert w.applyCancelTraining(0, id, removedTicket)
  doAssert not w.applyCancelTraining(0, id, removedTicket)
  doAssert w.productionSite(id).queueLength == 1
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  doAssert w.players[0].foodUsed == foodBefore

  w.instantTraining = true
  w.players[0].foodCap = foodBefore + 4
  w.players[0].gold = barracks.gold + peon.gold + soldier.gold + archer.gold
  w.players[0].wood = barracks.wood + peon.wood + soldier.wood + archer.wood
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  let snapshot = w.clone()
  doAssert snapshot.applyClearRally(0, id)
  doAssert Game(world: snapshot).stateHash() != Game(world: w).stateHash()
  doAssert w.productionSite(id).rally == rally
  doAssert snapshot.applySetRally(0, id, rally.x, rally.y)
  doAssert Game(world: snapshot).stateHash() == Game(world: w).stateHash()
  doAssert snapshot.applyRepeatTraining(0, id, false)
  doAssert Game(world: snapshot).stateHash() != Game(world: w).stateHash()
  doAssert w.productionSite(id).repeatTraining
  doAssert snapshot.applyRepeatTraining(0, id, true)
  doAssert Game(world: snapshot).stateHash() == Game(world: w).stateHash()
  w.tickTogether(snapshot)
  doAssert w.players[0].unitsTrained == 1 and w.buildingIndex(id) < 0
  doAssert w.players[0].gold == barracks.gold + soldier.gold + archer.gold
  for tick in 0 ..< 60 * TickRate:
    if w.buildingIndex(id) >= 0: break
    w.tickTogether(snapshot)
  let index = w.buildingIndex(id)
  doAssert index >= 0
  doAssert w.ghostProducer(id).id == NoEntity
  doAssert w.productionSite(id).state == BuildingUnderConstruction
  doAssert w.productionSite(id).queueTickets[0] == firstTicket
  doAssert w.productionSite(id).repeatTraining
  doAssert w.productionSite(id).hasRally and w.productionSite(id).rally == rally
  doAssert not w.applySetRally(1, id, updatedRally.x, updatedRally.y)
  doAssert not w.applyClearRally(1, id)
  for world in [w, snapshot]:
    doAssert world.applyClearRally(0, id)
    doAssert not world.productionSite(id).hasRally
    doAssert world.productionSite(id).rally == NoTile
    doAssert world.applySetRally(0, id, updatedRally.x, updatedRally.y)
  doAssert w.players[0].gold == soldier.gold + archer.gold
  doAssert w.players[0].wood == soldier.wood + archer.wood
  doAssert not w.applyTrain(0, id, ArcherUnit.ord)
  doAssert w.applyTrain(0, id, ArcherUnit.ord, deferred = true)
  doAssert snapshot.applyTrain(0, id, ArcherUnit.ord, deferred = true)
  let archerTicket = w.productionSite(id).queueTickets[1]
  doAssert archerTicket > removedTicket
  for tick in 0 ..< barracks.buildTicks + TickRate:
    if w.productionSite(id).state == BuildingComplete: break
    let current = w.productionSite(id)
    doAssert current.queueLength == 2 and current.trainTicks == 0
    doAssert current.queueFunding[0] == TrainingWaiting
    doAssert current.queueFunding[1] == TrainingWaiting
    doAssert w.players[0].gold == soldier.gold + archer.gold
    doAssert w.players[0].foodUsed == foodBefore + peon.food
    w.tickTogether(snapshot)
  doAssert w.productionSite(id).state == BuildingComplete
  w.tickTogether(snapshot)
  let afterSoldier = w.productionSite(id)
  doAssert afterSoldier.queueLength == 2
  doAssert afterSoldier.queueTickets[0] == archerTicket
  doAssert afterSoldier.queueTickets[1] > archerTicket
  doAssert afterSoldier.queueFunding[1] == TrainingWaiting
  doAssert afterSoldier.queue[1] == uint8(SoldierUnit.ord + 1)
  doAssert w.players[0].unitsTrained == 2 and w.players[0].gold == archer.gold
  doAssert w.players[0].foodUsed == foodBefore + peon.food + soldier.food
  doAssert afterSoldier.hasRally and afterSoldier.rally == updatedRally
  let firstSoldier = w.units[^1]
  doAssert firstSoldier.kind == SoldierUnit and firstSoldier.hasGoal
  doAssert firstSoldier.goal == updatedRally and firstSoldier.state == UnitMoving
  w.tickTogether(snapshot)
  let afterArcher = w.productionSite(id)
  doAssert afterArcher.queueLength == 2
  doAssert afterArcher.queue[0] == uint8(SoldierUnit.ord + 1)
  doAssert afterArcher.queue[1] == uint8(ArcherUnit.ord + 1)
  doAssert afterArcher.queueFunding[0] == TrainingWaiting
  doAssert afterArcher.queueFunding[1] == TrainingWaiting
  doAssert w.players[0].unitsTrained == 3
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0

block cancelledOrLostBlueprintDiscardsItsUnpaidTraining:
  for killed in [false, true]:
    let
      w = trafficFixture(0, "open").world
      worker = w.workerAt(20, 20)
      barracks = BuildingTable[BarracksBuilding]
      peon = unitOf(0, PeonUnit)
      hall = w.hallFor(0)
      foodBefore = w.players[0].foodUsed
    w.players[0].gold = 0
    w.players[0].wood = 0
    doAssert w.applyMove(0, worker.id, 26, 20)
    doAssert w.applyBuild(0, worker.id, BarracksBuilding.ord, 32, 20, append = true)
    let plan = worker.planAt(32, 20)
    doAssert not worker.hasBuildPlan and plan.buildId.isPlayerBuildingId
    doAssert w.applyTrain(0, plan.buildId, SoldierUnit.ord, deferred = true)
    doAssert w.applyRepeatTraining(0, plan.buildId, true)
    doAssert w.applySetRally(0, plan.buildId, 44, 20)
    let ticket = w.productionSite(plan.buildId).queueTickets[0]
    if killed:
      w.damageEntity(worker.id, worker.hp)
    else:
      doAssert not w.applyCancel(1, plan.buildId)
      doAssert w.applyCancel(0, plan.buildId)
    doAssert w.productionSite(plan.buildId).id == NoEntity
    doAssert not w.applyCancelTraining(0, plan.buildId, ticket)
    doAssert not w.applyTrain(0, plan.buildId, SoldierUnit.ord, deferred = true)
    doAssert not w.applyRepeatTraining(0, plan.buildId, true)
    doAssert not w.applySetRally(0, plan.buildId, 44, 20)
    doAssert not w.applyClearRally(0, plan.buildId)
    doAssert w.players[0].gold == 0 and w.players[0].wood == 0
    let releasedFood = if killed: peon.food else: 0'i32
    doAssert w.players[0].foodUsed == foodBefore - releasedFood
    let replacement = w.workerAt(24, 30)
    w.players[0].gold = barracks.gold + peon.gold
    w.players[0].wood = barracks.wood + peon.wood
    doAssert w.applyBuild(0, replacement.id, BarracksBuilding.ord, 32, 30)
    let newId = replacement.planAt(32, 30).buildId
    doAssert newId != plan.buildId
    doAssert w.productionSite(newId).queueLength == 0
    doAssert not w.productionSite(newId).repeatTraining
    doAssert not w.productionSite(newId).hasRally
    doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
    w.tickWorld(nil)
    doAssert w.productionSite(hall).queueFunding[0] == TrainingDeferredFunded

block firstWorkerFollowsTheBlueprintGoldRally:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(28, 35)
    mine = w.buildings[w.buildingIndex(FirstMineId)]
    hall = BuildingTable[TownHallBuilding]
    peon = unitOf(0, PeonUnit)
  w.players[0].gold = 0
  w.players[0].wood = 0
  doAssert w.applyBuild(0, worker.id, TownHallBuilding.ord, 32, 35, append = true)
  let id = worker.planAt(32, 35).buildId
  doAssert w.buildingIndex(id) < 0 and w.ghostProducer(id).id == id
  doAssert w.applySetRally(0, id, mine.origin.x, mine.origin.y)
  doAssert w.ghostProducer(id).rallyKind == RallyGold
  doAssert w.applyTrain(0, id, PeonUnit.ord, deferred = true)
  w.players[0].gold = hall.gold + peon.gold
  w.players[0].wood = hall.wood + peon.wood
  w.instantTraining = true
  doAssert w.awaitFoundation(0, TownHallBuilding, 32, 35) == id
  doAssert w.productionSite(id).rallyKind == RallyGold
  for tick in 0 ..< hall.buildTicks + TickRate:
    if w.players[0].unitsTrained > 0: break
    w.tickWorld(nil)
  doAssert w.players[0].unitsTrained == 1
  let trainee = w.units[^1]
  doAssert trainee.kind == PeonUnit and trainee.state == UnitToMine
  doAssert trainee.sourceId == mine.id and trainee.targetId == mine.id
  doAssert w.productionSite(id).hasRally and w.productionSite(id).rally == mine.origin

block cancelledUnfinishedProducerRefundsOnlyItsFoundation:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(20, 20)
    barracks = BuildingTable[BarracksBuilding]
    foodBefore = w.players[0].foodUsed
  w.players[0].gold = barracks.gold
  w.players[0].wood = barracks.wood
  doAssert w.applyBuild(0, worker.id, BarracksBuilding.ord, 21, 20)
  let id = w.awaitFoundation(0, BarracksBuilding, 21, 20)
  doAssert w.productionSite(id).state == BuildingUnderConstruction
  doAssert w.applyTrain(0, id, SoldierUnit.ord, deferred = true)
  doAssert w.applyRepeatTraining(0, id, true)
  doAssert w.applySetRally(0, id, 44, 20)
  let ticket = w.productionSite(id).queueTickets[0]
  doAssert w.applyCancel(0, id)
  doAssert w.players[0].gold == barracks.gold and w.players[0].wood == barracks.wood
  doAssert w.players[0].foodUsed == foodBefore
  doAssert not w.applyCancelTraining(0, id, ticket)
  doAssert not w.applyTrain(0, id, SoldierUnit.ord, deferred = true)
  doAssert not w.applyRepeatTraining(0, id, true)
  doAssert not w.applySetRally(0, id, 44, 20)
  doAssert not w.applyClearRally(0, id)
  w.tickWorld(nil)
  doAssert w.players[0].unitsTrained == 0

block producersCanLayFoundationsOutOfBlueprintOrder:
  let
    w = trafficFixture(0, "open").world
    first = w.workerAt(20, 20)
    second = w.workerAt(38, 30)
    barracks = BuildingTable[BarracksBuilding]
  w.players[0].gold = 2 * barracks.gold
  w.players[0].wood = 2 * barracks.wood
  doAssert w.applyBuild(0, first.id, BarracksBuilding.ord, 32, 20, append = true)
  let firstId = first.planAt(32, 20).buildId
  doAssert w.applyTrain(0, firstId, SoldierUnit.ord, deferred = true)
  let firstTicket = w.productionSite(firstId).queueTickets[0]
  doAssert w.applyBuild(0, first.id, BarracksBuilding.ord, 32, 20)
  doAssert first.planAt(32, 20).buildId == firstId
  doAssert first.planAt(32, 20).buildPaid
  doAssert w.applyBuild(0, second.id, BarracksBuilding.ord, 39, 30)
  let secondId = w.awaitFoundation(0, BarracksBuilding, 39, 30)
  doAssert secondId != firstId and w.buildingIndex(firstId) < 0
  doAssert w.applyTrain(0, secondId, SoldierUnit.ord, deferred = true)
  let secondTicket = w.productionSite(secondId).queueTickets[0]
  doAssert w.awaitFoundation(0, BarracksBuilding, 32, 20) == firstId
  doAssert w.buildings[w.buildingIndex(firstId)].queueTickets[0] == firstTicket
  doAssert w.buildings[w.buildingIndex(secondId)].queueTickets[0] == secondTicket
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  doAssert w.players[0].unitsTrained == 0

block blacksmithResearchWaitsForConstructionAndFunding:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(20, 20)
    smith = BuildingTable[BlacksmithBuilding]
    tierOne = researchStats(TemperedEdges, 1)
    tierTwo = researchStats(TemperedEdges, 2)
    research = TemperedEdges.ord.int32
  discard w.addFixtureBuilding(0, BarracksBuilding, 15, 20)
  w.players[0].gold = 0
  w.players[0].wood = 0
  doAssert w.applyBuild(0, worker.id, BlacksmithBuilding.ord, 32, 20, append = true)
  let id = worker.planAt(32, 20).buildId
  doAssert id.isPlayerBuildingId and w.buildingIndex(id) < 0
  doAssert w.ghostProducer(id).id == id
  doAssert not w.applyResearch(0, id, research)
  doAssert not w.applyResearch(1, id, research, deferred = true)
  doAssert not w.applyResearch(0, id, KeenflightArrows.ord, deferred = true)
  let before = Game(world: w).stateHash()
  doAssert w.canResearch(0, id, TemperedEdges, deferred = true)
  doAssert w.applyResearch(0, id, research, deferred = true)
  doAssert w.applyResearch(0, id, research, deferred = true)
  doAssert not w.applyResearch(0, id, research, deferred = true),
    "Planned ranks count toward the player-wide research limit"
  doAssert Game(world: w).stateHash() != before
  let
    orders = w.productionSite(id).researchQueue
    snapshot = w.clone()
  doAssert orders.len == 2 and orders[1].ticket > orders[0].ticket
  doAssert not snapshot.applyCancelResearch(1, id, orders[0].ticket)
  doAssert snapshot.applyCancelResearch(0, id, orders[0].ticket)
  doAssert not snapshot.applyCancelResearch(0, id, orders[0].ticket)
  doAssert snapshot.productionSite(id).researchQueue == @[orders[1]]
  doAssert w.productionSite(id).researchQueue == orders
  doAssert Game(world: snapshot).stateHash() != Game(world: w).stateHash()
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0

  for world in [w, snapshot]:
    world.players[0].gold = smith.gold
    world.players[0].wood = smith.wood
    doAssert world.awaitFoundation(0, BlacksmithBuilding, 32, 20) == id
    doAssert world.ghostProducer(id).id == NoEntity
    doAssert world.productionSite(id).researchTicks == 0
    doAssert world.players[0].gold == 0 and world.players[0].wood == 0
    for tick in 0 ..< smith.buildTicks + TickRate:
      if world.productionSite(id).state == BuildingComplete: break
      doAssert world.productionSite(id).researchTicks == 0
      world.tickWorld(nil)
    doAssert world.productionSite(id).state == BuildingComplete
    doAssert world.productionSite(id).researchQueue.len == (if world == w: 2 else: 1)
    world.players[0].gold = tierOne.gold - 1
    world.tickWorld(nil)
    doAssert world.productionSite(id).researchTicks == 0
    doAssert world.players[0].gold == tierOne.gold - 1
    inc world.players[0].gold
    world.tickWorld(nil)
    doAssert world.researchInProgress(0, TemperedEdges)
    doAssert world.productionSite(id).researchLevel == 1
    doAssert world.players[0].gold == 0
    for tick in 0 ..< tierOne.ticks:
      if world.researchLevel(0, TemperedEdges) == 1: break
      world.tickWorld(nil)
    doAssert world.researchLevel(0, TemperedEdges) == 1
  doAssert snapshot.productionSite(id).researchQueue.len == 0
  doAssert w.productionSite(id).researchQueue == @[orders[1]]
  w.players[0].gold = tierTwo.gold
  w.tickWorld(nil)
  doAssert w.productionSite(id).researchLevel == 2
  doAssert w.players[0].gold == 0

block traineeResearchAndRepeatShareOneProducer:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(20, 20)
    church = BuildingTable[ChurchBuilding]
    cleric = unitOf(0, ClericUnit)
    mage = unitOf(0, MageUnit)
    research = researchStats(DarkVisionResearch, 1)
  discard w.addFixtureBuilding(0, BarracksBuilding, 15, 20)
  w.players[0].gold = church.gold + cleric.gold + mage.gold + research.gold
  w.players[0].wood = church.wood + cleric.wood + mage.wood + research.wood
  w.instantTraining = true
  doAssert w.applyBuild(0, worker.id, ChurchBuilding.ord, 24, 20, append = true)
  let id = worker.planAt(24, 20).buildId
  doAssert w.applyRepeatTraining(0, id, true)
  doAssert w.applyTrain(0, id, ClericUnit.ord, deferred = true)
  doAssert w.applyResearch(0, id, DarkVisionResearch.ord, deferred = true)
  doAssert w.applyTrain(0, id, MageUnit.ord, deferred = true)
  let ghost = w.productionSite(id)
  doAssert ghost.queueTickets[0] < ghost.researchQueue[0].ticket
  doAssert ghost.researchQueue[0].ticket < ghost.queueTickets[1]
  doAssert w.awaitFoundation(0, ChurchBuilding, 24, 20) == id
  for tick in 0 ..< church.buildTicks + TickRate:
    if w.productionSite(id).state == BuildingComplete: break
    w.tickWorld(nil)
  doAssert w.productionSite(id).state == BuildingComplete
  w.players[0].foodCap = 100
  let snapshot = w.clone()
  w.tickTogether(snapshot)
  doAssert w.players[0].unitsTrained == 1 and w.units[^1].kind == ClericUnit
  doAssert w.productionSite(id).researchTicks == 0
  doAssert w.productionSite(id).queueLength == 2
  w.tickTogether(snapshot)
  doAssert w.researchInProgress(0, DarkVisionResearch)
  doAssert w.players[0].unitsTrained == 1 and w.players[0].gold == mage.gold
  doAssert w.productionSite(id).researchQueue.len == 0
  for tick in 0 ..< research.ticks:
    if w.researchLevel(0, DarkVisionResearch) == 1: break
    doAssert w.players[0].unitsTrained == 1
    w.tickTogether(snapshot)
  doAssert w.researchLevel(0, DarkVisionResearch) == 1
  w.tickTogether(snapshot)
  doAssert w.players[0].unitsTrained == 2 and w.units[^1].kind == MageUnit
  let site = w.productionSite(id)
  doAssert site.repeatTraining and site.queueLength == 2
  doAssert site.queue[0] == uint8(ClericUnit.ord + 1)
  doAssert site.queue[1] == uint8(MageUnit.ord + 1)
  doAssert site.researchQueue.len == 0

block discardedSitesFreeTheirQueuedResearch:
  for loseWorker in [false, true]:
    let
      w = trafficFixture(0, "open").world
      worker = w.workerAt(20, 20)
      other = w.addFixtureBuilding(0, ChurchBuilding, 35, 20)
    discard w.addFixtureBuilding(0, BarracksBuilding, 15, 20)
    w.players[0].gold = 0
    w.players[0].wood = 0
    doAssert w.applyBuild(0, worker.id, ChurchBuilding.ord, 32, 20, append = true)
    let id = worker.planAt(32, 20).buildId
    doAssert w.applyResearch(0, id, DarkVisionResearch.ord, deferred = true)
    doAssert not w.canResearch(0, other, DarkVisionResearch, deferred = true),
      "An already planned spell cannot be queued at a second producer"
    if loseWorker:
      w.damageEntity(worker.id, worker.hp)
    else:
      doAssert w.applyCancel(0, id)
    doAssert w.productionSite(id).id == NoEntity
    doAssert w.applyResearch(0, other, DarkVisionResearch.ord, deferred = true)
    w.players[0].gold = researchStats(DarkVisionResearch, 1).gold
    w.tickWorld(nil)
    doAssert w.researchInProgress(0, DarkVisionResearch)
    doAssert w.players[0].gold == 0

echo "Production blueprints: unpaid orders, research, rally points, stable IDs, Repeat, clone determinism and cancellation passed"
