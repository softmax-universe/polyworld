## Selection groups never issue orders or become part of replay state.
import trafficfixture
import ../controlgroups

block numberRowSlots:
  for slot in 0 ..< ControlGroupCount:
    let label = controlGroupLabel(slot)
    doAssert label.len == 1
    doAssert controlGroupSlot(label[0]) == slot
  doAssert controlGroupLabel(0) == "1"
  doAssert controlGroupLabel(9) == "0"
  for key in ['A', '/', '\0']:
    doAssert controlGroupSlot(key) == -1
  doAssert controlGroupLabel(-1) == ""
  doAssert controlGroupLabel(ControlGroupCount) == ""
echo "Control groups map all ten number keys in display order"

block saveRecallAndOwnership:
  let
    world = trafficFixture(0, "open").world
    first = world.spawnUnit(0, SoldierUnit, tile2(30, 30))
    second = world.spawnUnit(0, PeonUnit, tile2(31, 30))
    enemy = world.spawnUnit(1, SoldierUnit, tile2(32, 30))
    dying = world.spawnUnit(0, SoldierUnit, tile2(33, 30))
    dead = world.spawnUnit(0, SoldierUnit, tile2(34, 30))
  world.units[world.unitIndex(dying)].state = UnitDying
  world.units[world.unitIndex(dead)].hp = 0
  var
    hall = NoEntity
    groups: ControlGroups
  for building in world.buildings:
    if building.owner == 0 and building.kind == TownHallBuilding:
      hall = building.id
  doAssert hall != NoEntity
  let before = Game(world: world).stateHash()
  var selected = @[first, second, first, enemy, dying, dead, hall,
    FirstMineId, NoEntity, LastUnitId]
  groups.saveControlGroup(0, world, 0, selected, second)
  doAssert groups[0] == @[second, first, hall]
  selected[0] = enemy
  doAssert groups[0] == @[second, first, hall]
  var recalled = groups.recallControlGroup(0, world, 0)
  doAssert recalled == @[second, first, hall]
  recalled[0] = enemy
  doAssert groups[0] == @[second, first, hall]
  doAssert groups.recallControlGroup(0, world, 1).len == 0
  groups.pruneControlGroups(world, 0)
  doAssert Game(world: world).stateHash() == before
echo "Saving and recalling filters ownership, preserves order and copies IDs"

block independentGroupsAndReplacement:
  let
    world = trafficFixture(0, "open").world
    first = world.spawnUnit(0, SoldierUnit, tile2(30, 30))
    second = world.spawnUnit(0, PeonUnit, tile2(31, 30))
  var groups: ControlGroups
  groups.saveControlGroup(0, world, 0, [first, second])
  groups.saveControlGroup(9, world, 0, [second])
  groups.saveControlGroup(0, world, 0, [first])
  doAssert groups[0] == @[first]
  doAssert groups[9] == @[second]
  groups.saveControlGroup(0, world, 0, [])
  doAssert groups[0].len == 0
  doAssert groups[9] == @[second]
  groups.clearControlGroups()
  for members in groups:
    doAssert members.len == 0
echo "Groups replace independently and empty selections clear their button"

block minersRemainBookmarked:
  let
    world = trafficFixture(0, "open").world
    miner = world.spawnUnit(0, PeonUnit, tile2(30, 30))
    guard = world.spawnUnit(0, SoldierUnit, tile2(31, 30))
  var groups: ControlGroups
  groups.saveControlGroup(0, world, 0, [miner, guard])
  world.units[world.unitIndex(miner)].state = UnitInMine
  groups.pruneControlGroups(world, 0)
  doAssert groups[0] == @[miner, guard]
  doAssert groups.recallControlGroup(0, world, 0) == @[miner, guard]
  groups.saveControlGroup(1, world, 0, [miner])
  doAssert groups[1] == @[miner]
  doAssert groups.recallControlGroup(1, world, 0) == @[miner]
  world.units[world.unitIndex(miner)].state = UnitToDropGold
  doAssert groups.recallControlGroup(0, world, 0) == @[miner, guard]
  doAssert groups.recallControlGroup(1, world, 0) == @[miner]
echo "Workers remain selectable through their group while inside a mine"

block producerBlueprintKeepsItsControlGroup:
  let
    world = trafficFixture(0, "open").world
    builder = world.spawnUnit(0, PeonUnit, tile2(30, 30))
    worker = world.units[world.unitIndex(builder)]
  var groups: ControlGroups
  world.players[0].gold = 0
  world.players[0].wood = 0
  doAssert world.applyBuild(0, builder, BarracksBuilding.ord, 35, 30, append = true)
  var blueprint = NoEntity
  for order in worker.plannedBuilds():
    blueprint = order.buildId
  doAssert blueprint != NoEntity and world.ghostProducer(blueprint).id == blueprint
  groups.saveControlGroup(0, world, 0, [blueprint])
  doAssert groups.recallControlGroup(0, world, 0) == @[blueprint]
  doAssert groups.recallControlGroup(0, world, 1).len == 0
  world.players[0].gold = 10000
  world.players[0].wood = 10000
  for tick in 0 ..< TickRate * 10:
    if world.hasBuilding(blueprint): break
    world.tickWorld(nil)
  doAssert world.hasBuilding(blueprint) and world.ghostProducer(blueprint).id == NoEntity
  groups.pruneControlGroups(world, 0)
  doAssert groups.recallControlGroup(0, world, 0) == @[blueprint]
  doAssert world.applyCancel(0, blueprint)
  groups.pruneControlGroups(world, 0)
  doAssert groups.recallControlGroup(0, world, 0).len == 0
echo "Control groups retain a producer through foundation and release its ID on cancellation"

block deadRemovedAndTransferredMembers:
  let
    world = trafficFixture(0, "open").world
    dead = world.spawnUnit(0, SoldierUnit, tile2(30, 30))
    removed = world.spawnUnit(0, SoldierUnit, tile2(31, 30))
    neutral = world.spawnUnit(0, SoldierUnit, tile2(32, 30))
    living = world.spawnUnit(0, PeonUnit, tile2(33, 30))
  var
    groups: ControlGroups
    hall = NoEntity
  for building in world.buildings:
    if building.owner == 0 and building.kind == TownHallBuilding:
      hall = building.id
  groups.saveControlGroup(2, world, 0, [dead, removed, neutral, hall, living])
  world.units[world.unitIndex(dead)].hp = 0
  world.unitSlot[removed - FirstUnitId] = -1
  world.units[world.unitIndex(neutral)].owner = -1
  world.buildings[world.buildingIndex(hall)].state = BuildingDying
  let before = Game(world: world).stateHash()
  doAssert groups.recallControlGroup(2, world, 0) == @[living]
  groups.pruneControlGroups(world, 0)
  doAssert groups[2] == @[living]
  doAssert Game(world: world).stateHash() == before
echo "Dead, removed and neutralized entities cannot be recalled"

block safeInvalidSlotsAndScopes:
  let
    world = trafficFixture(0, "open").world
    id = world.spawnUnit(0, SoldierUnit, tile2(30, 30))
  var groups: ControlGroups
  groups.saveControlGroup(0, world, 0, [id])
  groups.saveControlGroup(-1, world, 0, [])
  groups.saveControlGroup(ControlGroupCount, world, 0, [])
  doAssert groups[0] == @[id]
  doAssert groups.recallControlGroup(-1, world, 0).len == 0
  doAssert groups.recallControlGroup(ControlGroupCount, world, 0).len == 0
  doAssert groups.recallControlGroup(0, nil, 0).len == 0
  doAssert groups.recallControlGroup(0, world, -1).len == 0
  doAssert groups.recallControlGroup(0, world, world.players.len.int32).len == 0
  groups.saveControlGroup(1, nil, 0, [id])
  doAssert groups[1].len == 0
  groups.pruneControlGroups(nil, 0)
  for members in groups:
    doAssert members.len == 0
echo "Invalid scopes and slots are safe and cannot retain another player's group"

block addingToAGroup:
  let
    world = trafficFixture(0, "open").world
    first = world.spawnUnit(0, SoldierUnit, tile2(30, 30))
    second = world.spawnUnit(0, PeonUnit, tile2(31, 30))
    third = world.spawnUnit(0, SoldierUnit, tile2(32, 30))
    enemy = world.spawnUnit(1, SoldierUnit, tile2(33, 30))
  var groups: ControlGroups
  groups.saveControlGroup(2, world, 0, [first])
  let before = Game(world: world).stateHash()
  doAssert groups.addToControlGroup(2, world, 0,
    [second, first, enemy, third, second, NoEntity])
  doAssert groups[2] == @[first, second, third]
  doAssert not groups.addToControlGroup(2, world, 0, [first, enemy])
  doAssert groups[2] == @[first, second, third]
  doAssert groups.addToControlGroup(5, world, 0, [third])
  doAssert groups[5] == @[third]
  doAssert not groups.addToControlGroup(5, world, 0, [])
  doAssert not groups.addToControlGroup(-1, world, 0, [first])
  doAssert not groups.addToControlGroup(ControlGroupCount, world, 0, [first])
  doAssert not groups.addToControlGroup(6, nil, 0, [first])
  doAssert groups[6].len == 0
  doAssert Game(world: world).stateHash() == before
echo "Adding keeps saved members first, skips duplicates and fills an empty group"
