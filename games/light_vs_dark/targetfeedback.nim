## Short-lived, game-owned target feedback. Never changes authoritative state.
import vmath
import polyworld/clickmarks
import content, sim, maps, controls, attackorders, orderfeedback

type
  TargetFlashKind* = enum
    NoTargetFlash, HarvestTreeFlash, HarvestEntityFlash, AttackEntityFlash,
    RepairEntityFlash
  TargetFeedback* = object
    kind*: TargetFlashKind
    target*, player*: int32
    remaining*: float32

proc flashTarget*(feedback: var TargetFeedback, kind: TargetFlashKind,
    target, player: int32) =
  feedback = TargetFeedback(kind: kind, target: target, player: player,
    remaining: ClickMarkDuration)

proc advanceTargetFeedback*(feedback: var TargetFeedback, dt: float32) =
  feedback.remaining = max(0'f32, feedback.remaining - max(0'f32, dt))
  if feedback.remaining <= 0: feedback = TargetFeedback()

proc targetFlashVisible*(feedback: TargetFeedback, world: World): bool =
  ## Keeps resource orders visible; enemy targets still require current sight.
  if world == nil or feedback.kind == NoTargetFlash or feedback.remaining <= 0:
    return false
  let target = feedback.target
  if feedback.kind == HarvestTreeFlash:
    return target >= 0 and target < world.treeWood.len and
      world.knownTreeWood(feedback.player, target) > 0
  if world.hasUnit(target):
    let unit = world.units[world.unitIndex(target)]
    return unit.hp > 0 and unit.state != UnitDying and
      not unit.state.isInsideBuilding and
      world.unitVisible(feedback.player, unit)
  if world.hasBuilding(target):
    let structure = world.buildings[world.buildingIndex(target)]
    return structure.hp > 0 and structure.state != BuildingDying and
      (structure.kind == GoldMineBuilding or
        world.buildingVisible(feedback.player, structure)) and
      (feedback.kind != HarvestEntityFlash or structure.kind != GoldMineBuilding or
        world.knownMineGold(feedback.player, structure) > 0)

proc targetFlashColor*(feedback: TargetFeedback): Vec3 =
  let color = orderFeedbackColor(feedback.kind == AttackEntityFlash)
  vec3(color.r.float32, color.g.float32, color.b.float32) / 255'f32

proc targetOrderUnits(world: World, player: int32, selected: openArray[int32],
    append: bool): seq[int32] =
  for id in selected:
    if not world.hasUnit(id): continue
    let unit = world.units[world.unitIndex(id)]
    if unit.owner != player or unit.hp <= 0 or unit.state == UnitDying or
        (not append and unit.state.isInsideBuilding) or
        (append and unit.orderQueue.len >= MaxUnitOrders): continue
    result.add id

proc queueFeedbackAttack*(world: World, player: int32, selected: openArray[int32],
    target: int32, append = false): bool =
  ## Existing attack validator and ordinary command queue, plus FIFO capacity.
  world.queueSelectedAttack(player, world.targetOrderUnits(player, selected, append),
    target, append)

proc queueFeedbackHarvest*(world: World, player: int32, selected: openArray[int32],
    target: int32, tree: bool, append = false): bool =
  ## Assigns selected peons now and selected producers' future peons to resources.
  let candidate = TargetFeedback(kind: (if tree: HarvestTreeFlash else: HarvestEntityFlash),
    target: target, player: player, remaining: ClickMarkDuration)
  if not candidate.targetFlashVisible(world): return false
  let building = if tree: -1'i32 else: world.buildingIndex(target)
  if not tree and (building < 0 or
      world.buildings[building].kind != GoldMineBuilding):
    return false
  for id in world.targetOrderUnits(player, selected, append):
    if world.units[world.unitIndex(id)].kind == PeonUnit:
      queueHarvest(player, id, target, tree.int32, append = append)
      result = true
  let
    x = if tree: target mod world.map.side
      else: world.buildings[building].origin.x.int32
    y = if tree: target div world.map.side
      else: world.buildings[building].origin.y.int32
  if world.queueSelectedRally(player, selected, x, y):
    result = true

proc nearestHarvestMine(world: World, unit: Unit): int32 =
  ## Ranks usable mines by distance to their footprint, with stable ties.
  var best = int64.high
  for mine in world.buildings:
    if mine.kind != GoldMineBuilding or mine.hp <= 0 or
        mine.state != BuildingComplete or world.knownMineGold(unit.owner, mine) <= 0:
      continue
    let
      x = mine.origin.x.int32
      y = mine.origin.y.int32
      dx = unit.tile.x.int64 -
        clamp(unit.tile.x.int32, x, x + mine.footprint.width - 1).int64
      dy = unit.tile.y.int64 -
        clamp(unit.tile.y.int32, y, y + mine.footprint.depth - 1).int64
      distance = dx * dx + dy * dy
    if (distance < best or (distance == best and mine.id < result)) and
        world.map.inGrid(world.approachTile(
          mine.origin, mine.footprint, unit.tile, unit.id, unit.owner)):
      best = distance
      result = mine.id

proc queueNearestHarvest*(world: World, player: int32,
    selected: openArray[int32], tree: bool, append = false): bool =
  ## Sends each Worker to a target chosen from its own current position.
  if world == nil or player < 0 or player >= world.players.len: return false
  for id in world.targetOrderUnits(player, selected, append):
    let unit = world.units[world.unitIndex(id)]
    if unit.kind != PeonUnit:
      continue
    let target =
      if tree: world.nearestTree(unit.tile, player)
      else: world.nearestHarvestMine(unit)
    if (tree and target >= 0) or (not tree and target != NoEntity):
      queueHarvest(player, id, target, tree.int32, append = append)
      result = true

proc queueFeedbackDeposit*(world: World, player: int32,
    selected: openArray[int32], target: int32, append = false): bool =
  ## Routes only loaded peons whose cargo is accepted by the clicked depot.
  for id in world.targetOrderUnits(player, selected, append):
    if world.canDeposit(player, id, target):
      queueDeposit(player, id, target, append = append)
      result = true

proc queueFeedbackRepair*(world: World, player: int32,
    selected: openArray[int32], target: int32, append = false): bool =
  ## Assigns selected workers to an owned damaged completed building.
  if world == nil or not world.hasBuilding(target): return false
  let structure = world.buildings[world.buildingIndex(target)]
  if structure.owner != player or structure.state != BuildingComplete or
      structure.hp <= 0 or structure.hp >= structure.maxHp:
    return false
  for id in world.targetOrderUnits(player, selected, append):
    if world.units[world.unitIndex(id)].kind == PeonUnit:
      queueRepair(player, id, target, append = append)
      result = true
