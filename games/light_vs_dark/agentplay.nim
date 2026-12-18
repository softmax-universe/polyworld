import std/[json, unicode]
import jsony, polyworld/[recordingsessions, agentseats, rooms, roomclients, mailboxes]
import bots, content, controls, mappings, multiplayer, presets, replays, sim

proc roomSetup*(count, limit, seed: int): RoomMessage =
  var config = defaultConfig(count)
  config.seed = seed.int32
  if limit > 0: config.maxTicks = limit.int32
  config.validate()
  RoomMessage(kind: CreateRoom, number: count.uint32, tickRate: TickRate.uint32,
    payload: config.toJson())

proc view(game: Game, p: int32): JsonNode =
  let w = game.world
  let player = w.players[p]
  var entities = newJArray()
  for obj in w.playerSnapshot(p):
    let kind = case obj.kind
      of ObservedBuilding: $BuildingKind(obj.sub)
      of ObservedUnit: $UnitKind(obj.sub)
      of ObservedMine: "mine"
      of ObservedTree: "tree"
      else: "corpse"
    entities.add %*{"id":obj.id, "kind":kind, "owner":obj.owner, "x":obj.x,
      "y":obj.y, "hp":obj.hp, "maxHp":obj.maxHp, "resource":obj.resource,
      "idle":(obj.flags and FlagIdle) != 0, "underConstruction":(obj.flags and FlagUnderConstruction) != 0,
      "failed":(obj.flags and FlagOrderFailed) != 0, "carrying":(obj.flags and FlagCarrying) != 0}
  var chat = newJArray()
  template tape: untyped = game.recorder.data.actions
  for i in countdown(tape.high, max(0, tape.len - 512)):
    let action = tape[i]
    if action.kind == ActionChat and (action.target in [-2'i32, p] or action.playerId == p) and
        validateUtf8(action.text) == -1:
      chat.add %*{"from":action.playerId, "to":action.target,
        "tick":action.tick, "text":action.text}
      if chat.len == 16: break
  %*{"player":p, "team":w.diplomacy.teamFor(p), "tick":w.tick,
    "gold":player.gold, "wood":player.wood, "foodUsed":player.foodUsed,
    "foodCap":player.foodCap, "mapSize":w.map.side, "top":w.map.topRow,
    "height":w.map.height, "entities":entities,
    "pings":game.activeMapPings(p), "chat":chat}

type Enqueue* = proc(command: PlayerCommand): bool

proc issue(game: Game, p: int32, order: JsonNode, enqueue: Enqueue): bool =
  let
    kind = order{"kind"}.getStr
    append = order{"append"}.getBool
    w = game.world
  template x: int32 = order.number("x", 0, w.map.side.int - 1)
  template y: int32 = order.number("y", w.map.topRow.int, (w.map.topRow + w.map.height).int - 1)
  if kind == "say":
    let text = order{"text"}.getStr
    if text.len notin 1..MaxChatBytes or validateUtf8(text) != -1: return false
    let to = if order.hasKey("to"): order.number("to", 0, w.players.high) else: -2'i32
    return game.sendChat(p, to, text) > 0
  if kind == "ping": return game.sendMapPing(p, x, y)
  let
    actor = order.number("actor")
    spell = if kind == "cast": order.number("type", 0, SpellKind.high.ord) else: -1'i32
    targeted = kind in ["attack", "harvest", "chop", "repair", "deposit"] or
      spell == FleshBindSpell.ord
    target = if targeted: order.number("target") else: -1'i32
  var owned, visible = false
  for obj in w.playerSnapshot(p):
    if obj.owner == p and obj.id == actor and obj.kind in [ObservedUnit, ObservedBuilding]:
      owned = true
    if targeted and obj.id == target and (obj.kind == ObservedTree) == (kind == "chop"):
      visible = true
  if not owned or (targeted and not visible): return false
  template submit(action: PlayerCommandKind, a: int32 = 0, b: int32 = 0, c: int32 = 0): bool =
    block:
      let command = PlayerCommand(kind: action, player: p, entityId: actor, first: a,
        second: b, third: c, append: append)
      if enqueue == nil: game.applyCommand(command) else: enqueue(command)
  template enabled: int32 = int32(order{"enabled"}.getBool(true))
  case kind
  of "move": submit(CommandMove, x, y)
  of "attackMove": submit(CommandAttackMove, x, y)
  of "attackGround": submit(CommandAttackGround, x, y)
  of "attack": submit(CommandAttack, target)
  of "harvest", "chop": submit(CommandHarvest, target, int32(kind == "chop"))
  of "repair": submit(CommandRepair, target)
  of "deposit": submit(CommandDeposit, target)
  of "train": submit(CommandTrain, order.number("type", 0, UnitKind.high.ord))
  of "build": submit(CommandBuild, order.number("type", 0, BuildableHigh.ord), x, y)
  of "research": submit(CommandResearch, order.number("type", 0, ResearchKind.high.ord))
  of "upgrade": submit(CommandUpgradeTower, order.number("type", 1, TowerUpgrade.high.ord))
  of "cast":
    case SpellKind(spell)
    of FleshBindSpell: submit(CommandCast, spell, target)
    of PoisonCloudSpell, DarkVisionSpell: submit(CommandCast, spell, x, y)
    else: submit(CommandCast, spell)
  of "rally": submit(CommandRally, x, y)
  of "clearRally": submit(CommandClearRally)
  of "cancel": submit(CommandCancel)
  of "hold": submit(CommandHoldPosition, enabled)
  of "holdFire": submit(CommandHoldFire, enabled)
  of "fireOnMove": submit(CommandFireOnMove, enabled)
  of "autoHeal": submit(CommandAutoHeal, enabled)
  of "autoRaise": submit(CommandAutoRaise, enabled)
  of "selfPreservation": submit(CommandSelfPreservation, enabled)
  of "repeatTraining": submit(CommandRepeatTraining, enabled)
  else: false

proc names[T: enum](_: typedesc[T], last = T.high): JsonNode =
  result = newJArray()
  for v in T.low..last: result.add %($v)

proc directPlayer*(game: Game, player: int, enqueue: Enqueue = nil): AgentSeat =
  let p = player.int32
  result = AgentSeat(game: ReplayGame, mode: "continuous", maxAge: 15 * TickRate,
    actions: %*{"actorXY":["move","attackMove","attackGround","rally"],
      "actorTarget":["attack","harvest","chop","repair","deposit"],
      "actorType":{"build":names(BuildingKind, BuildableHigh), "train":names(UnitKind),
        "research":names(ResearchKind), "upgrade":names(TowerUpgrade), "cast":names(SpellKind)},
      "actorEnabled":["hold","holdFire","fireOnMove","autoHeal","autoRaise",
        "selfPreservation","repeatTraining"], "other":["clearRally","cancel","ping","say"]})
  result.available = proc(): bool =
    player in 0..<game.brains.len and game.brains[player] == nil and
      not game.historyPlayback and not game.replayMode and not game.world.over and
      not game.world.players[p].defeated and not game.world.players[p].surrendered
  result.revision = proc(): int = game.world.tick.int
  result.observe = proc(): JsonNode = game.view(p)
  result.act = proc(order: JsonNode): bool = game.issue(p, order, enqueue)

proc attach*(client: RoomClient, slot: int, sources: seq[string]): AgentMatch =
  let
    match = prepareNetworkMatch(client, sources)
    seat = directPlayer(match.game, match.playerForSeat(slot))
    available = seat.available
    issueOrder = seat.act
  seat.available = proc(): bool =
    match.started and not match.finished and available()
  seat.act = proc(order: JsonNode): bool =
    if client.submissionCapacity() <= 0: return false
    result = issueOrder(order)
    if result: match.flushSubmissions()
  result = seat.bindRoom(client, slot)
  result.startGame = proc(event: RoomMessage) = match.start(event)
  result.step = proc(packet: RoomMessage) = match.applyPacket(packet)
  result.resume = proc() = match.resumeControllers()
  result.finished = proc(): bool = match.finished
  result.save = proc(path: string) = saveReplay(path, match.game.recorder.data)
  result.record = proc(session: var Recording, completed: bool) =
    if match.game.recorder != nil:
      session.finish(match.game.recorder.data, completed, encodeReplay)
