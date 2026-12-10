## In-process real relay test: human research intents, authoritative packets,
## duplicate rejection, completion and serialized replay from the fixture snapshot.
import constructionfixture, hallfixture
import jsony, polyworld/[rooms, relays, roomclients],
  ../[multiplayer, presets, sim, replays, content, controls]

var relay = Relay()
var clients: seq[RoomClient]
var sessions: seq[NetworkMatch]
var now = 0.0
proc exchange() =
  for _ in 0 ..< 30:
    var sent = false
    for i, client in clients:
      let outgoing = client.outgoing
      client.outgoing = @[]
      for bytes in outgoing:
        relay.process(i + 1, bytes, now)
        sent = true
    let outgoing = relay.outgoing
    relay.outgoing = @[]
    for message in outgoing:
      doAssert not message.close
      if message.bytes.len > 0:
        clients[message.connection - 1].accept(message.bytes)
        doAssert clients[message.connection - 1].error.len == 0,
          clients[message.connection - 1].error
        sent = true
    if not sent: return
  doAssert false, "Research relay exchange did not settle"

for i in 0 ..< 2:
  clients.add RoomClient(identity: lvdIdentity(), name: "Research human " & $i)
  clients[i].opened()
  exchange()
var config = defaultConfig(2)
let
  smithCost = BuildingTable[BlacksmithBuilding]
  arrowsCost = researchStats(KeenflightArrows, 1)
  edgesCost = researchStats(TemperedEdges, 1)
  platingCost = researchStats(RunedPlating, 1)
config.maxTicks = smithCost.buildTicks + edgesCost.ticks +
  platingCost.ticks + 30 * TickRate
config.mapSettings = MapSettings(layout: RandomLayout, expansions: 0)
clients[0].send(RoomMessage(kind: CreateRoom, name: "Research fixture", number: 2,
  tickRate: TickRate.uint32, flag: false, payload: config.toJson()))
exchange()
clients[1].send(RoomMessage(kind: JoinRoom, room: clients[0].snapshot.room))
exchange()
clients[0].claimHumanSeat(0)
clients[1].claimHumanSeat(1)
exchange()
var initial: World
for client in clients:
  let session = prepareNetworkMatch(client, ["", ""])
  let w = session.game.world
  # Retain a finished prerequisite for the owner and a Mill for each seat.
  for building in w.buildings.mitems:
    if building.owner >= 0: building.kind = LumberMillBuilding
  w.retainFixtureHalls()
  var barracks = NoTile
  for y in 5'i32 ..< w.map.side - 5:
    for x in 5'i32 ..< w.map.side - 5:
      if w.canPlace(0, BarracksBuilding, x, y):
        barracks = tile2(x, y)
        break
    if barracks != NoTile: break
  doAssert barracks != NoTile
  discard w.addFixtureBuilding(0, BarracksBuilding, barracks.x, barracks.y)
  w.players[0].gold += smithCost.gold + edgesCost.gold + platingCost.gold
  w.players[0].wood += smithCost.wood
  sessions.add session
  if initial == nil: initial = w.clone()

exchange()
clients[0].send(RoomMessage(kind: StartMatch, revision: clients[0].snapshot.revision,
  hash: setupHash(clients[0].snapshot)))
exchange()
for session in sessions:
  doAssert session.client.events.len == 1
  session.start(session.client.events[0])
exchange()
for player in 0'i32 .. 1'i32:
  let session = sessions[player]
  var id = NoEntity
  for building in session.game.world.buildings:
    if building.owner == player and building.kind == LumberMillBuilding:
      id = building.id
  let baseline = session.game.stateHash()
  queueResearch(player, id, KeenflightArrows)
  queueResearch(player, id, KeenflightArrows) # same-tick duplicate costs nothing
  session.flushSubmissions()
  doAssert session.game.stateHash() == baseline
let
  alice = sessions[0]
  w = alice.game.world
var
  worker: Unit
  origin = NoTile
for candidate in w.units:
  if candidate.owner != 0 or candidate.kind != PeonUnit: continue
  for y in candidate.tile.y.int32 - 7 .. candidate.tile.y.int32 + 7:
    for x in candidate.tile.x.int32 - 7 .. candidate.tile.x.int32 + 7:
      if tileDistance(candidate.tile, tile2(x, y)) == 7 and
          w.canPlace(0, BlacksmithBuilding, x, y, candidate.id):
        worker = candidate
        origin = tile2(x, y)
        break
    if origin != NoTile: break
  if origin != NoTile: break
doAssert worker != nil
queueBuild(0, worker.id, BlacksmithBuilding.ord, origin.x, origin.y, append = true)
alice.flushSubmissions()
exchange()
var
  smith, rejectedTicket: int32
  ordered, canceled, queuedOnFoundation: bool
for _ in 0 ..< config.maxTicks + 50:
  now += 1.0 / TickRate.float64
  relay.advance(now)
  exchange()
  for session in sessions: discard session.pump(16)
  exchange()
  if sessions[0].game.world.tick == sessions[1].game.world.tick:
    doAssert sessions[0].game.stateHash() == sessions[1].game.stateHash()
  if smith == NoEntity:
    for order in worker.plannedBuilds:
      if order.first == BlacksmithBuilding.ord:
        smith = order.buildId
    if smith != NoEntity:
      doAssert w.buildingIndex(smith) < 0 and w.ghostProducer(smith).id == smith
      let before = alice.game.stateHash()
      queueResearch(0, smith, TemperedEdges, deferred = true)
      doAssert w.queueSelectedUnresearch(0, [smith], TemperedEdges),
        "Undoing a local request should remove it before transmission"
      queueResearch(0, smith, TemperedEdges, deferred = true)
      queueResearch(0, smith, RunedPlating, deferred = true)
      alice.flushSubmissions()
      doAssert w.queueSelectedUnresearch(0, [smith], RunedPlating),
        "An in-flight order should be canceled by its assigned ticket"
      doAssert alice.game.stateHash() == before
      exchange()
  else:
    let site = w.productionSite(smith)
    if not ordered and site.researchQueue.len == 2:
      doAssert w.buildingIndex(smith) < 0
      doAssert site.researchTicks == 0 and site.researchQueue[0].kind == TemperedEdges
      rejectedTicket = site.researchQueue[1].ticket
      ordered = true
    elif ordered and not canceled and site.researchQueue.len == 1:
      doAssert site.researchQueue[0].kind == TemperedEdges
      doAssert w.players[0].gold == initial.players[0].gold - arrowsCost.gold
      canceled = true
    if canceled and not queuedOnFoundation and
        w.buildingIndex(smith) >= 0 and site.state == BuildingUnderConstruction:
      doAssert w.ghostProducer(smith).id == NoEntity
      doAssert site.researchTicks == 0 and site.researchQueue.len == 1
      queueResearch(0, smith, RunedPlating, deferred = true)
      alice.flushSubmissions()
      exchange()
      queuedOnFoundation = true
  if sessions[0].finished and sessions[1].finished: break
doAssert ordered and canceled and queuedOnFoundation
for session in sessions:
  doAssert session.finished
  doAssert session.game.recorder.data.actions.len == 7
  for player in 0'i32 .. 1'i32:
    doAssert session.game.world.researchLevel(player, KeenflightArrows) == 1
    doAssert session.game.world.players[player].gold == StartingGold - arrowsCost.gold
    doAssert session.game.world.players[player].wood == StartingWood
  doAssert session.game.world.researchLevel(0, TemperedEdges) == 1
  doAssert session.game.world.researchLevel(0, RunedPlating) == 1
  let data = decodeReplay(encodeReplay(session.game.recorder.data))
  var deferred, clears: int
  for action in data.actions:
    if action.kind == ActionResearch and action.append:
      doAssert action.entityId == smith
      inc deferred
    if action.kind == ActionCancelResearch:
      doAssert action.entityId == smith and action.first == rejectedTicket
      inc clears
  doAssert deferred == 3 and clears == 1
  let playback = Game(world: initial.clone())
  let cursor = initReplayPlayer(data)
  proc replay(w: World) =
    var action: ReplayAction
    while cursor.takeActionAt(w.tick.uint32, action):
      doAssert w.applyReplayAction(action)
  for hash in data.hashes:
    playback.world.tickWorld(replay)
    doAssert playback.stateHash() == hash
  doAssert playback.stateHash() == session.game.stateHash()
echo "LvD research: immediate and blueprint jobs, exact cancellation, real relay and replay passed"
