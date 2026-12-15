## LvD owns gameplay bytes; the universal relay only orders seat commands.
import jsony, polyworld/[rooms, roomclients, tapes, metrics, bodies, hashes, mailboxes],
  content, controls, mappings, presets, replays, sim
from versions import LvdVersion

when not defined(embedViewer):
  import bots

const
  LvdNetworkProtocol* = 10'u32
  LvdVersionLabel* = "LvD " & LvdVersion & " / net " & $LvdNetworkProtocol
  LiveMatchSpeed* =
    LiveMatchSpeedNumerator.float32 / LiveMatchSpeedDenominator.float32
  LvdRelayTickRate* = int32(TickRate.float32 * LiveMatchSpeed + 0.5'f)
    ## The relay accepts whole ticks per wall-clock second.

type NetworkMatch* = ref object
  client*: RoomClient
  game*: Game
  relayTickRate*: int
  revision*: uint32
  roomId: string
  matchId: uint32
  playerSeats*: seq[int] ## Packed simulation player -> stable lobby seat.
  started*, finished*: bool
  setupDigest: uint64
  sources: seq[string]
  controllers: seq[Seat]
  decisionTick: int32 = -1
  drainingOrders: bool
  submissionEdge: uint32
  submittedAtEdge: int

proc lvdIdentity*(): GameIdentity =
  GameIdentity(game: ReplayGame, gameplay: uint32(ReplayGameVersion),
    protocol: LvdNetworkProtocol)

proc networkHash*(game: Game): uint64 =
  var hash = HashySeed
  hash.addHashy(game.config.toJson())
  hash.addHashy(game.recorder.data.header.setup.toJson())
  for action in game.networkActions:
    hash.addHashy(action.toJson())
  (uint64(hash) shl 32) or game.stateHash()

proc humanSeatFor*(snapshot: RoomMessage, participant: uint32): int =
  result = -1
  for i, seat in snapshot.seats:
    if participant != 0 and seat.owner == participant and seat.kind == HumanSeat:
      return i

proc claimHumanSeat*(client: RoomClient, seat: int, previous = -1) =
  if client.participant == 0 or seat notin 0 ..< client.snapshot.seats.len or
    (client.snapshot.participant != client.participant and
      client.snapshot.seats[seat].owner notin [0'u32, client.participant]):
      reject("Cannot take another participant's slot")
  for i, current in client.snapshot.seats:
    if i != seat and (i == previous or
      (current.owner == client.participant and current.kind == HumanSeat)) and
      current.owner in [0'u32, client.participant]:
        client.send(RoomMessage(kind: ReleaseSeat, seat: uint32(i)))
  client.send(RoomMessage(kind: ClaimSeat, seat: uint32(seat),
    seatKind: HumanSeat, name: "Human"))

proc encodeSubmission*(action: ReplayAction): string =
  for value in [int32(action.kind), action.playerId, action.entityId,
      action.first, action.second, action.third,
      int32(action.offset.x), int32(action.offset.y), int32(action.append)]:
    result.put32(cast[uint32](value))

proc decodeSubmission*(bytes: string): ReplayAction =
  var reader = PacketReader(data: bytes)
  let kind = reader.get32()
  if kind < uint32(ActionMove) or
    (kind > uint32(ActionDeposit) and
      kind notin [uint32(ActionPing), uint32(ActionRepair), uint32(ActionCast),
        uint32(ActionUpgradeTower), uint32(ActionClearRally),
        uint32(ActionCancelTraining), uint32(ActionAttackGround),
        uint32(ActionHoldFire), uint32(ActionHoldPosition), uint32(ActionSurrender),
        uint32(ActionFireOnMove), uint32(ActionAutoHeal), uint32(ActionAutoRaise),
        uint32(ActionSelfPreservation), uint32(ActionCancelQueuedBuild),
        uint32(ActionRepeatTraining), uint32(ActionCancelResearch)]):
      reject("Unknown LvD action")
  result.kind = uint8(kind)
  result.playerId = cast[int32](reader.get32())
  result.entityId = cast[int32](reader.get32())
  result.first = cast[int32](reader.get32())
  result.second = cast[int32](reader.get32())
  result.third = cast[int32](reader.get32())
  result.offset.x = Fixed(cast[int32](reader.get32()))
  result.offset.y = Fixed(cast[int32](reader.get32()))
  let append = reader.get32()
  if append > 1: reject("Invalid LvD append flag")
  result.append = append == 1
  if reader.cursor != bytes.len or not result.offset.validTileOffset:
    reject("Invalid LvD command length or tile offset")

proc encodeChat*(chat: ChatSubmission): string =
  result.put32(0)
  result.put32(cast[uint32](chat.player))
  result.put32(cast[uint32](chat.target))
  result.putString(chat.text)

proc readChat(reader: var PacketReader, tick: uint32): ReplayAction =
  ## The caller consumed the chat tag while dispatching the packet.
  result.kind = ActionChat
  result.tick = tick
  result.playerId = cast[int32](reader.get32())
  result.target = cast[int32](reader.get32())
  result.text = reader.getString(MaxChatBytes)
  if reader.cursor != reader.data.len: reject("Trailing LvD mailbox bytes")

proc newLocalMatch*(config: LvdConfig, sources: openArray[string]): Game =
  config.validate()
  if sources.len != config.playerCount:
    reject("Policies must match the complete player roster")
  var diplomacy = config.diplomacySettings
  if diplomacy.teams.len == 0:
    diplomacy.teams = newSeq[int32](config.playerCount)
    for player in 0 ..< config.playerCount:
      diplomacy.teams[player] = config.playerTeam(player)
  let map = generateMap(config.seed, config.playerCount, config.mapSettings,
    diplomacy.teams)
  map.validateMap()
  result = newGame(map, config.maxTicks, diplomacy, config.botCommandDelayTicks)
  var setup = Setup(mapSeed: config.seed, tickRate: uint16(TickRate),
    gridTiles: uint16(map.side), decisionTicks: uint16(DecisionTicks),
    maximumTicks: uint32(config.maxTicks), mapHash: map.hash,
    contentHash: contentHash(), mapSettings: config.mapSettings,
    diplomacySettings: diplomacy)
  for i, origin in map.hallOrigin:
    setup.players.add ReplayPlayerSetup(id: int32(i),
      startX: int32(origin.x), startY: int32(origin.y))
  result.recorder = initReplayRecorder(setup)
  result.recorder.data.config = config.gameConfig()
  result.replayPlayer = ReplayPlayer(data: result.recorder.data)
  when not defined(embedViewer):
    result.loadBots(sources)
  else:
    discard sources
  clearPlayerCommands()

proc prepareNetworkMatch*(client: RoomClient,
    sources: openArray[string]): NetworkMatch =
  let snapshot = client.setupSnapshot()
  var config = parseConfig(snapshot.payload)
  if client.identity != lvdIdentity() or
      snapshot.tickRate notin [TickRate.uint32, LvdRelayTickRate.uint32] or
      snapshot.seats.len != config.playerCount:
    reject("LvD identity, roster, or tick rate differs from room setup")
  config.playerSlot = 0
  let
    potentialPlayers = config.players
    potentialTeams = config.diplomacySettings.teams
  config.players = @[]
  config.diplomacySettings.teams = @[]
  var owned: seq[string]
  var playerSeats: seq[int]
  for i, seat in snapshot.seats:
    if seat.owner == 0: continue
    discard snapshot.humanSeatFor(seat.owner)
    let player = config.players.len
    config.players.add potentialPlayers[i]
    config.diplomacySettings.teams.add potentialTeams[i]
    playerSeats.add i
    owned.add ""
    config.players[player].name = seat.name
    if seat.kind == HumanSeat:
      config.players[player].name = ""
      for participant in snapshot.participants:
        if participant.id == seat.owner:
          config.players[player].name = participant.name
      if config.players[player].name.len == 0:
        reject("Human seat has no named participant")
    elif seat.owner == client.participant and i < sources.len:
      owned[player] = sources[i]
  config.playerCount = config.players.len
  if config.playerCount == 0: reject("At least one occupied seat is required")
  let game = newLocalMatch(config, owned)
  game.networked = true
  result = NetworkMatch(client: client, game: game, revision: snapshot.revision,
    relayTickRate: snapshot.tickRate.int, playerSeats: playerSeats,
    setupDigest: snapshot.setupHash())
  for source in sources: result.sources.add source
  for seat in snapshot.seats: result.controllers.add seat

proc requestStart*(client: RoomClient, sources: openArray[string]): NetworkMatch =
  ## Starts the exact shared setup without requiring readiness from any player.
  if client.snapshot.phase != Lobby or
      client.snapshot.participant != client.participant:
    reject("Only the owner can start a lobby")
  result = prepareNetworkMatch(client, sources)
  client.send(RoomMessage(kind: StartMatch, revision: client.snapshot.revision,
    hash: client.snapshot.setupHash()))

proc reopenedLobby*(session: NetworkMatch): bool =
  ## The owner may reopen while another participant still views the results.
  ## Yield the finished renderer so the frontend can prepare the next revision.
  session != nil and session.started and session.client != nil and
    (session.client.snapshot.room.len == 0 or session.client.snapshot.phase == Lobby)

proc playerForSeat*(session: NetworkMatch, seat: int): int =
  result = -1
  for player, stableSeat in session.playerSeats:
    if stableSeat == seat: return player

proc humanPlayerFor*(session: NetworkMatch, participant: uint32): int =
  var roster = RoomMessage(seats: session.client.appliedSeats)
  if not session.started: roster = session.client.setupSnapshot()
  session.playerForSeat(roster.humanSeatFor(participant))

proc syncControllers*(session: NetworkMatch) =
  ## Changes local command producers after the authoritative roster is applied.
  let seats = session.client.appliedSeats
  for player, stableSeat in session.playerSeats:
    let
      previous = if stableSeat < session.controllers.len:
          session.controllers[stableSeat] else: Seat()
      current = if stableSeat < seats.len: seats[stableSeat] else: Seat()
      wasLocalBot = previous.owner == session.client.participant and
        previous.owner != 0 and previous.kind == BotSeat
      isLocalBot = current.owner == session.client.participant and
        current.owner != 0 and current.kind == BotSeat
    when not defined(embedViewer):
      if not isLocalBot:
        session.game.brains[player] = nil
      elif not wasLocalBot or previous.name != current.name:
        let source = if stableSeat < session.sources.len:
            session.sources[stableSeat] else: ""
        session.game.loadBot(player, source)
    else:
      discard (player, wasLocalBot, isLocalBot)
  session.controllers = @[]
  for seat in seats: session.controllers.add seat

proc runsBot*(session: NetworkMatch, seat: int): bool =
  ## True when the applied roster has this participant running `seat` as a bot.
  if seat in 0 ..< session.client.appliedSeats.len:
    let slot = session.client.appliedSeats[seat]
    result = slot.owner == session.client.participant and slot.owner != 0 and
      slot.kind == BotSeat

proc setBotSource*(session: NetworkMatch, seat: int, source: string) =
  ## Registers private code for a locally owned bot, including live takeovers.
  if seat < 0: reject("Invalid bot seat")
  if seat >= session.sources.len: session.sources.setLen(seat + 1)
  session.sources[seat] = source
  let player = session.playerForSeat(seat)
  if player >= 0 and session.runsBot(seat):
    when not defined(embedViewer):
      session.game.loadBot(player, source)

proc nextMatchSeats*(session: NetworkMatch): seq[int] =
  ## Newly occupied slots without an initial kingdom enter on the next match.
  for seat, slot in session.client.snapshot.seats:
    if slot.owner != 0 and session.playerForSeat(seat) < 0:
      result.add seat

proc submissionSeat(session: NetworkMatch, player: int32): uint32 =
  if player < 0 or player >= session.playerSeats.len:
    reject("LvD submission player is outside the occupied roster")
  uint32(session.playerSeats[player])

proc controlsSubmissionSeat(session: NetworkMatch, seat: uint32): bool =
  ## The applied seat identifies who generated the order; the live seat routes it.
  let client = session.client
  if seat >= uint32(client.snapshot.seats.len) or seat >= uint32(session.controllers.len):
    return false
  let
    applied = session.controllers[seat]
    live = client.snapshot.seats[seat]
  client.participant != 0 and applied.owner == client.participant and
    live.owner == applied.owner and live.kind == applied.kind

proc flushSubmissions*(session: NetworkMatch) =
  ## Keeps unsent orders until their original match and controller can send them.
  let client = session.client
  var rejected: RoomMessage
  while client.takeRejected(rejected):
    var reader = PacketReader(data: rejected.payload)
    if reader.get32() != 0:
      session.game.world.retireProductionReservation(
        rejected.payload.decodeSubmission(), rejected.sequence)
  session.game.flushPlayerCommands()
  if session.finished or client.leavingRoom or not client.began or
      client.match != session.matchId or client.snapshot.room != session.roomId or
      client.snapshot.phase notin {Playing, Waiting}:
    for action in session.game.submissions:
      session.game.world.retireProductionReservation(action)
    session.game.submissions.setLen(0)
    session.game.chatSubmissions.setLen(0)
    return
  if not client.connected or not client.welcomed:
    session.drainingOrders = session.game.submissions.len > 0
    session.game.chatSubmissions.setLen(0)
    return
  if session.game.submissions.len == 0 and session.game.chatSubmissions.len == 0:
    return

  if client.serverTick != session.submissionEdge:
    session.submissionEdge = client.serverTick
    session.submittedAtEdge = 0
  # Spread deferred bursts across relay ticks so a reconnect cannot fill a tick.
  let
    limited = session.drainingOrders or client.catchingUp
    batchSize = MaxCommandsPerTick div max(2, client.snapshot.participants.len)
  var
    kept = 0
    capacity = client.submissionCapacity()
  for action in session.game.submissions:
    if action.playerId < 0: continue
    let seat = session.submissionSeat(action.playerId)
    if not session.controlsSubmissionSeat(seat):
      session.game.world.retireProductionReservation(action)
      continue
    let canSend = capacity > 0 and (action.kind == ActionSurrender or
      (client.snapshot.phase == Playing and
        (not limited or session.submittedAtEdge < batchSize)))
    if not canSend:
      session.game.submissions[kept] = action
      inc kept
      continue
    if not client.submit(seat, action.encodeSubmission()):
      reject("Unable to queue a local LvD command")
    dec capacity
    inc session.submittedAtEdge
    session.game.world.tagProductionSubmission(action, client.lastSubmissionSequence)
  session.game.submissions.setLen(kept)
  session.drainingOrders = kept > 0
  if client.snapshot.phase != Playing:
    session.game.chatSubmissions.setLen(0)
    return
  for chat in session.game.chatSubmissions:
    if chat.player < 0: continue
    let seat = session.submissionSeat(chat.player)
    if not session.controlsSubmissionSeat(seat) or capacity <= 0:
      continue
    if not client.submit(seat, chat.encodeChat()):
      reject("Unable to queue a local LvD mailbox message")
    dec capacity
  session.game.chatSubmissions.setLen(0)

proc decide(session: NetworkMatch) =
  let client = session.client
  if session.decisionTick != session.game.world.tick and not session.finished and
      client.connected and client.welcomed and not client.catchingUp and
      not client.leavingRoom and client.match == session.matchId and
      client.snapshot.phase == Playing:
    session.decisionTick = session.game.world.tick
    if session.game.world.tick mod DecisionTicks == 0:
      when not defined(embedViewer):
        session.game.runBotDecisions()
  session.flushSubmissions()

proc start*(session: NetworkMatch, event: RoomMessage) =
  if session.started or event.kind != BeginMatch or
    event.match != session.client.match or event.revision != session.revision:
      reject("LvD setup changed before startup")
  if event.hash != session.setupDigest:
    reject("LvD initialization differs from the shared setup hash")
  session.roomId = session.client.snapshot.room
  session.matchId = event.match
  session.client.send(RoomMessage(kind: ReportHash, match: session.client.match,
    tick: 0, hash: session.game.networkHash()))
  session.started = true
  session.decide()

proc applyPacket*(session: NetworkMatch, packet: RoomMessage) =
  let game = session.game
  let client = session.client
  if not session.started or session.finished or packet.kind != TickPacket or
    packet.match != client.match or packet.tick != uint32(game.world.tick + 1):
      reject("LvD received an unexpected simulation tick")
  var
    actions: seq[ReplayAction]
    localSequences = newSeq[uint64](game.networkActions.len)
    chatCount = game.recorder.chatCount
  for command in packet.commands:
    # The relay authenticates ownership when accepting each command. Later
    # roster snapshots must never invalidate an earlier accepted command.
    if command.participant == 0 or session.playerForSeat(int(command.seat)) < 0:
      reject("Command refers to an uninitialized LvD player")
    var reader = PacketReader(data: command.payload)
    if reader.get32() == 0:
      let chat = reader.readChat(packet.tick)
      if chat.playerId != int32(session.playerForSeat(int(command.seat))) or chat.target < -2 or
        chat.target == -1 or chat.target >= game.world.players.len:
          reject("Invalid LvD mailbox sender or target")
      if chat.text.len > 0:
        try:
          chat.validateAction(game.recorder.data.header.setup)
        except ReplayError as error:
          reject(error.msg)
        actions.add chat
        localSequences.add 0
        inc chatCount
      continue
    var action = decodeSubmission(command.payload)
    action.tick = packet.tick
    try:
      if action.kind == ActionPing:
        action.validatePing(game.recorder.data.header.setup, submission = true)
      else:
        action.validateAction(game.recorder.data.header.setup)
    except ReplayError as error:
      reject(error.msg)
    if action.playerId != int32(session.playerForSeat(int(command.seat))):
      reject("LvD command player does not belong to this seat")
    # Orders in flight can still name surrendered assets after their transfer.
    # The simulation discards orders from the former player.
    if action.kind notin {ActionDiplomacy, ActionPing, ActionSurrender} and
        not game.world.players[action.playerId].surrendered:
      let index = game.world.unitIndex(action.entityId)
      if (index >= 0 and game.world.units[index].owner != action.playerId) or
        (action.entityId.isPlayerBuildingId and
          game.world.buildingOwner(action.entityId) >= 0 and
          game.world.buildingOwner(action.entityId) != action.playerId):
            reject("LvD entity belongs to another player")
    actions.add action
    localSequences.add(if command.participant == client.participant: command.sequence else: 0'u64)
  if chatCount > MaxReplayChats:
    reject("LvD replay chat limit exceeded")
  if game.recorder.data.actions.len + actions.len > MaxReplayActions:
    reject("LvD replay action limit exceeded")
  game.networkActions.add actions
  proc apply(w: World) =
    for i, pending in game.networkActions:
      var action = pending
      action.tick = packet.tick
      if action.kind == ActionChat:
        when not defined(embedViewer):
          discard game.deliverChat(int(action.playerId), int(action.target),
            action.text, int32(packet.tick))
      elif action.kind == ActionPing:
        discard game.deliverMapPing(action.playerId, action.first,
          action.second, int32(packet.tick), action.pingKind())
      else:
        let accepted = w.applyReplayAction(action)
        if accepted:
          game.recorder.record(action)
          game.metrics.command(int(action.playerId), w.tick)
        elif action.playerId == int32(session.humanPlayerFor(client.participant)):
          w.reportPurchaseFailure(action)
        if localSequences[i] != 0:
          game.settleProductionReservation(action, localSequences[i], accepted)
    game.networkActions.setLen(0)
  game.world.tickWorld(apply)
  if packet.tick mod uint32(DecisionTicks) != 0:
    apply(game.world)
  if uint32(game.world.tick) != packet.tick:
    reject("LvD failed to execute authoritative tick")
  game.recorder.recordHash(game.stateHash())
  session.finished = game.world.over or
    (game.maximumTicks > 0 and game.world.tick >= game.maximumTicks)
  game.sampleMetrics(session.finished)
  game.metrics.finishTick(game.world.tick)
  client.appliedTick(packet.tick)
  client.appliedSeats = @[]
  for seat in packet.seats: client.appliedSeats.add seat
  session.syncControllers()
  if packet.tick mod uint32(session.relayTickRate) == 0:
    client.send(RoomMessage(kind: ReportHash, match: client.match,
      tick: packet.tick, hash: game.networkHash()))
  if session.finished:
    client.send(RoomMessage(kind: FinishMatch, match: client.match,
      tick: packet.tick, hash: game.networkHash()))
  else:
    session.decide()

proc advance*(session: NetworkMatch): bool =
  var packet: RoomMessage
  if session.started and not session.finished and session.client.takeTick(packet):
    session.applyPacket(packet)
    result = true

proc resumeControllers*(session: NetworkMatch) =
  ## Resumes live decisions when catch-up completes without another tick.
  session.decide()

proc pump*(session: NetworkMatch, maxTicks = 8): int =
  while result < maxTicks and session.advance(): inc result
  session.resumeControllers()

proc abort*(session: NetworkMatch, detail: string) =
  session.client.error = detail
  session.client.snapshot.phase = Desynced
  session.client.send(RoomMessage(kind: AbortMatch, match: session.client.match,
    detail: detail))
