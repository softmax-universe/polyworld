import std/unittest
import networkfixtures
import ../[sim, controls, replays]

suite "LvD live controller changes":
  test "accepted old-owner commands survive newer room ownership snapshots":
    let f = newFixture()
    f.begin()
    let oldHash = f.clients[0].initialSnapshot.setupHash()
    let unit = f.sessions[0].game.world.units[0]
    queueMove(0, unit.id, int32(unit.tile.x), int32(unit.tile.y))
    f.sessions[0].flushSubmissions()
    f.exchange()
    f.clients[0].send(RoomMessage(kind: ClaimSeat, seat: 0,
      participant: f.clients[1].participant, seatKind: BotSeat, name: "Idle bot"))
    f.exchange()
    check f.clients[0].snapshot.seats[0].owner == f.clients[1].participant
    check f.clients[0].initialSnapshot.setupHash() == oldHash
    f.now += 1.0
    f.relay.advance(f.now)
    f.exchange()
    for session in f.sessions: check session.advance()
    check f.sessions[0].game.stateHash() == f.sessions[1].game.stateHash()
    check f.sessions[0].game.recorder.data.actions.len == 1
    check f.sessions[0].humanPlayerFor(f.clients[0].participant) == -1
    check f.sessions[1].humanPlayerFor(f.clients[1].participant) == 1

  test "newly occupied slots reserve the next match without spawning a kingdom":
    let f = newFixture()
    f.begin()
    f.clients[0].send(RoomMessage(kind: ClaimSeat, seat: 2,
      participant: f.clients[1].participant, seatKind: BotSeat, name: "Next match"))
    f.exchange()
    f.now += 1.0
    f.relay.advance(f.now)
    f.exchange()
    for session in f.sessions:
      check session.advance()
      check session.nextMatchSeats() == @[2]
      check session.game.world.players.len == 2
    check f.sessions[0].game.stateHash() == f.sessions[1].game.stateHash()

  test "host removal leaves the guest match while connection loss permits recovery":
    let f = newFixture()
    f.begin()
    f.clients[1].lost()
    check not f.sessions[1].reopenedLobby()
    f.clients[1].connected = true
    f.clients[1].welcomed = true
    f.clients[0].send(RoomMessage(kind: KickParticipant,
      participant: f.clients[1].participant))
    f.exchange()
    check f.sessions[1].reopenedLobby()
    check not f.sessions[0].reopenedLobby()

  test "a live bot takeover switches only the local command producer":
    let f = newFixture()
    f.clients[0].send(RoomMessage(kind: ClaimSeat, seat: 0,
      seatKind: BotSeat, name: "Idle bot"))
    f.exchange()
    f.sessions[0] = f.clients[0].requestStart(["a = 1"])
    f.exchange()
    f.sessions[1] = prepareNetworkMatch(f.clients[1], [])
    for i in 0 ..< 2:
      f.sessions[i].start(f.clients[i].events[0])
      f.clients[i].events.setLen(0)
    f.exchange()
    check f.sessions[0].game.brains[0] != nil
    check f.sessions[1].game.brains[0] == nil
    f.sessions[1].setBotSource(0, "a = 1")
    f.clients[0].send(RoomMessage(kind: ClaimSeat, seat: 0,
      participant: f.clients[1].participant, seatKind: BotSeat, name: "Idle bot"))
    f.exchange()
    f.now += 1.0
    f.relay.advance(f.now)
    f.exchange()
    for session in f.sessions: check session.advance()
    check f.sessions[0].game.brains[0] == nil
    check f.sessions[1].game.brains[0] != nil
    check f.sessions[0].game.stateHash() == f.sessions[1].game.stateHash()

  test "a connected controller can move units while catching up":
    let f = newFixture()
    f.begin()
    let
      lagging = f.sessions[0]
      peer = f.sessions[1]
      room = f.relay.rooms[0]
      unit = lagging.game.world.units[0]
    for _ in 0 ..< 20:
      f.now += 0.05
      f.relay.advance(f.now)
      f.exchange()
      require peer.advance()
      f.exchange()
    lagging.client.requestHistory()
    f.exchange()
    require lagging.client.catchingUp
    require lagging.game.world.tick == 0

    queueMove(0, unit.id, int32(unit.tile.x), int32(unit.tile.y))
    lagging.flushSubmissions()
    require lagging.client.lastSubmissionSequence() == 1
    f.exchange()
    require room.pending.len == 1
    check decodeSubmission(room.pending[0].payload).kind == ActionMove
    f.now += 0.05
    f.relay.advance(f.now)
    f.exchange()
    require peer.advance()
    check lagging.client.catchingUp
    check lagging.game.world.tick == 0
    require peer.game.recorder.data.actions.len == 1
    check peer.game.recorder.data.actions[0].kind == ActionMove
    check peer.game.recorder.data.actions[0].tick == 21

  test "same-seat reconnect delivers queued orders once in order and keeps reservations":
    let f = newFixture()
    f.begin()
    let
      session = f.sessions[0]
      world = session.game.world
      client = session.client
      room = f.relay.rooms[0]
      unit = world.units[0]
    var hall = NoEntity
    for building in world.buildings:
      if building.owner == 0 and building.kind == TownHallBuilding:
        hall = building.id
    require hall != NoEntity
    world.players[0].gold = unitOf(0, PeonUnit).gold
    world.players[0].foodCap = 100
    f.relay.disconnect(1)
    client.lost()
    queueMove(0, unit.id, int32(unit.tile.x), int32(unit.tile.y))
    session.flushSubmissions()
    require world.queueSelectedTrain(0, [hall], PeonUnit)
    session.flushSubmissions()
    queueAttackMove(0, unit.id, int32(unit.tile.x), int32(unit.tile.y))
    session.flushSubmissions()
    check client.lastSubmissionSequence() == 0
    check room.pending.len == 0
    check world.selectedProducer(0, [hall], PeonUnit) == NoEntity

    client.opened()
    f.exchange()
    require client.welcomed
    session.flushSubmissions()
    f.exchange()
    require room.pending.len == 3
    check room.pending[0].sequence == 1
    check room.pending[1].sequence == 2
    check room.pending[2].sequence == 3
    check decodeSubmission(room.pending[0].payload).kind == ActionMove
    check decodeSubmission(room.pending[1].payload).kind == ActionTrain
    check decodeSubmission(room.pending[2].payload).kind == ActionAttackMove
    check world.selectedProducer(0, [hall], PeonUnit) == NoEntity
    session.flushSubmissions()
    f.exchange()
    check room.pending.len == 3
    check client.lastSubmissionSequence() == 3

  test "a restarted client recovers its seat, pending command and live simulation":
    let f = newFixture()
    f.begin()
    let
      peer = f.sessions[0]
      room = f.relay.rooms[0]
      participant = f.clients[1].participant
      token = f.clients[1].token
    var unitId = NoEntity
    for unit in f.sessions[1].game.world.units:
      if unit.owner == 1:
        unitId = unit.id
        break
    require unitId != NoEntity and token.len > 0

    queueHoldFire(1, unitId, true)
    f.sessions[1].flushSubmissions()
    f.exchange()
    for _ in 0 ..< 3:
      f.now += 0.05
      f.relay.advance(f.now)
      f.exchange()
      for session in f.sessions: require session.advance()
      f.exchange()
    require f.clients[1].applied == 3
    require peer.game.recorder.data.actions.len == 1

    # The second command has reached the relay but has yet to appear in a tick.
    # The third command is still in the dying process's transport outbox.
    queueHoldPosition(1, unitId, true)
    f.sessions[1].flushSubmissions()
    f.exchange()
    require room.pending.len == 1 and room.pending[0].sequence == 2
    queueHoldFire(1, unitId, false)
    f.sessions[1].flushSubmissions()
    require f.clients[1].lastSubmissionSequence() == 3
    f.relay.disconnect(2)
    f.clients[1].lost()
    f.sessions[1] = nil
    let restarted = RoomClient(identity: lvdIdentity(), name: "Player 1",
      restartToken: token)
    f.clients[1] = restarted
    for _ in 0 ..< CatchupBatch.int * 3:
      f.now += 0.05
      f.relay.advance(f.now)
      f.exchange()
      require peer.advance()
      f.exchange()
    require peer.game.recorder.data.actions.len == 2

    restarted.opened()
    f.exchange()
    doAssert restarted.error.len == 0, restarted.error
    require restarted.welcomed and restarted.participant == participant
    require restarted.snapshot.room == room.id and restarted.match == room.match
    require restarted.lastSubmissionSequence() == 2
    require restarted.events.len == 1
    let recovered = prepareNetworkMatch(restarted, [])
    f.sessions[1] = recovered
    recovered.start(restarted.events[0])
    restarted.events.setLen(0)
    f.exchange()
    require restarted.catchingUp()
    require recovered.game.world.tick == 0
    while recovered.game.world.tick < peer.game.world.tick:
      require recovered.advance()
      f.exchange()
      doAssert restarted.error.len == 0, restarted.error
    check not restarted.catchingUp()
    check recovered.humanPlayerFor(participant) == 1
    check recovered.game.networkHash() == peer.game.networkHash()
    check recovered.game.recorder.data.hashes == peer.game.recorder.data.hashes

    queueHoldPosition(1, unitId, false)
    recovered.flushSubmissions()
    f.exchange()
    doAssert restarted.error.len == 0, restarted.error
    require room.pending.len == 1 and room.pending[0].sequence == 3
    check room.pending[0].participant == participant
    f.now += 0.05
    f.relay.advance(f.now)
    f.exchange()
    for session in f.sessions: require session.advance()
    f.exchange()
    check recovered.game.networkHash() == peer.game.networkHash()
    let actions = recovered.game.recorder.data.actions
    require actions.len == 3
    check actions[0].kind == ActionHoldFire and actions[0].first == 1
    check actions[1].kind == ActionHoldPosition and actions[1].first == 1
    check actions[2].kind == ActionHoldPosition and actions[2].first == 0

    restarted.requestLeaveRoom()
    f.exchange()
    check restarted.snapshot.room.len == 0
    check peer.client.snapshot.seats[1].owner == 0
    check room.phase == Playing
    f.relay.disconnect(2)
    let departed = RoomClient(identity: lvdIdentity(), name: "Player 1",
      restartToken: token)
    f.clients[1] = departed
    departed.opened()
    expect RoomsError:
      f.exchange()
    check departed.snapshot.room.len == 0
    check not departed.began
    check room.seats[1].owner == 0

  test "a reconnect burst drains across ticks without overflowing the relay":
    let f = newFixture()
    f.begin()
    let
      session = f.sessions[0]
      room = f.relay.rooms[0]
      unit = session.game.world.units[0]
    const queued = MaxCommandsPerTick + 76
    f.relay.disconnect(1)
    session.client.lost()
    for _ in 0 ..< queued:
      queueMove(0, unit.id, int32(unit.tile.x), int32(unit.tile.y))
    session.flushSubmissions()
    require session.client.lastSubmissionSequence() == 0
    session.client.opened()
    f.exchange()

    var sent = 0'u64
    for _ in 0 ..< 10:
      if sent == uint64(queued): break
      session.flushSubmissions()
      f.exchange()
      require room.pending.len in 1 .. MaxCommandsPerTick div 2
      for command in room.pending:
        inc sent
        check command.sequence == sent
      session.flushSubmissions()
      f.exchange()
      check session.client.lastSubmissionSequence() == sent
      f.now += 0.05
      f.relay.advance(f.now)
      f.exchange()
    check sent == uint64(queued)
    check room.phase == Playing

  test "losing a seat while disconnected discards orders and releases reservations":
    let f = newFixture()
    f.begin()
    let
      session = f.sessions[1]
      world = session.game.world
      client = session.client
      room = f.relay.rooms[0]
    var hall = NoEntity
    for building in world.buildings:
      if building.owner == 1 and building.kind == TownHallBuilding:
        hall = building.id
    require hall != NoEntity
    world.players[1].gold = unitOf(1, PeonUnit).gold
    world.players[1].foodCap = 100
    f.relay.disconnect(2)
    client.lost()
    require world.queueSelectedTrain(1, [hall], PeonUnit)
    session.flushSubmissions()
    check world.selectedProducer(1, [hall], PeonUnit) == NoEntity

    f.clients[0].send(RoomMessage(kind: ReleaseSeat, seat: 1))
    f.exchange()
    client.opened()
    f.exchange()
    require client.welcomed and client.snapshot.seats[1].owner == 0
    session.flushSubmissions()
    check client.lastSubmissionSequence() == 0
    check world.selectedProducer(1, [hall], PeonUnit) == hall

    client.claimHumanSeat(1)
    f.exchange()
    session.flushSubmissions()
    f.exchange()
    check client.lastSubmissionSequence() == 0
    check room.pending.len == 0

  test "orders wait for a paused room to resume":
    let f = newFixture()
    f.begin()
    let
      session = f.sessions[0]
      client = session.client
      room = f.relay.rooms[0]
      unit = session.game.world.units[0]
    client.send(RoomMessage(kind: PauseMatch, match: room.match, flag: true))
    f.exchange()
    require client.snapshot.phase == Waiting
    queueMove(0, unit.id, int32(unit.tile.x), int32(unit.tile.y))
    session.flushSubmissions()
    check client.lastSubmissionSequence() == 0

    client.send(RoomMessage(kind: PauseMatch, match: room.match, flag: false))
    f.exchange()
    f.now += 0.05
    f.relay.advance(f.now)
    f.exchange()
    require client.snapshot.phase == Playing
    session.flushSubmissions()
    f.exchange()
    require room.pending.len == 1
    check decodeSubmission(room.pending[0].payload).kind == ActionMove

  test "paused surrender waits for command capacity":
    let
      f = newFixture()
    f.begin()
    let
      session = f.sessions[0]
      client = session.client
      room = f.relay.rooms[0]
    client.send(RoomMessage(kind: PauseMatch, match: client.match, flag: true))
    f.exchange()
    require client.snapshot.flag
    for _ in 0 ..< client.submissionCapacity():
      client.send(RoomMessage(kind: Keepalive))
    require client.submissionCapacity() == 0

    queueSurrender(0)
    session.flushSubmissions()
    check client.lastSubmissionSequence() == 0
    require session.game.submissions.len == 1
    check session.game.submissions[0].kind == ActionSurrender

    f.exchange()
    session.flushSubmissions()
    require session.game.submissions.len == 0
    require client.lastSubmissionSequence() == 1
    f.exchange()
    require room.pending.len == 1
    check decodeSubmission(room.pending[0].payload).kind == ActionSurrender

  test "a full local action queue leaves room for one surrender":
    let f = newFixture()
    f.begin()
    let
      game = f.sessions[0].game
      unit = game.world.units[0]
    for _ in 0 ..< 4096:
      require game.applyMove(0, unit.id, int32(unit.tile.x), int32(unit.tile.y))
    check not game.applyMove(0, unit.id, int32(unit.tile.x), int32(unit.tile.y))
    require game.applySurrender(0)
    check game.submissions.len == 4097
    check game.submissions[^1].kind == ActionSurrender
    check game.applySurrender(0)
    check game.submissions.len == 4097

  test "wire ownership rejection retires the exact pending production reservation":
    let f = newFixture()
    f.begin()
    let session = f.sessions[0]
    let world = session.game.world
    var hall = NoEntity
    for building in world.buildings:
      if building.owner == 0 and building.kind == TownHallBuilding:
        hall = building.id
    require hall != NoEntity
    world.players[0].gold = unitOf(0, PeonUnit).gold
    world.players[0].foodCap = 100
    # Ownership changes at the relay before this still-unaware client submits.
    f.clients[0].send(RoomMessage(kind: ClaimSeat, seat: 0,
      participant: f.clients[1].participant, seatKind: BotSeat, name: "Idle bot"))
    require world.queueSelectedTrain(0, [hall], PeonUnit)
    session.flushSubmissions()
    check world.selectedProducer(0, [hall], PeonUnit) == NoEntity
    f.exchange()
    check f.clients[0].rejectedCommands == 1
    session.flushSubmissions()
    check world.selectedProducer(0, [hall], PeonUnit) == hall
