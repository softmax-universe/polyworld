import std/strutils
import jsony, polyworld/[rooms, relays]
import ../[presets, lobbies]

let frontend = readFile("games/light_vs_dark/frontend.nim")
doAssert "for policy in localPolicies.mitems:" notin frontend
doAssert "localPolicies[i] = base" notin frontend
doAssert "localPolicies.add base" notin frontend

block timeLimitLabels:
  doAssert timeLimitLabel(0) == "No limit"
  doAssert timeLimitLabel(DefaultDurationTicks) == "20 min"
  doAssert timeLimitLabel(SharedTickRate * 5) == "5 sec"
  doAssert timeLimitLabel(SharedTickRate * 65) == "1 min 5 sec"
  doAssert timeLimitLabel(1) == "1 sec"

when not defined(headless):
  import polyworld/menus

  let
    empty = LocalPolicy()
    bot = LocalPolicy(name: "Base bot", bytes: "END")
  doAssert [empty, empty].localHumanSeat(-1) == 0
  doAssert [bot, empty, empty].localHumanSeat(-1) == 1
  doAssert [empty, empty].localHumanSeat(1) == 1
  doAssert [empty, bot].localHumanSeat(2) == 0
  doAssert [bot, bot].localHumanSeat(-1) == -1

# The relay creates open slots for the game client to claim after joining.
let relay = Relay()
relay.receive(1, RoomMessage(kind: Hello, name: "空 白 :)",
  identity: GameIdentity(game: "lvd-defaults", gameplay: 1, protocol: 1)), 0)
relay.receive(1, RoomMessage(kind: CreateRoom, name: "空 白 :)'s game",
  number: 4, tickRate: 24, payload: defaultLobbyConfig(4).toJson()), 0)
doAssert parseConfig(relay.rooms[0].payload).maxTicks == 0
for seat in relay.rooms[0].seats:
  doAssert seat.owner == 0
echo "LvD lobby defaults passed"
