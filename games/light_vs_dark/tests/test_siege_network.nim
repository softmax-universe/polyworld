## Real binary relay + two human control queues; replay from declared fixture.
## No socket/server/browser. Fixture isolates combat from construction economy.
import jsony, polyworld/[rooms, relays, roomclients],
  ../[multiplayer, presets, replays, controls]
import siegefixture

var relay = Relay()
var clients: seq[RoomClient]
var sessions: seq[NetworkMatch]
var now = 0.0
proc exchange() =
  ## Delivers both directions until the in-process relay has no outgoing data.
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
  doAssert false, "Siege relay exchange did not settle"

for i in 0 ..< 2:
  clients.add RoomClient(identity: lvdIdentity(), name: "Siege human " & $i)
  clients[i].opened()
  exchange()
var
  config = defaultConfig(2)
  map = openTrafficMap()
# Use a distinct fingerprint for the arena replay fixture.
map.hash = 0x7369656765'u64
map.settings = MapSettings(size: map.side, expansions: 0)
config.seed = map.seed
config.mapSettings = map.settings
config.maxTicks = 1800
clients[0].send(RoomMessage(kind: CreateRoom, name: "Siege fixture", number: 2,
  tickRate: TickRate.uint32, flag: false, payload: config.toJson()))
exchange()
clients[1].send(RoomMessage(kind: JoinRoom, room: clients[0].snapshot.room))
exchange()
clients[0].claimHumanSeat(0)
clients[1].claimHumanSeat(1)
exchange()
var initial: World
var catapult, hiddenCatapult, victim: int32
var towers: array[2, int32]
let center = map.side div 2
for client in clients:
  let
    session = prepareNetworkMatch(client, ["", ""])
    w = newWorld(map, config.maxTicks, config.diplomacySettings)
  session.game.world = w
  w.players[1].gold = 20000
  w.players[1].wood = 20000
  (towers, catapult) = w.siegeLane()
  # A second lane puts the shooter inside firing range and beyond worker sight.
  hiddenCatapult = w.spawnUnit(1, CatapultUnit, tile2(center + 8, center - 12))
  victim = w.spawnUnit(0, PeonUnit, tile2(center, center - 12))
  w.units[w.unitIndex(victim)].hp = 10000
  doAssert w.applyHoldPosition(0, victim, true)
  doAssert w.applySelfPreservation(0, victim, false)
  w.rebuildVision()
  doAssert not w.unitVisible(0, w.units[w.unitIndex(hiddenCatapult)])
  doAssert w.unitVisible(1, w.units[w.unitIndex(victim)])
  # Describe the fixed arena in the tape. Playback starts from the same fixture.
  let setup = addr session.game.recorder.data.header.setup
  setup.gridTiles = map.side.uint16
  setup.mapHash = map.hash
  for player, origin in map.hallOrigin:
    setup.players[player].startX = origin.x.int32
    setup.players[player].startY = origin.y.int32
  sessions.add session
  if initial == nil:
    initial = w.clone()
  else:
    doAssert session.game.stateHash() == Game(world: initial).stateHash()

exchange()
clients[0].send(RoomMessage(kind: StartMatch, revision: clients[0].snapshot.revision,
  hash: setupHash(clients[0].snapshot)))
exchange()
for session in sessions:
  doAssert session.client.events.len == 1
  session.start(session.client.events[0])
exchange()
for i, session in sessions:
  let baseline = session.game.stateHash()
  if i == 0: queueAttackMove(0, catapult, center + 14, center)
  else: queueAttack(1, hiddenCatapult, victim)
  session.flushSubmissions()
  doAssert session.game.stateHash() == baseline, "Input mutated before authority"
exchange()
var sawHiddenShooter = false
for _ in 0 ..< config.maxTicks + 80:
  now += 1.0 / TickRate.float64
  relay.advance(now)
  exchange()
  for session in sessions: discard session.pump(16)
  exchange()
  let w = sessions[0].game.world
  for reveal in w.rangedReveals:
    if reveal.sourceId == hiddenCatapult and reveal.recipient == 0:
      doAssert w.unitVisible(0, w.units[w.unitIndex(hiddenCatapult)])
      sawHiddenShooter = true
  if w.tick == sessions[1].game.world.tick:
    doAssert sessions[0].game.stateHash() == sessions[1].game.stateHash()
  if sessions[0].finished and sessions[1].finished: break

doAssert sawHiddenShooter
for session in sessions:
  let w = session.game.world
  doAssert session.finished
  doAssert session.game.recorder.data.actions.len == 2
  for tower in towers: doAssert not w.entityAlive(tower)
  doAssert w.entityAlive(catapult), "The catapult must survive both Guard Towers"
  doAssert w.units[w.unitIndex(catapult)].hp == unitOf(0, CatapultUnit).hp
  doAssert w.units[w.unitIndex(catapult)].tile.x >= center + 12
  doAssert w.entityAlive(victim)
  doAssert w.units[w.unitIndex(victim)].hp < 10000
  let data = decodeReplay(encodeReplay(session.game.recorder.data))
  let playback = Game(world: initial.clone())
  let cursor = initReplayPlayer(data)
  proc replay(w: World) =
    ## Applies the accepted commands at their authoritative tick.
    var action: ReplayAction
    while cursor.takeActionAt(w.tick.uint32, action):
      doAssert w.applyReplayAction(action)
  for hash in data.hashes:
    playback.world.tickWorld(replay)
    doAssert playback.stateHash() == hash
  doAssert playback.stateHash() == session.game.stateHash()
doAssert sessions[0].game.recorder.data.hashes == sessions[1].game.recorder.data.hashes
echo "PASS siege: two human intents, two tower kills without retaliation, hidden ranged reveal, ",
  sessions[0].game.world.tick, " peer ticks and both serialized fixture replays"
