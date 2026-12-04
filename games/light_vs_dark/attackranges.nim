## Exposed circular weapon coverage in map coordinates.
import std/[algorithm, math]
import fixxy, vmath, content, rendervisibility, sim

const
  FullTurn = TAU.float32
  MaxSegmentLength = 0.25'f32

type
  AttackRangeCircle* = object
    center*: Vec2
    radius*: float32
    minimum*: bool
  ArcCut = tuple[angle: float32, point: Vec2]

proc selectedAttackRangeCircles*(world: World, selected: openArray[int32],
    viewMode: int32): seq[AttackRangeCircle] =
  ## Collect the actual ranges of visible, selected ranged weapons.
  for id in selected:
    var circle: AttackRangeCircle
    if id.isUnitId:
      let index = world.unitIndex(id)
      if index < 0: continue
      let unit = world.units[index]
      if unit.hp <= 0 or unit.state == UnitDying or
          not world.renderUnitVisible(viewMode, unit): continue
      let reach = unitOf(unit.owner, unit.kind).rangeTiles
      if reach <= 1: continue
      circle = AttackRangeCircle(
        center: vec2(unit.body.pos.x.toFloat32, unit.body.pos.y.toFloat32),
        radius: rangedUnitRadius(reach).toFloat32)
      if unit.kind == CatapultUnit:
        let inner = AttackRangeCircle(center: circle.center,
          radius: CatapultMinRangeTiles.float32, minimum: true)
        if inner notin result: result.add inner
    elif id.isBuildingId:
      let index = world.buildingIndex(id)
      if index < 0: continue
      let tower = world.buildings[index]
      if tower.kind != TowerBuilding or tower.hp <= 0 or
          tower.state != BuildingComplete or tower.towerUpgrade == NoTowerUpgrade or
          not world.renderBuildingVisible(viewMode, tower): continue
      let (center, radius) = tower.towerAttackCircle
      circle = AttackRangeCircle(center: vec2(center.x.toFloat32, center.y.toFloat32),
        radius: radius.toFloat32)
    else:
      continue
    if circle notin result: result.add circle

proc pointAt(circle: AttackRangeCircle, angle: float32): Vec2 =
  circle.center + vec2(cos(angle), sin(angle)) * circle.radius

proc addCut(cuts: var seq[ArcCut], angle: float32, point: Vec2) =
  let normalized =
    if angle < 0: angle + FullTurn
    elif angle >= FullTurn: angle - FullTurn
    else: angle
  cuts.add (normalized, point)

proc attackRangeOutlines*(circles: openArray[AttackRangeCircle],
    low, high: Vec2): seq[seq[Vec2]] =
  ## Cut at intersections and keep the arcs on the union boundary. Both
  ## sides of an intersection get the same endpoint for a seamless join.
  var
    cuts = newSeq[seq[ArcCut]](circles.len)
    neighbors = newSeq[seq[int]](circles.len)
    covered = newSeq[bool](circles.len)
  for i, circle in circles:
    let start = circle.center + vec2(circle.radius, 0)
    cuts[i] = @[(0'f32, start), (FullTurn, start)]
    for axis in 0 .. 1:
      let direction = axis.float32 * PI.float32 / 2
      for edge in [low[axis], high[axis]]:
        let along = (edge - circle.center[axis]) / circle.radius
        if abs(along) >= 1: continue
        let delta = arccos(along)
        for angle in [direction - delta, direction + delta]:
          var point = circle.pointAt(angle)
          point[axis] = edge
          cuts[i].addCut(angle, point)

  for i, a in circles:
    for j in i + 1 ..< circles.len:
      let
        b = circles[j]
        offset = b.center - a.center
        gap = length(offset)
      if a.minimum or b.minimum: continue
      if gap + b.radius <= a.radius:
        covered[j] = true
      elif gap + a.radius <= b.radius:
        covered[i] = true
      elif gap < a.radius + b.radius:
        neighbors[i].add j
        neighbors[j].add i
        let
          direction = offset / gap
          along = (a.radius * a.radius - b.radius * b.radius + gap * gap) /
            (2 * gap)
          middle = a.center + direction * along
          side = vec2(-direction.y, direction.x) *
            sqrt(max(0'f32, a.radius * a.radius - along * along))
        for point in [middle + side, middle - side]:
          let
            fromA = point - a.center
            fromB = point - b.center
          cuts[i].addCut(arctan2(fromA.y, fromA.x), point)
          cuts[j].addCut(arctan2(fromB.y, fromB.x), point)

  for i, circle in circles:
    if covered[i]: continue
    cuts[i].sort(proc(a, b: ArcCut): int = cmp(a.angle, b.angle))
    for j in 1 ..< cuts[i].len:
      let
        first = cuts[i][j - 1]
        last = cuts[i][j]
        span = last.angle - first.angle
      if span <= 0.000001'f32: continue
      let point = circle.pointAt(first.angle + span * 0.5'f32)
      if point.x < low.x or point.x > high.x or point.y < low.y or
          point.y > high.y:
        continue
      var hidden = false
      for other in neighbors[i]:
        if lengthSq(point - circles[other].center) <
            circles[other].radius * circles[other].radius:
          hidden = true
          break
      if hidden: continue
      let steps = max(1, ceil(span * circle.radius / MaxSegmentLength).int)
      var arc = newSeqOfCap[Vec2](steps + 1)
      arc.add first.point
      for step in 1 ..< steps:
        arc.add circle.pointAt(first.angle + span * step.float32 / steps.float32)
      arc.add last.point
      result.add arc
