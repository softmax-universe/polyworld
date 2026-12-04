## Visible placement cells describe terrain without changing build legality.
import std/sets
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
    mineClearance*: bool
      ## Town Hall exclusion cells around a currently visible gold mine.

proc placementKind(world: World, index, ignored: int32,
    occupied: HashSet[int32]): PlacementCellKind =
  ## Classifies a cell with the same builder exception as normal placement.
  let
    blocker = world.blocker[index]
    occupant = world.occupancy[index]
  if world.map.passable[index] == 0: SolidPlacementCell
  elif blocker == TreeBlocker: TreePlacementCell
  elif blocker != NoEntity or
      (occupant != NoEntity and occupant != ignored) or index in occupied:
    OccupiedPlacementCell
  else: OpenPlacementCell

proc inMineClearance(tile: Tile2, mine: Building): bool =
  ## Matches the square buffer measured from the mine footprint's outer edge.
  tile.x.int32 >= mine.origin.x.int32 - TownHallMineGap and
    tile.x.int32 < mine.origin.x.int32 + mine.footprint.width + TownHallMineGap and
    tile.y.int32 >= mine.origin.y.int32 - TownHallMineGap and
    tile.y.int32 < mine.origin.y.int32 + mine.footprint.depth + TownHallMineGap

proc placementCells*(world: World, player: int32, origin: Tile2,
    size: Footprint, builderId = NoEntity,
    margin = 5'i32, kind = FarmBuilding): seq[PlacementCell] =
  ## Shows visible local cells and, for Town Halls, visible mine buffers.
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
  let
    builder = world.unitIndex(builderId)
    ignoreBuilder = builder >= 0 and world.units[builder].owner == player and
      world.units[builder].kind == PeonUnit and world.units[builder].hp > 0 and
      world.units[builder].state notin {UnitDying, UnitInMine, UnitInHall}
    ignored = if ignoreBuilder: builderId else: NoEntity
  var occupied: HashSet[int32]
  for unit in world.units:
    if unit.id == ignored or unit.state in
        {UnitDying, UnitInMine, UnitInHall}:
      continue
    if world.map.inGrid(unit.tile):
      occupied.incl world.map.tileIndex(unit.tile)
  for y in firstY .. lastY:
    for x in firstX .. lastX:
      if not world.visible(player, x.int32, y.int32):
        continue
      let
        index = world.map.tileIndex(x.int32, y.int32)
      result.add PlacementCell(tile: tile2(x.int32, y.int32),
        kind: world.placementKind(index, ignored, occupied),
        inFootprint: x >= origin.x.int64 and
          x < origin.x.int64 + size.width.int64 and
          y >= origin.y.int64 and y < origin.y.int64 + size.depth.int64)
  if kind != TownHallBuilding:
    return
  var included: HashSet[int32]
  for cell in result:
    included.incl world.map.tileIndex(cell.tile)
  for mine in world.buildings:
    if mine.kind != GoldMineBuilding or mine.hp <= 0 or
        mine.state == BuildingDying or not world.buildingVisible(player, mine):
      continue
    for cell in result.mitems:
      if cell.tile.inMineClearance(mine):
        cell.mineClearance = true
    let
      lowX = max(0'i32, mine.origin.x.int32 - TownHallMineGap)
      lowY = max(0'i32, mine.origin.y.int32 - TownHallMineGap)
      highX = min(world.map.side - 1,
        mine.origin.x.int32 + mine.footprint.width + TownHallMineGap - 1)
      highY = min(world.map.side - 1,
        mine.origin.y.int32 + mine.footprint.depth + TownHallMineGap - 1)
    for y in lowY .. highY:
      for x in lowX .. highX:
        let index = world.map.tileIndex(x, y)
        if index in included or not world.visible(player, x, y):
          continue
        included.incl index
        result.add PlacementCell(tile: tile2(x, y),
          kind: world.placementKind(index, ignored, occupied),
          inFootprint: covers(origin, size, x, y), mineClearance: true)
