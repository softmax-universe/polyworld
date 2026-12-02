## Selection-only attack coverage in map tile coordinates.
import std/algorithm
import vmath, content, maps, rendervisibility, sim

const AttackRangeDotCount* = 64

type
  RangeBounds = object
    low, high: array[2, int32]
  RangeInterval = tuple[first, last: int32]
  RangeEdge = object
    axis: int
    coordinate: int32
    span: RangeInterval

proc rangeBounds(origin: Tile2, size: Footprint, reach, side: int32): RangeBounds =
  ## Combat uses king-move distance to the nearest tile of the footprint.
  RangeBounds(
    low: [max(0'i32, origin.x.int32 - reach), max(0'i32, origin.y.int32 - reach)],
    high: [min(side, origin.x.int32 + size.width + reach),
      min(side, origin.y.int32 + size.depth + reach)])

proc exposedEdges(ranges: openArray[RangeBounds]): seq[RangeEdge] =
  var covered: seq[RangeInterval]
  for i, bounds in ranges:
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
          # Remove borders covered from the outside, including shared seams
          # between touching ranges. Keep coincident exterior edges just once.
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
          let overlap = (max(first, other.low[along]), min(last, other.high[along]))
          if overlap[0] < overlap[1]:
            covered.add overlap
        covered.sort()
        var cursor = first
        for overlap in covered:
          if cursor < overlap.first:
            result.add RangeEdge(axis: axis, coordinate: coordinate,
              span: (cursor, overlap.first))
          cursor = max(cursor, overlap.last)
        if cursor < last:
          result.add RangeEdge(axis: axis, coordinate: coordinate, span: (cursor, last))

proc selectedAttackRangeDots*(world: World, selected: openArray[int32],
    viewMode: int32): seq[Vec2] =
  ## Shares a fixed dot budget across every visible selected weapon's outline.
  var ranges: seq[RangeBounds]
  for id in selected:
    if id.isUnitId:
      let index = world.unitIndex(id)
      if index < 0: continue
      let unit = world.units[index]
      if unit.kind == CatapultUnit and unit.hp > 0 and unit.state != UnitDying and
          world.renderUnitVisible(viewMode, unit):
        ranges.add rangeBounds(unit.tile, (1'i32, 1'i32),
          unitOf(unit.owner, unit.kind).rangeTiles, world.map.side)
    elif id.isBuildingId:
      let index = world.buildingIndex(id)
      if index < 0: continue
      let tower = world.buildings[index]
      if tower.kind == TowerBuilding and tower.hp > 0 and
          tower.state == BuildingComplete and tower.towerUpgrade != NoTowerUpgrade and
          world.renderBuildingVisible(viewMode, tower):
        ranges.add rangeBounds(tower.origin, tower.footprint,
          towerUpgradeStats(tower.towerUpgrade).rangeTiles, world.map.side)
  let edges = exposedEdges(ranges)
  if edges.len == 0: return
  var perimeter = 0'i32
  for edge in edges:
    perimeter += edge.span.last - edge.span.first
  let step = perimeter.float32 / AttackRangeDotCount.float32
  var
    index = 0
    walked = 0'i32
  for dot in 0 ..< AttackRangeDotCount:
    let distance = (dot.float32 + 0.5'f32) * step
    while distance >= (walked + edges[index].span.last - edges[index].span.first).float32:
      walked += edges[index].span.last - edges[index].span.first
      inc index
    let
      edge = edges[index]
      along = edge.span.first.float32 + distance - walked.float32
    result.add(
      if edge.axis == 0: vec2(edge.coordinate.float32, along)
      else: vec2(along, edge.coordinate.float32))
