## Selection-only attack coverage in map tile coordinates.
import std/math
import fixxy, vmath, content, maps, rendervisibility, sim

const
  DotSpacing = 1'f32
  FullTurn = TAU.float32

type
  RangeCircle = object
    center: Vec2
    radius: float32
proc addCircleDots(dots: var seq[Vec2], ranges: openArray[RangeCircle], i: int,
    low, high: Vec2) =
  ## Keep a fixed phase for this circle, even when neighboring ranges overlap.
  let circle = ranges[i]
  var neighbors: seq[RangeCircle]
  for j, other in ranges:
    if j == i: continue
    let gap = length(other.center - circle.center)
    if gap + circle.radius <= other.radius: return
    if gap < circle.radius + other.radius and gap + other.radius > circle.radius:
      neighbors.add other

  let
    dotCount = max(1, round(FullTurn * circle.radius / DotSpacing).int)
    step = FullTurn / dotCount.float32
  for dot in 0 ..< dotCount:
    let
      angle = (dot.float32 + 0.5'f32) * step
      point = circle.center + vec2(cos(angle), sin(angle)) * circle.radius
    if point.x < low.x or point.x > high.x or
        point.y < low.y or point.y > high.y:
      continue
    var covered = false
    for other in neighbors:
      if lengthSq(point - other.center) < other.radius * other.radius - 0.0001'f32:
        covered = true
        break
    if not covered:
      dots.add point

proc selectedAttackRangeDots*(world: World, selected: openArray[int32],
    viewMode: int32): seq[Vec2] =
  ## Place dots about one tile apart along each visible weapon outline.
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
  for i in 0 ..< ranges.len:
    result.addCircleDots(ranges, i, low, high)
