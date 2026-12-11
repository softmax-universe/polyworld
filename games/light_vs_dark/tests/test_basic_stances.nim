## Exercises all six human stances through the BASIC VM and replay authority.
import
  std/strformat,
  bassy,
  trafficfixture, ../[bots, replays]

const Ticks = DecisionTicks + BotCommandDelayTicks * 2

let
  world = trafficFixture(0, "open").world
  game = newGame(world.map, Ticks)
  archer = world.spawnUnit(0, ArcherUnit, tile2(20, 20))
  necrolyte = world.spawnUnit(0, ClericUnit, tile2(22, 20))
  worker = world.spawnUnit(0, PeonUnit, tile2(24, 20))
  catapult = world.spawnUnit(0, CatapultUnit, tile2(26, 20))
  foreignArcher = world.spawnUnit(1, ArcherUnit, tile2(40, 40))
  foreignNecrolyte = world.spawnUnit(1, ClericUnit, tile2(42, 40))
  playback = Game(world: world.clone())
  stances = [
    ("unitHoldFire", "setHoldFire", archer, foreignArcher, NoEntity,
      0, ActionHoldFire),
    ("unitHoldPosition", "setHoldPosition", archer, foreignArcher, NoEntity,
      0, ActionHoldPosition),
    ("unitSelfPreservation", "setSelfPreservation", archer, foreignArcher,
      catapult, 1, ActionSelfPreservation),
    ("unitFireOnMove", "setFireOnMove", archer, foreignArcher, worker,
      1, ActionFireOnMove),
    ("unitAutoHeal", "setAutoHeal", necrolyte, foreignNecrolyte, worker,
      1, ActionAutoHeal),
    ("unitAutoRaise", "setAutoRaise", necrolyte, foreignNecrolyte, worker,
      1, ActionAutoRaise)]

game.world = world
var setup = Setup(mapSeed: world.map.seed, tickRate: TickRate.uint16,
  gridTiles: world.map.side.uint16, decisionTicks: DecisionTicks.uint16,
  maximumTicks: Ticks.uint32, mapHash: 1, contentHash: contentHash())
for player, tile in world.map.hallOrigin:
  setup.players.add ReplayPlayerSetup(id: player.int32, startX: tile.x.int32,
    startY: tile.y.int32)
game.recorder = initReplayRecorder(setup)

var source: string
for reader, setter, id, foreign, unsupported, initial, _ in stances.items:
  source.add &"""
if worldTick = {DecisionTicks} then
  print {reader}({id}) = {initial}
  print {reader}({foreign}) = 0
  print {setter}({foreign}, {1 - initial}) = 0
  print {setter}({unsupported}, 1) = 0
  print {setter}({id}, 2) = 0
  print {setter}({id}, {1 - initial}) = 0
  print {reader}({id}) = {initial}
elseif worldTick = {DecisionTicks + BotCommandDelayTicks} then
  print {reader}({id}) = {1 - initial}
  print {setter}({id}, {initial}) = 0
elseif worldTick = {DecisionTicks + BotCommandDelayTicks * 2} then
  print {reader}({id}) = {initial}
end if
"""

game.loadBots([source, ""])
var checks: seq[int32]
game.brains[0].output = proc(event: PrintEvent) =
  if event.kind == ValuePrint: checks.add event.value
for tick in 1 .. Ticks:
  world.tickWorld(proc(w: World) = game.runBotDecisions())
  game.recorder.recordHash(game.stateHash())
doAssert not game.brains[0].failed, game.brains[0].lastError
doAssert checks.len == 10 * stances.len
for index, check in checks:
  doAssert check != 0, &"BASIC stance assertion {index} failed"

let data = decodeReplay(encodeReplay(game.recorder.data))
doAssert data.actions.len == 2 * stances.len
for i, stance in stances:
  let (_, _, id, _, _, initial, kind) = stance
  doAssert data.actions[i].kind == kind and data.actions[i].entityId == id
  doAssert data.actions[i].first == (1 - initial).int32
  doAssert data.actions[i + stances.len].kind == kind
  doAssert data.actions[i + stances.len].first == initial.int32
let cursor = initReplayPlayer(data)
proc replayDecision(w: World) =
  var action: ReplayAction
  while cursor.takeActionAt(w.tick.uint32, action):
    doAssert w.applyReplayAction(action)
for tick in 1 .. Ticks:
  playback.world.tickWorld(replayDecision)
  doAssert playback.stateHash() == data.hashes[tick - 1]
doAssert cursor.finished

echo "BASIC stance commands, ownership, validation and replay passed"
