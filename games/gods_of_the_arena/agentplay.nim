import std/json
import jsony, polyworld/[recordingsessions, agentseats, rooms, roomclients]
import content, multiplayer, presets, replays, sim

proc roomSetup*(count, limit, seed: int): RoomMessage =
  if count > MatchPlayerCount: reject("GotA has ten slots")
  var config = parseConfig("{}")
  config.seed = seed.int32
  if limit > 0: config.maxTicks = limit.int32
  RoomMessage(kind: CreateRoom, number: MatchPlayerCount.uint32,
    tickRate: TickRateNumerator.uint32, tickRateDenominator: TickRateDenominator.uint32, payload: config.toJson())

proc view(world: World, hero: Hero): JsonNode =
  result = %*{"hero":hero.id, "team": $hero.team, "phase": $world.phase,
    "gold":hero.gold, "hp":hero.hp, "mana":hero.mana, "level":hero.level,
    "x":mapCoordinate(hero.position.x, hero.team), "y":mapCoordinate(hero.position.z, hero.team),
    "inventory":hero.inventory, "objects":[]}
  if world.phase == Drafting:
    result["pick"] = %world.draftHeroId()
    result["classes"] = newJArray()
    for kind in HeroClass:
      if world.heroAvailable(kind.ord.int32, hero.id):
        result["classes"].add %*{"id":kind.ord, "name": $kind}
  else:
    result["class"] = %($hero.class)
    result["abilities"] = newJArray()
    for slot in HeroAbilitySlot:
      let spec = heroAbility(hero.class, slot).abilitySpec()
      result["abilities"].add %*{"slot":slot.ord, "name":spec.name,
        "casting": $spec.casting, "level":hero.abilityLevels[slot],
        "cooldown":hero.cooldowns[slot], "charges":hero.charges[slot]}
    for obj in world.scriptObjects(hero.id):
      result["objects"].add %*{"id":obj.id, "kind":obj.kind, "team": $obj.team,
        "hp":obj.hp, "x":mapCoordinate(obj.position.x, hero.team), "y":mapCoordinate(obj.position.z, hero.team)}

proc visibleTarget(world: World, hero: Hero, order: JsonNode): int32 =
  let target = order.number("target")
  for obj in world.scriptObjects(hero.id):
    if obj.id == target: return target
  raise newException(ValueError, "No visible target")

proc issue(match: NetworkMatch, hero: Hero, order: JsonNode): bool =
  let
    game = match.game
    world = game.world
    kind = order{"kind"}.getStr
    maximum = game.recorder.data.header.setup.gridTiles.int - 1
  var action = ReplayAction(heroId: hero.id, tick: world.tick.uint32)
  if world.phase == Drafting:
    if kind != "draft" or world.draftHeroId() != hero.id: return false
    action.kind = ActionDraft
    action.first = order.number("class", 0, HeroClass.high.ord)
    if not world.heroAvailable(action.first, hero.id): return false
  else:
    case kind
    of "move", "attackMove", "castPoint":
      action.first = order.number("x", 0, maximum)
      action.second = order.number("y", 0, maximum)
      action.kind = if kind == "move": ActionWalkTo
                    elif kind == "attackMove": ActionAttackMove
                    else: ActionCastPoint
    of "attack", "cast":
      action.first = world.visibleTarget(hero, order)
      action.kind = if kind == "attack": ActionAttackTarget else: ActionCastTarget
    of "stop": action.kind = ActionStop
    of "level": action.kind = ActionLevelAbility
    of "buy":
      action.kind = ActionBuyItem
      action.first = order.number("item", 1, Item.high.ord)
    of "sell", "use", "usePoint", "swap":
      let slot = order.number("slot", 0, InventorySlots - 1)
      case kind
      of "sell":
        action.kind = ActionSellItem
        action.slot = slot
      of "swap":
        action.kind = ActionSwapItems
        action.slot = slot
        action.first = order.number("other", 0, InventorySlots - 1)
      of "usePoint":
        action.kind = ActionUseItemAt
        action.slot = slot
        action.first = order.number("x", 0, maximum)
        action.second = order.number("y", 0, maximum)
      else:
        action.kind = ActionUseItem
        action.first = slot
        if order.hasKey("target"): action.second = world.visibleTarget(hero, order)
    of "buyback": action.kind = ActionBuyback
    else: return false
    if kind in ["cast", "castPoint", "level"]:
      action.slot = order.number("slot", 0, HeroAbilitySlot.high.ord)
    if order{"append"}.getBool:
      case action.kind
      of ActionWalkTo: action.kind = ActionQueueWalkTo
      of ActionAttackMove: action.kind = ActionQueueAttackMove
      of ActionAttackTarget: action.kind = ActionQueueAttackTarget
      else: return false
  result = game.submitAction(action)
  if result: match.flushSubmissions()

proc attach*(client: RoomClient, slot: int, sources: seq[string]): AgentMatch =
  let
    match = prepareNetworkMatch(client, sources)
    world = match.game.world
    p = client.packedPlayer(slot)
    seat = AgentSeat(game: ReplayGame, mode: "continuous", maxAge: ticks(10),
      actions: %*{"commands":["draft","move","attackMove","attack","cast","castPoint",
        "level","stop","buy","buyback","sell","use","usePoint","swap"], "items":[],
        "mapSize":match.game.recorder.data.header.setup.gridTiles})
  for item in Item:
    if item == NoItem: continue
    let spec = item.itemSpec()
    seat.actions["items"].add %*{"item":item.ord, "name":spec.name, "cost":spec.cost}
  seat.available = proc(): bool =
    not match.finished and match.liveControlReady() and
      match.game.heroVms[p] == nil
  seat.revision = proc(): int = world.tick.int
  seat.observe = proc(): JsonNode = world.view(world.heroes[p])
  seat.act = proc(order: JsonNode): bool =
    client.submissionCapacity() > 0 and match.issue(world.heroes[p], order)
  result = seat.bindRoom(client, slot)
  result.startGame = proc(event: RoomMessage) = match.start(event)
  result.step = proc(packet: RoomMessage) = match.applyPacket(packet)
  result.resume = proc() = match.resumeControls()
  result.finished = proc(): bool = match.finished
  result.save = proc(path: string) = saveReplay(path, match.game.recorder.data)
  result.record = proc(session: var Recording, completed: bool) =
    if match.game.recorder != nil and match.game.recordingError.len == 0:
      session.finish(match.game.recorder.data, completed, encodeReplay)
