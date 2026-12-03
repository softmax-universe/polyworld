## Players who create or join a room take a free seat, and with it the
## class or deck selector, even when another player claims the same seat.
import
  std/unittest,
  polyworld/[rooms, relays, roomclients],
  ../core/[battlesetup, core, decks],
  ../net/multiplayer

type Room = object
  relay: Relay
  clients: seq[RoomClient]
  claims: seq[SeatClaim]

proc exchange(room: var Room) =
  ## Passes messages between the clients and a real relay until it settles.
  ## A refused claim is a Failure the client keeps, not an assertion.
  for iteration in 0 ..< 30:
    var sent = false
    for index, client in room.clients:
      let outgoing = client.outgoing
      client.outgoing = @[]
      for bytes in outgoing:
        room.relay.process(index + 1, bytes, 0)
        sent = true
    let outgoing = room.relay.outgoing
    room.relay.outgoing = @[]
    for message in outgoing:
      if message.bytes.len > 0:
        room.clients[message.connection - 1].accept(message.bytes)
        sent = true
    if not sent:
      return
  doAssert false, "The synthetic network did not settle."

proc player(room: var Room, name: string): int =
  ## Connects a player who wants a seat in the room they enter.
  if room.relay == nil:
    room.relay = Relay()
  let client = RoomClient(identity: cacIdentity(), name: name)
  room.clients.add client
  room.claims.add SeatClaim(wanted: true)
  client.opened()
  room.exchange()
  room.clients.high

proc seatName(seat: int): string =
  humanSeatName(DeckChoice(heroClass: Warrior))

proc claimSeats(room: var Room, players: openArray[int]): seq[bool] =
  ## Lets each player's claim act on the room as they see it now, all before
  ## any of them hears back, as when they join at once.
  for index in players:
    result.add room.claims[index].claimFreeSeat(room.clients[index], seatName)

proc createRoom(room: var Room, seats: int) =
  ## The host creates a room and takes a seat in it.
  room.clients[0].send(RoomMessage(kind: CreateRoom, name: "Seat claims",
    number: seats.uint32, tickRate: CacNetworkTickRate.uint32,
    payload: defaultBattleSetup(seats).encodeBattleSetup))
  room.exchange()
  discard room.claimSeats([0])
  room.exchange()

proc join(room: var Room, players: openArray[int]) =
  for index in players:
    room.clients[index].send(RoomMessage(kind: JoinRoom,
      room: room.clients[0].snapshot.room))
  room.exchange()

proc seatOf(room: Room, index: int): int =
  room.clients[index].snapshot.humanSeatFor(room.clients[index].participant)

suite "Seat claims in rooms":
  test "two players who join at once both get a seat":
    var room: Room
    let host = room.player("Host")
    let first = room.player("First guest")
    let second = room.player("Second guest")
    room.createRoom(3)
    check room.seatOf(host) == 0
    room.join([first, second])
    # Both see seat 1 free and claim it; the relay gives it to the first.
    check room.claimSeats([first, second]) == @[false, false]
    room.exchange()
    check room.seatOf(first) == 1
    check room.seatOf(second) < 0
    check room.clients[second].error.len > 0
    check room.claims[second].wanted
    # The second claims the seat still free, and the failure is cleared.
    check room.claimSeats([first, second]) == @[false, false]
    room.exchange()
    check room.claimSeats([first, second]) == @[false, true]
    check room.seatOf(second) == 2
    check room.clients[second].error.len == 0
    check room.clients[second].snapshot.seats[2].name == seatName(2)
    check not room.claims[first].wanted and not room.claims[second].wanted

  test "a claim waits for the room to answer before claiming again":
    var room: Room
    discard room.player("Host")
    let guest = room.player("Guest")
    room.createRoom(3)
    room.join([guest])
    discard room.claimSeats([guest])
    discard room.claimSeats([guest])
    check room.clients[guest].outgoing.len == 1
    room.exchange()
    check room.seatOf(guest) == 1
    check room.clients[guest].snapshot.seats[2].owner == 0

  test "a full room leaves a joining player watching":
    var room: Room
    let host = room.player("Host")
    let guest = room.player("Guest")
    room.createRoom(2)
    room.clients[host].send(RoomMessage(kind: ClaimSeat, seat: 1,
      seatKind: BotSeat, name: "Warrior bot"))
    room.exchange()
    room.join([guest])
    discard room.claimSeats([guest])
    check room.clients[guest].outgoing.len == 0
    check not room.claims[guest].wanted
    check room.seatOf(guest) < 0

  test "watching a room claims no seat":
    var room: Room
    discard room.player("Host")
    let guest = room.player("Guest")
    room.createRoom(2)
    room.claims[guest] = SeatClaim(wanted: false)
    room.join([guest])
    discard room.claimSeats([guest])
    check room.clients[guest].outgoing.len == 0
    check room.seatOf(guest) < 0
