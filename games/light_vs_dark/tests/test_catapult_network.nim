## Two human queues through the binary relay, replayed from a declared fixture.
import
  jsony,
  polyworld/[rooms, relays, roomclients],
  ../[multiplayer, presets, sim, replays, content, controls]

var
  relay = Relay()
  clients: seq[RoomClient]
  sessions: seq[NetworkMatch]
  now = 0.0

proc exchange() =
  ## Exchanges the ordinary relay protocol until all pending bytes settle.
  for attempt in 0 ..< 30:
    var sent = false
    for i, client in clients:
      var outgoing: seq[string]
      swap(outgoing, client.outgoing)
      for bytes in outgoing:
        relay.process(i + 1, bytes, now)
        sent = true
    var outgoing: seq[Outgoing]
    swap(outgoing, relay.outgoing)
    for message in outgoing:
      doAssert not message.close
      if message.bytes.len > 0:
        clients[message.connection - 1].accept(message.bytes)
        doAssert clients[message.connection - 1].error.len == 0,
          clients[message.connection - 1].error
        sent = true
    if not sent: return
  doAssert false, "Catapult relay exchange did not settle"

proc openLane(world: World): Tile2 =
  ## Finds room for two separate manual firing lanes without changing terrain.
  for y in 10'i32 .. world.map.side - 20:
    for x in 10'i32 .. world.map.side - 20:
      var clear = true
      for row in y - 1 .. y + 10:
        for column in x - 1 .. x + 8:
          if not world.tileFree(column, row):
            clear = false
            break
        if not clear: break
      if clear: return tile2(x, y)
  raise newException(ValueError, "No open catapult lanes in the fixture map")

clearPlayerCommands()
for i in 0 ..< 2:
  clients.add RoomClient(identity: lvdIdentity(), name: "Catapult human " & $i)
  clients[i].opened()
  exchange()
var config = defaultConfig(2)
config.maxTicks = 360
config.mapSettings = MapSettings(layout: RandomLayout, size: 90, expansions: 0)
clients[0].send(RoomMessage(kind: CreateRoom, name: "Catapult orders", number: 2,
  tickRate: TickRate.uint32, flag: false, payload: config.toJson()))
exchange()
clients[1].send(RoomMessage(kind: JoinRoom, room: clients[0].snapshot.room))
exchange()
clients[0].claimHumanSeat(0)
clients[1].claimHumanSeat(1)
exchange()

var
  initial: World
  catapults, friends, enemies: array[2, int32]
  lane: Tile2
let offset = fixedVec2(0.25'fx, -0.25'fx)
for client in clients:
  let
    session = prepareNetworkMatch(client, ["", ""])
    world = session.game.world
  lane = world.openLane()
  for player in 0'i32 .. 1'i32:
    let y = lane.y.int32 + player * 8
    catapults[player] = world.spawnUnit(player, CatapultUnit,
      tile2(lane.x.int32, y))
    friends[player] = world.spawnUnit(player, PeonUnit,
      tile2(lane.x.int32 + 6, y + 1))
    enemies[player] = world.spawnUnit(1 - player, PeonUnit,
      tile2(lane.x.int32 + 6, y))
    for id in [friends[player], enemies[player]]:
      let unit = world.units[world.unitIndex(id)]
      unit.hp = 500
      unit.holdPosition = true
  world.rebuildVision()
  sessions.add session
  if initial == nil: initial = world.clone()
  else:
    doAssert Game(world: initial).stateHash() == session.game.stateHash()

exchange()
clients[0].send(RoomMessage(kind: StartMatch,
  revision: clients[0].snapshot.revision, hash: setupHash(clients[0].snapshot)))
exchange()
for session in sessions:
  doAssert session.client.events.len == 1
  session.start(session.client.events[0])
exchange()
for player, session in sessions:
  let
    before = session.game.stateHash()
    y = lane.y.int32 + player.int32 * 8
  for id in [catapults[player], friends[player]]:
    queueHoldFire(player.int32, id, true)
    queueHoldPosition(player.int32, id, true)
  queueMove(player.int32, catapults[player], lane.x.int32, y)
  queueAttackGround(player.int32, catapults[player], lane.x.int32 + 6, y,
    append = true, offset = offset)
  session.flushSubmissions()
  doAssert session.game.stateHash() == before,
    "Local catapult commands must wait for relay authority"
exchange()

var
  released, heldAgain = false
  sawHold, sawReleased: array[2, bool]
  sawWorkerHold, sawWorkerReleased: array[2, bool]
  checkedTicks = 0
for frame in 0 ..< config.maxTicks + 80:
  now += 1.0 / TickRate.float64
  relay.advance(now)
  exchange()
  for session in sessions: discard session.pump(16)
  exchange()
  let world = sessions[0].game.world
  for player in 0 .. 1:
    let
      catapult = world.units[world.unitIndex(catapults[player])]
      worker = world.units[world.unitIndex(friends[player])]
    if world.tick > 0 and world.tick < 200:
      sawHold[player] = sawHold[player] or
        (catapult.holdFire and catapult.standGround)
      sawWorkerHold[player] = sawWorkerHold[player] or
        (worker.holdFire and worker.standGround)
    if world.tick > 200 and world.tick < 240:
      sawReleased[player] = sawReleased[player] or
        (not catapult.holdFire and not catapult.standGround)
      sawWorkerReleased[player] = sawWorkerReleased[player] or
        (not worker.holdFire and not worker.standGround)
  if world.tick >= 200 and not released:
    for player, session in sessions:
      let before = session.game.stateHash()
      queueCancel(player.int32, catapults[player])
      for id in [catapults[player], friends[player]]:
        queueHoldFire(player.int32, id, false)
        queueHoldPosition(player.int32, id, false)
      session.flushSubmissions()
      doAssert session.game.stateHash() == before
    released = true
  if world.tick >= 240 and not heldAgain:
    for player, session in sessions:
      let before = session.game.stateHash()
      for id in [catapults[player], friends[player]]:
        queueHoldFire(player.int32, id, true)
        queueHoldPosition(player.int32, id, true)
      session.flushSubmissions()
      doAssert session.game.stateHash() == before
    heldAgain = true
  if world.tick == sessions[1].game.world.tick:
    doAssert sessions[0].game.stateHash() == sessions[1].game.stateHash()
    inc checkedTicks
  if sessions[0].finished and sessions[1].finished: break

doAssert released and heldAgain and checkedTicks >= config.maxTicks
for player in 0 .. 1:
  doAssert sawHold[player] and sawReleased[player]
  doAssert sawWorkerHold[player] and sawWorkerReleased[player]
for session in sessions:
  let world = session.game.world
  doAssert session.finished
  for player in 0 .. 1:
    for id in [catapults[player], friends[player]]:
      let unit = world.units[world.unitIndex(id)]
      doAssert unit.holdFire and unit.standGround
    doAssert world.units[world.unitIndex(friends[player])].hp < 500,
      "Manual ground fire must damage friendly units despite Hold Fire"
    doAssert world.units[world.unitIndex(enemies[player])].hp < 500
  let data = decodeReplay(encodeReplay(session.game.recorder.data))
  var groundOrders, holdOrders, releases, positionOrders, positionReleases: int
  for action in data.actions:
    case action.kind
    of ActionAttackGround:
      inc groundOrders
      doAssert action.append and action.offset == offset
      doAssert action.first == lane.x.int32 + 6
      doAssert action.second == lane.y.int32 + action.playerId * 8
    of ActionHoldFire:
      inc holdOrders
      if action.first == 0: inc releases
    of ActionHoldPosition:
      inc positionOrders
      if action.first == 0: inc positionReleases
      doAssert action.entityId in [catapults[action.playerId],
        friends[action.playerId]]
      doAssert action.first in [0'i32, 1'i32]
      doAssert action.second == 0 and action.third == 0
      doAssert not action.append and action.offset == FixedVec2Zero
    else: discard
  doAssert groundOrders == 2 and holdOrders == 12 and releases == 4
  doAssert positionOrders == 12 and positionReleases == 4
  let
    playback = Game(world: initial.clone())
    cursor = initReplayPlayer(data)
  proc replay(world: World) =
    ## Replays accepted commands from the same explicitly declared fixture.
    var action: ReplayAction
    while cursor.takeActionAt(world.tick.uint32, action):
      doAssert world.applyReplayAction(action)
  for expected in data.hashes:
    playback.world.tickWorld(replay)
    doAssert playback.stateHash() == expected
  doAssert playback.stateHash() == session.game.stateHash()
doAssert sessions[0].game.recorder.data.hashes ==
  sessions[1].game.recorder.data.hashes
clearPlayerCommands()
echo "Unit stance toggles and catapult ground aim: both peers and replays passed"
