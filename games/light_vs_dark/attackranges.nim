## Selection-only attack coverage in map tile coordinates.
import std/[algorithm, math]
import fixxy, vmath, content, maps, rendervisibility, sim

const
  AttackRangeDotCount* = 64
  FullTurn = TAU.float32

type
  RangeCircle = object
    center: Vec2
    radius: float32
  RangeArc = object
    circle: RangeCircle
    first, last: float32

proc pointAt(circle: RangeCircle, angle: float32): Vec2 =
  circle.center + vec2(cos(angle), sin(angle)) * circle.radius

proc addAngle(cuts: var seq[float32], angle: float32) =
  cuts.add if angle < 0: angle + FullTurn
    elif angle >= FullTurn: angle - FullTurn
    else: angle

proc exposedArcs(arcs: var seq[RangeArc], ranges: openArray[RangeCircle], i: int,
    low, high: Vec2) =
  ## Split at map boundaries and circle intersections, then keep exposed arcs.
  let circle = ranges[i]
  var
    cuts = @[0'f32, FullTurn]
    neighbors: seq[RangeCircle]
  for axis in 0 .. 1:
    let direction = axis.float32 * PI.float32 / 2
    for coordinate in [low[axis], high[axis]]:
      let along = (coordinate - circle.center[axis]) / circle.radius
      if abs(along) > 1: continue
      let angle = arccos(along)
      cuts.addAngle(direction - angle)
      cuts.addAngle(direction + angle)
  for j, other in ranges:
    if j == i: continue
    let
      delta = other.center - circle.center
      gap = length(delta)
    if gap > circle.radius + other.radius: continue
    if gap + circle.radius <= other.radius: return
    if gap + other.radius <= circle.radius: continue
    neighbors.add other
    let
      along = (circle.radius * circle.radius + gap * gap - other.radius * other.radius) /
        (2 * circle.radius * gap)
      facing = arctan2(delta.y, delta.x)
      angle = arccos(clamp(along, -1'f32, 1'f32))
    cuts.addAngle(facing - angle)
    cuts.addAngle(facing + angle)
  cuts.sort()
  for s in 1 ..< cuts.len:
    let
      (first, last) = (cuts[s - 1], cuts[s])
      point = circle.pointAt((first + last) / 2)
    if first == last or point.x < low.x or point.x > high.x or
        point.y < low.y or point.y > high.y:
      continue
    var covered = false
    for other in neighbors:
      if lengthSq(point - other.center) < other.radius * other.radius - 0.0001'f32:
        covered = true
        break
    if not covered:
      arcs.add RangeArc(circle: circle, first: first, last: last)

proc arcLength(arc: RangeArc): float32 =
  (arc.last - arc.first) * arc.circle.radius

proc selectedAttackRangeDots*(world: World, selected: openArray[int32],
    viewMode: int32): seq[Vec2] =
  ## Share one dot budget across all visible selected ranged weapons.
  var ranges: seq[RangeCircle]
  for id in selected:
    var circle: RangeCircle
    if id.isUnitId:
      let index = world.unitIndex(id)
      if index < 0: continue
      let unit = world.units[index]
      if unit.hp <= 0 or unit.state == UnitDying or
          not world.renderUnitVisible(viewMode, unit): continue
      let reach = unitOf(unit.owner, unit.kind).rangeTiles
      if reach <= 1: continue
      circle = RangeCircle(
        center: vec2(unit.body.pos.x.toFloat32, unit.body.pos.y.toFloat32),
        radius: rangedUnitRadius(reach).toFloat32)
    elif id.isBuildingId:
      let index = world.buildingIndex(id)
      if index < 0: continue
      let tower = world.buildings[index]
      if tower.kind != TowerBuilding or tower.hp <= 0 or
          tower.state != BuildingComplete or tower.towerUpgrade == NoTowerUpgrade or
          not world.renderBuildingVisible(viewMode, tower): continue
      let (center, radius) = tower.towerAttackCircle
      circle = RangeCircle(center: vec2(center.x.toFloat32, center.y.toFloat32),
        radius: radius.toFloat32)
    else:
      continue
    if circle notin ranges: ranges.add circle

  let
    low = vec2(0, world.map.topRow.float32)
    high = vec2(world.map.side.float32, (world.map.topRow + world.map.height).float32)
  var arcs: seq[RangeArc]
  for i in 0 ..< ranges.len:
    arcs.exposedArcs(ranges, i, low, high)
  if arcs.len == 0: return
  var perimeter = 0'f32
  for arc in arcs: perimeter += arc.arcLength
  let step = perimeter / AttackRangeDotCount.float32
  var
    index = 0
    walked = 0'f32
  for dot in 0 ..< AttackRangeDotCount:
    let distance = (dot.float32 + 0.5'f32) * step
    while distance >= walked + arcs[index].arcLength:
      walked += arcs[index].arcLength
      inc index
    let arc = arcs[index]
    result.add arc.circle.pointAt(arc.first + (distance - walked) / arc.circle.radius)
