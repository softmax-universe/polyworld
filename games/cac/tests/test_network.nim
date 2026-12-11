import
  std/os,
  polyworld/[rooms, relays, roomclients, mailboxes],
  ../core/[battlesetup, decks, replays, sim],
  ../net/multiplayer

var
  relay = Relay()
  clients: seq[RoomClient]
  sessions: seq[NetworkMatch]
  now = 0.0

proc exchange() =
  ## Passes binary messages between independent clients and the real relay.
  for iteration in 0 ..< 30:
    var sent = false
    for index, client in clients:
      if not client.connected:
        continue
      let outgoing = client.outgoing
      client.outgoing = @[]
      for bytes in outgoing:
        relay.process(index + 1, bytes, now)
        sent = true
    let outgoing = relay.outgoing
    relay.outgoing = @[]
    for message in outgoing:
      let client = clients[message.connection - 1]
      if not client.connected:
        continue
      if message.bytes.len > 0:
        client.accept(message.bytes)
        doAssert client.error.len == 0, client.error
        sent = true
      if message.close:
        client.lost()
    if not sent:
      return
  doAssert false, "The synthetic network did not settle."

proc addClient(): RoomClient =
  ## Opens a separate client with its own participant and reconnect token.
  result = RoomClient(identity: cacIdentity(), name: "Player " & $clients.len)
  clients.add result
  result.opened()
  exchange()

proc claimTestHuman(client: RoomClient, seat: int) =
  let setup = parseBattleSetup(client.snapshot.payload)
  client.claimHumanSeat(seat, name = humanSeatName(DeckChoice(heroClass: setup.classes[seat])))

proc readyPlayers() =
  for client in clients:
    if client.connected and client.snapshot.canReady(client.participant) and
        not client.snapshot.participantReady(client.participant):
      client.send(RoomMessage(kind: ReadyStatus, flag: true))
  exchange()

proc compareGames() =
  ## Compares only simulations that have applied the same relay history.
  for first in sessions:
    for second in sessions:
      if first.tick == second.tick:
        doAssert first.actionCount == second.actionCount
        doAssert first.game.stateHash == second.game.stateHash
        doAssert first.recorder.data.actions == second.recorder.data.actions
        doAssert first.recorder.data.hashes == second.recorder.data.hashes

proc advanceClients() =
  ## Drains catch-up batches without advancing game state outside packets.
  for iteration in 0 ..< 40:
    var applied = false
    for session in sessions:
      if not session.client.connected:
        continue
      var packet: RoomMessage
      while session.client.takeTick(packet):
        session.applyPacket(packet)
        applied = true
    exchange()
    if not applied:
      compareGames()
      return
  doAssert false, "Client history did not drain."

proc step() =
  ## Advances one relay deadline and delivers its authoritative packet.
  now += 1.0 / CacNetworkTickRate.float64 + 0.0001
  for client in clients:
    if client.connected:
      client.send(RoomMessage(kind: Keepalive))
  exchange()
  relay.advance(now)
  exchange()
  advanceClients()
  doAssert relay.rooms[0].phase != Desynced, relay.rooms[0].detail

proc prepareAll(sources: seq[seq[string]] = @[]) =
  ## Each human fixture has explicitly selected its precon before readying.
  readyPlayers()
  sessions.setLen(0)
  for index, client in clients:
    let source = if index < sources.len: sources[index] else: @[]
    let session = prepareNetworkMatch(client, source)
    sessions.add session
  exchange()

proc beginMatch() =
  ## Starts the prepared lobby and consumes its independent begin messages.
  sessions[0].client.send(RoomMessage(kind: StartMatch,
    revision: sessions[0].revision, hash: setupHash(sessions[0].client.snapshot)))
  exchange()
  for session in sessions:
    doAssert session.client.events.len == 1
    session.start(session.client.events[0])
    session.client.events.setLen(0)
    doAssert session.started
  exchange()
  compareGames()

proc endTurnAction(game: GameState): ReplayAction =
  ## Makes a legal passive move, including required hand-limit discards.
  result = ReplayAction(playerId: game.actingPlayer.int32, kind: ActionEndTurn)
  if game.waitingToss:
    result.kind = ActionToss
    for index in 0 ..< game.pendingToss.count:
      result.indices.add index.int32

proc submitHumans() =
  ## Queues each local human's move without changing any local simulation.
  for session in sessions:
    if session.finished or not session.client.connected or
      session.humanSeat != session.game.actingPlayer or session.pendingAction:
      continue
    let
      hashBefore = session.game.stateHash
      countBefore = session.actionCount
    doAssert session.submitAction(session.game.endTurnAction)
    doAssert session.pendingAction
    doAssert not session.submitAction(session.game.endTurnAction),
      "One turn must not queue multiple conflicting local intentions."
    doAssert session.game.stateHash == hashBefore
    doAssert session.actionCount == countBefore

proc finishMatch() =
  ## Finishes a bounded match while every controller retains its own policy.
  for iteration in 0 ..< 800:
    submitHumans()
    for session in sessions:
      session.pumpBots()
    step()
    var allFinished = true
    for session in sessions:
      allFinished = allFinished and session.finished
    if allFinished:
      exchange()
      relay.advance(now)
      exchange()
      doAssert relay.rooms[0].phase == rooms.Ended
      compareGames()
      return
  doAssert false, "The bounded match did not finish."

proc resetHarness() =
  ## Starts an unrelated relay instance without sharing client state.
  relay = Relay()
  clients = @[]
  sessions = @[]
  now = 0

proc createHumanMatch(players: int, maximumActions: uint32) =
  ## Creates a fresh minimal match for isolated network lifecycle regressions.
  resetHarness()
  for index in 0 ..< players:
    discard addClient()
  var battle = defaultBattleSetup(players)
  battle.maxActions = maximumActions
  clients[0].send(RoomMessage(kind: CreateRoom, name: "CaC regression test",
    number: players.uint32, tickRate: CacNetworkTickRate.uint32,
    payload: battle.encodeBattleSetup))
  exchange()
  for index in 1 ..< players:
    clients[index].send(RoomMessage(kind: JoinRoom,
      room: clients[0].snapshot.room))
  exchange()
  for index, client in clients:
    client.claimTestHuman(index)
  exchange()
  prepareAll()
  beginMatch()

proc assertMailbox(session: NetworkMatch, player: int, expected: seq[string],
    sender = 0) =
  ## Checks inbox order and sender identity without consuming any messages.
  let inbox = session.inboxes[player]
  doAssert inbox.count == expected.len
  for index, message in expected:
    let slot = (inbox.first + index) mod MaxMailboxMessages
    doAssert inbox.messages[slot] == message
    doAssert inbox.ids[slot] == sender.int32

proc assertPacketRejected(session: NetworkMatch, commands: seq[Command]) =
  ## Verifies envelope validation is atomic even after an earlier valid intent.
  let
    originalHash = session.game.stateHash
    originalTick = session.tick
    originalActions = session.actionCount
    originalEntries = session.recorder.data.actions.len
  var rejected = false
  try:
    session.applyPacket(RoomMessage(kind: TickPacket,
      match: session.client.match, tick: session.tick + 1,
      commands: commands))
  except RoomsError:
    rejected = true
  doAssert rejected
  doAssert session.game.stateHash == originalHash
  doAssert session.tick == originalTick
  doAssert session.actionCount == originalActions
  doAssert session.recorder.data.actions.len == originalEntries

proc assertInvalidPackets(session: NetworkMatch) =
  ## Rejects malformed and wrongly attributed actions before any state changes.
  let
    action = session.game.endTurnAction
    player = action.playerId.int
    other = 1 - player
    valid = Command(participant: session.client.snapshot.seats[player].owner,
      seat: player.uint32, sequence: 500,
      payload: ActionSubmission(revision: session.actionCount,
        action: action).encodeSubmission)
  var invalid = valid
  invalid.seat = other.uint32
  session.assertPacketRejected(@[valid, invalid])
  invalid = valid
  invalid.participant = 0
  session.assertPacketRejected(@[valid, invalid])
  invalid = valid
  invalid.payload = "incomplete"
  session.assertPacketRejected(@[valid, invalid])
  invalid.payload = valid.payload & "trailing"
  session.assertPacketRejected(@[valid, invalid])
  invalid.payload = ActionSubmission(mailbox: true, target: -2,
    action: ReplayAction(playerId: player.int32)).encodeSubmission()
  session.assertPacketRejected(@[valid, invalid])
  invalid.payload = ActionSubmission(action: ReplayAction(
    kind: ActionMailbox, playerId: player.int32)).encodeSubmission()
  session.assertPacketRejected(@[valid, invalid])

proc assertInitialHashesMatch() =
  ## Compare game-state hashes separately from shared initialization metadata.
  let mismatchRelay = Relay()
  for connection in 1 .. 2:
    mismatchRelay.receive(connection, RoomMessage(kind: Hello,
      identity: cacIdentity(), name: "Hash test " & $connection), 0)
  mismatchRelay.receive(1, RoomMessage(kind: CreateRoom, name: "Hash test",
    number: 2, tickRate: CacNetworkTickRate.uint32,
    payload: defaultBattleSetup().encodeBattleSetup), 0)
  let room = mismatchRelay.rooms[0]
  mismatchRelay.receive(2, RoomMessage(kind: JoinRoom, room: room.id), 0)
  for connection in 1 .. 2:
    mismatchRelay.receive(connection, RoomMessage(kind: ClaimSeat,
      seat: (connection - 1).uint32, seatKind: HumanSeat,
      name: humanSeatName(DeckChoice(heroClass: HeroClass(connection - 1)))), 0)
  for connection in 1 .. 2:
    mismatchRelay.receive(connection, RoomMessage(kind: ReadyStatus, flag: true), 0)
  let
    host = RoomClient(participant: 1, snapshot: mismatchRelay.state(room))
    prepared = host.requestStart()
  for bytes in host.outgoing:
    mismatchRelay.receive(1, decode(bytes), 0)
  host.outgoing = @[]
  doAssert room.phase == Playing
  var begin: RoomMessage
  for outgoing in mismatchRelay.outgoing:
    let message = decode(outgoing.bytes)
    if outgoing.connection == 2 and message.kind == BeginMatch:
      begin = message
  doAssert begin.kind == BeginMatch
  begin.delivery = 0
  begin.timing = PacketTiming()
  host.accept(begin.encode())
  prepared.start(begin)
  for bytes in host.outgoing:
    mismatchRelay.receive(1, decode(bytes), 0)
  let peer = RoomClient(participant: 2, snapshot: mismatchRelay.state(room))
  peer.accept(begin.encode())
  let incompatible = prepareNetworkMatch(peer)
  doAssert incompatible.game.networkHash == prepared.game.networkHash
  dec incompatible.game.players[0].life
  incompatible.start(begin)
  doAssert incompatible.started and incompatible.tick == 0
  for bytes in peer.outgoing:
    mismatchRelay.receive(2, decode(bytes), 0)
  doAssert room.phase == Desynced
  doAssert room.tick == 0 and room.match > 0

assertInitialHashesMatch()

echo "Testing two human players, packet-only actions and spectator catch-up"
let
  first = addClient()
  second = addClient()
var setup = defaultBattleSetup(2)
setup.seed = 5721
setup.maxActions = 40
first.send(RoomMessage(kind: CreateRoom, name: "CaC human test", number: 2,
  tickRate: CacNetworkTickRate.uint32, flag: true,
  payload: setup.encodeBattleSetup))
exchange()
let roomId = first.snapshot.room
second.send(RoomMessage(kind: JoinRoom, room: roomId))
exchange()
first.claimTestHuman(0)
second.claimTestHuman(1)
exchange()
doAssert first.snapshot.controllersConnected
for participant in first.snapshot.participants:
  doAssert not participant.ready
var startRejected = false
try:
  relay.receive(1, RoomMessage(kind: StartMatch,
    revision: first.snapshot.revision - 1), now)
except RoomsError:
  startRejected = true
doAssert startRejected and relay.rooms[0].phase == Lobby
readyPlayers()
sessions = @[first.requestStart()]
exchange()
doAssert relay.rooms[0].phase == Playing
doAssert second.events.len == 1
sessions.add prepareNetworkMatch(second)
doAssert sessions[0].humanSeat == 0
doAssert sessions[1].humanSeat == 1
doAssert first.snapshot.humanSeatFor(second.participant) == 1
doAssert sessions[0].game.networkHash == sessions[1].game.networkHash
doAssert first.snapshot.controllersConnected
for session in sessions:
  doAssert session.client.events.len == 1
  session.start(session.client.events[0])
  session.client.events.setLen(0)
  doAssert session.started
exchange()
compareGames()
sessions[0].assertInvalidPackets()

let initialActor = sessions[0].game.actingPlayer
let wrongSession = sessions[1 - initialActor]
doAssert not wrongSession.submitAction(sessions[0].game.endTurnAction),
  "A human must not submit another player's move."
submitHumans()
exchange()
doAssert sessions[0].actionCount == 0
step()
doAssert sessions[0].actionCount == 1
doAssert sessions[1].actionCount == 1

echo "Testing stale actions and out-of-turn owned intents"
let
  staleAction = sessions[0].game.endTurnAction
  staleActor = staleAction.playerId.int
  staleCount = sessions[0].actionCount
  staleHash = sessions[0].game.stateHash
doAssert clients[staleActor].submit(staleActor.uint32,
  ActionSubmission(revision: staleCount - 1, action: staleAction).encodeSubmission)
let wrongActor = 1 - staleActor
doAssert clients[wrongActor].submit(wrongActor.uint32,
  ActionSubmission(revision: staleCount,
    action: ReplayAction(playerId: wrongActor.int32,
      kind: ActionEndTurn)).encodeSubmission)
step()
doAssert sessions[0].actionCount == staleCount
doAssert sessions[0].game.stateHash == staleHash

echo "Testing explicit pause and resume"
first.send(RoomMessage(kind: PauseMatch, match: first.match, flag: true))
exchange()
let pausedTick = relay.rooms[0].tick
for iteration in 0 ..< 3:
  step()
  doAssert relay.rooms[0].tick == pausedTick
  doAssert sessions[0].tick == pausedTick
first.send(RoomMessage(kind: PauseMatch, match: first.match, flag: false))
exchange()
step()
doAssert relay.rooms[0].phase == Playing
step()
doAssert relay.rooms[0].tick > pausedTick

echo "Testing late spectator and reconnect without replacing the simulation"
for iteration in 0 ..< 4:
  submitHumans()
  step()
let spectator = addClient()
spectator.send(RoomMessage(kind: JoinRoom, room: roomId))
exchange()
let watching = prepareNetworkMatch(spectator, [])
sessions.add watching
doAssert watching.humanSeat == -1
doAssert spectator.events.len == 1
watching.start(spectator.events[0])
spectator.events.setLen(0)
exchange()
advanceClients()
doAssert watching.tick == sessions[0].tick
doAssert watching.game.stateHash == sessions[0].game.stateHash
doAssert not watching.submitAction(watching.game.endTurnAction)

while sessions[0].game.actingPlayer != sessions[0].humanSeat:
  submitHumans()
  step()
let beforePendingAction = sessions[0].actionCount
doAssert sessions[0].submitAction(sessions[0].game.endTurnAction)
doAssert sessions[0].pendingAction
let
  reconnectToken = first.token
  participantId = first.participant
  beforeDisconnect = sessions[0].tick
relay.disconnect(1)
first.lost()
doAssert not sessions[0].returnedToLobby
for iteration in 0 ..< 5:
  submitHumans()
  step()
doAssert relay.rooms[0].tick > beforeDisconnect
doAssert sessions[0].tick == beforeDisconnect
doAssert sessions[1].actionCount == beforePendingAction
first.opened()
exchange()
doAssert first.participant == participantId
doAssert first.token == reconnectToken
advanceClients()
doAssert sessions[0].tick == sessions[1].tick
doAssert sessions[0].game.stateHash == sessions[1].game.stateHash
doAssert sessions[0].pendingAction
step()
doAssert sessions[0].actionCount == beforePendingAction + 1
doAssert not sessions[0].pendingAction
finishMatch()

echo "Testing rematch in the same room"
let
  previousMatch = first.match
  previousActions = sessions[0].actionCount
doAssert previousActions > 1
first.send(RoomMessage(kind: ReturnLobby))
exchange()
for session in sessions:
  doAssert session.returnedToLobby
doAssert first.snapshot.room == roomId
doAssert first.snapshot.seats[0].owner == first.participant
doAssert first.snapshot.seats[1].owner == second.participant
for participant in first.snapshot.participants:
  doAssert not participant.ready
prepareAll()
for session in sessions:
  doAssert session.actionCount == 0
  doAssert session.recorder.data.actions.len == 0
beginMatch()
doAssert first.match > previousMatch
finishMatch()

echo "Testing distributed owned bots and ignored remote source"
resetHarness()
let
  owner = addClient()
  guest = addClient()
var botSetup = defaultBattleSetup(4)
botSetup.seed = 9182
botSetup.classes = @[Archer, Warrior, Mage, Archer]
botSetup.maxActions = 120
owner.send(RoomMessage(kind: CreateRoom, name: "CaC owned bot test", number: 4,
  tickRate: CacNetworkTickRate.uint32, flag: true,
  payload: botSetup.encodeBattleSetup))
exchange()
guest.send(RoomMessage(kind: JoinRoom, room: owner.snapshot.room))
exchange()
owner.claimTestHuman(0)
guest.claimTestHuman(1)
owner.send(RoomMessage(kind: ClaimSeat, seat: 2, seatKind: BotSeat, name: "Mage bot"))
guest.send(RoomMessage(kind: ClaimSeat, seat: 3, seatKind: BotSeat, name: "Archer bot"))
exchange()
let rosterRevision = owner.snapshot.revision
for ready in [true, false, true]:
  guest.send(RoomMessage(kind: ReadyStatus, flag: ready))
  exchange()
  doAssert owner.snapshot.revision == rosterRevision
  doAssert owner.snapshot.controllersConnected
  doAssert relay.guest(guest.participant).ready == ready
  doAssert not relay.guest(owner.participant).ready
readyPlayers()
let
  invalidRemoteSource = "THIS IS NOT VALID BASIC @@@"
  players = currentSourcePath().parentDir.parentDir / "players"
  mage = readFile(players / "mage.bas")
  archer = readFile(players / "archer.bas")
block:
  var rejected = false
  try:
    discard owner.requestStart(["", "", invalidRemoteSource, ""])
  except RoomsError:
    rejected = true
  doAssert rejected
  doAssert owner.outgoing.len == 0
  doAssert relay.rooms[0].phase == Lobby
prepareAll(@[
  @["", "", mage, invalidRemoteSource],
  @["", "", invalidRemoteSource, archer]
])
doAssert sessions[0].bots[2] != nil
doAssert sessions[0].bots[3] == nil
doAssert sessions[1].bots[2] == nil
doAssert sessions[1].bots[3] != nil
beginMatch()
finishMatch()
var acted: array[4, bool]
for action in sessions[0].recorder.data.actions:
  acted[action.playerId] = true
for player in 0 ..< acted.len:
  doAssert acted[player], "Each independently owned seat must take a turn."
doAssert sessions[0].recorder.data.actions == sessions[1].recorder.data.actions
doAssert sessions[0].recorder.data.hashes == sessions[1].recorder.data.hashes

echo "Testing empty lobby slots retain their selected classes and seat owners"
resetHarness()
let
  sparseHost = addClient()
  sparseGuest = addClient()
var sparseSetup = defaultBattleSetup(4)
sparseSetup.classes = @[Warrior, Mage, Warrior, Archer]
sparseSetup.maxActions = 8
sparseHost.send(RoomMessage(kind: CreateRoom, name: "CaC sparse seats",
  number: 4, tickRate: CacNetworkTickRate.uint32,
  payload: sparseSetup.encodeBattleSetup))
exchange()
sparseGuest.send(RoomMessage(kind: JoinRoom, room: sparseHost.snapshot.room))
exchange()
sparseHost.claimTestHuman(1)
sparseGuest.claimTestHuman(3)
exchange()
prepareAll()
doAssert sessions[0].humanSeat == 0
doAssert sessions[1].humanSeat == 1
doAssert sessions[0].recorder.data.header.setup.classes == @[Mage.ord.uint8,
  Archer.ord.uint8]
beginMatch()
finishMatch()

echo "Testing elimination skips the dead controller's current turn"
resetHarness()
for index in 0 ..< 3:
  discard addClient()
var eliminationSetup = defaultBattleSetup(3)
eliminationSetup.maxActions = 8
clients[0].send(RoomMessage(kind: CreateRoom, name: "CaC elimination test",
  number: 3, tickRate: CacNetworkTickRate.uint32,
  payload: eliminationSetup.encodeBattleSetup))
exchange()
for index in 1 .. 2:
  clients[index].send(RoomMessage(kind: JoinRoom,
    room: clients[0].snapshot.room))
exchange()
for index, client in clients:
  client.claimTestHuman(index)
exchange()
prepareAll()
beginMatch()
let eliminatedPlayer = sessions[0].game.currentPlayer
for session in sessions:
  session.game.players[eliminatedPlayer].life = 0
  session.game.checkWinCondition()
  doAssert session.game.dead(eliminatedPlayer)
  doAssert not session.game.gameOver
  let hashBefore = session.game.stateHash
  session.pumpBots()
  doAssert session.game.stateHash == hashBefore
for session in sessions:
  doAssert session.pendingAction == (session.humanSeat == eliminatedPlayer)
step()
for session in sessions:
  doAssert session.actionCount == 1
  doAssert session.game.currentPlayer != eliminatedPlayer
  doAssert session.recorder.data.actions[0].kind == ActionEndTurn
  doAssert session.recorder.data.actions[0].playerId == eliminatedPlayer.int32

echo "Testing a buffered history reports its finish checkpoint only once"
createHumanMatch(2, 1)
submitHumans()
exchange()
for index in 0 ..< 4:
  now += 1.0 / CacNetworkTickRate.float64 + 0.0001
  relay.advance(now)
  exchange()
for session in sessions:
  doAssert session.tick == 0
  doAssert session.client.packets.len == 4
advanceClients()
relay.advance(now)
exchange()
doAssert relay.rooms[0].phase == rooms.Ended
for session in sessions:
  doAssert session.finished
  doAssert session.actionCount == 1
  doAssert session.tick == 4

echo "Testing authoritative mailboxes, reconnect and late spectator history"
createHumanMatch(2, 40)
let mailboxGameHash = sessions[0].game.stateHash
doAssert sessions[1].submitMailbox(0, 1, "Wrong owner") == 0
doAssert sessions[0].submitMailbox(0, 1, "First remote message") == 1
exchange()
for session in sessions:
  session.assertMailbox(1, @[])
step()
for session in sessions:
  session.assertMailbox(1, @["First remote message"])
  doAssert session.actionCount == 0
  doAssert session.game.stateHash == mailboxGameHash
  doAssert session.recorder.data.actions.len == 1
  doAssert session.recorder.data.actions[0] == ReplayAction(
    kind: ActionMailbox, playerId: 0, target: 1,
    text: "First remote message", tick: 0)
for client in clients:
  client.accept(relay.rooms[0].history[0])
advanceClients()
for session in sessions:
  session.assertMailbox(1, @["First remote message"])
  doAssert session.recorder.data.actions.len == 1

relay.disconnect(2)
clients[1].lost()
doAssert clients[0].submit(0, ActionSubmission(mailbox: true, target: 1,
  text: "Delivered during reconnect",
  action: ReplayAction(playerId: 0)).encodeSubmission)
step()
sessions[0].assertMailbox(1, @["First remote message",
  "Delivered during reconnect"])
sessions[1].assertMailbox(1, @["First remote message"])
clients[1].opened()
exchange()
advanceClients()
for session in sessions:
  session.assertMailbox(1, @["First remote message",
    "Delivered during reconnect"])
  doAssert session.actionCount == 0

let mailboxSpectator = addClient()
mailboxSpectator.send(RoomMessage(kind: JoinRoom, room: clients[0].snapshot.room))
exchange()
let mailboxWatching = prepareNetworkMatch(mailboxSpectator)
sessions.add mailboxWatching
doAssert mailboxSpectator.events.len == 1
mailboxWatching.start(mailboxSpectator.events[0])
mailboxSpectator.events.setLen(0)
exchange()
advanceClients()
doAssert mailboxWatching.isSpectator
doAssert mailboxWatching.tick == sessions[0].tick
doAssert mailboxWatching.submitMailbox(0, 1, "Spectator message") == 0
mailboxWatching.assertMailbox(1, @["First remote message",
  "Delivered during reconnect"])
doAssert mailboxWatching.game.stateHash == mailboxGameHash
doAssert mailboxWatching.recorder.data.actions == sessions[0].recorder.data.actions
doAssert mailboxWatching.recorder.data.actions.len == 2
let mailboxData = mailboxWatching.recorder.data.encodeReplay().decodeReplay()
var mailboxCursor = mailboxData.initReplayCursor()
mailboxData.applyReplayMailboxes(mailboxCursor, 0)
doAssert mailboxCursor.actionIndex == 2
doAssert mailboxCursor.inboxes[1].count == 2

echo "Testing one relay tick saves action, mailbox, action in admission order"
createHumanMatch(2, 40)
let
  firstPlayer = sessions[0].game.actingPlayer()
  secondPlayer = 1 - firstPlayer
doAssert sessions[firstPlayer].submitAction(sessions[firstPlayer].game.endTurnAction())
exchange()
doAssert sessions[firstPlayer].submitMailbox(firstPlayer, secondPlayer,
  "Between accepted actions") == 1
exchange()
doAssert clients[secondPlayer].submit(secondPlayer.uint32,
  ActionSubmission(revision: 1, action: ReplayAction(kind: ActionEndTurn,
    playerId: secondPlayer.int32)).encodeSubmission())
exchange()
step()
for session in sessions:
  doAssert session.actionCount == 2
  let data = session.recorder.data.encodeReplay().decodeReplay()
  doAssert data.actions.len == 3 and data.hashes.len == 2
  doAssert data.actions[0].kind == ActionEndTurn and data.actions[0].tick == 1
  doAssert data.actions[1] == ReplayAction(kind: ActionMailbox,
    tick: 1, playerId: firstPlayer.int32, target: secondPlayer.int32,
    text: "Between accepted actions")
  doAssert data.actions[2].kind == ActionEndTurn and data.actions[2].tick == 2
  var
    cursor = data.initReplayCursor()
    game = newGame(data.header.setup)
    action: ReplayAction
  doAssert data.takeReplayAction(cursor, 0, action)
  doAssert cursor.inboxes[secondPlayer].count == 0
  doAssert game.applyAction(action)
  doAssert game.stateHash == data.hashes[0]
  doAssert data.takeReplayAction(cursor, 1, action)
  doAssert cursor.inboxes[secondPlayer].count == 1
  doAssert game.applyAction(action)
  doAssert game.stateHash == data.hashes[1]
  doAssert not data.takeReplayAction(cursor, 2, action)
  doAssert cursor.inboxes[secondPlayer].count == 1
  doAssert game.stateHash == session.game.stateHash
for client in clients:
  client.accept(relay.rooms[0].history[0])
advanceClients()
for session in sessions:
  doAssert session.recorder.data.actions.len == 3

echo "Testing BASIC policy mail crosses independent bot owners"
resetHarness()
for index in 0 ..< 2:
  discard addClient()
var talkingSetup = defaultBattleSetup(2)
talkingSetup.maxActions = 2
clients[0].send(RoomMessage(kind: CreateRoom, name: "CaC talking policies",
  number: 2, tickRate: CacNetworkTickRate.uint32,
  payload: talkingSetup.encodeBattleSetup))
exchange()
clients[1].send(RoomMessage(kind: JoinRoom, room: clients[0].snapshot.room))
exchange()
for index, client in clients:
  client.send(RoomMessage(kind: ClaimSeat, seat: index.uint32,
    seatKind: BotSeat, name: "Talking bot " & $index))
exchange()
let talkingPolicy = "sent = sendChat(enemyPlayer, \"From BASIC\")\nendTurn()\nend\n"
prepareAll(@[@[talkingPolicy, ""], @["", talkingPolicy]])
let firstTalker = sessions[0].game.actingPlayer
beginMatch()
for session in sessions:
  session.assertMailbox(0, @[])
  session.assertMailbox(1, @[])
step()
for session in sessions:
  session.assertMailbox(1 - firstTalker, @["From BASIC"], firstTalker)
  session.assertMailbox(firstTalker, @[])
  session.pumpBots()
step()
relay.advance(now)
exchange()
doAssert relay.rooms[0].phase == rooms.Ended
for session in sessions:
  session.assertMailbox(0, @["From BASIC"], 1)
  session.assertMailbox(1, @["From BASIC"], 0)
  doAssert session.finished and session.actionCount == 2
  doAssert session.recorder.data.actions.len == 4
  doAssert session.recorder.data.actions[0].kind == ActionMailbox
  doAssert session.recorder.data.actions[1].kind == ActionEndTurn
  doAssert session.recorder.data.actions[2].kind == ActionMailbox
  doAssert session.recorder.data.actions[3].kind == ActionEndTurn

echo "Testing live ownership transfer preserves admitted commands and setup"
createHumanMatch(2, 40)
let
  initialSetupHash = setupHash(clients[0].setupSnapshot())
  transferPlayer = sessions[0].game.actingPlayer()
  originalController = clients[transferPlayer]
  joining = addClient()
joining.send(RoomMessage(kind: JoinRoom, room: clients[0].snapshot.room))
exchange()
doAssert joining.events.len == 1
let transferredAction = sessions[transferPlayer].game.endTurnAction()
doAssert sessions[transferPlayer].submitAction(transferredAction)
exchange()
clients[0].send(RoomMessage(kind: ClaimSeat, seat: transferPlayer.uint32,
  participant: joining.participant, seatKind: HumanSeat, name: "New controller"))
exchange()
doAssert clients[0].snapshot.seats[transferPlayer].owner == joining.participant
doAssert not originalController.submit(transferPlayer.uint32,
  ActionSubmission(action: transferredAction).encodeSubmission())
doAssert setupHash(clients[0].setupSnapshot()) == initialSetupHash
let takeover = prepareNetworkMatch(joining)
sessions.add takeover
takeover.start(joining.events[0])
joining.events.setLen(0)
exchange()
step()
for session in sessions:
  doAssert session.actionCount == 1
  doAssert session.game.stateHash == sessions[0].game.stateHash
  doAssert setupHash(session.client.setupSnapshot()) == initialSetupHash
doAssert takeover.humanSeat == transferPlayer
doAssert sessions[transferPlayer].humanSeat == -1
doAssert sessions[transferPlayer].isSpectator

echo "Testing live bot removal stops its private policy without changing game"
clients[0].send(RoomMessage(kind: ClaimSeat, seat: transferPlayer.uint32,
  participant: joining.participant, seatKind: BotSeat, name: "Human"))
exchange()
step()
doAssert takeover.humanSeat == -1
# No private policy was supplied for the transferred bot; its owner stays idle.
doAssert takeover.bots[transferPlayer] == nil
doAssert not takeover.pendingAction
clients[0].send(RoomMessage(kind: ReleaseSeat, seat: transferPlayer.uint32))
exchange()
step()
doAssert takeover.isSpectator
compareGames()

echo "Testing a host kick exits only the removed client's match"
clients[0].send(RoomMessage(kind: KickParticipant,
  participant: joining.participant))
exchange()
doAssert joining.snapshot.room.len == 0
doAssert takeover.returnedToLobby
doAssert not sessions[0].returnedToLobby

echo "Testing ownership revocation acknowledges an in-flight action safely"
createHumanMatch(2, 40)
let
  revokedPlayer = sessions[0].game.actingPlayer()
  revokedSession = sessions[revokedPlayer]
for rejection in 1 .. 3:
  doAssert revokedSession.submitAction(revokedSession.game.endTurnAction())
  doAssert revokedSession.pendingAction
  # Process removal before the already-queued command reaches the relay.
  relay.receive(1, RoomMessage(kind: ReleaseSeat,
    seat: revokedPlayer.uint32), now)
  exchange()
  doAssert revokedSession.client.rejectedCommands == rejection.uint64
  doAssert not revokedSession.pendingAction
  var discarded: RoomMessage
  doAssert not revokedSession.client.takeRejected(discarded),
    "The normal session pump must drain every discarded acknowledgement."
  doAssert revokedSession.client.error.len == 0
  step()
  doAssert relay.rooms[0].phase == Playing
  for session in sessions:
    doAssert session.actionCount == 0
  clients[0].send(RoomMessage(kind: ClaimSeat, seat: revokedPlayer.uint32,
    participant: revokedSession.client.participant,
    seatKind: HumanSeat, name: "Returned controller"))
  exchange()
  step()
# Restored ownership can issue a fresh sequence after repeated cancellations.
doAssert revokedSession.submitAction(revokedSession.game.endTurnAction())
step()
doAssert not revokedSession.pendingAction
for session in sessions:
  doAssert session.actionCount == 1
compareGames()

echo "Testing remote-owned bots without a private policy stay idle"
resetHarness()
let
  idleHost = addClient()
  idleOwner = addClient()
idleHost.send(RoomMessage(kind: CreateRoom, name: "CaC idle bot",
  number: 2, tickRate: CacNetworkTickRate.uint32,
  payload: defaultBattleSetup().encodeBattleSetup))
exchange()
idleOwner.send(RoomMessage(kind: JoinRoom, room: idleHost.snapshot.room))
exchange()
idleHost.claimTestHuman(0)
idleHost.send(RoomMessage(kind: ClaimSeat, seat: 1,
  participant: idleOwner.participant, seatKind: BotSeat, name: "Human"))
exchange()
prepareAll()
doAssert sessions[1].humanSeat == -1
for bot in sessions[1].bots:
  doAssert bot == nil
beginMatch()
step()
doAssert relay.rooms[0].phase == Playing

echo "Testing multiple owned human slots select one local control view"
idleHost.send(RoomMessage(kind: ClaimSeat, seat: 1,
  participant: idleHost.participant, seatKind: HumanSeat, name: "Second human"))
exchange()
step()
doAssert sessions[0].humanSeat == 0
doAssert sessions[1].isSpectator
compareGames()

echo "CaC universal relay, humans, distributed bots and match lifecycle passed"
