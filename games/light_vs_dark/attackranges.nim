## Selection-only attack coverage in map tile coordinates.
import std/[algorithm, math]
import fixxy, vmath, content, maps, rendervisibility, sim

const
  AttackRangeDotCount* = 64
  FullTurn = TAU.float32

type
  RangeShape = object
    low, high, center: Vec2
    radius: float32
      ## Zero for the Bomber's tile-aligned rectangle.
  RangeInterval = tuple[first, last: float32]
  RangeEdge = object
    origin, direction: Vec2
    radius: float32
    span: RangeInterval
      ## Tile coordinates for lines and angles in radians for arcs.

proc rectEdges(edges: var seq[RangeEdge], ranges: openArray[RangeShape], i: int) =
  ## Subtract intervals covered by another weapon from each edge of the box.
  let bounds = ranges[i]
  var covered: seq[RangeInterval]
  for axis in 0 .. 1:
    let
      along = 1 - axis
      first = bounds.low[along]
      last = bounds.high[along]
    for lower in [true, false]:
      let coordinate = if lower: bounds.low[axis] else: bounds.high[axis]
      covered.setLen(0)
      for j, other in ranges:
        if j == i: continue
        var low = other.low[along]
        var high = other.high[along]
        if other.radius > 0:
          let
            offset = coordinate - other.center[axis]
            squared = other.radius * other.radius - offset * offset
          if squared <= 0: continue
          let half = sqrt(squared)
          low = other.center[along] - half
          high = other.center[along] + half
        else:
          # Also remove seams where two rectangles touch and deduplicate
          # exterior edges that coincide with an earlier rectangle's edge.
          let hides =
            if lower:
              other.high[axis] >= coordinate and
                (other.low[axis] < coordinate or
                  (j < i and other.low[axis] == coordinate))
            else:
              other.low[axis] <= coordinate and
                (other.high[axis] > coordinate or
                  (j < i and other.high[axis] == coordinate))
          if not hides: continue
        let overlap = (max(first, low), min(last, high))
        if overlap[0] < overlap[1]: covered.add overlap
      covered.sort()
      let
        origin = if axis == 0: vec2(coordinate, 0) else: vec2(0, coordinate)
        direction = if axis == 0: vec2(0, 1) else: vec2(1, 0)
      var cursor = first
      for overlap in covered:
        if cursor < overlap.first:
          edges.add RangeEdge(origin: origin, direction: direction, span: (cursor, overlap.first))
        cursor = max(cursor, overlap.last)
      if cursor < last:
        edges.add RangeEdge(origin: origin, direction: direction, span: (cursor, last))

proc addAngle(cuts: var seq[float32], angle: float32) =
  cuts.add if angle < 0: angle + FullTurn
    elif angle >= FullTurn: angle - FullTurn
    else: angle

proc cutAtRect(cuts: var seq[float32], circle, rect: RangeShape) =
  ## Split at crossings with the four lines through the rectangle's sides.
  for axis in 0 .. 1:
    let direction = axis.float32 * PI.float32 / 2
    for coordinate in [rect.low[axis], rect.high[axis]]:
      let along = (coordinate - circle.center[axis]) / circle.radius
      if abs(along) > 1: continue
      let angle = arccos(along)
      cuts.addAngle(direction - angle)
      cuts.addAngle(direction + angle)

proc arcEdges(edges: var seq[RangeEdge], ranges: openArray[RangeShape], i: int,
    playable: RangeShape) =
  ## Split a tower's circle into arcs with uniform coverage, then keep the visible arcs.
  let circle = ranges[i]
  var
    cuts = @[0'f32, FullTurn]
    neighbors: seq[RangeShape]
  cuts.cutAtRect(circle, playable)
  for j, other in ranges:
    if j == i or other.low.x > circle.high.x or other.high.x < circle.low.x or
        other.low.y > circle.high.y or other.high.y < circle.low.y:
      continue
    neighbors.add other
    if other.radius == 0:
      cuts.cutAtRect(circle, other)
    else:
      let
        delta = other.center - circle.center
        gap = length(delta)
      if gap == 0: continue
      let along = (circle.radius * circle.radius + gap * gap - other.radius * other.radius) /
        (2 * circle.radius * gap)
      if abs(along) > 1: continue
      let
        facing = arctan2(delta.y, delta.x)
        angle = arccos(along)
      cuts.addAngle(facing - angle)
      cuts.addAngle(facing + angle)
  cuts.sort()
  for s in 1 ..< cuts.len:
    let
      (first, last) = (cuts[s - 1], cuts[s])
      angle = (first + last) / 2
      point = circle.center + vec2(cos(angle), sin(angle)) * circle.radius
    if first == last or point.x < playable.low.x or point.x > playable.high.x or
        point.y < playable.low.y or point.y > playable.high.y:
      continue
    var covered = false
    for other in neighbors:
      if other.radius > 0:
        covered = lengthSq(point - other.center) < other.radius * other.radius - 0.0001'f32
      else:
        covered = point.x > other.low.x and point.x < other.high.x and
          point.y > other.low.y and point.y < other.high.y
      if covered: break
    if not covered:
      edges.add RangeEdge(origin: circle.center, radius: circle.radius, span: (first, last))

proc edgeScale(edge: RangeEdge): float32 =
  if edge.radius > 0: edge.radius else: 1'f32

proc edgeLength(edge: RangeEdge): float32 =
  (edge.span.last - edge.span.first) * edge.edgeScale

proc selectedAttackRangeDots*(world: World, selected: openArray[int32],
    viewMode: int32): seq[Vec2] =
  ## Share one dot budget across exposed rectangle edges and tower arcs.
  let playable = RangeShape(low: vec2(0, world.map.topRow.float32),
    high: vec2(world.map.side.float32, (world.map.topRow + world.map.height).float32))
  var ranges: seq[RangeShape]
  for id in selected:
    var shape: RangeShape
    if id.isUnitId:
      let index = world.unitIndex(id)
      if index < 0: continue
      let unit = world.units[index]
      if unit.kind != CatapultUnit or unit.hp <= 0 or unit.state == UnitDying or
          not world.renderUnitVisible(viewMode, unit): continue
      let
        tile = vec2(unit.tile.x.float32, unit.tile.y.float32)
        reach = unitOf(unit.owner, unit.kind).rangeTiles.float32
      shape.low = max(playable.low, tile - vec2(reach))
      shape.high = min(playable.high, tile + vec2(reach + 1))
    elif id.isBuildingId:
      let index = world.buildingIndex(id)
      if index < 0: continue
      let tower = world.buildings[index]
      if tower.kind != TowerBuilding or tower.hp <= 0 or
          tower.state != BuildingComplete or tower.towerUpgrade == NoTowerUpgrade or
          not world.renderBuildingVisible(viewMode, tower): continue
      let (center, radius) = tower.towerAttackCircle
      let
        at = vec2(center.x.toFloat32, center.y.toFloat32)
        reach = radius.toFloat32
      shape = RangeShape(low: at - vec2(reach), high: at + vec2(reach),
        center: at, radius: reach)
    else:
      continue
    if shape notin ranges: ranges.add shape

  var edges: seq[RangeEdge]
  for i, shape in ranges:
    if shape.radius > 0: edges.arcEdges(ranges, i, playable)
    else: edges.rectEdges(ranges, i)
  if edges.len == 0: return
  var perimeter = 0'f32
  for edge in edges: perimeter += edge.edgeLength
  let step = perimeter / AttackRangeDotCount.float32
  var
    index = 0
    walked = 0'f32
  for dot in 0 ..< AttackRangeDotCount:
    let distance = (dot.float32 + 0.5'f32) * step
    while distance >= walked + edges[index].edgeLength:
      walked += edges[index].edgeLength
      inc index
    let
      edge = edges[index]
      along = edge.span.first + (distance - walked) / edge.edgeScale
    result.add edge.origin +
      (if edge.radius > 0: vec2(cos(along), sin(along)) * edge.radius
       else: edge.direction * along)
