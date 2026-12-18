## One opt-in, loopback-only player endpoint per native process.
import std/[json, os, monotimes]
import mummy, agentseats

type
  Input = object
    socket: WebSocket
    event: WebSocketEvent
    data: string
  Listener = tuple[server: Server, port: Port]
  PlayerServer* = ref object
    server: Server
    thread: Thread[Listener]
    peer: WebSocket
    attached: bool
    nextRead: int64

var
  inbox: Channel[Input]
  ready: Channel[string]

proc upgrade(request: Request) {.gcsafe.} =
  if request.path != "/player" or request.headers["Origin"].len != 0 or
      request.headers["Authorization"] != "Bearer " & getEnv("POLYWORLD_AGENT_TOKEN"):
    request.respond(403)
    return
  discard request.upgradeToWebSocket()

proc receive(socket: WebSocket, event: WebSocketEvent, message: Message) {.gcsafe.} =
  if event == MessageEvent:
    if message.kind in {Ping, Pong}: return
    if message.kind != TextMessage:
      socket.close()
      return
  if not inbox.trySend(Input(socket: socket, event: event, data: message.data)):
    socket.close()

proc listenForPlayers(config: Listener) {.thread.} =
  try:
    config.server.serve(config.port, "127.0.0.1", proc() {.gcsafe, raises: [].} =
      ready.send(""))
  except MummyError as error:
    ready.send(error.msg)

proc openPlayerServer*(port: int): PlayerServer =
  if getEnv("POLYWORLD_AGENT_TOKEN").len < 24 or port notin 1..65535:
    raise newException(ValueError, "Set a random POLYWORLD_AGENT_TOKEN (24+ characters) and a valid port")
  inbox.open(64)
  ready.open()
  result = PlayerServer(server: newServer(upgrade, receive, workerThreads = 1,
    maxBodyLen = 0, maxMessageLen = 8192))
  createThread(result.thread, listenForPlayers, (result.server, Port(port)))
  let error = ready.recv()
  if error.len > 0:
    joinThread(result.thread)
    inbox.close()
    ready.close()
    raise newException(IOError, error)
  stderr.writeLine "Player endpoint ws://127.0.0.1:" & $port & "/player"

proc close*(server: PlayerServer) =
  if server == nil or server.server == nil: return
  if server.attached: server.peer.close()
  server.server.close()
  joinThread(server.thread)
  inbox.close()
  ready.close()
  server.server = nil

proc pump*(server: PlayerServer, seat: AgentSeat) =
  if server == nil: return
  discard seat.active()
  # The latest authenticated socket owns delivery. The receipt survives a
  # transport reconnect, but not a change of game or seat ownership.
  for i in 0..<8:
    let input = inbox.tryRecv()
    if not input.dataAvailable: break
    let msg = input.msg
    case msg.event
    of OpenEvent:
      if server.attached: server.peer.close()
      server.peer = msg.socket
      server.attached = true
    of CloseEvent, ErrorEvent:
      if msg.socket == server.peer: server.attached = false
    of MessageEvent:
      if not server.attached or msg.socket != server.peer: continue
      var reply: JsonNode
      try:
        let request = parseJson(msg.data)
        if request{"op"}.getStr == "observe":
          let now = getMonoTime().ticks
          if now < server.nextRead:
            msg.socket.send($failure("rate_limited"))
            continue
          server.nextRead = now + 50_000_000
        reply = seat.request(request)
      except ValueError:
        reply = failure("invalid_json")
      msg.socket.send($reply)
