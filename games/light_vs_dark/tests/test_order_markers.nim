## Selected order markers follow authoritative orders without simulation writes.
import trafficfixture
import ../[linemoves, ordermarkers, replays]

proc marker(x, y: int32, attack = false,
    offset = FixedVec2Zero): OrderMarker =
  ## Builds an expected tile-space destination including its formation offset.
  OrderMarker(position: fixedVec2(fixed(x) + FixedHalf,
    fixed(y) + FixedHalf) + offset, attack: attack)

proc worker(world: World, owner = 0'i32, x = 30'i32, y = 30'i32): Unit =
  ## Spawns one passive worker in the open fixture without automatic combat.
  let id = world.spawnUnit(owner, PeonUnit, tile2(x, y))
  world.units[world.unitIndex(id)]

block movementLifecycle:
  let
    world = trafficFixture(0, "open").world
    unit = world.worker()
  doAssert world.applyMove(0, unit.id, 32, 30)
  doAssert world.applyMove(0, unit.id, 35, 30, append = true)
  doAssert world.applyMove(0, unit.id, 35, 34, append = true)
  let expected = @[marker(32, 30), marker(35, 30), marker(35, 34)]
  let before = Game(world: world).stateHash()
  doAssert world.selectedOrderMarkers(@[unit.id], 0) == expected
  doAssert world.selectedOrderMarkers(@[], 0).len == 0
  doAssert world.selectedOrderMarkers(@[unit.id], 0) == expected
  doAssert Game(world: world).stateHash() == before
  var completedFirst = false
  for tick in 0 ..< TickRate * 30:
    world.tickWorld(nil)
    let markers = world.selectedOrderMarkers(@[unit.id], 0)
    if unit.goal == tile2(35, 30) and unit.state == UnitMoving:
      doAssert markers == expected[1 .. 2]
      completedFirst = true
    if unit.state == UnitIdle and unit.orderQueue.len == 0:
      doAssert markers.len == 0
      break
  doAssert completedFirst and unit.state == UnitIdle
  doAssert unit.tile == tile2(35, 34)
  doAssert world.applyMove(0, unit.id, 36, 34)
  doAssert world.applyMove(0, unit.id, 37, 34, append = true)
  doAssert world.applyMove(0, unit.id, 39, 34)
  doAssert world.selectedOrderMarkers(@[unit.id], 0) == @[marker(39, 34)]
  doAssert world.applyCancel(0, unit.id)
  doAssert world.selectedOrderMarkers(@[unit.id], 0).len == 0
echo "Markers track queue completion, cancellation, replacement and reselection"

block fullQueueAndGroupDestinations:
  let
    world = trafficFixture(0, "open").world
    first = world.worker()
    second = world.worker(x = 30, y = 32)
  # Spread the full queue across several rows of the 80-tile fixture.
  var expected: seq[OrderMarker]
  for i in 0 .. MaxUnitOrders:
    let
      x = 31 + i.int32 mod 32
      y = 30 + i.int32 div 32
    expected.add marker(x, y)
    for unit in [first, second]:
      doAssert world.applyMove(0, unit.id, x, y, append = i > 0)
  let markers = world.selectedOrderMarkers(@[first.id, second.id, first.id], 0)
  doAssert markers == expected
  let
    left = fixedVec2(-0.2'fx, 0.1'fx)
    right = fixedVec2(0.2'fx, 0.1'fx)
  doAssert world.applyMove(0, first.id, 40, 40, left)
  doAssert world.applyMove(0, second.id, 40, 40, right)
  doAssert world.applyMove(0, first.id, 41, 40, right, append = true)
  doAssert world.selectedOrderMarkers(@[first.id, second.id], 0) == @[
    marker(40, 40, offset = left), marker(41, 40, offset = right),
    marker(40, 40, offset = right)]
echo "All queued destinations survive and formations retain exact offsets"

block attackMoveKeepsItsDestinationDuringCombat:
  let
    world = trafficFixture(0, "open").world
    id = world.spawnUnit(0, SoldierUnit, tile2(30, 30))
    unit = world.units[world.unitIndex(id)]
    enemy = world.worker(1, 33, 30)
    offset = fixedVec2(0.2'fx, -0.1'fx)
  enemy.hp = 1
  world.rebuildVision()
  doAssert world.applyAttackMove(0, id, 37, 30, offset)
  doAssert world.applyMove(0, id, 37, 30, offset, append = true)
  doAssert world.applyAttackMove(0, id, 38, 34, append = true)
  let expected = @[marker(37, 30, true, offset),
    marker(37, 30, false, offset), marker(38, 34, true)]
  doAssert world.selectedOrderMarkers(@[id], 0) == expected
  var fought = false
  for tick in 0 ..< TickRate * 15:
    world.tickWorld(nil)
    if unit.state in {UnitChasing, UnitAttacking}:
      doAssert world.selectedOrderMarkers(@[id], 0) == expected
      fought = true
    if fought and not world.entityAlive(enemy.id): break
  doAssert fought and not world.entityAlive(enemy.id)
  doAssert world.selectedOrderMarkers(@[id], 0) == expected
echo "Attack-move markers retain their original goal and attack color in combat"

block catapultGroundTargetsKeepExactPoints:
  let
    world = trafficFixture(0, "open").world
    id = world.spawnUnit(0, CatapultUnit, tile2(30, 30))
    offset = fixedVec2(0.25'fx, -0.125'fx)
  doAssert world.applyAttackGround(0, id, 36, 30, offset = offset)
  doAssert world.applyAttackGround(0, id, 37, 31, append = true,
    offset = -offset)
  let before = Game(world: world).stateHash()
  doAssert world.selectedOrderMarkers(@[id], 0) == @[
    marker(36, 30, true, offset), marker(37, 31, true, -offset)]
  doAssert Game(world: world).stateHash() == before
  doAssert world.applyCancel(0, id)
  doAssert world.selectedOrderMarkers(@[id], 0).len == 0
echo "Catapult impact markers retain active and queued ground offsets"

block selectionScopeAndInvalidDestinations:
  let
    world = trafficFixture(0, "open").world
    owned = world.worker()
    enemy = world.worker(1, 30, 35)
  doAssert world.applyMove(0, owned.id, 31, 30)
  doAssert world.applyMove(1, enemy.id, 31, 35)
  let selected = @[owned.id, enemy.id, FirstBuildingId, 123456789'i32]
  doAssert world.selectedOrderMarkers(selected, 0) == @[marker(31, 30)]
  doAssert world.selectedOrderMarkers(selected, 1) == @[marker(31, 35)]
  doAssert world.selectedOrderMarkers(selected, -1) ==
    @[marker(31, 30), marker(31, 35)]
  doAssert World(nil).selectedOrderMarkers(selected, 0).len == 0
  owned.orderQueue = @[
    UnitOrder(kind: ActionMove, first: -1, second: 30),
    UnitOrder(kind: ActionAttackMove, first: world.map.side, second: 30),
    UnitOrder(kind: ActionMove, first: 31, second: 30,
      offset: fixedVec2(1'fx, 0'fx)),
    UnitOrder(kind: ActionHarvest, first: 35, second: 30),
    UnitOrder(kind: ActionAttack, first: enemy.id),
    UnitOrder(kind: ActionDeposit, first: FirstBuildingId)]
  doAssert world.selectedOrderMarkers(@[owned.id], 0) == @[marker(31, 30)]
  for state in [UnitDying, UnitInMine]:
    owned.state = state
    doAssert world.selectedOrderMarkers(@[owned.id], 0).len == 0
  owned.state = UnitMoving
  owned.hp = 0
  doAssert world.selectedOrderMarkers(@[owned.id], 0).len == 0
  owned.hp = 100
  owned.autoAttacking = true
  doAssert world.selectedOrderMarkers(@[owned.id], 0).len == 0
echo "Selection markers hide foreign, dead, mining and non-movement orders"

block trailsFollowObstaclesAndTheQueue:
  let
    world = trafficFixture(0, "open").world
    unit = world.worker()
    offset = fixedVec2(0.2'fx, -0.1'fx)
  for y in 25'i32 .. 35'i32:
    world.blocker[world.map.tileIndex(34, y)] = TreeBlocker
  doAssert world.applyMove(0, unit.id, 39, 30)
  doAssert world.applyAttackMove(0, unit.id, 43, 33, offset, append = true)
  var cache: OrderTrailCache
  let
    before = Game(world: world).stateHash()
    trails = cache.selectedOrderTrails(world, @[unit.id], 0)
  doAssert trails.len == 2 and trails[0].points.len > 2
  doAssert trails[0].points[0] == unit.body.pos
  doAssert trails[0].points[^1] == marker(39, 30).position
  doAssert trails[1].points[0] == trails[0].points[^1]
  doAssert trails[1].points[^1] == marker(43, 33, offset = offset).position
  doAssert trails[1].kind == AttackTrail
  doAssert Game(world: world).stateHash() == before
  world.tickWorld(nil)
  let active = cache.selectedOrderTrails(world, @[unit.id], 0)[0]
  doAssert active.points.len == unit.path.len - unit.pathIndex + 1
  doAssert active.points[0] == unit.body.pos
  doAssert world.applyCancel(0, unit.id)
  doAssert cache.selectedOrderTrails(world, @[unit.id], 0).len == 0

block rallyUsesSpawnAndMineApproach:
  let
    world = trafficFixture(0, "miners").world
    hall = world.buildings[world.buildingIndex(FirstBuildingId)]
    mine = world.buildings[world.buildingIndex(FirstMineId)]
    spawn = tile2(24, 40) # Middle of the east edge facing the mine.
    approach = world.approachTile(mine.origin, mine.footprint, spawn, NoEntity)
  doAssert world.applySetRally(0, hall.id, mine.origin.x, mine.origin.y)
  var cache: OrderTrailCache
  let trails = cache.selectedOrderTrails(world, @[hall.id], 0)
  doAssert trails.len == 1 and trails[0].kind == RallyTrail
  doAssert trails[0].points[0] == marker(spawn.x, spawn.y).position
  doAssert trails[0].points[^1] == marker(approach.x, approach.y).position
  doAssert cache.selectedOrderTrails(world, @[hall.id], 1).len == 0

echo "Selected trails follow terrain, chain fractional targets, and show resource rallies"

block hiddenFellingKeepsPreview:
  var map = openTrafficMap()
  let tree = map.tileIndex(40, 30)
  map.treeWood[tree] = WoodPerTree
  let
    world = newWorld(map, TickRate * 60)
    worker = world.worker(0, 20, 30)
    enemy = world.worker(1, 41, 30)
    orders = @[UnitOrder(kind: ActionMove, first: 50, second: 30),
      UnitOrder(kind: ActionHarvest, first: tree, second: 1)]
    selection = [worker.id]
    line = [linePoint(40.5, 30.5)]
  var cache: OrderTrailCache
  world.rebuildVision()
  worker.orderQueue = orders
  let
    before = cache.selectedOrderTrails(world, selection, 0)
    formation = world.planLineMove(0, selection, line)
  doAssert before.len == 2 and before[0].points.len > 2
  doAssert formation[0].tile != tile2(40, 30)
  worker.orderQueue.setLen(0)
  doAssert world.applyHarvest(1, enemy.id, tree, 1)
  for tick in 0 ..< ChopTicks + TickRate:
    world.tickWorld(nil)
    if world.treeWood[tree] == 0: break
  doAssert world.tileOpen(40, 30) and not world.visible(0, 40, 30)
  worker.orderQueue = orders
  doAssert cache.selectedOrderTrails(world, selection, 0) == before
  doAssert world.planLineMove(0, selection, line) == formation
  var spectator: OrderTrailCache
  let after = spectator.selectedOrderTrails(world, selection, -1)
  doAssert after.len == 1 and after[0].points.len == 2
  # Even a real path with a visible destination must not reveal a hidden gap.
  let mover = world.worker(0, 19, 30)
  discard world.worker(0, 51, 30)
  worker.orderQueue.setLen(0)
  doAssert world.applyMove(0, mover.id, 50, 30)
  world.tickWorld(nil)
  doAssert world.visible(0, 50, 30) and not world.visible(0, 40, 30)
  doAssert spectator.selectedOrderTrails(world, [mover.id], -1)[0].points.len == 2
  doAssert cache.selectedOrderTrails(world, [mover.id], 0)[0].points.len > 2
  worker.orderQueue = orders
  discard world.worker(0, 39, 30)
  world.rebuildVision()
  doAssert cache.selectedOrderTrails(world, selection, 0) == after
  doAssert world.planLineMove(0, selection, line)[0].tile == tile2(40, 30)

echo "Queued trails and formation previews remember trees until scouted"
