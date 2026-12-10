## Room lifetime follows connected people with bounded live recovery.
import std/unittest
import polyworld/[rooms, relays]

proc send(r: Relay, c: int, m: RoomMessage, now = 0.0) =
  r.receive(c, decode(m.encode()), now)

proc connect(r: Relay, c: int, token = ""): Guest =
  r.send(c, RoomMessage(kind: Hello, name: "Person " & $c, token: token,
    identity: GameIdentity(game: "cleanup-test", gameplay: 1, protocol: 1)))
  for g in r.guests:
    if g.connection == c: return g

proc create(r: Relay): RelayRoom =
  r.send(1, RoomMessage(kind: CreateRoom, name: "Cleanup", number: 2,
    tickRate: 24, flag: true, payload: "setup"))
  r.rooms[0]

suite "Room recovery and cleanup":
  test "last lobby disconnect immediately deletes room and clears membership":
    let r = Relay()
    let host = r.connect(1)
    let room = r.create()
    let invite = room.id
    check r.room(invite) == room # Seatless creator is already a watcher.
    r.disconnect(1)
    check r.room(invite) == nil
    check r.rooms.len == 0
    check host.room == ""
    discard r.connect(2, host.token)
    check host.room == ""
    expect RoomsError: r.send(2, RoomMessage(kind: JoinRoom, room: invite))
    r.send(2, RoomMessage(kind: ListRooms))
    check decode(r.outgoing[^1].bytes).rooms.len == 0
    r.send(2, RoomMessage(kind: CreateRoom, name: "New room", number: 1,
      tickRate: 24))
    check r.rooms.len == 1

  test "last seatless watcher leaving deletes disconnected bot owner's room":
    let r = Relay()
    let host = r.connect(1)
    let room = r.create()
    let invite = room.id
    r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Private bot",
      seatKind: BotSeat))
    let watcher = r.connect(2)
    r.send(2, RoomMessage(kind: JoinRoom, room: invite))
    r.disconnect(1)
    check r.room(invite) == room
    check watcher.room == invite
    r.send(2, RoomMessage(kind: LeaveRoom))
    check r.room(invite) == nil
    check host.room == ""
    check watcher.room == ""
    check decode(r.outgoing[^1].bytes).kind == RoomState
    check decode(r.outgoing[^1].bytes).room == ""

  test "all phases eventually retire after the last person disconnects":
    for phase in RoomPhase:
      for timeout in [false, true]:
        let r = Relay()
        let host = r.connect(1)
        let room = r.create()
        let invite = room.id
        r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Private bot",
          seatKind: BotSeat))
        room.phase = phase
        room.paused = phase == Waiting
        room.pending = @[Command(participant: host.id, payload: "queued")]
        room.history = @["retained"]
        room.deadline = 100
        host.ready = true
        host.recovering = true
        if timeout: r.advance(16)
        else: r.disconnect(1)
        let expiry = (if timeout: 16.0 else: 0.0) + RoomReconnectSeconds
        if phase in {Playing, Waiting}:
          r.advance(expiry - 0.1)
          check r.room(invite) == room
          check room.tick == 0
          check host.room == invite
          check room.history == @["retained"]
          r.advance(expiry)
        check r.room(invite) == nil
        check host.room == ""
        check not host.ready and not host.recovering
        check room.participants.len == 0
        check room.seats.len == 0
        check room.pending.len == 0
        check room.history.len == 0
        check room.deadline == 0
        check not room.paused
        r.advance(expiry + 1)
        check r.rooms.len == 0

  test "seatless spectator preserves every phase and then live recovery applies":
    for phase in RoomPhase:
      let r = Relay()
      let host = r.connect(1)
      let room = r.create()
      let invite = room.id
      r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Private bot",
        seatKind: BotSeat))
      let watcher = r.connect(2)
      r.send(2, RoomMessage(kind: JoinRoom, room: invite))
      room.phase = phase
      room.paused = phase == Waiting
      r.disconnect(1)
      check r.room(invite) == room
      check watcher.room == invite and host.room == invite
      r.send(2, RoomMessage(kind: LeaveRoom))
      check watcher.room == ""
      if phase in {Playing, Waiting}:
        check r.room(invite) == room
        check host.room == invite
        r.advance(RoomReconnectSeconds)
      check r.room(invite) == nil
      check host.room == "" and watcher.room == ""

  test "explicit final Leave immediately retires an active room":
    let r = Relay()
    let host = r.connect(1)
    let room = r.create()
    r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Human"))
    let setup = r.state(room)
    r.send(1, RoomMessage(kind: StartMatch, revision: setup.revision,
      hash: setup.setupHash()))
    r.send(1, RoomMessage(kind: ReadyStatus, flag: true))
    check host.ready
    r.send(1, RoomMessage(kind: LeaveRoom))
    check not host.ready
    check host.room == ""
    check r.rooms.len == 0

  test "restart restores the final controller before the room expires":
    let r = Relay()
    let host = r.connect(1)
    let room = r.create()
    r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Human"))
    let setup = r.state(room)
    r.send(1, RoomMessage(kind: StartMatch, revision: setup.revision,
      hash: setup.setupHash()))
    r.advance(1)
    r.send(1, RoomMessage(kind: AppliedTick, match: room.match, tick: 1), 1)
    let handshake = RoomMessage(kind: Hello, name: host.name,
      identity: host.identity, token: host.token, flag: true)
    expect RoomsError:
      r.send(2, handshake, 1)
    check host.connection == 1 and host.applied == 1
    r.disconnect(1)
    r.advance(60)
    check room.tick == 1
    r.send(2, handshake, 60.1)
    check host.connection == 2 and host.applied == 0
    check room.seats[0].owner == host.id
    r.advance(60.2)
    check room.tick == 2
    r.disconnect(2)
    expect RoomsError:
      r.send(3, handshake, 61.2 + RoomReconnectSeconds)
    check r.room(room.id) == nil
    check host.room == ""

  test "a returning controller takes ownership when the host left deliberately":
    let r = Relay()
    discard r.connect(1)
    let room = r.create()
    let guest = r.connect(2)
    r.send(2, RoomMessage(kind: JoinRoom, room: room.id))
    r.send(2, RoomMessage(kind: ClaimSeat, seat: 1, name: "Survivor"))
    let setup = r.state(room)
    r.send(1, RoomMessage(kind: StartMatch, revision: setup.revision,
      hash: setup.setupHash()))
    r.disconnect(2)
    r.send(1, RoomMessage(kind: LeaveRoom))
    check room.owner == 0 and r.rooms == @[room]
    r.send(3, RoomMessage(kind: Hello, name: guest.name,
      identity: guest.identity, token: guest.token, flag: true), 2)
    check room.owner == guest.id and room.seats[1].owner == guest.id

  test "leaving a running room frees every owned seat for the remaining player":
    let r = Relay()
    let host = r.connect(1)
    let room = r.create()
    let watcher = r.connect(2)
    r.send(2, RoomMessage(kind: JoinRoom, room: room.id))
    r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Human"))
    r.send(1, RoomMessage(kind: ClaimSeat, seat: 1, name: "Private bot",
      seatKind: BotSeat))
    let setup = r.state(room)
    r.send(1, RoomMessage(kind: StartMatch, revision: setup.revision,
      hash: setup.setupHash()))
    r.send(1, RoomMessage(kind: LeaveRoom))
    check host.room == ""
    check room.owner == watcher.id
    check room.participants == @[watcher.id]
    check room.seats == @[Seat(), Seat()]
    r.send(2, RoomMessage(kind: ClaimSeat, seat: 1, name: "Replacement"))
    r.advance(0.05)
    check room.seats[1].owner == watcher.id
    check room.phase == Playing and room.tick == 1

  test "expired lobby connections free both seats and transfer to a connected host":
    for closedSocket in [false, true]:
      let r = Relay()
      let host = r.connect(1)
      let room = r.create()
      let offline = r.connect(2)
      let watcher = r.connect(3)
      r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Human"), 2)
      r.send(1, RoomMessage(kind: ClaimSeat, seat: 1, name: "Private bot",
        seatKind: BotSeat), 2)
      r.send(2, RoomMessage(kind: JoinRoom, room: room.id), 4)
      r.send(3, RoomMessage(kind: JoinRoom, room: room.id), 4)
      r.disconnect(2)
      if closedSocket:
        r.disconnect(1)

      let revision = room.revision
      r.advance(16)
      check room.owner == host.id and host.room == room.id
      check room.seats[0].owner == host.id and room.seats[1].owner == host.id
      check room.revision == revision

      r.advance(17.1)
      check r.rooms == @[room]
      check host.room == "" and host.connection == 0
      check room.owner == watcher.id
      check room.participants == @[offline.id, watcher.id]
      check room.seats == @[Seat(), Seat()]
      check room.revision == revision + 1
      let update = decode(r.outgoing[^1].bytes)
      check r.outgoing[^1].connection == 3
      check update.kind == RoomState and update.participant == watcher.id
      check update.seats == @[Seat(), Seat()]
      r.send(3, RoomMessage(kind: ClaimSeat, seat: 0, name: "Replacement"), 17.2)
      check room.seats[0].owner == watcher.id

  test "a disconnected controller keeps its running seat until setup reopens":
    let r = Relay()
    let host = r.connect(1)
    let room = r.create()
    let guest = r.connect(2)
    r.send(2, RoomMessage(kind: JoinRoom, room: room.id))
    r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Host"))
    r.send(2, RoomMessage(kind: ClaimSeat, seat: 1, name: "Guest"))
    let setup = r.state(room)
    r.send(1, RoomMessage(kind: StartMatch, revision: setup.revision,
      hash: setup.setupHash()))
    r.disconnect(2)
    r.send(1, RoomMessage(kind: Keepalive), 16)
    r.advance(16.1)
    check room.phase == Playing
    check room.seats[1].owner == guest.id and guest.room == room.id

    r.send(1, RoomMessage(kind: AbortMatch, match: room.match,
      detail: "Return to setup"), 16.2)
    r.send(1, RoomMessage(kind: ReturnLobby), 16.3)
    check room.phase == Lobby
    check room.participants == @[host.id]
    check room.seats[0].owner == host.id and room.seats[1] == Seat()
    check guest.room == ""

  test "an expired host in a completed room yields the lobby to a connected player":
    let r = Relay()
    let host = r.connect(1)
    let room = r.create()
    let guest = r.connect(2)
    r.send(2, RoomMessage(kind: JoinRoom, room: room.id))
    r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Host"))
    r.send(2, RoomMessage(kind: ClaimSeat, seat: 1, name: "Guest"))
    let setup = r.state(room)
    r.send(1, RoomMessage(kind: StartMatch, revision: setup.revision,
      hash: setup.setupHash()))
    r.advance(0.05)
    r.send(2, RoomMessage(kind: FinishMatch, match: room.match, tick: 1,
      hash: 5), 0.06)
    r.advance(0.07)
    check room.phase == Ended
    r.disconnect(1)
    r.send(2, RoomMessage(kind: Keepalive), 16)
    r.advance(16.1)
    check host.room == "" and room.owner == guest.id
    r.send(2, RoomMessage(kind: ReturnLobby), 16.2)
    check room.phase == Lobby
    check room.seats[0] == Seat() and room.seats[1].owner == guest.id

  test "connected bot-only owner remains a person without a human seat":
    let r = Relay()
    discard r.connect(1)
    let room = r.create()
    r.send(1, RoomMessage(kind: ClaimSeat, seat: 0, name: "Private bot",
      seatKind: BotSeat))
    r.advance(1)
    check r.room(room.id) == room
    r.send(1, RoomMessage(kind: ReleaseSeat, seat: 0))
    r.advance(2)
    check r.room(room.id) == room

  test "authenticated socket replacement never transiently empties a room":
    let r = Relay()
    let host = r.connect(1)
    let room = r.create()
    let invite = room.id
    discard r.connect(2, host.token)
    check r.room(invite) == room
    check host.connection == 2 and host.room == invite
    r.disconnect(1) # Delayed close from replaced socket.
    check r.room(invite) == room

  test "transport backpressure cannot leave an unwatched ghost room":
    let r = Relay()
    let host = r.connect(1)
    let room = r.create()
    let invite = room.id
    for i in 0 .. 10000:
      if host.connection == 0: break
      r.send(1, RoomMessage(kind: Keepalive), float64(i))
    check host.connection == 0
    r.advance(10001)
    check r.room(invite) == nil
    check host.room == ""
