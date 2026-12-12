## Construction and training share a player budget through source rotation.
import constructionfixture, trafficfixture

proc hallFor(w: World, player: int32): int32 =
  for building in w.buildings:
    if building.owner == player and building.kind == TownHallBuilding:
      return building.id
  doAssert false, "Missing starting Town Hall"

proc workerAt(w: World, x, y: int32): Unit =
  let id = w.spawnUnit(0, PeonUnit, tile2(x, y))
  w.units[w.unitIndex(id)]

proc advance(w: World, ticks: int32) =
  for tick in 0 ..< ticks:
    w.tickWorld(nil)

proc firstBuildTicket(worker: Unit): int32 =
  for plan in worker.plannedBuilds:
    return plan.buildTicket

proc waitingTraining(building: Building): int =
  for slot in 0 ..< building.queueLength:
    if building.queueFunding[slot] == TrainingWaiting:
      inc result

block directConstructionChargesBeforeTravelAndRefundsOnce:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(20, 20)
    cost = BuildingTable[FarmBuilding]
    before = w.buildings.len
  w.players[0].gold = cost.gold - 1
  w.players[0].wood = cost.wood
  let initial = Game(world: w).stateHash()
  doAssert not w.applyBuild(0, worker.id, FarmBuilding.ord, 32, 20)
  doAssert Game(world: w).stateHash() == initial
  inc w.players[0].gold
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 32, 20)
  doAssert worker.hasBuildPlan and worker.buildPlanPaid
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  doAssert w.tileOpen(32, 20) and w.buildings.len == before
  let ticket = worker.firstBuildTicket()
  doAssert ticket > 0
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 32, 20)
  doAssert worker.firstBuildTicket() == ticket
  doAssert w.applyCancelQueuedBuild(0, worker.id, ticket)
  doAssert not w.applyCancelQueuedBuild(0, worker.id, ticket)
  doAssert w.players[0].gold == cost.gold and w.players[0].wood == cost.wood

block walkingBuilderDoesNotDelayReadySources:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(20, 20)
    farmWorker = w.workerAt(40, 35)
    hall = w.hallFor(0)
    otherHall = w.hallFor(1)
    hallIndex = w.buildingIndex(hall)
    otherHallIndex = w.buildingIndex(otherHall)
    barracks = BuildingTable[BarracksBuilding]
    farm = BuildingTable[FarmBuilding]
    peon = unitOf(0, PeonUnit)
    otherPeon = unitOf(1, PeonUnit)
    foodBefore = w.players[0].foodUsed
    siteOrigin = tile2(34, 20)
    farmOrigin = tile2(41, 35)
    site = Building(origin: siteOrigin, footprint: barracks.footprint)
    farmland = Building(origin: farmOrigin, footprint: farm.footprint)
  w.players[0].gold = barracks.gold + peon.gold + farm.gold
  w.players[0].wood = barracks.wood + peon.wood + farm.wood
  w.players[1].gold = otherPeon.gold
  w.players[1].wood = otherPeon.wood
  doAssert w.applyBuild(0, worker.id, BarracksBuilding.ord, siteOrigin.x, siteOrigin.y,
    append = true)
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  doAssert w.applyBuild(0, farmWorker.id, FarmBuilding.ord, farmOrigin.x, farmOrigin.y,
    append = true)
  doAssert w.applyTrain(1, otherHall, PeonUnit.ord, deferred = true)
  doAssert worker.hasBuildPlan and not worker.buildPlanPaid
  doAssert farmWorker.hasBuildPlan and not farmWorker.buildPlanPaid
  doAssert constructionInRange(farmland, farmWorker)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingWaiting
  doAssert w.players[0].foodUsed == foodBefore
  w.advance(1)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.buildings[otherHallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.players[0].gold == barracks.gold + farm.gold
  doAssert w.players[1].gold == 0
  doAssert w.tileOpen(farmOrigin), "Each player gets at most one deferred purchase per tick"
  w.advance(1)
  doAssert not constructionInRange(site, worker)
  doAssert w.tileOpen(siteOrigin) and not w.tileOpen(farmOrigin)
  doAssert w.players[0].gold == barracks.gold and w.players[0].wood == barracks.wood
  doAssert w.players[0].foodUsed == foodBefore
  discard w.awaitFoundation(0, BarracksBuilding, siteOrigin.x, siteOrigin.y)
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0

block readyConstructionSavesForItsCostWithoutTyingUpSurplus:
  for missingWood in [false, true]:
    let
      w = trafficFixture(0, "open").world
      worker = w.workerAt(20, 20)
      hall = w.hallFor(0)
      hallIndex = w.buildingIndex(hall)
      barracks = BuildingTable[BarracksBuilding]
      peon = unitOf(0, PeonUnit)
    w.players[0].gold = if missingWood: barracks.gold + peon.gold else: barracks.gold - 1
    w.players[0].wood = barracks.wood - int32(missingWood)
    doAssert barracks.gold > peon.gold and peon.wood == 0
    doAssert w.applyBuild(0, worker.id, BarracksBuilding.ord, 21, 20, append = true)
    doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
    w.advance(2)
    doAssert w.tileOpen(21, 20)
    if missingWood:
      doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
      doAssert w.players[0].gold == barracks.gold
      inc w.players[0].wood
    else:
      doAssert w.buildings[hallIndex].queueFunding[0] == TrainingWaiting
      doAssert w.players[0].gold == barracks.gold - 1
      inc w.players[0].gold
    discard w.awaitFoundation(0, BarracksBuilding, 21, 20)
    doAssert w.players[0].gold == 0 and w.players[0].wood == 0
    if not missingWood:
      w.players[0].gold = peon.gold
      w.advance(1)
      doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded

block aBusyProducerDoesNotDelayReadyConstruction:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(20, 20)
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    peon = unitOf(0, PeonUnit)
    farm = BuildingTable[FarmBuilding]
  w.players[0].gold = 2 * peon.gold + farm.gold
  w.players[0].wood = farm.wood
  doAssert w.applyTrain(0, hall, PeonUnit.ord)
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 21, 20, append = true)
  w.advance(3)
  doAssert w.buildings[hallIndex].queueLength == 2
  doAssert w.buildings[hallIndex].queueFunding[1] == TrainingWaiting
  doAssert not w.tileOpen(21, 20)
  doAssert w.players[0].gold == peon.gold
  for tick in 0 ..< peon.trainTicks + 2:
    if w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded: break
    w.tickWorld(nil)
  doAssert w.players[0].unitsTrained == 1
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.players[0].gold == 0

block aBuilderTrappedAtItsOldSiteDoesNotBuyAnotherFoundation:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(41, 40)
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    farm = BuildingTable[FarmBuilding]
    peon = unitOf(0, PeonUnit)
  w.players[0].gold = 2 * farm.gold + peon.gold
  w.players[0].wood = 2 * farm.wood + peon.wood
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 40, 40)
  let oldSite = worker.constructionSiteId
  doAssert oldSite != NoEntity
  doAssert w.applyCancel(0, worker.id)
  # The worker's center has reached the outer ring but its body still touches
  # the old foundation. Seal the ring while keeping the next footprint clear.
  w.place(worker, tile2(42, 40))
  worker.body.pos.x = 42.05'fx
  for y in 39'i32 .. 42'i32:
    for x in 39'i32 .. 42'i32:
      if x in 40'i32 .. 41'i32 and y in 40'i32 .. 41'i32: continue
      w.blocker[w.map.tileIndex(x, y)] = TreeBlocker
  inc w.pathTerrainRevision
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 43, 40, append = true)
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  w.advance(2)
  doAssert worker.hasBuildPlan and worker.constructionSiteId == oldSite
  doAssert w.tileOpen(43, 40)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.players[0].gold == farm.gold and w.players[0].wood == farm.wood
  w.blocker[w.map.tileIndex(42, 40)] = NoEntity
  inc w.pathTerrainRevision
  discard w.awaitFoundation(0, FarmBuilding, 43, 40)
  doAssert worker.constructionSiteId == NoEntity
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0

block eachWorkerAndProducerGetsItsOwnTurn:
  let
    w = trafficFixture(0, "open").world
    firstWorker = w.workerAt(20, 20)
    secondWorker = w.workerAt(36, 22)
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    barracks = w.addFixtureBuilding(0, BarracksBuilding, 26, 26)
    barracksIndex = w.buildingIndex(barracks)
    farm = BuildingTable[FarmBuilding]
    peon = unitOf(0, PeonUnit)
    soldier = unitOf(0, SoldierUnit)
    initialGold = 3 * farm.gold + 2 * peon.gold + 2 * soldier.gold
  w.instantTraining = true
  w.players[0].foodCap = 30
  w.players[0].gold = initialGold
  w.players[0].wood = 3 * farm.wood + 2 * peon.wood + 2 * soldier.wood
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  doAssert w.applyBuild(0, firstWorker.id, FarmBuilding.ord, 21, 20, append = true)
  doAssert w.applyBuild(0, firstWorker.id, FarmBuilding.ord, 20, 18, append = true)
  doAssert w.applyTrain(0, barracks, SoldierUnit.ord, deferred = true)
  doAssert w.applyTrain(0, barracks, SoldierUnit.ord, deferred = true)
  doAssert w.applyBuild(0, secondWorker.id, FarmBuilding.ord, 37, 22, append = true)
  w.advance(1)
  doAssert w.players[0].gold == initialGold - peon.gold
  doAssert w.buildings[hallIndex].waitingTraining == 1
  w.advance(1)
  doAssert not w.tileOpen(21, 20) and w.tileOpen(20, 18)
  doAssert w.buildings[hallIndex].waitingTraining == 1
  w.advance(1)
  doAssert w.buildings[barracksIndex].waitingTraining == 1
  doAssert w.buildings[hallIndex].waitingTraining == 1
  w.advance(1)
  doAssert not w.tileOpen(37, 22) and w.tileOpen(20, 18)
  doAssert w.buildings[hallIndex].waitingTraining == 1
  doAssert w.buildings[barracksIndex].waitingTraining == 1
  w.advance(1)
  doAssert w.buildings[hallIndex].waitingTraining == 0
  doAssert w.buildings[barracksIndex].waitingTraining == 1
  w.advance(1)
  doAssert w.buildings[barracksIndex].waitingTraining == 0
  doAssert w.players[0].gold == farm.gold
  doAssert firstWorker.orderQueue.len == 1

block plainTrainingPrepaysAndCanCancelIndependentlyOfADeferredSlot:
  let
    w = trafficFixture(0, "open").world
    church = w.addFixtureBuilding(0, ChurchBuilding, 26, 22)
    index = w.buildingIndex(church)
    cleric = unitOf(0, ClericUnit)
    foodBefore = w.players[0].foodUsed
  w.players[0].gold = 0
  w.players[0].wood = 0
  doAssert not w.applyTrain(0, church, ClericUnit.ord)
  doAssert w.applyTrain(0, church, MageUnit.ord, deferred = true)
  let ghost = w.buildings[index].queueTickets[0]
  doAssert w.players[0].foodUsed == foodBefore
  w.players[0].gold = cleric.gold
  w.players[0].wood = cleric.wood
  doAssert w.applyTrain(0, church, ClericUnit.ord)
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  doAssert w.players[0].foodUsed == foodBefore
  doAssert w.buildings[index].queueFunding[0] == TrainingFunded
  doAssert w.buildings[index].queueFunding[1] == TrainingWaiting
  let paid = w.buildings[index].queueTickets[0]
  doAssert w.applyCancelTraining(0, church, ghost)
  doAssert not w.applyCancelTraining(0, church, ghost)
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  doAssert w.players[0].foodUsed == foodBefore
  doAssert w.applyCancelTraining(0, church, paid)
  doAssert not w.applyCancelTraining(0, church, paid)
  doAssert w.players[0].gold == cleric.gold and w.players[0].wood == cleric.wood
  doAssert w.players[0].foodUsed == foodBefore

block deferredTrainingFinishesBeforeTheFarmCreatesFood:
  let
    w = trafficFixture(0, "open").world
    worker = w.workerAt(20, 20)
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    peon = unitOf(0, PeonUnit)
    farm = BuildingTable[FarmBuilding]
    foodBefore = w.players[0].foodUsed
  w.players[0].foodCap = foodBefore
  w.players[0].gold = peon.gold + farm.gold
  w.players[0].wood = peon.wood + farm.wood
  doAssert w.applyRepeatTraining(0, hall, true)
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  let ticket = w.buildings[hallIndex].queueTickets[0]
  doAssert w.applyBuild(0, worker.id, FarmBuilding.ord, 21, 20, append = true)
  w.advance(1)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.buildings[hallIndex].trainTicks == peon.trainTicks - 1
  doAssert w.players[0].gold == farm.gold and w.players[0].foodUsed == foodBefore
  doAssert w.tileOpen(21, 20)
  w.advance(1)
  doAssert not w.tileOpen(21, 20)
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  w.advance(peon.trainTicks - 2)
  doAssert w.buildings[hallIndex].trainTicks == 0
  doAssert w.buildings[hallIndex].queueLength == 1
  doAssert w.buildings[hallIndex].queueTickets[0] == ticket
  doAssert w.players[0].unitsTrained == 0 and w.players[0].foodUsed == foodBefore

  w.advance(farm.buildTicks - peon.trainTicks + 2)
  doAssert w.players[0].unitsTrained == 1
  doAssert w.buildings[hallIndex].queueLength == 1
  doAssert w.buildings[hallIndex].queueTickets[0] > ticket
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingWaiting
  doAssert w.players[0].gold == 0 and w.players[0].foodUsed == foodBefore + peon.food

block oneOfTwoFinishedTraineesCanUseTheLastFood:
  let
    w = trafficFixture(0, "open").world
    first = w.hallFor(0)
    second = w.addFixtureBuilding(0, TownHallBuilding, 20, 20)
    secondIndex = w.buildingIndex(second)
    peon = unitOf(0, PeonUnit)
    foodBefore = w.players[0].foodUsed
    firstUnit = w.nextUnitId
  w.players[0].foodCap = foodBefore + peon.food
  w.players[0].gold = 2 * peon.gold
  w.players[0].wood = 2 * peon.wood
  doAssert w.applyTrain(0, first, PeonUnit.ord)
  doAssert w.applyTrain(0, second, PeonUnit.ord, deferred = true)
  w.advance(peon.trainTicks)
  doAssert w.productionSite(first).queueLength == 0
  doAssert w.buildings[secondIndex].trainTicks == 0
  doAssert w.buildings[secondIndex].queueLength == 1
  doAssert w.players[0].unitsTrained == 1
  doAssert w.players[0].foodUsed == foodBefore + peon.food
  w.damageEntity(firstUnit, w.units[w.unitIndex(firstUnit)].hp)
  doAssert w.players[0].foodUsed == foodBefore
  w.advance(1)
  doAssert w.buildings[secondIndex].queueLength == 0
  doAssert w.players[0].unitsTrained == 2
  doAssert w.players[0].foodUsed == foodBefore + peon.food

block losingAProducerClearsItsWaitingOrdersWithoutRefundingThem:
  let
    w = trafficFixture(0, "open").world
    church = w.addFixtureBuilding(0, ChurchBuilding, 26, 22)
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    peon = unitOf(0, PeonUnit)
    foodBefore = w.players[0].foodUsed
  w.players[0].gold = peon.gold
  w.players[0].wood = peon.wood
  doAssert w.applyTrain(0, church, MageUnit.ord, deferred = true)
  doAssert w.applyTrain(0, church, MageUnit.ord, deferred = true)
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  w.advance(2)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingWaiting
  doAssert w.players[0].gold == peon.gold
  w.damageEntity(church, w.buildings[w.buildingIndex(church)].hp)
  doAssert w.players[0].gold == peon.gold and w.players[0].foodUsed == foodBefore
  w.advance(2)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.players[0].gold == 0 and w.players[0].foodUsed == foodBefore
  w.players[0].foodCap = foodBefore
  w.advance(peon.trainTicks)
  doAssert w.buildings[hallIndex].queueLength == 1 and w.buildings[hallIndex].trainTicks == 0
  w.damageEntity(hall, w.buildings[hallIndex].hp)
  doAssert w.buildings[hallIndex].queueLength == 0
  doAssert w.players[0].gold == 0 and w.players[0].foodUsed == foodBefore

block cancellingOneDeferredOrderLeavesItsSourceEnrolled:
  let
    w = trafficFixture(0, "open").world
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    barracks = w.addFixtureBuilding(0, BarracksBuilding, 26, 22)
    barracksIndex = w.buildingIndex(barracks)
    peon = unitOf(0, PeonUnit)
    soldier = unitOf(0, SoldierUnit)
  w.players[0].gold = peon.gold + soldier.gold
  w.players[0].wood = peon.wood + soldier.wood
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  doAssert w.applyTrain(0, barracks, SoldierUnit.ord, deferred = true)
  let cancelled = w.buildings[hallIndex].queueTickets[0]
  doAssert w.applyCancelTraining(0, hall, cancelled)
  doAssert not w.applyCancelTraining(0, hall, cancelled)
  doAssert w.players[0].gold == peon.gold + soldier.gold
  w.advance(1)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.buildings[barracksIndex].queueFunding[0] == TrainingWaiting
  w.advance(1)
  doAssert w.buildings[barracksIndex].queueFunding[0] == TrainingDeferredFunded

block repeatAddsAFreshDeferredOrderBehindAnExistingProducer:
  let
    w = trafficFixture(0, "open").world
    barracks = w.addFixtureBuilding(0, BarracksBuilding, 26, 22)
    barracksIndex = w.buildingIndex(barracks)
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    soldier = unitOf(0, SoldierUnit)
    peon = unitOf(0, PeonUnit)
  w.players[0].foodCap = 20
  w.players[0].gold = soldier.gold
  w.players[0].wood = soldier.wood
  doAssert w.applyRepeatTraining(0, barracks, true)
  doAssert w.applyTrain(0, barracks, SoldierUnit.ord, deferred = true)
  let initial = w.buildings[barracksIndex].queueTickets[0]
  w.advance(2)
  doAssert w.buildings[barracksIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  let clone = w.clone()
  for tick in 0 ..< soldier.trainTicks + TickRate:
    if w.players[0].unitsTrained > 0: break
    w.tickWorld(nil)
    clone.tickWorld(nil)
    doAssert Game(world: w).stateHash() == Game(world: clone).stateHash()
  doAssert w.players[0].unitsTrained == 1
  doAssert w.buildings[barracksIndex].queueLength == 1
  doAssert w.buildings[barracksIndex].queueTickets[0] > initial
  doAssert w.buildings[barracksIndex].queueFunding[0] == TrainingWaiting
  w.players[0].gold = peon.gold
  w.advance(2)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.buildings[barracksIndex].queueFunding[0] == TrainingWaiting
  doAssert w.applyRepeatTraining(0, barracks, false)
  w.players[0].gold = soldier.gold
  w.advance(soldier.trainTicks + peon.trainTicks + 2 * TickRate)
  doAssert w.players[0].unitsTrained == 3
  doAssert w.buildings[barracksIndex].queueLength == 0

block repeatCopiesAPrepaidUnitAsDeferred:
  let
    w = trafficFixture(0, "open").world
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    peon = unitOf(0, PeonUnit)
  w.players[0].gold = peon.gold
  w.players[0].wood = peon.wood
  doAssert w.applyRepeatTraining(0, hall, true)
  doAssert w.applyTrain(0, hall, PeonUnit.ord)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingFunded
  let firstTicket = w.buildings[hallIndex].queueTickets[0]
  w.advance(peon.trainTicks)
  doAssert w.players[0].unitsTrained == 1
  doAssert w.buildings[hallIndex].queueLength == 1
  doAssert w.buildings[hallIndex].queueTickets[0] > firstTicket
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingWaiting
  doAssert w.players[0].gold == 0
  w.players[0].gold = peon.gold
  w.players[0].wood = peon.wood
  w.advance(peon.trainTicks + 2)
  doAssert w.players[0].unitsTrained == 2
  doAssert w.buildings[hallIndex].queueLength == 1
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingWaiting
  doAssert w.players[0].gold == 0

echo "Global build queue: prepayment, source rotation, cancellation and repeat passed"
