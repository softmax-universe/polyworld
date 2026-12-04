## Surrender uses owned relay seats, strict replay payloads, and shared authority.
import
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

proc finishSurrender(fixture: NetworkFixture, initial: World) =
  ## Advances the real relay and checks both live peers against recorded replay.
  for frame in 0 ..< TickRate * 5:
    fixture.now += 1.0 / TickRate.float64
    fixture.relay.advance(fixture.now)
    fixture.exchange()
    for session in fixture.sessions:
      discard session.pump(16)
    fixture.exchange()
    if fixture.sessions[0].finished and fixture.sessions[1].finished:
      break
  for session in fixture.sessions:
    doAssert session.finished
    doAssert session.game.world.players[1].defeated
    doAssert session.game.world.players[1].surrendered
    doAssert not session.game.world.players[0].defeated
    let data = decodeReplay(encodeReplay(session.game.recorder.data))
    var surrenders = 0
    for action in data.actions:
      if action.kind == ActionSurrender:
        inc surrenders
        doAssert action.playerId == 1
        doAssert action.entityId == NoEntity
        doAssert action.first == 0 and action.second == 0 and action.third == 0
        doAssert not action.append and action.offset == FixedVec2Zero
    doAssert surrenders == 1, "Duplicate surrender must not enter the replay"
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

clearPlayerCommands()
echo "Surrender: strict payloads, owned seats, paused submission, peers and replay passed"
