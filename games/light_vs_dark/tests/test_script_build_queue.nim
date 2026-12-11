## Construction plans are visible and cancellable through the BASIC policy API.
import std/strformat
import bassy, polyworld/tapes
import trafficfixture, ../[bots, multiplayer, replays]

const Duration = 60 * TickRate

proc fixture(): Game =
  let world = trafficFixture(0, "open").world
  result = newGame(world.map, Duration)
  result.world = world

proc capture(game: Game, source: string): ref seq[int32] =
  game.loadBots([source, ""])
  new(result)
  let output = result
  game.brains[0].output = proc(event: PrintEvent) =
    if event.kind == ValuePrint: output[].add event.value

proc checkOutput(game: Game, values: openArray[int32], expected: int) =
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert values.len == expected, $values
  for index, value in values:
    doAssert value != 0, &"BASIC assertion {index} returned {value}"

block cancelOneBuildRetainsOtherOrdersWithoutSpendingFunds:
  let
    game = fixture()
    world = game.world
    worker = world.spawnUnit(0, PeonUnit, tile2(20, 20))
    other = world.spawnUnit(0, PeonUnit, tile2(20, 24))
    foreign = world.spawnUnit(1, PeonUnit, tile2(40, 40))
    farm = FarmBuilding.ord.int32
    cost = BuildingTable[FarmBuilding]
  world.players[0].gold = cost.gold
  world.players[0].wood = cost.wood
  doAssert world.applyBuild(1, foreign, farm, 45, 40)
  let values = game.capture(&"""
if worldTick = 0 then
  print moveUnit({worker}, 24, 20) = 0
  print queueBuild({worker}, {farm}, 30, 20) = 0
  print queueMove({worker}, 27, 20) = 0
  print queueBuild({worker}, {farm}, 35, 20) = 0
  print queueBuild({worker}, {farm}, 40, 20) = 0
elseif worldTick = {BotCommandDelayTicks} then
  print buildQueueCount({worker}) = 3
  print buildQueueKind({worker}, 1) = {farm}
  print buildQueueX({worker}, 1) = 35
  print buildQueueY({worker}, 1) = 20
  print buildQueuePaid({worker}, 0) = 0
  print buildQueuePaid({worker}, 1) = 0
  print buildQueueCount({foreign}) = 0
  print buildQueueKind({foreign}, 0) = -1
  print buildQueueTicket({foreign}, 0) = 0
  print buildQueueKind({worker}, -1) = -1
  firstTicket = buildQueueTicket({worker}, 0)
  middleTicket = buildQueueTicket({worker}, 1)
  lastTicket = buildQueueTicket({worker}, 2)
  print firstTicket = 1
  print cancelQueuedBuild({foreign}, firstTicket) = 0
  print cancelQueuedBuild({other}, firstTicket) = 0
  print cancelQueuedBuild({worker}, middleTicket) = 0
elseif worldTick = {BotCommandDelayTicks * 2} then
  print buildQueueCount({worker}) = 2
  print buildQueueTicket({worker}, 1) = lastTicket
  print cancelQueuedBuild({worker}, firstTicket) = 0
elseif worldTick = {BotCommandDelayTicks * 3} then
  print buildQueueTicket({worker}, 0) = lastTicket
  print buildQueuePaid({worker}, 0) = 0
  print buildQueueX({worker}, 0) = 40
  print queuedOrderCount({worker}) = 2
  print queuedOrderKind({worker}, 0) = {ActionMove}
  print queuedOrderFirst({worker}, 0) = 27
  print cancelQueuedBuild({worker}, firstTicket) = 0
end if
""")
  for step in 0 .. 3:
    world.tick = step.int32 * BotCommandDelayTicks
    game.runBotDecisions()
  game.checkOutput(values[], 29)
  doAssert world.players[0].gold == cost.gold and world.players[0].wood == cost.wood
  doAssert world.units[world.unitIndex(worker)].goal == tile2(24, 20)
  doAssert world.units[world.unitIndex(foreign)].hasBuildPlan

block cancelPromotedGhostWithSameTicketAndReplay:
  let
    game = fixture()
    world = game.world
    worker = world.spawnUnit(0, PeonUnit, tile2(20, 20))
    farm = FarmBuilding.ord
  world.players[0].gold = 10000
  world.players[0].wood = 10000
  let initial = world.clone()
  var setup = Setup(mapSeed: world.map.seed, tickRate: TickRate.uint16,
    gridTiles: world.map.side.uint16, decisionTicks: DecisionTicks.uint16,
    maximumTicks: Duration.uint32, mapHash: 1, contentHash: contentHash())
  for player, origin in world.map.hallOrigin:
    setup.players.add ReplayPlayerSetup(id: player.int32,
      startX: origin.x.int32, startY: origin.y.int32)
  game.recorder = initReplayRecorder(setup)
  let values = game.capture(&"""
if worldTick = {DecisionTicks} then
  print moveUnit({worker}, 23, 20) = 0
  print queueBuild({worker}, {farm}, 33, 20) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks} then
  original = buildQueueTicket({worker}, 0)
  print original > 0
end if
if worldTick > {DecisionTicks + BotCommandDelayTicks} and cancelled = 0 and plannedBuildKind({worker}) = {farm} then
  print buildQueueTicket({worker}, 0) = original
  print cancelQueuedBuild({worker}, original) = 0
  print build({worker}, {farm}, 33, 20) = 0
  cancelled = 1
  cancelTick = worldTick + {BotCommandDelayTicks}
end if
if cancelled = 1 and worldTick = cancelTick then
  replacement = buildQueueTicket({worker}, 0)
  print replacement > original
  print cancelQueuedBuild({worker}, original) = 0
  cancelled = 2
end if
if cancelled = 2 and buildQueueCount({worker}) = 0 then
  print cancelQueuedBuild({worker}, replacement) = 0
  cancelled = 3
end if
""")
  proc decide(w: World) =
    game.runBotDecisions()
  for _ in 0 ..< Duration:
    world.tickWorld(decide)
    game.recorder.recordHash(game.stateHash())
  game.checkOutput(values[], 9)
  let data = decodeReplay(encodeReplay(game.recorder.data))
  doAssert data.actions.len == 4
  let cancellation = data.actions[2]
  doAssert cancellation.kind == ActionCancelQueuedBuild
  var packet = decodeSubmission(encodeSubmission(cancellation))
  packet.tick = cancellation.tick
  doAssert packet == cancellation
  packet.second = 1
  doAssert not world.applyReplayAction(packet)
  var refused = false
  try: packet.validateAction(data.header.setup)
  except ReplayError: refused = true
  doAssert refused
  doAssert world.buildingCount(0) == 2

  let playback = Game(world: initial)
  let cursor = initReplayPlayer(data)
  proc replay(w: World) =
    var action: ReplayAction
    while cursor.takeActionAt(w.tick.uint32, action):
      doAssert w.applyReplayAction(action)
  for hash in data.hashes:
    playback.world.tickWorld(replay)
    doAssert playback.stateHash() == hash
  doAssert cursor.finished

echo "BASIC construction queue queries, targeted cancellation, and replay passed"
