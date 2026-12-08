## Read-only selection queries, independent of camera and simulation writes.
import content, sim

proc buildingCommandGroup*(world: World, player: int32,
    selected: openArray[int32], primary: int32): tuple[ids: seq[int32], next: int32] =
  ## A building-only selection uses the primary building's type for commands.
  ## Cycle distinct types in selection order and retain every member of the active type.
  result.ids = @selected
  if selected.len < 2 or world == nil or player < 0: return
  var
    members: array[BuildingKind, seq[int32]]
    kinds: seq[BuildingKind]
  for id in selected:
    if id.isUnitId: return
    let index = world.buildingIndex(id)
    if index < 0: continue
    let building = world.buildings[index]
    if building.owner != player or building.hp <= 0 or
        building.state == BuildingDying: continue
    if members[building.kind].len == 0:
      kinds.add building.kind
    members[building.kind].add id
  if kinds.len < 2: return
  var active = 0
  for i, kind in kinds:
    if primary in members[kind]:
      active = i
      break
  result.ids = members[kinds[active]]
  result.next = members[kinds[(active + 1) mod kinds.len]][0]

proc nextIdlePeon*(world: World, owner, after: int32): int32 =
  ## Cycles owned idle workers by identifier without changing their orders.
  if world == nil or owner < 0 or owner >= world.players.len: return NoEntity
  var first = NoEntity
  for unit in world.units:
    if unit.owner != owner or unit.kind != PeonUnit or unit.hp <= 0 or
        unit.state != UnitIdle or unit.hasGoal or unit.orderQueue.len > 0:
      continue
    if first == NoEntity or unit.id < first: first = unit.id
    if unit.id > after and (result == NoEntity or unit.id < result):
      result = unit.id
  if result == NoEntity: result = first

proc nextTownHall*(world: World, owner, after: int32): int32 =
  ## Cycles living owned Town Halls by identifier, starting at the first
  ## when the current selection is something else.
  if world == nil or owner < 0 or owner >= world.players.len: return NoEntity
  let index = world.buildingIndex(after)
  let cursor =
    if index >= 0 and world.buildings[index].owner == owner and
        world.buildings[index].kind == TownHallBuilding: after
    else: NoEntity
  var first = NoEntity
  for building in world.buildings:
    if building.owner != owner or building.kind != TownHallBuilding or
        building.hp <= 0 or building.state == BuildingDying:
      continue
    if first == NoEntity or building.id < first: first = building.id
    if building.id > cursor and (result == NoEntity or building.id < result):
      result = building.id
  if result == NoEntity: result = first

proc matchingUnitIds*(world: World, clicked, owner: int32,
    inView: proc(unit: Unit): bool = nil): seq[int32] =
  ## A negative owner is the existing omniscient spectator selection scope.
  ## Keep the clicked unit first so group selection preserves its primary.
  if world == nil:
    return
  let index = world.unitIndex(clicked)
  if index < 0:
    return
  let target = world.units[index]
  if target.hp <= 0 or target.state == UnitDying or
      target.state.isInsideBuilding or
      (owner >= 0 and target.owner != owner) or
      (inView != nil and not inView(target)):
    return
  result.add clicked
  for unit in world.units:
    if unit.id != clicked and unit.kind == target.kind and unit.hp > 0 and
        unit.state != UnitDying and not unit.state.isInsideBuilding and
        (owner < 0 or unit.owner == owner) and (inView == nil or inView(unit)):
      result.add unit.id
