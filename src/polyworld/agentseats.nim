## The game owns visibility and legal moves. Only the match thread calls these hooks.
import std/[json, sysrand, strutils]
import rooms, roomclients, recordingevidence

type
  AgentSeat* = ref object
    game*, mode*: string
    actions*: JsonNode
    revision*: proc(): int
    maxAge*: int
    activity*: DirectActivity = DirectActivity()
    observe*: proc(): JsonNode
    act*: proc(order: JsonNode): bool
    available*: proc(): bool
    room: RoomClient
    slot: int
    roomRevision, matchId: uint32
    binding: string
    lastId: int
    lastOrder, lastReply: JsonNode
  AgentMatch* = ref object
    startGame*: proc(event: RoomMessage)
    step*: proc(packet: RoomMessage)
    resume*: proc()
    finished*: proc(): bool
    save*: proc(path: string)
    record*: proc(session: var Recording, completed: bool)
    seat*: AgentSeat

proc failure*(reason: string): JsonNode =
  %*{"error": reason}

proc number*(node: JsonNode, key: string, low = 0, high = int32.high.int): int32 =
  let value = node{key}
  if value == nil or value.kind != JInt or value.getBiggestInt notin low .. high:
    raise newException(ValueError, "Invalid " & key)
  value.getInt.int32

proc revoke*(seat: AgentSeat) =
  if seat != nil:
    seat.binding = ""
    seat.lastId = 0
    seat.lastOrder = nil
    seat.lastReply = nil

proc ownedBot(client: RoomClient, slot: int): bool =
  if not client.began or client.leavingRoom or not client.connected or
      not client.welcomed or client.catchingUp or client.participant == 0 or
      client.snapshot.phase != Playing or client.snapshot.flag or
      slot notin 0 ..< client.snapshot.seats.len or
      slot notin 0 ..< client.appliedSeats.len:
    return false
  let
    live = client.snapshot.seats[slot]
    applied = client.appliedSeats[slot]
  live.owner == client.participant and applied.owner == live.owner and
    live.kind == BotSeat and applied.kind == BotSeat

proc bindRoom*(seat: AgentSeat, client: RoomClient, slot: int): AgentMatch =
  seat.room = client
  seat.slot = slot
  seat.matchId = client.match
  AgentMatch(seat: seat)

proc start*(match: AgentMatch, event: RoomMessage) =
  ## A host prepares its game in the lobby, before the relay assigns the match ID.
  match.startGame(event)
  match.seat.matchId = event.match

proc active*(seat: AgentSeat): bool =
  if seat == nil: return false
  if seat.room != nil:
    let client = seat.room
    # The relay revises routing even if a slot changes hands twice between polls.
    if seat.roomRevision != client.snapshot.revision:
      seat.revoke()
      seat.roomRevision = client.snapshot.revision
    if seat.matchId != client.match or not client.ownedBot(seat.slot):
      seat.revoke()
      return false
  result = seat.available()
  if not result: seat.revoke()

proc newBinding(): string =
  for b in urandom(16): result.add toHex(b, 2)

proc request*(seat: AgentSeat, msg: JsonNode): JsonNode =
  if seat == nil: return failure("waiting")
  if msg == nil or msg.kind != JObject: return failure("invalid_request")
  if msg{"op"}.getStr == "describe":
    return %*{"protocol":"polyworld-player/1", "game":seat.game,
      "mode":seat.mode, "actions":seat.actions, "maxAge":seat.maxAge}
  if not seat.active(): return failure("unavailable")
  let revision = seat.revision()
  case msg{"op"}.getStr
  of "observe":
    inc seat.activity.observations
    if seat.binding.len == 0: seat.binding = newBinding()
    return %*{"binding":seat.binding, "at":revision, "nextId":seat.lastId + 1,
      "view":seat.observe()}
  of "act":
    inc seat.activity.orders
    if seat.binding.len == 0 or msg{"binding"}.getStr != seat.binding:
      return failure("stale_binding")
    let order = msg{"order"}
    if order == nil or order.kind != JObject: return failure("invalid_order")
    try:
      let id = msg.number("id", 1).int
      # A lost reply may be retried after the game advances. Never enqueue twice.
      if id == seat.lastId and msg == seat.lastOrder:
        inc seat.activity.retries
        return seat.lastReply
      if id != seat.lastId + 1: return failure("out_of_sequence")
      let at = msg.number("at").int
      if at > revision or revision - at > seat.maxAge:
        return failure("stale_observation")
      let accepted = seat.act(order)
      if accepted: inc seat.activity.queued
      result = %*{"id":id, "at":revision, "queued":accepted}
      seat.lastId = id
      seat.lastOrder = msg
      seat.lastReply = result
    except ValueError:
      return failure("invalid_order")
  else:
    return failure("unknown_operation")

proc packedPlayer*(client: RoomClient, slot: int): int =
  for index, seat in client.setupSnapshot().seats:
    if seat.owner != 0:
      if index == slot: return result
      inc result
  raise newException(ValueError, "The requested slot had no player at match start")
