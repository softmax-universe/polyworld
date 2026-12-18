## Retrying a player command is safe only within the same live control period.
import std/json
import polyworld/[agentseats, roomclients, rooms]

let
  client = RoomClient(participant: 3, match: 2, connected: true,
    welcomed: true, began: true)
  player = AgentSeat(mode: "turn")
var
  revision = 1
  queued = 0
client.snapshot = RoomMessage(phase: Playing, revision: 4, seats: @[
  Seat(owner: 3, kind: BotSeat)])
client.appliedSeats = client.snapshot.seats
player.available = proc(): bool = true
player.observe = proc(): JsonNode = %*{}
player.revision = proc(): int = revision
player.act = proc(order: JsonNode): bool =
  inc queued
  true
discard player.bindRoom(client, 0)

proc order(): JsonNode =
  let view = player.request(%*{"op":"observe"})
  %*{"op":"act", "binding":view["binding"], "at":view["at"],
    "id":view["nextId"], "order":{"kind":"endTurn"}}

let
  first = order()
  receipt = player.request(first)
inc revision
doAssert receipt["queued"].getBool
doAssert player.request(first) == receipt
doAssert player.activity.queued == 1 and player.activity.retries == 1
let replacement = first.copy()
replacement["order"]["kind"] = %"play"
doAssert player.request(replacement) == failure("out_of_sequence")
let second = order()
inc revision
doAssert player.request(second) == failure("stale_observation")
doAssert queued == 1

let before = order()
client.lost()
doAssert player.request(before) == failure("unavailable")
client.connected = true
client.welcomed = true
doAssert player.request(before) == failure("unavailable") # history still outstanding
client.accept(RoomMessage(kind: CaughtUp, match: 2, tick: 0).encode())
doAssert player.request(before) == failure("stale_binding")
let resumed = order()
inc client.snapshot.revision, 2 # released and reclaimed between two polls
doAssert player.request(resumed) == failure("stale_binding")
let current = order()
client.appliedSeats[0].kind = HumanSeat
doAssert player.request(current) == failure("unavailable")
client.appliedSeats = client.snapshot.seats
doAssert player.request(order())["queued"].getBool
doAssert queued == 2
