## Curved formation geometry and input state, independent of graphics.
import std/[math, algorithm, sets, tables]
import fixxy
import content, controls, maps, sim

const
  FormationSpacing = 0.85
  MaxDragFormationRows = 6
  SlotPadding = 0.13'fx

type LineDestination* = object
  unitId*: int32
  tile*: Tile2
  offset*: FixedVec2

type LinePoint* = object
  ## Absolute tile-space body coordinates; tile (x,y) is centred at x+.5,y+.5.
  x*, y*: float64

proc linePoint*(x, y: SomeNumber): LinePoint =
  LinePoint(x: x.float64, y: y.float64)

proc distanceSquared(a, b: LinePoint): float64 =
  (a.x-b.x)*(a.x-b.x) + (a.y-b.y)*(a.y-b.y)

proc sampleLine*(stroke: openArray[LinePoint], count: int): seq[LinePoint] =
  ## Uniform arc-length samples, including endpoints (one unit uses midpoint).
  if count <= 0 or stroke.len == 0: return
  var lengths = newSeq[float64](stroke.len)
  for i in 1 ..< stroke.len:
    lengths[i] = lengths[i-1] + sqrt(distanceSquared(stroke[i-1], stroke[i]))
  var segment = 1
  for i in 0 ..< count:
    let at = lengths[^1] * (if count == 1: 0.5 else: i.float64/(count-1).float64)
    while segment < stroke.len-1 and lengths[segment] < at: inc segment
    if stroke.len == 1 or lengths[^1] <= 1e-9:
      result.add stroke[0]
    else:
      let span = lengths[segment] - lengths[segment-1]
      let t = if span <= 1e-9: 0.0 else: (at-lengths[segment-1])/span
      result.add linePoint(stroke[segment-1].x + t*(stroke[segment].x-stroke[segment-1].x),
        stroke[segment-1].y + t*(stroke[segment].y-stroke[segment-1].y))

proc destinationPosition*(target: LineDestination): FixedVec2 =
  ## Returns the exact fixed-point point sent through movement commands.
  fixedVec2(fixed(target.tile.x.int32) + FixedHalf,
    fixed(target.tile.y.int32) + FixedHalf) + target.offset

proc destinationPoint*(target: LineDestination): LinePoint =
  ## Converts a committed destination to preview coordinates.
  let position = target.destinationPosition()
  linePoint(toFloat64(position.x), toFloat64(position.y))

proc offsetInTile(point: LinePoint, tile: Tile2): FixedVec2 =
  ## Rounds to fixed point and keeps the point inside its containing tile.
  let upper = FixedHalf - Fixed(1)
  fixedVec2(
    clamp(toFixed(clamp(point.x - tile.x.float64 - 0.5, -0.5, 0.5)),
      -FixedHalf, upper),
    clamp(toFixed(clamp(point.y - tile.y.float64 - 0.5, -0.5, 0.5)),
      -FixedHalf, upper))

proc groundDestination*(point: LinePoint, side: int32): LineDestination =
  ## Splits an absolute ground click into a tile and a fractional offset.
  let tile = tile2(floor(clamp(point.x, 0.0, (side - 1).float64)).int32,
    floor(clamp(point.y, 0.0, (side - 1).float64)).int32)
  LineDestination(tile: tile, offset: point.offsetInTile(tile))

proc formationColumns(length: float64): int =
  ## Counts the slots across a stroke at formation spacing.
  floor(length / FormationSpacing).int + 1

proc formationSamples(stroke: openArray[LinePoint], count: int): seq[LinePoint] =
  ## Adds parallel rows when the stroke cannot hold one body-spaced row.
  if count <= 0 or stroke.len == 0: return
  var lengths = newSeq[float64](stroke.len)
  for i in 1 ..< stroke.len:
    lengths[i] = lengths[i-1] + sqrt(distanceSquared(stroke[i-1], stroke[i]))
  let length = lengths[^1]
  if length <= 1e-9 or length >= (count-1).float64 * FormationSpacing:
    return sampleLine(stroke, count)
  let columns = formationColumns(length)
  var row = 0
  while result.len < count:
    let
      rowCount = min(columns, count - result.len)
      samples = sampleLine(stroke, rowCount)
      depth = ((row + 1) div 2).float64 * FormationSpacing *
        (if row mod 2 == 1: 1.0 else: -1.0)
    var segment = 1
    for i, sample in samples:
      let at = length * (if rowCount == 1: 0.5 else: i.float64/(rowCount-1).float64)
      while segment < stroke.len-1 and
          (lengths[segment] < at or lengths[segment] == lengths[segment-1]):
        inc segment
      while segment > 1 and lengths[segment] == lengths[segment-1]:
        dec segment
      let
        dx = stroke[segment].x - stroke[segment-1].x
        dy = stroke[segment].y - stroke[segment-1].y
        span = lengths[segment] - lengths[segment-1]
      result.add linePoint(sample.x - dy / span * depth,
        sample.y + dx / span * depth)
    inc row

proc eligibleLineUnits*(world: World, player: int32,
    selected: openArray[int32]): seq[int32] =
  if world == nil or player < 0 or player >= world.players.len: return
  var seen: HashSet[int32]
  for id in selected:
    let index = world.unitIndex(id)
    if index < 0: continue
    let unit = world.units[index]
    if unit.owner == player and unit.hp > 0 and
        unit.state != UnitDying and not unit.state.isInsideBuilding and
        not seen.containsOrIncl(id):
      result.add id
  result.sort()

proc unitPoint(world: World, id: int32): LinePoint =
  let pos = world.units[world.unitIndex(id)].body.pos
  linePoint(int32(pos.x).float64/65536, int32(pos.y).float64/65536)

type LinePlanWork* = object
  ## Deterministic operation counts for performance regression tests.
  slotCells*, connectivityCells*, validationCells*, assignmentPairs*: int
  connectivityBuilds*: int

var lastLinePlanWork*: LinePlanWork

type SlotBody = object
  position: FixedVec2
  radius: Fixed

type LineConnectivity = object
  ## Gesture-owned: never retains another match or leaks across gestures.
  world: World
  side: int
  open: seq[bool]
  solid: HashSet[int]
  occupants: seq[SlotBody]
  selected: seq[int32]
  labels, queue: seq[int]

proc refresh(cache: var LineConnectivity, world: World, ids: seq[int32]): bool =
  ## Compare exact openness, occupants and eligible units so changes invalidate
  ## the preview even without a simulation tick or pointer movement.
  let side = world.map.side.int
  var
    solid = initHashSet[int]()
    occupants: seq[SlotBody]
  let selected = ids.toHashSet()
  let owner = if ids.len > 0: world.units[world.unitIndex(ids[0])].owner else: -1
  for unit in world.units:
    if unit.state != UnitDying and not unit.state.isInsideBuilding and
        unit.hp > 0 and
        unit.id notin selected and world.map.inGrid(unit.tile):
      let cell = world.map.tileIndex(unit.tile).int
      occupants.add SlotBody(position: unit.body.pos, radius: unit.body.radius)
      # Friendlies can yield along a route. Foreign bodies block its tile.
      if unit.owner != owner: solid.incl cell
  result = cache.world != world or cache.side != side or
    cache.solid != solid or cache.selected != ids
  let occupantsMoved = cache.occupants != occupants
  cache.occupants = move(occupants)
  if cache.open.len != side*side:
    cache.open = newSeq[bool](side*side)
    result = true
  for cell in 0 ..< cache.open.len:
    inc lastLinePlanWork.validationCells
    let isOpen = world.map.passable[cell] == 1 and world.blocker[cell] == 0
    if cache.open[cell] != isOpen:
      cache.open[cell] = isOpen
      result = true
  if not result: return occupantsMoved
  cache.world = world
  cache.side = side
  cache.solid = move(solid)
  cache.selected = ids
  cache.labels.setLen(side*side)
  inc lastLinePlanWork.connectivityBuilds
  for cell in 0 ..< cache.labels.len:
    inc lastLinePlanWork.connectivityCells
    cache.labels[cell] = if cache.open[cell] and cell notin cache.solid: 0 else: -1
  var component = 0
  for index in 0 ..< cache.labels.len:
    inc lastLinePlanWork.connectivityCells
    if cache.labels[index] != 0: continue
    inc component
    cache.queue.setLen(0)
    cache.queue.add index
    cache.labels[index] = component
    var cursor = 0
    while cursor < cache.queue.len:
      let cell = cache.queue[cursor]
      inc lastLinePlanWork.connectivityCells
      inc cursor
      let x = cell mod side
      let y = cell div side
      for delta in [(-1,0), (1,0), (0,-1), (0,1)]:
        let nx = x + delta[0]
        let ny = y + delta[1]
        if nx >= 0 and ny >= 0 and nx < side and ny < side:
          let next = ny*side+nx
          if cache.labels[next] == 0:
            cache.labels[next] = component
            cache.queue.add next

proc reserve(slots: var Table[int, seq[SlotBody]], side: int, body: SlotBody) =
  ## Indexes body centers for local clearance checks across tile boundaries.
  let cell = whole(body.position.y).int * side + whole(body.position.x).int
  slots.mgetOrPut(cell, @[]).add body

proc slotClear(slots: Table[int, seq[SlotBody]], side: int,
    target: LineDestination, radius: Fixed): bool =
  ## Takes the moving body's radius and the neighbor's radius into account.
  let point = target.destinationPosition()
  for y in max(0, target.tile.y.int - 1) .. min(side - 1, target.tile.y.int + 1):
    for x in max(0, target.tile.x.int - 1) .. min(side - 1, target.tile.x.int + 1):
      for body in slots.getOrDefault(y * side + x):
        let reach = int64(radius + body.radius + SlotPadding)
        if lengthSquared(point - body.position) < reach * reach:
          return false
  true

proc nearestSlot(cache: LineConnectivity, component: int, sample: LinePoint,
    slots: Table[int, seq[SlotBody]], unit: Unit): LineDestination =
  ## Searches nearby reachable tiles for a body-sized point along the stroke.
  let side = cache.side
  let cx = floor(clamp(sample.x, 0.0, (side-1).float64)).int
  let cy = floor(clamp(sample.y, 0.0, (side-1).float64)).int
  var best = LineDestination(tile: NoTile)
  var bestDistance = Inf
  var bestCell = int.high
  proc consider(tile: Tile2, cell: int, offset: FixedVec2): bool =
    ## Fits the point to static terrain using the simulation's own clearance.
    let target = LineDestination(unitId: unit.id, tile: tile,
      offset: cache.world.legalGoalOffset(unit, tile, offset))
    if not slots.slotClear(side, target, unit.body.radius):
      return false
    let cost = distanceSquared(target.destinationPoint(), sample)
    if cost < bestDistance or (cost == bestDistance and cell < bestCell):
      best = target
      bestCell = cell
      bestDistance = cost
    true
  template examine(x, y: int) =
    let cell = y*side+x
    inc lastLinePlanWork.slotCells
    if cache.labels[cell] == component:
      let tile = tile2(x.int32, y.int32)
      if not consider(tile, cell, sample.offsetInTile(tile)):
        # Try alternatives inside this tile before moving the slot farther out.
        const Edges = [-0.25'fx, 0'fx, 0.25'fx]
        for dx in Edges:
          for dy in Edges:
            discard consider(tile, cell, fixedVec2(dx, dy))
  for radius in 0 .. max(max(cx, side-1-cx), max(cy, side-1-cy)):
    let left = cx-radius
    let right = cx+radius
    let top = cy-radius
    let bottom = cy+radius
    for x in max(0,left) .. min(side-1,right):
      if top >= 0: examine(x, top)
      if bottom < side and bottom != top: examine(x, bottom)
    for y in max(0,top+1) .. min(side-1,bottom-1):
      if left >= 0: examine(left, y)
      if right < side and right != left: examine(right, y)
    # Lower bound for every unvisited cell: it lies beyond one of these edges.
    var outsideDistance = Inf
    if left > 0: outsideDistance = min(outsideDistance, sample.x - left.float64)
    if right < side-1: outsideDistance = min(outsideDistance, right.float64 + 1 - sample.x)
    if top > 0: outsideDistance = min(outsideDistance, sample.y - top.float64)
    if bottom < side-1: outsideDistance = min(outsideDistance, bottom.float64 + 1 - sample.y)
    if best.tile != NoTile and bestDistance < outsideDistance*outsideDistance: break
  best

proc planLineMove(world: World, ids: seq[int32],
    stroke: openArray[LinePoint], cache: var LineConnectivity,
    refreshed = false): seq[LineDestination] =
  ## Fits all units in rows, then chooses distinct reachable points.
  if not refreshed: lastLinePlanWork = LinePlanWork()
  let samples = formationSamples(stroke, ids.len)
  if samples.len == 0: return
  let side = world.map.side.int
  if not refreshed: discard cache.refresh(world, ids)
  # Deterministic pair-exchange assignment minimizes total travel length;
  # crossing straight segments can be uncrossed by a cheaper swap.
  var assignment = newSeq[int](ids.len)
  for i in 0 ..< ids.len: assignment[i] = i
  for pass in 0 ..< ids.len:
    var changed = false
    for i in 0 ..< ids.len:
      for j in i+1 ..< ids.len:
        inc lastLinePlanWork.assignmentPairs
        let a = world.unitPoint(ids[i])
        let b = world.unitPoint(ids[j])
        let oldCost = sqrt(distanceSquared(a, samples[assignment[i]])) +
          sqrt(distanceSquared(b, samples[assignment[j]]))
        let newCost = sqrt(distanceSquared(a, samples[assignment[j]])) +
          sqrt(distanceSquared(b, samples[assignment[i]]))
        if newCost + 1e-8 < oldCost:
          swap(assignment[i], assignment[j])
          changed = true
    if not changed: break
  var slots = initTable[int, seq[SlotBody]]()
  for body in cache.occupants:
    slots.reserve(side, body)
  for i, id in ids:
    let unit = world.units[world.unitIndex(id)]
    let origin = world.map.tileIndex(unit.tile.x.int32, unit.tile.y.int32).int
    if cache.labels[origin] <= 0: continue
    let sample = samples[assignment[i]]
    let target = cache.nearestSlot(cache.labels[origin], sample, slots, unit)
    if target.tile == NoTile: continue
    slots.reserve(side, SlotBody(position: target.destinationPosition(),
      radius: unit.body.radius))
    result.add target

proc planLineMove*(world: World, player: int32, selected: openArray[int32],
    stroke: openArray[LinePoint]): seq[LineDestination] =
  var cache: LineConnectivity
  world.planLineMove(world.eligibleLineUnits(player, selected), stroke, cache)

type
  LineRelease* = enum
    LineCancelled, LineClick, LineCommitted
  LineGesture* = object
    active*, dragging*, attackMove*, pointMove*: bool
    player*: int32
    selection*: seq[int32]
    stroke*: seq[LinePoint]
    targets*: seq[LineDestination]
    press*: LinePoint
    world: World
    connectivity: LineConnectivity

const
  LineDragPixels* = 12.0
  LineDragTiles = 1.0

proc cancelLine*(gesture: var LineGesture) =
  gesture = LineGesture()

proc selectionKey(selected: openArray[int32]): seq[int32] =
  result = @selected
  result.sort()

proc beginLine*(gesture: var LineGesture, world: World, player: int32,
    selected: openArray[int32], ground, screen: LinePoint, attackMove = false) =
  gesture = LineGesture(active: world != nil, world: world, player: player,
    selection: selectionKey(selected), stroke: @[ground], press: screen,
    attackMove: attackMove)

proc validGesture(gesture: LineGesture, world: World, selected: openArray[int32]): bool =
  gesture.active and gesture.world == world and
    world.matchesOrderSelection(gesture.selection, selectionKey(selected))

proc fitsDragFormation(stroke: openArray[LinePoint], count: int): bool =
  ## Applies the same column spacing as the formation planner.
  var length = 0.0
  for i in 1 ..< stroke.len:
    length += sqrt(distanceSquared(stroke[i - 1], stroke[i]))
  count <= MaxDragFormationRows * formationColumns(length)

proc updateLine*(gesture: var LineGesture, world: World, selected: openArray[int32],
    ground, screen: LinePoint) =
  if not gesture.validGesture(world, selected):
    gesture.cancelLine()
    return
  # Accidental mouse motion and strokes shorter than one tile are point orders.
  # Once a line is visible, keep it active while the player draws a curve.
  if not gesture.dragging and
      distanceSquared(gesture.press, screen) >= LineDragPixels * LineDragPixels and
      distanceSquared(gesture.stroke[0], ground) >= LineDragTiles * LineDragTiles:
    gesture.dragging = true
  let moved = distanceSquared(gesture.stroke[^1], ground) > 1e-8
  if moved:
    gesture.stroke.add ground
    # Bound pointer-history work without converting a curve into its chord.
    if gesture.stroke.len > 2048:
      var reduced: seq[LinePoint]
      for i in countup(0, gesture.stroke.high, 2): reduced.add gesture.stroke[i]
      reduced.add gesture.stroke[^1]
      gesture.stroke = reduced
  if not gesture.dragging:
    return
  lastLinePlanWork = LinePlanWork()
  let ids = world.eligibleLineUnits(gesture.player, selected)
  let wasPoint = gesture.pointMove
  gesture.pointMove = not gesture.stroke.fitsDragFormation(ids.len)
  if gesture.pointMove:
    # Skip assignment and reachability entirely for a shared destination.
    gesture.targets = @[groundDestination(ground, world.map.side)]
  elif moved or wasPoint or gesture.targets.len == 0:
    gesture.targets = world.planLineMove(ids, gesture.stroke, gesture.connectivity)
  elif gesture.connectivity.refresh(world, ids):
    gesture.targets = world.planLineMove(ids, gesture.stroke,
      gesture.connectivity, refreshed = true)

proc targetsReachable(gesture: var LineGesture, world: World): bool =
  ## Validate, but never reassign, the displayed snapshot at release. A newly
  ## blocked route cancels instead of committing stale destinations or unseen ones.
  let ids = world.eligibleLineUnits(gesture.player, gesture.selection)
  var assigned = initHashSet[int32]()
  lastLinePlanWork = LinePlanWork()
  discard gesture.connectivity.refresh(world, ids)
  let side = gesture.connectivity.side
  var slots = initTable[int, seq[SlotBody]]()
  for body in gesture.connectivity.occupants:
    slots.reserve(side, body)
  for target in gesture.targets:
    if target.unitId notin ids: continue # Dispatch already skips ineligible units.
    if target.unitId in assigned: return false
    assigned.incl target.unitId
    let unit = world.units[world.unitIndex(target.unitId)]
    if not world.map.inGrid(unit.tile) or not world.map.inGrid(target.tile): return false
    let origin = world.map.tileIndex(unit.tile).int
    let destination = world.map.tileIndex(target.tile).int
    if gesture.connectivity.labels[origin] <= 0 or
        gesture.connectivity.labels[origin] != gesture.connectivity.labels[destination] or
        world.legalGoalOffset(unit, target.tile, target.offset) != target.offset or
        not slots.slotClear(side, target, unit.body.radius):
      return false
    slots.reserve(side, SlotBody(position: target.destinationPosition(),
      radius: unit.body.radius))
  assigned.len == ids.len

proc queueLineDestination(player, unitId: int32, target: LineDestination,
    attackMove, append: bool) =
  ## Sends an exact destination through the ordinary move command queue.
  let (x, y) = (target.tile.x.int32, target.tile.y.int32)
  if attackMove:
    queueAttackMove(player, unitId, x, y, append = append, offset = target.offset)
  else:
    queueMove(player, unitId, x, y, append = append, offset = target.offset)

proc queueLineTargets*(world: World, player: int32,
    targets: openArray[LineDestination], attackMove = false, append = false): int =
  ## Dispatches the chosen movement order to every eligible formation member.
  for target in targets:
    if world.eligibleLineUnits(player, [target.unitId]).len == 0: continue
    queueLineDestination(player, target.unitId, target, attackMove, append)
    inc result

proc releaseLine*(gesture: var LineGesture, world: World,
    selected: openArray[int32], inside = true, append = false): LineRelease =
  ## Never resample here: the displayed target snapshot is the committed one.
  ## Off-window release cancels; caller routes LineClick to contextual orders.
  result = LineCancelled
  if inside and gesture.validGesture(world, selected):
    if not gesture.dragging:
      result = LineClick
    elif gesture.pointMove:
      let target = gesture.targets[0]
      if world.terrainOpen(target.tile.x.int32, target.tile.y.int32):
        for id in world.eligibleLineUnits(gesture.player, selected):
          queueLineDestination(gesture.player, id, target, gesture.attackMove, append)
          result = LineCommitted
    elif gesture.targetsReachable(world) and
        world.queueLineTargets(gesture.player, gesture.targets,
        gesture.attackMove, append) > 0:
      result = LineCommitted
  gesture.cancelLine()
