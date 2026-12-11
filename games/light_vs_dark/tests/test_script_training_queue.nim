## BASIC uses the same recorded orders as the player for production queues.
import std/strformat
import bassy
import constructionfixture, trafficfixture, ../[bots, replays]

const Duration = TickRate * 120

let
  world = trafficFixture(0, "open").world
  game = newGame(world.map, Duration)
  church = world.addFixtureBuilding(0, ChurchBuilding, 24, 12)
  enemyChurch = world.addFixtureBuilding(1, ChurchBuilding, 48, 48)
  mage = unitOf(0, MageUnit)
  cleric = unitOf(0, ClericUnit)
world.maximumTicks = Duration
game.world = world
for player in world.players.mitems:
  player.gold = 20000
  player.wood = 20000
  player.foodCap = 100
doAssert world.applyTrain(1, enemyChurch, MageUnit.ord)
doAssert world.applyTrain(0, church, MageUnit.ord)
let
  churchIndex = world.buildingIndex(church)
  enemyIndex = world.buildingIndex(enemyChurch)
  enemyTicket = world.buildings[enemyIndex].queueTickets[0]
  before = world.players[0]
  initial = world.clone()
var setup = Setup(mapSeed: world.map.seed, tickRate: TickRate.uint16,
  gridTiles: world.map.side.uint16, decisionTicks: DecisionTicks.uint16,
  maximumTicks: world.maximumTicks.uint32, mapHash: 1, contentHash: contentHash())
for player, origin in world.map.hallOrigin:
  setup.players.add ReplayPlayerSetup(id: player.int32,
    startX: origin.x.int32, startY: origin.y.int32)
game.recorder = initReplayRecorder(setup)
game.loadBots([&"""
if worldTick = {DecisionTicks} then
  print trainingCount({church}) = 1
  print canTrain({church}, {ClericUnit.ord})
  print train({church}, {ClericUnit.ord}) = 0
  print train({church}, {ClericUnit.ord}) = 0
  print trainingCount({enemyChurch}) = 0
  print trainingTicket({enemyChurch}, 0) = 0
  print cancelTraining({enemyChurch}, {enemyTicket}) = 0
  print cancelTraining({church}, 99) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks} then
  print trainingCount({church}) = 3
  print trainingKind({church}, 0) = {MageUnit.ord}
  print trainingKind({church}, 1) = {ClericUnit.ord}
  print trainingKind({church}, 2) = {ClericUnit.ord}
  print trainingKind({church}, 3) = -1
  print trainingTicket({church}, -1) = 0
  print trainingTicket({church}, 3) = 0
  firstTicket = trainingTicket({church}, 0)
  middleTicket = trainingTicket({church}, 1)
  lastTicket = trainingTicket({church}, 2)
  print firstTicket = 1
  print middleTicket > firstTicket
  print lastTicket > middleTicket
  activeTicks = trainingTicks({church})
  print activeTicks > 0
  print cancelTraining({church}, middleTicket) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks * 2} then
  print cancelTraining({church}, middleTicket) = 0
  print trainingCount({church}) = 2
  print trainingTicket({church}, 1) = lastTicket
  print trainingTicks({church}) = activeTicks - {BotCommandDelayTicks}
  print cancelTraining({church}, firstTicket) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks * 3} then
  print trainingCount({church}) = 1
  print trainingTicket({church}, 0) = lastTicket
  print trainingTicks({church}) = unitTrainTicks({ClericUnit.ord})
end if
""", ""])
var values: seq[int32]
game.brains[0].output = proc(event: PrintEvent) =
  if event.kind == ValuePrint: values.add event.value
proc decide(w: World) = game.runBotDecisions()
for tick in 0 ..< DecisionTicks + BotCommandDelayTicks * 3 + cleric.trainTicks + 4:
  world.tickWorld(decide)
  game.recorder.recordHash(game.stateHash())
doAssert not game.brains[0].failed, game.brains[0].lastError
doAssert values.len == 28
for index, value in values:
  doAssert value != 0, &"BASIC training assertion {index} returned {value}"
doAssert world.players[0].gold == before.gold + mage.gold - cleric.gold
doAssert world.players[0].wood == before.wood + mage.wood - cleric.wood
doAssert world.players[0].foodUsed == before.foodUsed + cleric.food
doAssert world.players[0].unitsTrained == 1
doAssert world.buildings[churchIndex].queueLength == 0

let
  data = decodeReplay(encodeReplay(game.recorder.data))
  playback = Game(world: initial)
  cursor = initReplayPlayer(data)
doAssert data.actions.len == 4
doAssert data.actions[0].kind == ActionTrain and data.actions[1].kind == ActionTrain
doAssert data.actions[2].kind == ActionCancelTraining
doAssert data.actions[3].kind == ActionCancelTraining
proc replay(w: World) =
  var action: ReplayAction
  while cursor.takeActionAt(w.tick.uint32, action):
    doAssert w.applyReplayAction(action)
for hash in data.hashes:
  playback.world.tickWorld(replay)
  doAssert playback.stateHash() == hash
doAssert cursor.finished
echo "BASIC training queue inspection, cancellation, refunds and replay passed"

block deferredTrainingCanRepeatWithoutPrepaying:
  let
    world = trafficFixture(0, "open").world
    game = newGame(world.map, Duration)
    church = world.addFixtureBuilding(0, ChurchBuilding, 24, 12)
    enemyChurch = world.addFixtureBuilding(1, ChurchBuilding, 48, 48)
    index = world.buildingIndex(church)
    kind = ClericUnit.ord
    stats = unitOf(0, ClericUnit)
    initialFood = world.players[0].foodUsed
  game.world = world
  world.maximumTicks = Duration
  world.players[0].gold = 0
  world.players[0].wood = 0
  world.players[0].foodCap = 100
  game.loadBots([&"""
if worldTick = {DecisionTicks} then
  print canTrain({church}, {kind}) = 0
  print canQueueTrain({church}, {kind})
  print canQueueTrain({enemyChurch}, {kind}) = 0
  print train({church}, {kind}) = 0
  print queueTrain({enemyChurch}, {kind}) = 0
  print setTrainingRepeat({enemyChurch}, 1) = 0
  print setTrainingRepeat({church}, 2) = 0
  print trainingRepeat({church}) = 0
  print setTrainingRepeat({church}, 1) = 0
  print queueTrain({church}, {kind}) = 0
  print queueTrain({church}, {kind}) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks} then
  print trainingRepeat({church})
  print trainingCount({church}) = 2
  print trainingKind({church}, 0) = {kind}
  print trainingTicks({church}) = 0
  print trainingPaid({church}, 0) = 0
  print trainingDeferred({church}, 0)
  print trainingDeferred({church}, 4) = 0
  print cancelTraining({church}, trainingTicket({church}, 1)) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks * 2} then
  print trainingCount({church}) = 1
elseif worldTick = {DecisionTicks + BotCommandDelayTicks * 2 + 2} then
  print trainingPaid({church}, 0)
  print trainingDeferred({church}, 0)
end if
""", ""])
  var values: seq[int32]
  game.brains[0].output = proc(event: PrintEvent) =
    if event.kind == ValuePrint: values.add event.value
  proc decideDeferred(w: World) = game.runBotDecisions()
  for _ in 0 ..< DecisionTicks + BotCommandDelayTicks * 2:
    world.tickWorld(decideDeferred)
  doAssert values.len == 20, $values
  doAssert world.players[0].gold == 0 and world.players[0].wood == 0
  doAssert world.players[0].foodUsed == initialFood
  let firstTicket = world.buildings[index].queueTickets[0]
  doAssert firstTicket > 0

  world.players[0].gold = stats.gold
  world.players[0].wood = stats.wood
  for _ in 0 ..< stats.trainTicks + DecisionTicks * 2:
    world.tickWorld(decideDeferred)
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert values.len == 22, $values
  for index, value in values:
    doAssert value != 0, &"BASIC deferred training assertion {index} returned {value}"
  doAssert world.players[0].unitsTrained == 1
  doAssert world.players[0].gold == 0 and world.players[0].wood == 0
  doAssert world.players[0].foodUsed == initialFood + stats.food
  doAssert world.buildings[index].queueLength == 1
  doAssert world.buildings[index].queueFunding[0] == TrainingWaiting
  doAssert world.buildings[index].queueTickets[0] > firstTicket
  echo "BASIC deferred training spends at start and repeats with a new unpaid ticket"

block trainingRepeatAndRallyOnAnOwnedGhostFollowTheProducer:
  let
    world = trafficFixture(0, "open").world
    game = newGame(world.map, Duration)
    worker = world.spawnUnit(0, PeonUnit, tile2(20, 20))
    opponent = world.spawnUnit(1, PeonUnit, tile2(40, 40))
    building = BuildingTable[BarracksBuilding]
    trainee = unitOf(0, SoldierUnit)
  game.world = world
  world.maximumTicks = Duration
  world.players[0].gold = 0
  world.players[0].wood = 0
  doAssert world.applyBuild(1, opponent, BarracksBuilding.ord, 45, 40, append = true)
  var enemyProducer: int32
  for order in world.units[world.unitIndex(opponent)].plannedBuilds:
    enemyProducer = order.buildId
  doAssert enemyProducer.isPlayerBuildingId
  doAssert world.applySetRally(1, enemyProducer, 48, 35)
  game.loadBots([&"""
if worldTick = {DecisionTicks} then
  print buildQueueProducer({opponent}, 0) = 0
  print canQueueTrain({enemyProducer}, {SoldierUnit.ord}) = 0
  print queueTrain({enemyProducer}, {SoldierUnit.ord}) = 0
  print setTrainingRepeat({enemyProducer}, 1) = 0
  print rallyX({enemyProducer}) = -1
  print setRally({enemyProducer}, 30, 20) = 0
  print clearRally({enemyProducer}) = 0
  print queueBuild({worker}, {BarracksBuilding.ord}, 25, 20) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks} then
  producer = buildQueueProducer({worker}, 0)
  print producer > 0
  print canTrain(producer, {SoldierUnit.ord}) = 0
  print train(producer, {SoldierUnit.ord}) = 0
  print canQueueTrain(producer, {SoldierUnit.ord})
  print trainingRepeat(producer) = 0
  print setTrainingRepeat(producer, 1) = 0
  print queueTrain(producer, {SoldierUnit.ord}) = 0
  print queueTrain(producer, {SoldierUnit.ord}) = 0
  print setRally(producer, 30, 20) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks * 2} then
  print trainingCount(producer) = 2
  print trainingDeferred(producer, 0)
  print trainingPaid(producer, 0) = 0
  print trainingTicks(producer) = 0
  print cancelTraining(producer, trainingTicket(producer, 1)) = 0
  print rallyKind(producer) = {RallyMove.ord}
  print rallyX(producer) = 30 and rallyY(producer) = 20
  print clearRally(producer) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks * 3} then
  print trainingCount(producer) = 1
  print rallyKind(producer) = -1
  print setRally(producer, 32, 20) = 0
end if
""", ""])
  var values: seq[int32]
  game.brains[0].output = proc(event: PrintEvent) =
    if event.kind == ValuePrint: values.add event.value
  proc decideBeforeConstruction(w: World) = game.runBotDecisions()
  for _ in 0 ..< DecisionTicks + BotCommandDelayTicks * 4:
    world.tickWorld(decideBeforeConstruction)
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert values.len == 28, $values
  for index, value in values:
    doAssert value != 0, &"BASIC prebuild training assertion {index} returned {value}"
  var producer: int32
  for order in world.units[world.unitIndex(worker)].plannedBuilds:
    producer = order.buildId
  doAssert producer.isPlayerBuildingId and world.buildingIndex(producer) < 0
  let blueprint = world.productionSite(producer)
  doAssert blueprint.repeatTraining and blueprint.queueLength == 1
  doAssert blueprint.hasRally and blueprint.rally == tile2(32, 20)
  doAssert world.productionSite(enemyProducer).rally == tile2(48, 35)
  doAssert world.players[0].gold == 0 and world.players[0].wood == 0

  world.players[0].gold = building.gold + trainee.gold
  world.players[0].wood = building.wood + trainee.wood
  for _ in 0 ..< (building.buildTicks + trainee.trainTicks + TickRate * 10):
    if world.players[0].unitsTrained != 0: break
    world.tickWorld(decideBeforeConstruction)
  doAssert world.players[0].unitsTrained == 1
  let barracks = world.productionSite(producer)
  doAssert barracks.state == BuildingComplete and barracks.repeatTraining
  doAssert barracks.hasRally and barracks.rally == blueprint.rally
  doAssert barracks.queueLength == 1 and barracks.queueFunding[0] == TrainingWaiting
  doAssert barracks.queueTickets[0] > blueprint.queueTickets[0]
  let trained = world.units[^1]
  doAssert trained.kind == SoldierUnit and trained.goal == blueprint.rally
  echo "BASIC prebuild training, Repeat, and rallies follow the blueprint into production"

block researchOnAnOwnedGhostSharesTheProductionQueue:
  let
    world = trafficFixture(0, "open").world
    game = newGame(world.map, Duration)
    worker = world.spawnUnit(0, PeonUnit, tile2(20, 20))
    opponent = world.spawnUnit(1, PeonUnit, tile2(40, 40))
    building = BuildingTable[BlacksmithBuilding]
    researchCost = researchStats(RunedPlating, 1)
  game.world = world
  world.maximumTicks = Duration
  discard world.addFixtureBuilding(0, BarracksBuilding, 15, 20)
  discard world.addFixtureBuilding(1, BarracksBuilding, 53, 45)
  world.players[0].gold = 0
  world.players[0].wood = 0
  world.players[1].gold = 0
  world.players[1].wood = 0
  doAssert world.applyBuild(1, opponent, BlacksmithBuilding.ord, 45, 40, append = true)
  var rival: int32
  for order in world.units[world.unitIndex(opponent)].plannedBuilds:
    rival = order.buildId
  doAssert rival.isPlayerBuildingId
  doAssert world.applyResearch(1, rival, TemperedEdges.ord, deferred = true)
  let rivalTicket = world.ghostProducer(rival).researchQueue[0].ticket
  game.loadBots([&"""
if worldTick = {DecisionTicks} then
  print queuedResearchCount({rival}) = 0
  print queuedResearchKind({rival}, 0) = -1
  print queuedResearchTicket({rival}, 0) = 0
  print canQueueResearch({rival}, {TemperedEdges.ord}) = 0
  print queueResearch({rival}, {TemperedEdges.ord}) = 0
  print cancelResearch({rival}, {rivalTicket}) = 0
  print queueBuild({worker}, {BlacksmithBuilding.ord}, 25, 20) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks} then
  smith = buildQueueProducer({worker}, 0)
  print smith > 0
  print canResearch(smith, {RunedPlating.ord}) = 0
  print research(smith, {RunedPlating.ord}) = 0
  print canQueueResearch(smith, {RunedPlating.ord})
  print queueResearch(smith, {RunedPlating.ord}) = 0
  print queueResearch(smith, {TemperedEdges.ord}) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks * 2} then
  print queuedResearchCount(smith) = 2
  print queuedResearchKind(smith, 0) = {RunedPlating.ord}
  print queuedResearchKind(smith, 1) = {TemperedEdges.ord}
  print queuedResearchKind(smith, 2) = -1
  first = queuedResearchTicket(smith, 0)
  second = queuedResearchTicket(smith, 1)
  print first > 0 and second > first
  print cancelResearch(smith, second) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks * 3} then
  print cancelResearch(smith, second) = 0
  print queuedResearchCount(smith) = 1
  print queuedResearchTicket(smith, 0) = first
end if
""", ""])
  var values: seq[int32]
  game.brains[0].output = proc(event: PrintEvent) =
    if event.kind == ValuePrint: values.add event.value
  proc decideResearch(w: World) = game.runBotDecisions()
  for _ in 0 ..< DecisionTicks + BotCommandDelayTicks * 3:
    world.tickWorld(decideResearch)
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert values.len == 22, $values
  for index, value in values:
    doAssert value != 0, &"BASIC deferred research assertion {index} returned {value}"
  var producer: int32
  for order in world.units[world.unitIndex(worker)].plannedBuilds:
    producer = order.buildId
  doAssert producer.isPlayerBuildingId and world.buildingIndex(producer) < 0
  doAssert world.ghostProducer(producer).researchQueue.len == 1
  doAssert world.ghostProducer(rival).researchQueue[0].ticket == rivalTicket
  doAssert world.players[0].gold == 0 and world.players[0].wood == 0

  world.players[0].gold = building.gold + researchCost.gold
  world.players[0].wood = building.wood + researchCost.wood
  for _ in 0 ..< building.buildTicks + researchCost.ticks + TickRate * 10:
    if world.researchLevel(0, RunedPlating) == 1: break
    world.tickWorld(decideResearch)
  doAssert world.productionSite(producer).state == BuildingComplete
  doAssert world.productionSite(producer).researchQueue.len == 0
  doAssert world.researchLevel(0, RunedPlating) == 1
  doAssert world.researchLevel(0, TemperedEdges) == 0
  doAssert world.players[0].gold == 0 and world.players[0].wood == 0
  echo "BASIC prebuild research inspection, exact cancellation and deferred funding passed"
