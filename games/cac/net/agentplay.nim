import std/json
import polyworld/[recordingsessions, agentseats, rooms, roomclients]
import ../core/[replays, sim], multiplayer

proc roomSetup*(count, limit, seed: int): RoomMessage =
  var setup = defaultBattleSetup(count)
  setup.seed = seed.int32
  if limit > 0: setup.maxActions = limit.uint32
  RoomMessage(kind: CreateRoom, number: count.uint32,
    tickRate: CacNetworkTickRate.uint32, payload: setup.encodeBattleSetup())

proc view(match: NetworkMatch, p: int): JsonNode =
  let
    game = match.game
    current = game.actingPlayer()
    canAct = current == p and not match.pendingAction()
  result = %*{"player":p, "acting":current, "canAct":canAct,
    "players":[], "hand":[], "attacks":[]}
  for player in game.players:
    var board = newJArray()
    for unit in player.board:
      board.add %*{"id":unit.id, "name":unit.card.name, "hp":unit.currentToughness,
        "ready":unit.canAttack}
    result["players"].add %*{"class": $player.heroClass, "life":player.life,
      "energy":player.energy, "handSize":player.hand.len, "board":board}
  for index, card in game.players[p].hand:
    let playable = canAct and game.canPlay(index)
    var info = %*{"index":index, "name":card.name, "cost":game.playCost(p, card),
      "rules":card.ruleText, "playable":playable}
    if playable and card.needsChoice():
      let choices = game.previewCardChoices(index)
      info["choices"] = %choices.toReplay
      for i, choice in choices:
        if card.targetCount(@[choice]) > 1:
          info["choices"][i]["next"] = %game.previewCardChoices(index, @[choice]).toReplay
    result["hand"].add info
  if not canAct: return
  if game.waitingToss:
    result["discard"] = %game.pendingToss.count
  elif game.waitingTrigger:
    result["trigger"] = %game.triggerChoices().toReplay
  else:
    for id in game.eligibleAttackers():
      result["attacks"].add %*{"actor":id, "choices":game.attackTargets(id).toReplay}

proc issue(match: NetworkMatch, p: int, order: JsonNode): bool =
  if match.game.actingPlayer() != p or match.pendingAction(): return false
  var action = ReplayAction(playerId: p.int32)
  if order.hasKey("choices"):
    let choices = order["choices"]
    if choices.kind != JArray or choices.len > 64: return false
    for choice in choices:
      if choice.kind != JObject: return false
      let kind = ChoiceKind(choice.number("kind", 0, ChoiceKind.high.ord))
      var target = ReplayChoice(kind: kind.ord.uint8)
      if kind in {HeroChoice, CreatureChoice}:
        target.owner = choice.number("owner", 0, match.game.players.high)
      if kind == CreatureChoice: target.creatureId = choice.number("creatureId")
      if kind == OptionChoice: target.option = choice.number("option", 0, 1024)
      action.choices.add target
  case order{"kind"}.getStr
  of "play":
    action.kind = ActionPlayCard
    action.handIndex = order.number("index", 0, match.game.players[p].hand.high)
  of "attack":
    action.kind = ActionAttack
    action.attacker = order.number("actor")
  of "resolve": action.kind = ActionResolveTrigger
  of "discard":
    action.kind = ActionToss
    let indices = order{"indices"}
    if indices == nil or indices.kind != JArray or indices.len > 64: return false
    for index in indices:
      if index.getInt(-1) notin 0..<match.game.players[p].hand.len: return false
      action.indices.add index.getInt.int32
  of "endTurn": action.kind = ActionEndTurn
  else: return false
  match.submitBotAction(action)

proc attach*(client: RoomClient, slot: int, sources: seq[string]): AgentMatch =
  let
    match = prepareNetworkMatch(client, sources)
    p = client.packedPlayer(slot)
    seat = AgentSeat(game: ReplayGame, mode: "turn", maxAge: 0,
      actions: %*["play","attack","resolve","discard","endTurn"])
  seat.available = proc(): bool =
    match.started and not match.finished and match.bots[p] == nil
  seat.revision = proc(): int = match.actionCount.int
  seat.observe = proc(): JsonNode = match.view(p)
  seat.act = proc(order: JsonNode): bool = match.issue(p, order)
  result = seat.bindRoom(client, slot)
  result.startGame = proc(event: RoomMessage) = match.start(event)
  result.step = proc(packet: RoomMessage) = match.applyPacket(packet)
  result.resume = proc() = match.pumpBots()
  result.finished = proc(): bool = match.finished
  result.save = proc(path: string) = saveReplay(path, match.recorder.data)
  result.record = proc(session: var Recording, completed: bool) =
    if match.recorder != nil:
      session.finish(match.recorder.data, completed, encodeReplay)
