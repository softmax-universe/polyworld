## Auto Raise toggles and manual Raise Dead survive relay and serialized replay.
import
  jsony,
  polyworld/[rooms, relays, roomclients, tapes],
  ../[multiplayer, presets, sim, replays, content, controls]

var
  relay = Relay()
  clients: seq[RoomClient]
  sessions: seq[NetworkMatch]
  now = 0.0

proc exchange() =
  ## Delivers real binary room messages until every queue settles.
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
  doAssert false, "Auto Raise relay exchange did not settle"

proc openLane(world: World): Tile2 =
  ## Keeps both sets of corpses visible to their nearby caster and out of combat.
  for y in 10'i32 .. world.map.side - 20:
    for x in 10'i32 .. world.map.side - 10:
      var clear = true
      for row in y - 2 .. y + 12:
        for column in x - 1 .. x + 4:
          if not world.tileFree(column, row):
            clear = false
            break
        if not clear: break
      if clear: return tile2(x, y)
  raise newException(ValueError, "No open Auto Raise lanes in the fixture map")

proc skeletons(world: World, player: int32): int =
  ## Counts surviving results without counting consumed corpse entities.
  for unit in world.units:
    if unit.owner == player and unit.kind == SkeletonUnit and unit.hp > 0:
      inc result

clearPlayerCommands()
for i in 0 ..< 2:
  clients.add RoomClient(identity: lvdIdentity(), name: "Necrolyte human " & $i)
  clients[i].opened()
  exchange()
var config = defaultConfig(2)
config.maxTicks = 144
config.mapSettings = MapSettings(layout: RandomLayout, size: 90, expansions: 0)
clients[0].send(RoomMessage(kind: CreateRoom, name: "Auto Raise orders", number: 2,
  tickRate: TickRate.uint32, flag: false, payload: config.toJson()))
exchange()
clients[1].send(RoomMessage(kind: JoinRoom, room: clients[0].snapshot.room))
exchange()
clients[0].claimHumanSeat(0)
clients[1].claimHumanSeat(1)
exchange()

var
  initial: World
  casters: array[2, int32]
for client in clients:
  let
    session = prepareNetworkMatch(client, ["", ""])
    world = session.game.world
    lane = world.openLane()
  for player in 0'i32 .. 1'i32:
    let y = lane.y.int32 + player * 10
    casters[player] = world.spawnUnit(player, ClericUnit,
      tile2(lane.x.int32, y))
    let caster = world.units[world.unitIndex(casters[player])]
    doAssert caster.autoRaise, "New Necrolytes must start with Auto Raise enabled"
    caster.mana = CasterMaxMana
    caster.holdFire = true
    caster.standGround = true
    world.players[player].researchLevels[RaiseDeadResearch] = 1
    for index, maturityTick in [0'i32, 24'i32, 60'i32]:
      # These ages are part of the declared initial fixture. All later changes
      # come from simulation ticks and recorded commands, including in replay.
      doAssert maturityTick <= CorpseDelayTicks
      let id = world.spawnUnit(player, SoldierUnit,
        tile2(lane.x.int32 + 2, y + index.int32 - 1))
      let corpse = world.units[world.unitIndex(id)]
      world.damageEntity(id, corpse.hp)
      corpse.deathTicks = CorpseTicks - CorpseDelayTicks + maturityTick
  world.rebuildVision()
  sessions.add session
  if initial == nil: initial = world.clone()
  else: doAssert Game(world: initial).stateHash() == session.game.stateHash()

block malformedTogglePayloadsAreRejected:
  let
    setup = sessions[0].game.recorder.data.header.setup
    valid = ReplayAction(kind: ActionAutoRaise, tick: DecisionTicks.uint32,
      playerId: 0, entityId: casters[0], first: 1)
  valid.validateAction(setup)
  let decoded = decodeSubmission(encodeSubmission(valid))
  doAssert decoded.kind == ActionAutoRaise and decoded.first == 1
  doAssert decoded.entityId == casters[0] and decoded.playerId == 0
  for field in 0 .. 5:
    var invalid = valid
    case field
    of 0: invalid.first = 2
    of 1: invalid.second = 1
    of 2: invalid.third = 1
    of 3: invalid.append = true
    of 4: invalid.offset = fixedVec2(0.25'fx, 0'fx)
    else: invalid.entityId = FirstMineId
    var rejected = false
    try: invalid.validateAction(setup)
    except ReplayError: rejected = true
    doAssert rejected, "Malformed Auto Raise payload escaped replay validation"
    let copy = initial.clone()
    let before = Game(world: copy).stateHash()
    doAssert not copy.applyReplayAction(invalid)
    doAssert Game(world: copy).stateHash() == before

exchange()
clients[0].send(RoomMessage(kind: StartMatch,
  revision: clients[0].snapshot.revision, hash: setupHash(clients[0].snapshot)))
exchange()
for session in sessions:
  doAssert session.client.events.len == 1
  session.start(session.client.events[0])
exchange()

var
  stopped, manual, resumed = false
  sawDefaultRaise, sawDisabled, sawManualRaise, sawResumed: array[2, bool]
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
      caster = world.units[world.unitIndex(casters[player])]
      raised = world.skeletons(player.int32)
    if world.tick > 0 and world.tick < 8:
      sawDefaultRaise[player] = sawDefaultRaise[player] or
        (caster.autoRaise and raised == 1 and caster.mana < CasterMaxMana)
    if world.tick > 24 and world.tick < 32:
      doAssert not caster.autoRaise and raised == 1,
        "A newly mature corpse must remain untouched while Auto Raise is off"
      sawDisabled[player] = true
    if world.tick >= 48 and world.tick < 72:
      doAssert not caster.autoRaise and raised == 2,
        "Manual Raise Dead works with Auto Raise off; later corpses remain"
      sawManualRaise[player] = true
    if world.tick > 96:
      sawResumed[player] = sawResumed[player] or
        (caster.autoRaise and raised == 3)
  if world.tick >= 8 and not stopped:
    for player, session in sessions:
      let before = session.game.stateHash()
      queueAutoRaise(player.int32, casters[player], false)
      session.flushSubmissions()
      doAssert session.game.stateHash() == before,
        "Local Auto Raise toggles must wait for relay authority"
    stopped = true
  if world.tick >= 32 and not manual:
    for player, session in sessions:
      let before = session.game.stateHash()
      queueCast(player.int32, casters[player], RaiseDeadSpell.ord.int32)
      session.flushSubmissions()
      doAssert session.game.stateHash() == before
    manual = true
  if world.tick >= 72 and not resumed:
    for player, session in sessions:
      let before = session.game.stateHash()
      queueAutoRaise(player.int32, casters[player], true)
      session.flushSubmissions()
      doAssert session.game.stateHash() == before
    resumed = true
  if world.tick == sessions[1].game.world.tick:
    doAssert sessions[0].game.stateHash() == sessions[1].game.stateHash()
    inc checkedTicks
  if sessions[0].finished and sessions[1].finished: break

doAssert stopped and manual and resumed and checkedTicks >= config.maxTicks
for player in 0 .. 1:
  doAssert sawDefaultRaise[player] and sawDisabled[player]
  doAssert sawManualRaise[player] and sawResumed[player]
for session in sessions:
  doAssert session.finished
  let data = decodeReplay(encodeReplay(session.game.recorder.data))
  var disables, enables, casts: int
  for action in data.actions:
    case action.kind
    of ActionAutoRaise:
      if action.first == 0: inc disables
      else: inc enables
      doAssert action.entityId == casters[action.playerId]
      doAssert action.second == 0 and action.third == 0
      doAssert not action.append and action.offset == FixedVec2Zero
    of ActionCast:
      inc casts
      doAssert action.entityId == casters[action.playerId]
      doAssert action.first == RaiseDeadSpell.ord.int32
      doAssert action.second == 0 and action.third == 0
    else: doAssert false, "Unexpected action in the Auto Raise recording"
  doAssert disables == 2 and enables == 2 and casts == 2
  let
    playback = Game(world: initial.clone())
    cursor = initReplayPlayer(data)
  proc replay(world: World) =
    ## Replays from the same initial corpse ages and accepted commands.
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
echo "Auto Raise: binary relay peers and serialized replays passed"
