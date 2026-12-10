## Real binary WebSocket regression. Run only against an isolated candidate.
## ROOM_CLEANUP_SERVER defaults to loopback port 19951; never use the live relay.
import std/[asyncdispatch, os]
import ws
import polyworld/rooms

type Client = ref object
  socket: WebSocket
  id: uint32
  token: string

proc send(c: Client, m: RoomMessage) {.async.} =
  await c.socket.send(m.encode(), Binary)

proc next(c: Client): Future[RoomMessage] {.async.} =
  let receive = c.socket.receivePacket()
  doAssert await withTimeout(receive, 3000), "Timed out waiting for relay"
  let (opcode, bytes) = receive.read()
  doAssert opcode == Binary
  result = decode(bytes)
  if result.delivery != 0:
    await c.send(RoomMessage(kind: Received, sequence: result.delivery))

proc until(c: Client, kind: MessageKind, emptyRoom = false): Future[RoomMessage] {.async.} =
  for i in 0 ..< 100:
    let m = await c.next()
    if m.kind == kind and (not emptyRoom or m.room == ""): return m
    doAssert m.kind != Failure, m.detail
  doAssert false, "Expected packet never arrived"

proc connect(url: string, token = ""): Future[Client] {.async.} =
  result = Client(socket: await newWebSocket(url))
  await result.send(RoomMessage(kind: Hello, name: "Cleanup socket QA", token: token,
    identity: GameIdentity(game: "cleanup-socket-test", gameplay: 1, protocol: 1)))
  let welcome = await result.until(Welcome)
  result.id = welcome.participant
  result.token = welcome.token

proc listings(c: Client): Future[seq[RoomListing]] {.async.} =
  await c.send(RoomMessage(kind: ListRooms))
  return (await c.until(RoomList)).rooms

proc create(c: Client): Future[string] {.async.} =
  await c.send(RoomMessage(kind: CreateRoom, name: "Room cleanup socket QA",
    number: 2, tickRate: 24, flag: true))
  return (await c.until(RoomState)).room

proc main() {.async.} =
  let url = getEnv("ROOM_CLEANUP_SERVER", "ws://127.0.0.1:19951/ws")
  doAssert url == "ws://127.0.0.1:19951/ws", "Use the isolated loopback candidate"
  let observer = await connect(url)
  var host = await connect(url)
  let token = host.token
  let invite = await host.create()
  doAssert (await observer.listings()).len == 1
  let watcher = await connect(url)
  await watcher.send(RoomMessage(kind: JoinRoom, room: invite))
  discard await watcher.until(RoomState)
  host.socket.hangup()
  await sleepAsync(100)
  doAssert (await observer.listings()).len == 1, "Seatless watcher must retain room"
  await watcher.send(RoomMessage(kind: LeaveRoom))
  discard await watcher.until(RoomState, emptyRoom = true)
  doAssert (await observer.listings()).len == 0, "Deleted room must vanish from listing"
  await observer.send(RoomMessage(kind: JoinRoom, room: invite))
  doAssert (await observer.until(Failure)).detail.len > 0
  host = await connect(url, token)
  doAssert host.token == token
  await host.send(RoomMessage(kind: ReturnLobby))
  doAssert (await host.until(Failure)).detail == "Join a room first"
  doAssert (await observer.listings()).len == 0, "Reconnect must not resurrect room"
  let secondInvite = await host.create()
  host.socket.hangup()
  await sleepAsync(100)
  doAssert (await observer.listings()).len == 0, "Last disconnect must delete room"
  await observer.send(RoomMessage(kind: JoinRoom, room: secondInvite))
  discard await observer.until(Failure)
  host = await connect(url, token)
  let timeoutInvite = await host.create()
  await host.send(RoomMessage(kind: ClaimSeat, seat: 0, name: "Human"))
  discard await host.until(RoomState)
  await host.send(RoomMessage(kind: ClaimSeat, seat: 1, name: "Private bot",
    seatKind: BotSeat))
  discard await host.until(RoomState)
  await watcher.send(RoomMessage(kind: JoinRoom, room: timeoutInvite))
  let setup = await watcher.until(RoomState)
  doAssert setup.seats[0].owner == host.id and setup.seats[1].owner == host.id
  # Leave the controller inactive while another person remains in the room.
  for second in 0 ..< 17:
    await sleepAsync(1000)
    await observer.send(RoomMessage(kind: Keepalive))
    discard await observer.until(Keepalive)
    await watcher.send(RoomMessage(kind: Keepalive))
    discard await watcher.until(Keepalive)
  let rooms = await observer.listings()
  doAssert rooms.len == 1 and rooms[0].occupied == 0,
    "A timed-out player's seats must be empty while the room remains open"
  await watcher.send(RoomMessage(kind: ClaimSeat, seat: 0, name: "Replacement"))
  let reclaimed = await watcher.until(RoomState)
  doAssert reclaimed.participant == watcher.id
  doAssert reclaimed.seats[0].owner == watcher.id
  doAssert reclaimed.seats[1] == Seat()
  await watcher.send(RoomMessage(kind: LeaveRoom))
  discard await watcher.until(RoomState, emptyRoom = true)
  doAssert (await observer.listings()).len == 0
  observer.socket.hangup()
  watcher.socket.hangup()
  host.socket.hangup()

  let solo = await connect(url)
  let liveInvite = await solo.create()
  await solo.send(RoomMessage(kind: ClaimSeat, seat: 0, name: "Survivor"))
  let liveSetup = await solo.until(RoomState)
  await solo.send(RoomMessage(kind: StartMatch, revision: liveSetup.revision,
    hash: liveSetup.setupHash()))
  let initial = await solo.until(BeginMatch)
  await solo.send(RoomMessage(kind: SubmitCommand, match: initial.match,
    seat: 0, sequence: 1, payload: "accepted before restart"))
  var admitted = await solo.until(TickPacket)
  while admitted.commands.len == 0:
    admitted = await solo.until(TickPacket)
  await solo.send(RoomMessage(kind: AppliedTick, match: initial.match,
    tick: admitted.tick))
  solo.socket.hangup()
  await sleepAsync(100)

  let restored = Client(socket: await newWebSocket(url))
  await restored.send(RoomMessage(kind: Hello, name: "Restarted client",
    token: solo.token, flag: true,
    identity: GameIdentity(game: "cleanup-socket-test", gameplay: 1, protocol: 1)))
  let welcome = await restored.until(Welcome)
  doAssert welcome.flag and welcome.match == initial.match
  doAssert welcome.participant == solo.id and welcome.sequence == 1
  let liveState = await restored.until(RoomState)
  doAssert liveState.room == liveInvite and liveState.seats[0].owner == solo.id
  doAssert (await restored.until(BeginMatch)).hash == initial.hash
  await restored.send(RoomMessage(kind: Catchup, match: initial.match))
  for i in 0 ..< 100:
    let packet = await restored.next()
    doAssert packet.kind != Failure, packet.detail
    if packet.kind == TickPacket and packet.tick == admitted.tick:
      doAssert packet.commands == admitted.commands
      break
    doAssert packet.kind != CaughtUp, "Catch-up omitted the original command"
  await restored.send(RoomMessage(kind: AppliedTick, match: initial.match,
    tick: admitted.tick))
  await restored.send(RoomMessage(kind: SubmitCommand, match: initial.match,
    seat: 0, sequence: 2, payload: "accepted after restart"))
  var newCommand = await restored.until(TickPacket)
  while newCommand.tick <= admitted.tick or newCommand.commands.len == 0:
    newCommand = await restored.until(TickPacket)
  doAssert newCommand.commands[0].sequence == 2
  await restored.send(RoomMessage(kind: LeaveRoom))
  discard await restored.until(RoomState, emptyRoom = true)
  restored.socket.hangup()
  echo "Socket cleanup, crash recovery, and command continuation passed"

waitFor main()
