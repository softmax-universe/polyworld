## Unlimited lobby matches retain relay authority, replay hashes and messages.
import
  jsony,
  networkfixtures,
  ../[sim, replays, controls, bots, mappings]

proc fixture(maxTicks: int32): NetworkFixture =
  ## Uses the real room settings path before both clients begin the match.
  result = newFixture(2)
  let host = result.clients[0]
  var config = parseConfig(host.snapshot.payload)
  config.maxTicks = maxTicks
  host.send(RoomMessage(kind: ResizeRoom, name: host.snapshot.name,
    number: 2, tickRate: host.snapshot.tickRate, flag: host.snapshot.flag,
    payload: config.toJson()))
  result.exchange()
  result.begin()

proc advance(fixture: NetworkFixture) =
  ## Delivers one frame of real relay packets to both independent peers.
  fixture.now += 1.0 / TickRate.float64
  fixture.relay.advance(fixture.now)
  fixture.exchange()
  for session in fixture.sessions:
    discard session.pump(16)
  fixture.exchange()

block unlimitedRelayAndReplay:
  clearPlayerCommands()
  let
    network = fixture(0)
    session = network.sessions[0]
    initial = session.game.world.clone()
    unit = session.game.world.units[0]
  doAssert unit.owner == 0
  queueHoldPosition(0, unit.id, true)
  doAssert session.game.sendChat(0, -2, "Unlimited match") > 0
  let pingX = int32(unit.tile.x)
  doAssert session.game.sendMapPing(0, pingX, unit.tile.y)
  doAssert session.game.sendMapPing(0, pingX + 1, unit.tile.y, BrokenHeartPing)
  session.flushSubmissions()
  network.exchange()
  for frame in 0 ..< TickRate:
    network.advance()
    for peer in network.sessions:
      doAssert not peer.finished and not peer.game.world.over
    doAssert network.sessions[0].game.stateHash() ==
      network.sessions[1].game.stateHash()
  doAssert session.game.world.tick >= 8
  doAssert session.game.world.units[
    session.game.world.unitIndex(unit.id)].standGround
  let data = decodeReplay(encodeReplay(session.game.recorder.data))
  doAssert data.header.setup.maximumTicks == 0 and data.config.maxTicks == 0
  var held, chatted = false
  var pings: seq[tuple[x: int32, kind: MapPingKind]]
  for action in data.actions:
    held = held or action.kind == ActionHoldPosition
    chatted = chatted or action.kind == ActionChat
    if action.kind == ActionPing:
      pings.add (action.first, action.pingKind())
  doAssert held and chatted and pings == @[(pingX, NeutralPing),
    (pingX + 1, BrokenHeartPing)]
  doAssert data.hashes == network.sessions[1].game.recorder.data.hashes
  doAssert data.actions == network.sessions[1].game.recorder.data.actions
  let
    playback = Game(world: initial.clone(), replayMode: true, replayData: data)
    cursor = initReplayPlayer(data)
  proc replay(world: World) =
    ## Applies only simulation commands from the recorded authoritative stream.
    var action: ReplayAction
    while cursor.takeActionAt(world.tick.uint32, action):
      if action.kind notin {ActionChat, ActionPing}:
        doAssert world.applyReplayAction(action)
  for expected in data.hashes:
    playback.world.tickWorld(replay)
    doAssert playback.stateHash() == expected
  doAssert playback.world.tick == data.hashes.len
  doAssert not playback.world.over
  let shown = playback.activeMapPings(0)
  doAssert shown.len == 2 and shown[0].kind == NeutralPing and
    shown[1].kind == BrokenHeartPing
  doAssert playback.activeMapPings(1).len == 0
echo "PASS unlimited relay matches remain active and replay every recorded tick"

block commandsAfterFormerTimeLimits:
  for elapsed in [DefaultDurationTicks, MaxMatchTicks.int32]:
    clearPlayerCommands()
    let network = fixture(0)
    for session in network.sessions:
      # Skip idle time only for this boundary check, never as replay data.
      session.game.world.tick = elapsed
      session.client.applied = elapsed.uint32
      let
        unit = session.game.world.units[0]
        hold = ReplayAction(kind: ActionHoldPosition, playerId: 0,
          entityId: unit.id, first: 1)
        ping = ReplayAction(kind: ActionPing, playerId: 0,
          first: unit.tile.x, second: unit.tile.y)
        chat = ChatSubmission(player: 0, target: -2,
          text: "Still playing after the former limit")
        owner = session.client.snapshot.seats[0].owner
        packet = RoomMessage(kind: TickPacket, match: session.client.match,
          seats: session.client.snapshot.seats, tick: elapsed.uint32 + 1,
          commands: @[
            Command(participant: owner, seat: 0, sequence: 1,
              payload: hold.encodeSubmission()),
            Command(participant: owner, seat: 0, sequence: 2,
              payload: ping.encodeSubmission()),
            Command(participant: owner, seat: 0, sequence: 3,
              payload: chat.encodeChat())
          ])
      session.applyPacket(packet)
      doAssert not session.finished and not session.game.world.over
      doAssert session.game.world.tick == elapsed + 1
      doAssert session.game.world.units[
        session.game.world.unitIndex(unit.id)].standGround
      doAssert session.game.recorder.data.actions.len == 3
      for action in session.game.recorder.data.actions:
        doAssert action.tick == elapsed.uint32 + 1
    doAssert network.sessions[0].game.stateHash() ==
      network.sessions[1].game.stateHash()
    doAssert network.sessions[0].game.recorder.data.actions ==
      network.sessions[1].game.recorder.data.actions
echo "PASS commands, chat and pings continue beyond twenty minutes and one hour"

block positiveCapsStillFinish:
  clearPlayerCommands()
  let network = fixture(3)
  for frame in 0 ..< TickRate * 3:
    network.advance()
    if network.sessions[0].finished and network.sessions[1].finished:
      break
  for session in network.sessions:
    doAssert session.finished and session.game.world.over
    doAssert session.game.world.tick == 3
    doAssert session.game.recorder.data.hashes.len == 3
echo "PASS explicitly timed relay matches still end at their configured tick"

clearPlayerCommands()
