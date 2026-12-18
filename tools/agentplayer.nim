## Windowless native player for a private simulation or an existing room.
import std/[os, strutils, parseopt]
from windy import pollHttp
import polyworld/[recordingsessions, agentseats, agentserver, rooms, roomclients, relays, connections]
when defined(cogent):
  import polyworld/[agentai, cogents]
import ../games/light_vs_dark/agentplay as lvd
import ../games/light_vs_dark/multiplayer as lvdNet
import ../games/gods_of_the_arena/agentplay as gota
import ../games/gods_of_the_arena/multiplayer as gotaNet
import ../games/cac/net/agentplay as cac
import ../games/cac/net/multiplayer as cacNet

type
  Game = object
    identity: GameIdentity
    setup: proc(count, limit, seed: int): RoomMessage
    attach: proc(client: RoomClient, slot: int, sources: seq[string]): AgentMatch
  Options = object
    game: Game
    port, slot, seed, limit, count: int
    host, aide: bool
    address, join, name, replay: string
    bots: seq[tuple[slot: int, path: string]]

proc gameNamed(value: string): Game =
  case value
  of "lvd": Game(identity: lvdNet.lvdIdentity(), setup: lvd.roomSetup, attach: lvd.attach)
  of "gota": Game(identity: gotaNet.gotaIdentity(), setup: gota.roomSetup, attach: gota.attach)
  of "cac": Game(identity: cacNet.cacIdentity(), setup: cac.roomSetup, attach: cac.attach)
  else: raise newException(ValueError, "Use --game:lvd, --game:gota or --game:cac")

proc options(): Options =
  result = Options(game: gameNamed("lvd"), name: "Agent", port: 9811,
    count: 2, seed: 2026, address: DefaultMultiplayerServer)
  for kind, key, val in getopt():
    case key
    of "game": result.game = gameNamed(val)
    of "port": result.port = parseInt(val)
    of "seat": result.slot = parseInt(val) - 1
    of "seed": result.seed = parseInt(val)
    of "limit": result.limit = parseInt(val)
    of "players": result.count = parseInt(val)
    of "name": result.name = val
    of "server": result.address = val
    of "join": result.join = val
    of "host": result.host = true
    of "aide":
      when defined(cogent): result.aide = true
      else: reject("Build agentplayer with -d:cogent for --aide")
    of "replay": result.replay = val
    of "bot":
      let pair = val.split('=', 1)
      if pair.len != 2: raise newException(ValueError, "Use --bot:2=path.bas")
      result.bots.add (parseInt(pair[0]) - 1, pair[1])
    of "help", "h":
      quit("""agentplayer --game:lvd|gota|cac --seat:1 --port:9811 --name:Agent
  [--host | --join:ROOM] [--server:ws://localhost:9911/ws]
  [--seed:2026] [--players:2] [--bot:2=path.bas] [--limit:N] [--replay:path]
Set POLYWORLD_AGENT_TOKEN to a random secret, or use --aide with -d:cogent.
Default mode uses an in-process room.""", 0)
    else: raise newException(ValueError, "Unknown option " & key)
  if result.slot notin 0..<MaxSeats or result.count notin 2..MaxSeats or
      result.seed notin 0..int32.high.int or result.limit notin 0..int32.high.int:
    raise newException(ValueError, "Invalid seat, player count, seed or limit")
  if result.join != "" and (result.host or result.bots.len > 0):
    raise newException(ValueError, "A joining player claims only its own slot")

proc readyToStart(client: RoomClient): bool =
  client.identity != cacNet.cacIdentity() or cacNet.allPlayersReady(client.snapshot)

proc startOutdated(client: RoomClient, request: RoomMessage): bool =
  let lobby = client.snapshot
  client.welcomed and lobby.phase == Lobby and lobby.participant == client.participant and
    (request.revision != lobby.revision or request.hash != lobby.setupHash() or
      not client.readyToStart())

proc run(opt: Options) =
  let
    remote = opt.host or opt.join != ""
    owner = opt.join == ""
    link = if opt.aide: nil else: openPlayerServer(opt.port)
  when defined(cogent):
    var
      aide: Cogent
      direct: DirectTools
    defer:
      direct.remove()
      aide.close()
  defer: link.close()
  var
    setup: RoomMessage
    sources: seq[string]
  if owner:
    setup = opt.game.setup(opt.count, opt.limit, opt.seed)
    setup.name = opt.name & " match"
    sources.setLen(setup.number.int)
    if opt.slot >= sources.len: reject("The agent seat is outside this setup")
    for bot in opt.bots:
      if bot.slot notin 0..<sources.len or bot.slot == opt.slot or sources[bot.slot].len > 0:
        reject("Invalid or duplicate bot slot")
      sources[bot.slot] = readFile(bot.path)
      if sources[bot.slot].len == 0: reject("Empty program")
    if not remote and opt.bots.len + 1 != opt.count:
      reject("Local games require one --bot:SEAT=FILE for each other player")
  var
    relay: Relay
    connection: Connection
    client: RoomClient
  if remote:
    connection = connect(opt.address, opt.name, opt.game.identity)
    client = connection.client
  else:
    relay = Relay()
    client = RoomClient(identity: opt.game.identity, name: opt.name)
    client.opened()
  defer: connection.close()

  startRecordings()
  var
    session: Recording
    prepared, match: AgentMatch
    startRequest: RoomMessage
    sentRoom, sentClaim, wasConnected: bool
    announced = false
    endTime = 0.0
  defer:
    if match != nil: match.record(session, false)
    finishRecordings()
  while true:
    let now = networkTime()
    if remote or opt.aide: pollHttp()
    if remote:
      connection.pump()
    else:
      for bytes in client.outgoing: relay.process(1, bytes, now)
      client.outgoing.setLen(0)
      relay.advance(now)
      for output in relay.outgoing:
        if output.bytes.len > 0: client.accept(output.bytes)
        if output.close: reject("Local relay closed")
      relay.outgoing.setLen(0)
    if client.error.len > 0:
      # Another player can change the lobby between preparation and the
      # relay accepting the start. Only retry against a changed setup.
      if prepared == nil or not client.startOutdated(startRequest):
        reject(client.error)
      client.error = ""
      prepared = nil
    if client.snapshot.phase == Desynced: reject(client.status)
    if not client.welcomed:
      if wasConnected:
        stderr.writeLine "Room connection interrupted. Resuming."
        if match != nil: match.seat.revoke()
        sentRoom = false
        sentClaim = false
        prepared = nil
      wasConnected = false
    else:
      wasConnected = true
      if client.snapshot.room == "":
        if announced: reject("Room membership ended")
        if not sentRoom:
          if owner: client.send(setup)
          else: client.send(RoomMessage(kind: JoinRoom, room: opt.join))
          sentRoom = true
      elif client.snapshot.phase == Lobby:
        if match != nil: break
        let lobby = client.snapshot
        if not announced:
          stderr.writeLine "Room " & lobby.room
          announced = true
        if opt.slot >= lobby.seats.len: reject("No such seat in this room")
        if not sentClaim:
          for i, seat in lobby.seats:
            if i != opt.slot and (i >= sources.len or sources[i].len == 0): continue
            if seat.owner != 0:
              if seat.owner != client.participant or seat.kind != BotSeat: reject("Seat occupied")
              continue
            client.send(RoomMessage(kind: ClaimSeat, seat: i.uint32, seatKind: BotSeat,
              name: if i == opt.slot: opt.name else: "BASIC " & $(i + 1)))
          sentClaim = true
        elif owner and prepared == nil:
          var occupied = 0
          var assigned = true
          for index, seat in lobby.seats:
            if seat.owner != 0: inc occupied
            if index == opt.slot or (index < sources.len and sources[index].len > 0):
              if seat.owner != client.participant or seat.kind != BotSeat: assigned = false
          if occupied >= opt.count and assigned and client.readyToStart():
            # Compile owned policies before committing everyone to the match.
            prepared = opt.game.attach(client, opt.slot, sources)
            startRequest = RoomMessage(kind: StartMatch, revision: lobby.revision, hash: lobby.setupHash())
            client.send(startRequest)
      for event in client.events:
        if event.kind == BeginMatch and match == nil:
          let initial = client.setupSnapshot()
          if opt.slot >= initial.seats.len or initial.seats[opt.slot].owner != client.participant or
              initial.seats[opt.slot].kind != BotSeat:
            reject("No assigned bot seat at match start. Join the lobby before play.")
          match = if prepared != nil: move prepared else: opt.game.attach(client, opt.slot, sources)
          match.start(event)
          session = beginRecording(client = client, local = not remote, runtime = "agent")
          session.markDirect(client.packedPlayer(opt.slot), opt.aide, match.seat.activity)
          when defined(cogent):
            if opt.aide:
              aide = connectCogent(AideApp(id: "polyworld-player-" & client.identity.game,
                name: opt.name, kind: "game"), DirectGuide)
              direct = aide.link.registerPlayer(match.seat)
      client.events.setLen(0)
      if match != nil:
        var packet: RoomMessage
        for i in 0..<16:
          if match.finished() or not client.takeTick(packet): break
          match.step(packet)
          discard match.seat.active()
        if not match.finished(): match.resume()
        elif endTime == 0:
          match.record(session, true)
          if opt.replay.len > 0: match.save(opt.replay)
          stderr.writeLine "Finished at tick " & $client.applied
          endTime = now + 1
        elif now >= endTime: break
    when defined(cogent):
      if aide != nil:
        aide.pump()
        for line in aide.takeLines(): stderr.writeLine line.text
    link.pump(if match == nil: nil else: match.seat)
    sleep(2)

initHeadlessRecordings()
try:
  run(options())
except CatchableError as error:
  quit(error.msg)
