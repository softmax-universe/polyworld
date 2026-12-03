## Local selection bookmarks, separate from simulation and replay state.
import content, sim

const ControlGroupCount* = 10

type ControlGroups* = array[ControlGroupCount, seq[int32]]

proc controlGroupSlot*(key: char): int =
  ## Maps the number row to slots ordered 1 through 9, then 0.
  if key in {'1' .. '9'}:
    key.ord - '1'.ord
  elif key == '0':
    ControlGroupCount - 1
  else:
    -1

proc controlGroupLabel*(slot: int): string =
  ## Returns the number shown on a valid group button.
  if slot in 0 ..< ControlGroupCount:
    $(if slot == ControlGroupCount - 1: 0 else: slot + 1)
  else:
    ""

proc groupMember(world: World, owner, id: int32): bool =
  ## Keeps living owned entities, including workers temporarily in buildings.
  if world == nil or owner < 0 or owner >= world.players.len:
    return false
  if id.isUnitId:
    let index = world.unitIndex(id)
    if index >= 0:
      let unit = world.units[index]
      return unit.owner == owner and unit.hp > 0 and unit.state != UnitDying
  elif id.isBuildingId:
    let index = world.buildingIndex(id)
    if index >= 0:
      let building = world.buildings[index]
      return building.owner == owner and building.hp > 0 and
        building.state != BuildingDying

proc clearControlGroups*(groups: var ControlGroups) =
  ## Drops all saved selections when the local match or player changes.
  for members in groups.mitems:
    members.setLen(0)

proc saveControlGroup*(groups: var ControlGroups, slot: int,
    world: World, owner: int32, selected: openArray[int32],
    primary = NoEntity) =
  ## Replaces a group with unique owned members, retaining its primary first.
  if slot notin 0 ..< ControlGroupCount:
    return
  var members: seq[int32]
  if primary in selected and world.groupMember(owner, primary):
    members.add primary
  for id in selected:
    if id notin members and world.groupMember(owner, id):
      members.add id
  groups[slot] = members

proc addToControlGroup*(groups: var ControlGroups, slot: int,
    world: World, owner: int32, selected: openArray[int32]): bool =
  ## Appends unique owned members after the saved ones; reports any addition.
  if slot notin 0 ..< ControlGroupCount:
    return false
  for id in selected:
    if id notin groups[slot] and world.groupMember(owner, id):
      groups[slot].add id
      result = true

proc pruneControlGroups*(groups: var ControlGroups, world: World,
    owner: int32) =
  ## Removes dead, missing, or no-longer-owned members without losing workers.
  for members in groups.mitems:
    var count = 0
    for id in members:
      if world.groupMember(owner, id):
        members[count] = id
        inc count
    members.setLen(count)

proc recallControlGroup*(groups: ControlGroups, slot: int,
    world: World, owner: int32): seq[int32] =
  ## Recalls living owned members, including workers temporarily in buildings.
  if slot notin 0 ..< ControlGroupCount:
    return
  for id in groups[slot]:
    if not world.groupMember(owner, id):
      continue
    result.add id
