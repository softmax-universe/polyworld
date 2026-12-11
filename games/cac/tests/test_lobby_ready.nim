## Explicit decks and unanimous readiness, including the authoritative relay.
import polyworld/[rooms, relays, roomclients]
import ../core/[decks, sim]
import ../net/multiplayer

proc makeLobby(): Relay =
  result = Relay()
  for connection in 1 .. 3:
    result.receive(connection, RoomMessage(kind: Hello,
      identity: cacIdentity(), name: "Player " & $connection), 0)
  result.receive(1, RoomMessage(kind: CreateRoom, name: "Ready test", number: 2,
    tickRate: CacNetworkTickRate.uint32, payload: defaultBattleSetup().encodeBattleSetup), 0)
  let room = result.rooms[0]
  for connection in 2 .. 3:
    result.receive(connection, RoomMessage(kind: JoinRoom, room: room.id), 0)
  for connection in 1 .. 2:
    result.receive(connection, RoomMessage(kind: ClaimSeat, seat: (connection - 1).uint32,
      seatKind: HumanSeat, name: "Human"), 0)

proc selectDeck(relay: Relay, connection: int, hero: HeroClass) =
  relay.receive(connection, RoomMessage(kind: ClaimSeat, seat: (connection - 1).uint32,
    seatKind: HumanSeat, name: humanSeatName(DeckChoice(heroClass: hero))), 0)

proc ready(relay: Relay, connection: int, value = true) =
  relay.receive(connection, RoomMessage(kind: ReadyStatus, flag: value), 0)

proc start(relay: Relay) =
  let room = relay.rooms[0]
  relay.receive(1, RoomMessage(kind: StartMatch, revision: room.revision,
    hash: relay.state(room).setupHash), 0)

template rejected(body: untyped) =
  block:
    var failed = false
    try: body
    except RoomsError: failed = true
    doAssert failed

block:
  let relay = makeLobby()
  let room = relay.rooms[0]
  var snapshot = relay.state(room)
  doAssert not snapshot.canReady(1) and not snapshot.allPlayersReady
  rejected: relay.ready(1)
  rejected: relay.start()
  doAssert not relay.guest(1).ready and room.phase == Lobby
  let client = RoomClient(participant: 1, snapshot: snapshot)
  rejected: discard client.requestStart()
  doAssert client.outgoing.len == 0
  relay.selectDeck(1, Archer)
  relay.selectDeck(2, Warrior)
  snapshot = relay.state(room)
  doAssert snapshot.canReady(1) and snapshot.canReady(2)
  doAssert not snapshot.canReady(3), "Spectators cannot ready as players"
  relay.ready(1)
  rejected: relay.start()
  doAssert room.phase == Lobby
  relay.ready(2)
  doAssert relay.state(room).allPlayersReady, "The unready spectator does not block the players"
  relay.selectDeck(2, Mage)
  doAssert not relay.guest(2).ready
  doAssert not relay.state(room).allPlayersReady
  rejected: relay.start()
  relay.ready(2)
  relay.ready(1, false)
  rejected: relay.start()
  relay.ready(1)
  doAssert relay.state(room).allPlayersReady
  relay.start()
  doAssert room.phase == Playing
  room.phase = Ended
  relay.receive(1, RoomMessage(kind: ReturnLobby), 0)
  doAssert not relay.guest(1).ready and not relay.guest(2).ready
  doAssert not relay.state(room).allPlayersReady, "A rematch requires fresh readiness"

block:
  let relay = makeLobby()
  let room = relay.rooms[0]
  relay.selectDeck(1, Archer)
  relay.ready(1)
  relay.receive(1, RoomMessage(kind: ClaimSeat, seat: 1,
    seatKind: BotSeat, name: "Warrior bot"), 0)
  doAssert relay.state(room).allPlayersReady, "Bots are automatically ready"
  relay.start()
  doAssert room.phase == Playing

block:
  let relay = makeLobby()
  let room = relay.rooms[0]
  relay.selectDeck(1, Archer)
  relay.selectDeck(2, Warrior)
  relay.ready(1)
  relay.ready(2)
  relay.receive(1, RoomMessage(kind: ConfigureRoom, name: "Renamed room", number: 2,
    tickRate: CacNetworkTickRate.uint32, payload: room.payload), 0)
  doAssert not relay.guest(1).ready and not relay.guest(2).ready
  rejected: relay.start()
  relay.ready(1)
  relay.ready(2)
  relay.disconnect(2)
  doAssert not relay.state(room).allPlayersReady
  rejected: relay.start()

block:
  let relay = makeLobby()
  let room = relay.rooms[0]
  relay.selectDeck(1, Archer)
  relay.selectDeck(2, Warrior)
  relay.ready(1)
  relay.ready(2)
  let client = RoomClient(participant: 2, snapshot: relay.state(room))
  rejected: discard client.requestStart()
  doAssert client.outgoing.len == 0, "Guests cannot issue a host start"
  client.participant = 1
  discard client.requestStart()
  doAssert client.outgoing.len == 1 and decode(client.outgoing[0]).kind == StartMatch

echo "Lobby deck selection, ready gates, bot readiness, spectators and relay start checks passed"
