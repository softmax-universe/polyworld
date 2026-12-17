## Surrender uses owned relay seats, strict replay payloads, and shared authority.
import
  jsony,
  polyworld/tapes,
  networkfixtures,
  ../[sim, replays, controls]

proc rejects(action: ReplayAction, setup: Setup) =
  ## Requires malformed surrender payloads to fail before world mutation.
  var rejected = false
  try:
    action.validateAction(setup)
  except ReplayError:
    rejected = true
  doAssert rejected, "Malformed surrender action was accepted"

proc advanceMatch(fixture: NetworkFixture) =
  fixture.now += 1.01 / TickRate.float64
  fixture.relay.advance(fixture.now)
  fixture.exchange()
  for session in fixture.sessions:
    if session.client.began:
      discard session.pump(16)
  fixture.exchange()

proc verifyReplays(fixture: NetworkFixture, initial: World) =
  ## Rebuilds both peers' worlds from the portable command recording.
  for session in fixture.sessions:
    let data = decodeReplay(encodeReplay(session.game.recorder.data))
    let
      playback = Game(world: initial.clone())
      cursor = initReplayPlayer(data)
    proc replay(world: World) =
      ## Applies accepted commands at the same ticks as the live relay.
      var action: ReplayAction
      while cursor.takeActionAt(world.tick.uint32, action):
        doAssert world.applyReplayAction(action)
    for expected in data.hashes:
      playback.world.tickWorld(replay)
      doAssert playback.stateHash() == expected
    doAssert playback.stateHash() == session.game.stateHash()
  doAssert fixture.sessions[0].game.recorder.data.hashes ==
    fixture.sessions[1].game.recorder.data.hashes
  doAssert fixture.sessions[0].game.recorder.data.actions ==
    fixture.sessions[1].game.recorder.data.actions

proc finishSurrender(fixture: NetworkFixture, initial: World) =
  for frame in 0 ..< TickRate * 5:
    fixture.advanceMatch()
    if fixture.sessions[0].finished and fixture.sessions[1].finished:
      break
  for session in fixture.sessions:
    doAssert session.finished
    doAssert session.game.world.players[1].defeated
    doAssert session.game.world.players[1].surrendered
    doAssert not session.game.world.players[0].defeated
    doAssert session.game.world.over and session.game.world.winner == 0
    for unit in initial.units:
      doAssert session.game.world.unitOwner(unit.id) == unit.owner
    var surrenders = 0
    for action in session.game.recorder.data.actions:
      if action.kind == ActionSurrender:
        inc surrenders
        doAssert action.playerId == 1
        doAssert action.entityId == NoEntity
        doAssert action.first == 0 and action.second == 0 and action.third == 0
        doAssert not action.append and action.offset == FixedVec2Zero
    doAssert surrenders == 1, "Duplicate surrender must not enter the replay"
  fixture.verifyReplays(initial)

block strictPayloadAndSeatAuthority:
  clearPlayerCommands()
  let fixture = newFixture(2)
  fixture.begin()
  let
    session = fixture.sessions[1]
    initial = session.game.world.clone()
    baseline = session.game.stateHash()
    setup = session.game.recorder.data.header.setup
    valid = ReplayAction(kind: ActionSurrender, tick: DecisionTicks.uint32,
      playerId: 1)
  valid.validateAction(setup)
  var wireAction = valid
  wireAction.tick = 0
  doAssert decodeSubmission(wireAction.encodeSubmission()) == wireAction
  for invalid in 0 .. 10:
    var action = valid
    case invalid
    of 0: action.entityId = FirstUnitId
    of 1: action.first = 1
    of 2: action.second = 1
    of 3: action.third = 1
    of 4: action.append = true
    of 5: action.offset = fixedVec2(0.25'fx, 0'fx)
    of 6: action.target = 1
    of 7: action.text = "unexpected"
    of 8: action.playerId = -1
    of 9: action.playerId = 2
    else: action.tick = 0
    action.rejects(setup)

  # Neither local routing nor the generic client may submit another owned seat.
  queueSurrender(0)
  session.flushSubmissions()
  doAssert session.game.submissions.len == 0
  doAssert not session.client.submit(0, wireAction.encodeSubmission())
  doAssert session.game.stateHash() == baseline
  for invalid in 0 .. 1:
    var forged = wireAction
    if invalid == 0: forged.playerId = 0
    else: forged.first = 1
    var rejected = false
    try:
      session.applyPacket(RoomMessage(kind: TickPacket,
        seats: session.client.snapshot.seats, match: session.client.match,
        tick: 1, commands: @[Command(participant: session.client.participant,
          seat: 1, sequence: 1, payload: forged.encodeSubmission())]))
    except RoomsError:
      rejected = true
    doAssert rejected, "Forged surrender must be rejected by game authority"
    doAssert session.game.stateHash() == baseline

  queueSurrender(1)
  queueSurrender(1)
  session.flushSubmissions()
  doAssert session.game.stateHash() == baseline,
    "Surrender must wait for the ordered relay tick"
  fixture.exchange()
  fixture.finishSurrender(initial)

block pausedSurrenderIsQueuedBeforeExplicitResume:
  clearPlayerCommands()
  let fixture = newFixture(2)
  fixture.begin()
  let
    session = fixture.sessions[1]
    initial = session.game.world.clone()
    baseline = session.game.stateHash()
  fixture.clients[0].send(RoomMessage(kind: PauseMatch,
    match: fixture.clients[0].match, flag: true))
  fixture.exchange()
  doAssert session.client.snapshot.phase == Waiting
  doAssert session.client.snapshot.flag
  queueSurrender(1)
  session.flushSubmissions()
  fixture.exchange()
  for frame in 0 ..< 3:
    fixture.now += 1.0 / TickRate.float64
    fixture.relay.advance(fixture.now)
    fixture.exchange()
    for peer in fixture.sessions:
      discard peer.pump(16)
  doAssert session.game.stateHash() == baseline
  doAssert session.client.snapshot.phase == Waiting
  doAssert session.client.snapshot.flag,
    "Surrender submission itself must not silently unpause the match"
  session.client.send(RoomMessage(kind: PauseMatch,
    match: session.client.match, flag: false))
  fixture.exchange()
  fixture.finishSurrender(initial)

block abandonedArmyRejectsLateInput:
  clearPlayerCommands()
  let fixture = newFixture(3)
  fixture.clients[1].send(RoomMessage(kind: ClaimSeat, seat: 2,
    name: "Third kingdom", seatKind: BotSeat))
  fixture.exchange()
  fixture.begin()
  let
    donor = fixture.sessions[0]
    initial = donor.game.world.clone()
    worker = initial.units[0]
    move = ReplayAction(kind: ActionMove, playerId: 0, entityId: worker.id,
      first: worker.tile.x.int32, second: worker.tile.y.int32)
  doAssert donor.game.applySurrender(0)
  donor.flushSubmissions()
  fixture.exchange()
  fixture.advanceMatch()
  doAssert donor.client.submit(0, move.encodeSubmission())
  fixture.exchange()
  fixture.advanceMatch()
  for session in fixture.sessions:
    doAssert not session.finished and session.client.error.len == 0
    doAssert session.game.world.players[0].surrendered
    doAssert session.game.world.unitOwner(worker.id) == 0
    doAssert session.game.recorder.data.actions.len == 1
    doAssert session.game.recorder.data.actions[0].kind == ActionSurrender
  fixture.verifyReplays(initial)

block commonHostileTeamReplay:
  clearPlayerCommands()
  let fixture = newFixture(4)
  for seat in 2'u32 .. 3'u32:
    fixture.clients[0].send(RoomMessage(kind: ClaimSeat, seat: seat,
      name: "Kingdom " & $seat, seatKind: BotSeat))
  fixture.exchange()
  fixture.begin()
  let initial = fixture.sessions[0].game.world.clone()
  for seat, session in fixture.sessions:
    doAssert session.game.applySurrender(seat.int32)
    session.flushSubmissions()
  fixture.exchange()
  fixture.advanceMatch()
  for session in fixture.sessions:
    let world = session.game.world
    doAssert not session.finished and session.client.error.len == 0
    doAssert world.diplomacy.sharesVision(0, 1)
    doAssert world.visible(0, world.map.hallOrigin[1])
    doAssert world.visible(1, world.map.hallOrigin[0])
    doAssert world.atWar(0, 2) and world.atWar(1, 3)
    doAssert session.game.recorder.data.actions.len == 2
  fixture.verifyReplays(initial)

block transferredArmySurvivesLateInputAndLeave:
  clearPlayerCommands()
  let fixture = newFixture(3)
  # Both human players are allied against the independent bot seat.
  var config = defaultConfig(3)
  config.teamCount = 2
  config.diplomacySettings.teams = @[0'i32, 0, 1]
  fixture.clients[0].send(RoomMessage(kind: ConfigureRoom, name: "Team game",
    number: 3, tickRate: TickRate.uint32, payload: config.toJson()))
  fixture.clients[1].send(RoomMessage(kind: ClaimSeat, seat: 2,
    name: "Third kingdom", seatKind: BotSeat))
  fixture.exchange()
  fixture.begin()
  let
    donor = fixture.sessions[0]
    recipient = fixture.sessions[1]
    initial = donor.game.world.clone()
    worker = initial.units[0]
  doAssert worker.owner == 0
  doAssert initial.diplomacy.sharesVision(0, 1)
  doAssert initial.score(1) == initial.score(2)
  doAssert donor.game.applySurrender(0)
  donor.flushSubmissions()
  fixture.exchange()
  fixture.advanceMatch()
  for session in fixture.sessions:
    doAssert not session.finished
    doAssert session.game.world.players[0].surrendered
    doAssert session.game.world.unitOwner(worker.id) == 1

  let
    move = ReplayAction(kind: ActionMove, playerId: 0, entityId: worker.id,
      first: worker.tile.x.int32, second: worker.tile.y.int32)
    acceptedActions = donor.game.recorder.data.actions.len
  # A delayed command can reach the relay before Leave releases the old seat.
  doAssert donor.client.submit(0, move.encodeSubmission())
  fixture.exchange()
  fixture.advanceMatch()
  for session in fixture.sessions:
    doAssert session.client.error.len == 0
    doAssert session.game.recorder.data.actions.len == acceptedActions
  doAssert recipient.game.applyMove(1, worker.id, move.first, move.second)
  recipient.flushSubmissions()
  fixture.exchange()
  fixture.advanceMatch()
  for session in fixture.sessions:
    doAssert session.game.recorder.data.actions.len == acceptedActions + 1
    doAssert session.game.recorder.data.actions[^1].playerId == 1
    doAssert session.game.recorder.data.actions[^1].entityId == worker.id
  fixture.verifyReplays(initial)

  donor.client.requestLeaveRoom()
  fixture.exchange()
  fixture.advanceMatch()
  doAssert donor.client.snapshot.room.len == 0
  doAssert recipient.client.snapshot.seats[0].owner == 0
  doAssert recipient.game.world.unitOwner(worker.id) == 1
  doAssert not recipient.finished and recipient.client.error.len == 0

clearPlayerCommands()
echo "Surrender: strict payloads, owned seats, transfer, deliberate leave and replay passed"
