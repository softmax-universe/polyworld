## Construction and training share the player's order of deferred purchases.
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

block oldestConstructionReceivesFundsBeforeEveryCheaperDeferredOrder:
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
  w.players[0].gold = barracks.gold - 1
  w.players[0].wood = barracks.wood + farm.wood
  w.players[1].gold = otherPeon.gold
  w.players[1].wood = otherPeon.wood
  doAssert barracks.gold > peon.gold and barracks.gold > farm.gold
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
  w.advance(3)
  doAssert w.buildings[otherHallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.players[1].gold == 0
  doAssert w.players[0].gold == barracks.gold - 1
  inc w.players[0].gold
  w.advance(2)
  doAssert not constructionInRange(site, worker)
  doAssert w.players[0].gold == barracks.gold,
    "Travel time alone must not charge a deferred blueprint"
  dec w.players[0].gold
  for tick in 0 ..< 45 * TickRate:
    if constructionInRange(site, worker): break
    w.tickWorld(nil)
  doAssert constructionInRange(site, worker)
  w.advance(2)
  doAssert w.players[0].gold == barracks.gold - 1
  doAssert w.players[0].wood == barracks.wood + farm.wood
  doAssert w.tileOpen(siteOrigin) and w.tileOpen(farmOrigin)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingWaiting
  inc w.players[0].gold
  discard w.awaitFoundation(0, BarracksBuilding, siteOrigin.x, siteOrigin.y)
  doAssert w.players[0].gold == 0 and w.players[0].wood == farm.wood
  doAssert w.tileOpen(farmOrigin)
  w.players[0].gold = peon.gold
  w.advance(2)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.players[0].gold == 0 and w.players[0].foodUsed == foodBefore + peon.food
  doAssert w.tileOpen(farmOrigin)
  w.players[0].gold = farm.gold
  discard w.awaitFoundation(0, FarmBuilding, farmOrigin.x, farmOrigin.y)
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0

block aProducerAlreadyTrainingDelaysItsDeferredSlotBeforeLaterConstruction:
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
  doAssert w.tileOpen(21, 20)
  doAssert w.players[0].gold == peon.gold + farm.gold
  discard w.awaitFoundation(0, FarmBuilding, 21, 20)
  doAssert w.players[0].unitsTrained == 1
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.players[0].gold == 0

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
  doAssert w.players[0].foodUsed == foodBefore + cleric.food
  doAssert w.buildings[index].queueFunding[0] == TrainingFunded
  doAssert w.buildings[index].queueFunding[1] == TrainingWaiting
  let paid = w.buildings[index].queueTickets[0]
  doAssert w.applyCancelTraining(0, church, ghost)
  doAssert not w.applyCancelTraining(0, church, ghost)
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  doAssert w.players[0].foodUsed == foodBefore + cleric.food
  doAssert w.applyCancelTraining(0, church, paid)
  doAssert not w.applyCancelTraining(0, church, paid)
  doAssert w.players[0].gold == cleric.gold and w.players[0].wood == cleric.wood
  doAssert w.players[0].foodUsed == foodBefore

block deferredTrainingWaitsForFoodBeforeSpending:
  let
    w = trafficFixture(0, "open").world
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    peon = unitOf(0, PeonUnit)
    foodBefore = w.players[0].foodUsed
  w.players[0].foodCap = foodBefore
  w.players[0].gold = peon.gold
  w.players[0].wood = peon.wood
  doAssert not w.applyTrain(0, hall, PeonUnit.ord)
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  w.advance(2)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingWaiting
  doAssert w.players[0].gold == peon.gold and w.players[0].foodUsed == foodBefore
  discard w.addFixtureBuilding(0, FarmBuilding, 20, 20)
  w.advance(2)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.players[0].gold == 0 and w.players[0].foodUsed == foodBefore + peon.food

block losingAProducerRemovesItsUnpaidHeadWithoutRefundingIt:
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
  doAssert w.applyTrain(0, hall, PeonUnit.ord, deferred = true)
  w.advance(2)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingWaiting
  doAssert w.players[0].gold == peon.gold
  w.damageEntity(church, w.buildings[w.buildingIndex(church)].hp)
  doAssert w.players[0].gold == peon.gold and w.players[0].foodUsed == foodBefore
  w.advance(2)
  doAssert w.buildings[hallIndex].queueFunding[0] == TrainingDeferredFunded
  doAssert w.players[0].gold == 0 and w.players[0].foodUsed == foodBefore + peon.food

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

block repeatNeverCopiesAPrepaidUnit:
  let
    w = trafficFixture(0, "open").world
    hall = w.hallFor(0)
    hallIndex = w.buildingIndex(hall)
    peon = unitOf(0, PeonUnit)
  w.players[0].gold = peon.gold * 2
  w.players[0].wood = peon.wood * 2
  doAssert w.applyRepeatTraining(0, hall, true)
  doAssert w.applyTrain(0, hall, PeonUnit.ord)
  w.advance(peon.trainTicks * 2 + TickRate)
  doAssert w.players[0].unitsTrained == 1
  doAssert w.buildings[hallIndex].queueLength == 0
  doAssert w.players[0].gold == peon.gold

echo "Global build queue: prepayment, shared priority, cancellation and repeat passed"
