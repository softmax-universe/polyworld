## Read-only destinations and routes for selected orders and rallies.
import
  std/[sets, tables],
  fixxy,
  polyworld/bodies,
  content, maps, sim, replays

type
  OrderMarker* = object
    position*: FixedVec2
    attack*: bool
  BuildMarker* = object
    owner*: int32
    kind*: BuildingKind
    origin*: Tile2
    paid*: bool
    buildId*: int32
  OrderTrailKind* = enum
    MoveTrail, AttackTrail, RallyTrail
  OrderTrail* = object
    kind*: OrderTrailKind
    points*: seq[FixedVec2]
  OrderTrailCache* = object
    world: World
    owner, revision, treeRevision, tick: int32
    buildingRevision, restoreEpoch: uint64
    paths: Table[tuple[start, goal: Tile2], seq[Tile2]]
    rally: RallyPreview

proc orderPoint(tile: Tile2): FixedVec2 =
  fixedVec2(fixed(tile.x.int32) + FixedHalf, fixed(tile.y.int32) + FixedHalf)

proc trailTile(point: FixedVec2): Tile2 =
  tile2(whole(point.x), whole(point.y))

proc addPoint(trail: var OrderTrail, point: FixedVec2) =
  if trail.points.len == 0 or trail.points[^1] != point:
    trail.points.add point

proc forecastTrail(cache: var OrderTrailCache, trails: var seq[OrderTrail],
    world: World, at: var FixedVec2, goal: Tile2, offset: FixedVec2,
    kind: OrderTrailKind): bool =
  ## Continues from the last reachable waypoint when a route is partial.
  if not world.map.inGrid(goal): return true
  let start = trailTile(at)
  if not world.map.inGrid(start): return true
  var trail = OrderTrail(kind: kind, points: @[at])
  if start != goal:
    let key = (start, goal)
    if not cache.paths.hasKey(key):
      if cache.rally.searchesLeft == 0: return false
      dec cache.rally.searchesLeft
      cache.paths[key] = world.previewPath(start, goal, cache.owner)
    for i, tile in cache.paths[key]:
      if i == 0 and tile == start: continue
      trail.addPoint(orderPoint(tile) + (if tile == goal: offset else: FixedVec2Zero))
  else:
    trail.addPoint(orderPoint(goal) + offset)
  if trail.points.len > 1:
    at = trail.points[^1]
    trails.add trail
  true

proc buildingApproach(world: World, id: int32, fromTile: Tile2,
    unitId, observer: int32): Tile2 =
  let index = world.buildingIndex(id)
  if index < 0 or not world.entityAlive(id): return NoTile
  let building = world.buildings[index]
  world.approachTile(building.origin, building.footprint, fromTile, unitId, observer)

proc queuedTrailGoal(world: World, unit: Unit, order: UnitOrder,
    fromTile: Tile2, observer: int32): Tile2 =
  case order.kind
  of ActionMove, ActionAttackMove:
    if order.offset.validTileOffset: tile2(order.first, order.second) else: NoTile
  of ActionAttack:
    if not world.entityAlive(order.first): return NoTile
    if order.first.isUnitId:
      let target = world.units[world.unitIndex(order.first)]
      if world.unitVisible(unit.owner, target): target.tile else: NoTile
    else:
      let building = world.buildings[world.buildingIndex(order.first)]
      if world.buildingVisible(unit.owner, building):
        world.buildingApproach(order.first, fromTile, unit.id, observer)
      else: NoTile
  of ActionHarvest:
    if order.second == 0:
      world.buildingApproach(order.first, fromTile, unit.id, observer)
    elif order.first in 0'i32 ..< world.treeWood.len.int32 and
        world.knownTreeWood(observer, order.first) > 0:
      let tree = tile2(order.first mod world.map.side, order.first div world.map.side)
      world.approachTile(tree, (1'i32, 1'i32), fromTile, unit.id, observer)
    else: NoTile
  of ActionDeposit, ActionRepair:
    world.buildingApproach(order.first, fromTile, unit.id, observer)
  of ActionBuild:
    if order.first notin 0'i32 .. BuildableHigh.ord.int32: return NoTile
    let
      origin = tile2(order.second, order.third)
      size = BuildingTable[BuildingKind(order.first)].footprint
    if covers(origin, size, fromTile.x, fromTile.y): fromTile
    else: world.approachTile(origin, size, fromTile, unit.id, observer)
  else:
    NoTile

proc routeInSight(world: World, unit: Unit, observer: int32): bool =
  ## A scout can see the destination while a clearing along the path is
  ## still hidden. Use live waypoints only for fully visible local segments.
  if observer < 0: return true
  if not world.visible(observer, unit.goal): return false
  var previous = unit.tile
  for i in unit.pathIndex.int ..< unit.path.len:
    let next = unit.path[i]
    if tileDistance(previous, next) > unitOf(unit.owner, unit.kind).sightTiles:
      return false
    for y in min(previous.y, next.y) .. max(previous.y, next.y):
      for x in min(previous.x, next.x) .. max(previous.x, next.x):
        if not world.visible(observer, x, y): return false
    previous = next
  true

proc selectedOrderTrails*(cache: var OrderTrailCache, world: World,
    selected: openArray[int32], owner: int32): seq[OrderTrail] =
  ## Uses live waypoints for current orders and cached terrain routes for future legs.
  if world == nil or selected.len == 0 or owner >= world.players.len: return
  let
    treeRevision = world.knownTreeRevision(owner)
    buildingRevision = if owner < 0: 0'u64 else: world.buildingMemoryRevision(owner)
  if cache.world != world or cache.owner != owner or
      cache.revision != world.pathTerrainRevision or cache.treeRevision != treeRevision or
      cache.buildingRevision != buildingRevision or cache.restoreEpoch != world.restoreEpoch or
      cache.tick > world.tick or cache.paths.len + cache.rally.reachable.len > 8192:
    cache = OrderTrailCache(world: world, owner: owner, revision: world.pathTerrainRevision,
      treeRevision: treeRevision, buildingRevision: buildingRevision,
      restoreEpoch: world.restoreEpoch)
  cache.tick = world.tick
  cache.rally.searchesLeft = 24
  var seen: HashSet[int32]
  for id in selected:
    if id in seen: continue
    seen.incl id
    if id.isBuildingId:
      let building = world.productionSite(id)
      if building.owner < 0 or (owner >= 0 and building.owner != owner) or
          building.state == BuildingDying or building.hp <= 0 or
          not building.hasRally or not world.map.inGrid(building.rally):
        continue
      let
        destination = world.trainingExit(building, addr cache.rally)
        spawn = destination.spawn
      if not world.map.inGrid(spawn): continue
      var goal = building.rally
      if destination.mine != NoEntity:
        goal = world.buildingApproach(destination.mine, spawn, NoEntity, owner)
      elif destination.tree >= 0:
        let tree = tile2(destination.tree mod world.map.side, destination.tree div world.map.side)
        goal = world.approachTile(tree, (1'i32, 1'i32), spawn, NoEntity, owner)
      var at = orderPoint(spawn)
      let kind = if building.rallyKind == RallyAttackMove: AttackTrail else: RallyTrail
      discard cache.forecastTrail(result, world, at, goal, FixedVec2Zero, kind)
      continue
    let index = world.unitIndex(id)
    if index < 0: continue
    let unit = world.units[index]
    if unit.hp <= 0 or unit.state == UnitDying or
        (owner >= 0 and unit.owner != owner):
      continue
    var at = unit.body.pos
    if unit.hasGoal and not unit.isInsideBuilding:
      let kind = if unit.attackMove or unit.state == UnitChasing: AttackTrail else: MoveTrail
      if unit.pathGoal == unit.goal and unit.path.len > 0 and
          world.routeInSight(unit, owner):
        var trail = OrderTrail(kind: kind, points: @[at])
        for i in unit.pathIndex.int ..< unit.path.len:
          trail.addPoint(unit.routeWaypoint(i))
        if unit.path[^1] == unit.goal:
          trail.addPoint(orderPoint(unit.goal) + unit.goalOffset)
        if trail.points.len > 1:
          at = trail.points[^1]
          result.add trail
      elif not cache.forecastTrail(result, world, at, unit.goal, unit.goalOffset, kind):
        continue
    if unit.attackMove and (not unit.hasGoal or unit.goal != unit.attackMoveGoal):
      if not cache.forecastTrail(result, world, at, unit.attackMoveGoal,
          unit.attackMoveOffset, AttackTrail): continue
    for order in unit.orderQueue:
      let
        goal = world.queuedTrailGoal(unit, order, trailTile(at), owner)
        kind = if order.kind in {ActionAttack, ActionAttackMove}: AttackTrail else: MoveTrail
        offset = if order.kind in {ActionMove, ActionAttackMove}: order.offset else: FixedVec2Zero
      if not cache.forecastTrail(result, world, at, goal, offset, kind): break

proc selectedOrderMarkers*(world: World, selected: openArray[int32],
    owner: int32): seq[OrderMarker] =
  ## Lists active and queued movement destinations without changing orders.
  if world == nil: return
  var seen: HashSet[tuple[x, y: int32, attack: bool]]
  template addMarker(targetX, targetY: int32, offsetValue: FixedVec2,
      isAttack: bool) =
    block:
      let
        x = targetX
        y = targetY
        offset = offsetValue
      if world.map.inGrid(x, y) and offset.validTileOffset:
        let
          marker = OrderMarker(position: fixedVec2(
            fixed(x) + FixedHalf, fixed(y) + FixedHalf) + offset,
            attack: isAttack)
          key = (int32(marker.position.x), int32(marker.position.y),
            marker.attack)
        if key notin seen:
          seen.incl key
          result.add marker
  template addRepairMarker(id: int32) =
    block:
      let buildingIndex = world.buildingIndex(id)
      if buildingIndex >= 0:
        let building = world.buildings[buildingIndex]
        if building.hp > 0 and building.state == BuildingComplete:
          addMarker(building.origin.x.int32 + building.footprint.width div 2,
            building.origin.y.int32 + building.footprint.depth div 2,
            fixedVec2(
              (if building.footprint.width mod 2 == 0: -FixedHalf else: FixedZero),
              (if building.footprint.depth mod 2 == 0: -FixedHalf else: FixedZero)),
            false)
  for id in selected:
    let index = world.unitIndex(id)
    if index < 0 or index >= world.units.len: continue
    let unit = world.units[index]
    if unit.hp <= 0 or unit.state == UnitDying or unit.state.isInsideBuilding or
        (owner >= 0 and unit.owner != owner):
      continue
    if unit.groundAttack:
      let
        target = tile2(whole(unit.groundAttackPoint.x), whole(unit.groundAttackPoint.y))
        offset = unit.groundAttackPoint - orderPoint(target)
      addMarker(target.x.int32, target.y.int32, offset, true)
    elif unit.attackMove:
      addMarker(unit.attackMoveGoal.x.int32, unit.attackMoveGoal.y.int32,
        unit.attackMoveOffset, true)
    elif unit.state == UnitMoving and unit.hasGoal and not unit.autoAttacking:
      addMarker(unit.goal.x.int32, unit.goal.y.int32, unit.goalOffset, false)
    elif unit.state in {UnitToRepair, UnitRepairing}:
      addRepairMarker(unit.targetId)
    for order in unit.orderQueue:
      if order.kind in {ActionMove, ActionAttackMove, ActionAttackGround}:
        addMarker(order.first, order.second, order.offset,
          order.kind in {ActionAttackMove, ActionAttackGround})
      elif order.kind == ActionRepair:
        addRepairMarker(order.first)

proc plannedBuildMarkers*(world: World, viewer: int32): seq[BuildMarker] =
  ## Plans remain visible to their owner's shared-vision team after deselection.
  if world == nil: return
  var seen: HashSet[tuple[owner: int32, kind: BuildingKind, x, y: int32]]
  for unit in world.units:
    if unit.kind != PeonUnit or unit.hp <= 0 or unit.state == UnitDying or
        (viewer >= 0 and unit.owner != viewer and
          not world.diplomacy.sharesVision(viewer, unit.owner)):
      continue
    for order in unit.plannedBuilds():
      if order.first notin 0'i32 .. BuildableHigh.ord.int32 or
          order.offset != FixedVec2Zero:
        continue
      let
        kind = BuildingKind(order.first)
        size = BuildingTable[kind].footprint
        x = order.second
        y = order.third
      if x < 0 or y < 0 or x > world.map.side - size.width or
          y > world.map.side - size.depth:
        continue
      # A queued request to resume an owned foundation already has a model.
      let site = world.buildingIndex(world.blocker[world.map.tileIndex(x, y)])
      if site >= 0:
        let building = world.buildings[site]
        if building.owner == unit.owner and building.kind == kind and
            building.origin == tile2(x, y):
          continue
      let key = (unit.owner, kind, x, y)
      if key notin seen:
        seen.incl key
        result.add BuildMarker(owner: unit.owner, kind: kind,
          origin: tile2(x, y), paid: order.buildPaid, buildId: order.buildId)
