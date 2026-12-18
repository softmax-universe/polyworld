## Optional AIDE 2 tools for one explicitly assigned player.
import std/json
import softmax_aide, agentseats

const DirectGuide* = """You control one player in a live game. Pull player_view to get
game, view, binding, at and nextId. Send player_order with binding and at unchanged,
id set to nextId and an order from game.actions. Wait for a fresh view on any error.
Orders are queued, so check the next view for outcomes. In Light vs Dark, send a
worker to a visible mine with {"kind":"harvest","actor":workerId,"target":mineId}.
In Gods of the Arena when pick equals hero, send {"kind":"draft","class":classId}.
In Cards and Casters, only act while canAct. Play a hand index with kind play or
pass with {"kind":"endTurn"}. Never guess another player's orders."""

type DirectTools* = object
  observation: AideSensor
  action: AideActuator
  seat: AgentSeat

proc remove*(tools: var DirectTools) =
  if tools.seat != nil:
    tools.seat.revoke()
    tools.observation.remove()
    tools.action.remove()
    tools = DirectTools()

proc registerPlayer*(link: AideLink, seat: AgentSeat): DirectTools =
  result.seat = seat
  proc observe(args: JsonNode): JsonNode =
    result = seat.request(%*{"op":"observe"})
    result["game"] = seat.request(%*{"op":"describe"})
  proc act(args: JsonNode): JsonNode =
    if args == nil or args.kind != JObject:
      raise newAideError("invalid", "Expected an order")
    let msg = args.copy()
    msg["op"] = %"act"
    seat.request(msg)
  result.observation = link.sensor("player_view",
    "Pull your assigned player's current view and command list. Use nextId, binding and at for player_order.",
    pull = aidePull(observe))
  result.action = link.actuator("player_order",
    "Queue one game order for your assigned player. Use the latest player_view. A receipt confirms queueing only.",
    act, args = %*{"type":"object", "properties":{
      "id":{"type":"integer"}, "binding":{"type":"string"}, "at":{"type":"integer"},
      "order":{"type":"object", "properties":{"kind":{"type":"string"}}, "required":["kind"]}},
      "required":["binding","id","at","order"]})
