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

echo "Production blueprints: unpaid orders, rally points, stable IDs, Repeat, clone determinism and cancellation passed"
