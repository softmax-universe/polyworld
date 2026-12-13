## Cursor placement cells describe known terrain without changing build legality.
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
    OccupiedPlacementCell, UnseenPlacementCell
  PlacementCell* = object
    tile*: Tile2
    kind*: PlacementCellKind
    inFootprint*: bool
    mineClearance*: bool
      ## Town Hall exclusion cells around a currently visible gold mine.

proc placementKind(world: World, player, index, ignored: int32,
    occupied: HashSet[int32], visible: bool): PlacementCellKind =
  ## Shows rendered terrain blockers while keeping fogged occupancy private.
  let blocker = world.blocker[index]
  if not world.map.buildableTerrain(index): SolidPlacementCell
  elif blocker == TreeBlocker: TreePlacementCell
  elif not visible:
    # Seeing one tile reveals the entire building, including its far edge.
    let site = world.buildingIndex(blocker)
    if site >= 0 and world.buildings[site].owner >= 0 and
        world.buildingVisible(player, world.buildings[site]):
      OccupiedPlacementCell
    else:
      UnseenPlacementCell
  elif blocker != NoEntity or index in occupied:
    OccupiedPlacementCell
  elif world.occupancy[index] != NoEntity and world.occupancy[index] != ignored:
    let occIdx = world.unitIndex(world.occupancy[index])
    if occIdx >= 0 and canStepAsideForBuild(world.units[occIdx], player, ignored):
      OpenPlacementCell
    else:
      OccupiedPlacementCell
  else: OpenPlacementCell

proc inMineClearance(tile: Tile2, mine: Building): bool =
  ## Uses the same circular tile test as authoritative Town Hall placement.
  inMineExclusion(tile.x.int32, tile.y.int32, mine.origin, mine.footprint)

proc placementCells*(world: World, player: int32, origin: Tile2,
    size: Footprint, builderId = NoEntity,
    margin = 5'i32, kind = FarmBuilding): seq[PlacementCell] =
  ## Shows local terrain and current occupancy under the placement cursor.
  if world == nil or player < 0 or player >= world.players.len or
      world.map.side <= 0 or size.width <= 0 or size.depth <= 0 or
      size.width > MaxPlacementFootprint.width or
      size.depth > MaxPlacementFootprint.depth:
    return
  let
    padding = clamp(margin, 0'i32, MaxPlacementMargin).int64
    firstX = max(0'i64, origin.x.int64 - padding)
    firstY = max(world.map.topRow.int64, origin.y.int64 - padding)
    lastX = min(world.map.side.int64 - 1,
      origin.x.int64 + size.width.int64 - 1 + padding)
    lastY = min((world.map.topRow + world.map.height - 1).int64,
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
        {UnitDying, UnitInMine, UnitInHall} or
        canStepAsideForBuild(unit, player, ignored):
      continue
    if world.map.inGrid(unit.tile):
      occupied.incl world.map.tileIndex(unit.tile)
  for y in firstY .. lastY:
    for x in firstX .. lastX:
      let
        tile = tile2(x.int32, y.int32)
        cellKind = world.placementKind(player, world.map.tileIndex(tile), ignored,
          occupied, world.visible(player, tile))
      result.add PlacementCell(tile: tile, kind: cellKind,
        inFootprint: covers(origin, size, tile.x.int32, tile.y.int32))
  if kind != TownHallBuilding:
    return
  var included: HashSet[int32]
  for cell in result:
    included.incl world.map.tileIndex(cell.tile)
  for mine in world.buildings:
    if mine.kind != GoldMineBuilding or mine.hp <= 0 or
        mine.state == BuildingDying or not world.buildingExplored(player, mine):
      continue
    for cell in result.mitems:
      if cell.tile.inMineClearance(mine):
        cell.mineClearance = true
    let
      centerX = mine.origin.x.int32 + mine.footprint.width div 2
      centerY = mine.origin.y.int32 + mine.footprint.depth div 2
      lowX = max(0'i32, centerX - TownHallMineRadius)
      lowY = max(world.map.topRow, centerY - TownHallMineRadius)
      highX = min(world.map.side - 1,
        centerX + TownHallMineRadius)
      highY = min(world.map.topRow + world.map.height - 1,
        centerY + TownHallMineRadius)
    for y in lowY .. highY:
      for x in lowX .. highX:
        let index = world.map.tileIndex(x, y)
        if index in included or
            not inMineExclusion(x, y, mine.origin, mine.footprint):
          continue
        included.incl index
        result.add PlacementCell(tile: tile2(x, y),
          kind: world.placementKind(player, index, ignored, occupied,
            visible = world.visible(player, x, y)),
          inFootprint: covers(origin, size, x, y), mineClearance: true)
