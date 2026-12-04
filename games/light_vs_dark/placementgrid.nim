## Visible placement cells describe terrain without changing build legality.
import content, maps, sim

const
  MaxPlacementMargin = 16'i32
  MaxPlacementFootprint = block:
    var size: Footprint
    for stats in BuildingTable:
      size.width = max(size.width, stats.footprint.width)
      size.depth = max(size.depth, stats.footprint.depth)
    size

type
  PlacementCellKind* = enum
    OpenPlacementCell, TreePlacementCell, SolidPlacementCell,
    OccupiedPlacementCell
  PlacementCell* = object
    tile*: Tile2
    kind*: PlacementCellKind
    inFootprint*: bool

proc placementCells*(world: World, player: int32, origin: Tile2,
    size: Footprint, builderId = NoEntity,
    margin = 5'i32): seq[PlacementCell] =
  ## Returns only currently visible cells around a building-sized footprint.
  if world == nil or player < 0 or player >= world.players.len or
      world.map.side <= 0 or size.width <= 0 or size.depth <= 0 or
      size.width > MaxPlacementFootprint.width or
      size.depth > MaxPlacementFootprint.depth:
    return
  let
    padding = clamp(margin, 0'i32, MaxPlacementMargin).int64
    firstX = max(0'i64, origin.x.int64 - padding)
    firstY = max(0'i64, origin.y.int64 - padding)
    lastX = min(world.map.side.int64 - 1,
      origin.x.int64 + size.width.int64 - 1 + padding)
    lastY = min(world.map.side.int64 - 1,
      origin.y.int64 + size.depth.int64 - 1 + padding)
  if firstX > lastX or firstY > lastY:
    return
  let
    width = (lastX - firstX + 1).int
    height = (lastY - firstY + 1).int
    builder = world.unitIndex(builderId)
    ignoreBuilder = builder >= 0 and world.units[builder].owner == player and
      world.units[builder].kind == PeonUnit and world.units[builder].hp > 0 and
      world.units[builder].state notin {UnitDying, UnitInMine, UnitInHall}
    ignored = if ignoreBuilder: builderId else: NoEntity
  var occupied = newSeq[bool](width * height)
  for unit in world.units:
    if unit.id == ignored or unit.state in
        {UnitDying, UnitInMine, UnitInHall}:
      continue
    let
      x = unit.tile.x.int64
      y = unit.tile.y.int64
    if x >= firstX and x <= lastX and y >= firstY and y <= lastY:
      occupied[(y - firstY).int * width + (x - firstX).int] = true
  for y in firstY .. lastY:
    for x in firstX .. lastX:
      if not world.visible(player, x.int32, y.int32):
        continue
      let
        index = world.map.tileIndex(x.int32, y.int32)
        blocker = world.blocker[index]
        occupant = world.occupancy[index]
        kind =
          if world.map.passable[index] == 0: SolidPlacementCell
          elif blocker == TreeBlocker: TreePlacementCell
          elif blocker != NoEntity or
              (occupant != NoEntity and occupant != ignored) or
              occupied[(y - firstY).int * width + (x - firstX).int]:
            OccupiedPlacementCell
          else: OpenPlacementCell
      result.add PlacementCell(tile: tile2(x.int32, y.int32), kind: kind,
        inFootprint: x >= origin.x.int64 and
          x < origin.x.int64 + size.width.int64 and
          y >= origin.y.int64 and y < origin.y.int64 + size.depth.int64)
