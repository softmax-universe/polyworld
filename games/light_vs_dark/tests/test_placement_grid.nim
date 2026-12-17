## Placement colors follow live blockers and cannot expose fogged occupancy.
import std/sets
import constructionfixture, trafficfixture, ../placementgrid, polyworld/pathing

proc fixture(): World =
  ## Provides real sight over a small local preview region.
  result = trafficFixture(0, "open").world
  discard result.spawnUnit(0, ArcherUnit, tile2(30, 30))
  result.rebuildVision()

proc cell(world: World, tile: Tile2,
    builder = NoEntity): PlacementCell =
  ## Requires exactly the requested visible cell with no surrounding margin.
  let cells = world.placementCells(0, tile, (1'i32, 1'i32), builder, 0)
  doAssert cells.len == 1
  doAssert cells[0].tile == tile and cells[0].inFootprint
  cells[0]

block decorativeRockGroundRemainsOpen:
  let
    world = fixture()
    at = tile2(33, 30)
    index = world.map.tileIndex(at)
  world.map.kinds[index] = uint8(RockTile)
  doAssert world.map.passable[index] == 1
  doAssert world.cell(at).kind == OpenPlacementCell

block riverTilesShowAsBlockedEvenInFog:
  let world = fixture()
  for at in [tile2(33, 30), tile2(50, 50)]:
    let index = world.map.tileIndex(at)
    world.map.kinds[index] = uint8(MarshTile)
    doAssert world.tileOpen(at)
    doAssert world.visible(0, at) == (at.x == 33)
    doAssert world.cell(at).kind == SolidPlacementCell

block treesUseLiveBlockersAfterDepletion:
  let
    world = fixture()
    at = tile2(33, 30)
    index = world.map.tileIndex(at)
  world.map.kinds[index] = uint8(TreeTile)
  world.treeWood[index] = WoodPerTree.int16
  world.blocker[index] = TreeBlocker
  doAssert world.cell(at).kind == TreePlacementCell
  world.treeWood[index] = 0
  world.blocker[index] = NoEntity
  doAssert world.cell(at).kind == OpenPlacementCell

block bouldersCoverTheirEntireSolidFootprint:
  let
    world = fixture()
    at = tile2(33, 30)
  world.map.boulders.add world.map.tileIndex(at)
  for y in 30'i32 .. 31'i32:
    for x in 33'i32 .. 34'i32:
      let index = world.map.tileIndex(x, y)
      world.map.passable[index] = 0
      world.map.kinds[index] = uint8(RockTile)
  let cells = world.placementCells(0, at, (2'i32, 2'i32), margin = 0)
  doAssert cells.len == 4
  for item in cells:
    doAssert item.kind == SolidPlacementCell and item.inFootprint

block ownMovableUnitsYieldWhileEnemiesAndLockedBuildersBlock:
  let
    world = fixture()
    at = tile2(33, 30)
    builder = world.spawnUnit(0, PeonUnit, at)
  doAssert world.cell(at).kind == OpenPlacementCell
  doAssert world.cell(at, builder).kind == OpenPlacementCell
  let other = world.spawnUnit(0, PeonUnit, at)
  world.occupancy[world.map.tileIndex(at)] = builder
  doAssert world.cell(at, builder).kind == OpenPlacementCell
  world.units[world.unitIndex(other)].state = UnitBuilding
  doAssert world.cell(at, builder).kind == OccupiedPlacementCell
  world.units[world.unitIndex(other)].state = UnitInMine
  doAssert world.cell(at, builder).kind == OpenPlacementCell
  world.units[world.unitIndex(builder)].owner = 1
  doAssert world.cell(at, builder).kind == OccupiedPlacementCell

block buildingsRemainOccupied:
  let
    world = fixture()
    at = tile2(33, 30)
  world.blocker[world.map.tileIndex(at)] = world.buildings[0].id
  doAssert world.cell(at).kind == OccupiedPlacementCell

block partiallyVisibleEnemyBuildingMarksItsWholeFootprint:
  let
    world = fixture()
    nearEdge = tile2(46, 30)
    farEdge = tile2(48, 32)
  discard world.addFixtureBuilding(1, BarracksBuilding, nearEdge.x, nearEdge.y)
  world.rebuildVision()
  doAssert world.cell(nearEdge).kind == UnseenPlacementCell
  doAssert world.cell(farEdge).kind == UnseenPlacementCell
  let scout = world.spawnUnit(0, ArcherUnit, tile2(39, 30))
  world.rebuildVision()
  doAssert world.visible(0, nearEdge) and not world.visible(0, farEdge)
  doAssert world.cell(nearEdge).kind == OccupiedPlacementCell
  doAssert world.cell(farEdge).kind == OccupiedPlacementCell
  world.place(world.units[world.unitIndex(scout)], tile2(25, 30))
  world.rebuildVision()
  doAssert world.explored(0, nearEdge.x, nearEdge.y)
  doAssert world.cell(nearEdge).kind == OccupiedPlacementCell
  doAssert world.cell(farEdge).kind == OccupiedPlacementCell

block barracksAndSanctumOccupyNineTiles:
  let world = trafficFixture(0, "open").world
  world.players[0].gold = 5000
  world.players[0].wood = 5000
  for (kind, x) in [(BarracksBuilding, 30'i32), (ChurchBuilding, 38'i32)]:
    const Y = 30'i32
    let
      origin = tile2(x, Y)
      builder = world.spawnUnit(0, PeonUnit, tile2(x + 1, Y + 1))
      corner = world.map.tileIndex(x + 2, Y + 2)
      lastFit = world.map.side - 3
    world.rebuildVision()
    doAssert world.canPlace(kind, lastFit, lastFit)
    doAssert not world.applyBuild(0, builder, kind.ord.int32, lastFit + 1, Y)
    doAssert not world.applyBuild(0, builder, kind.ord.int32, x, lastFit + 1)

    world.blocker[corner] = TreeBlocker
    let preview = world.placementCells(0, origin, BuildingTable[kind].footprint,
      builder, margin = 0, kind = kind)
    doAssert preview.len == 9
    for cell in preview:
      doAssert cell.inFootprint
      doAssert cell.kind == (if world.map.tileIndex(cell.tile) == corner:
        TreePlacementCell else: OpenPlacementCell)
    doAssert not world.applyBuild(0, builder, kind.ord.int32, x, Y)
    world.blocker[corner] = NoEntity

    doAssert world.applyBuild(0, builder, kind.ord.int32, x, Y)
    let site = world.buildings[^1]
    doAssert site.kind == kind and site.footprint == (3'i32, 3'i32)
    for dy in -1'i32 .. 3:
      for dx in -1'i32 .. 3:
        let inside = dx in 0'i32 .. 2 and dy in 0'i32 .. 2
        doAssert world.tileOpen(x + dx, Y + dy) == (not inside)
        if inside:
          doAssert world.blocker[world.map.tileIndex(x + dx, Y + dy)] == site.id
    doAssert not world.canPlace(FarmBuilding, x + 2, Y + 2)
    doAssert world.canPlace(FarmBuilding, x + 3, Y + 2)
    for tick in 0 .. site.buildTicks:
      world.tickWorld(nil)
    doAssert world.buildings[world.buildingIndex(site.id)].state == BuildingComplete

block marginsFollowTheFootprintAndKeepUnseenOccupancyHidden:
  let
    world = fixture()
    at = tile2(33, 30)
    hidden = tile2(50, 50)
    rock = tile2(51, 50)
    occupied = tile2(50, 51)
  world.explored[0][world.map.tileIndex(hidden)] = 1
  world.blocker[world.map.tileIndex(hidden)] = TreeBlocker
  world.map.passable[world.map.tileIndex(rock)] = 0
  doAssert world.explored(0, hidden.x, hidden.y)
  doAssert not world.visible(0, hidden)
  let fogged = world.placementCells(0, hidden, (2'i32, 2'i32), margin = 1)
  doAssert fogged.len == 16
  var foggedFootprint = 0
  for item in fogged:
    doAssert not item.mineClearance
    if item.tile == hidden:
      doAssert item.kind == TreePlacementCell
    elif item.tile == rock:
      doAssert item.kind == SolidPlacementCell
    else:
      doAssert item.kind == UnseenPlacementCell
    doAssert item.tile.x in 49'i32 .. 52'i32 and item.tile.y in 49'i32 .. 52'i32
    if item.inFootprint:
      inc foggedFootprint
  doAssert foggedFootprint == 4
  discard world.spawnUnit(1, SoldierUnit, occupied)
  world.blocker[world.map.tileIndex(tile2(51, 51))] = world.buildings[0].id
  doAssert world.placementCells(0, hidden, (2'i32, 2'i32), margin = 1) == fogged
  let
    before = Game(world: world).stateHash()
    cells = world.placementCells(0, at, (2'i32, 2'i32), margin = 1)
  doAssert cells.len == 16
  var footprint = 0
  for item in cells:
    doAssert world.visible(0, item.tile)
    doAssert item.tile.x in 32'i32 .. 35'i32
    doAssert item.tile.y in 29'i32 .. 32'i32
    if item.inFootprint:
      inc footprint
  doAssert footprint == 4
  doAssert Game(world: world).stateHash() == before

block invalidPlayersAndOffMapBoundsAreSafe:
  let world = fixture()
  for player in [-1'i32, world.players.len.int32]:
    doAssert world.placementCells(player, tile2(30, 30),
      (2'i32, 2'i32)).len == 0
  doAssert World(nil).placementCells(0, tile2(30, 30),
    (2'i32, 2'i32)).len == 0
  doAssert world.placementCells(0, tile2(-100, -100),
    (2'i32, 2'i32), margin = int32.high).len == 0
  doAssert world.placementCells(0, tile2(30, 30),
    (int32.high, int32.high)).len == 0
  for item in world.placementCells(0, tile2(-1, -1),
      (2'i32, 2'i32), margin = int32.high):
    doAssert world.map.inGrid(item.tile)

proc mineFixture(): World =
  ## Isolates known terrain from unit occupancy when comparing placement rules.
  result = trafficFixture(0, "open").world
  result.rebuildVision()
  for stamp in result.visibleStamp[0].mitems:
    stamp = result.visionGeneration[0]

proc clearanceTiles(cells: openArray[PlacementCell], world: World): HashSet[int32] =
  ## Collects red zone cells while rejecting any duplicate overlay geometry.
  var seen: HashSet[int32]
  for item in cells:
    let index = world.map.tileIndex(item.tile)
    doAssert index notin seen
    seen.incl index
    if item.mineClearance:
      result.incl index

proc expectedCircle(world: World, mine: Building): HashSet[int32] =
  ## Uses independently enumerated rows of the five-tile-radius disk.
  const HalfWidths = [0, 3, 4, 4, 4, 5, 4, 4, 4, 3, 0]
  doAssert mine.footprint == (3'i32, 3'i32)
  let center = tile2(mine.origin.x.int32 + 1, mine.origin.y.int32 + 1)
  for row, halfWidth in HalfWidths:
    let y = center.y.int32 + row.int32 - 5
    for dx in -halfWidth .. halfWidth:
      let x = center.x.int32 + dx.int32
      if world.map.inGrid(x, y):
        result.incl world.map.tileIndex(x, y)

block townHallZonesAreFiveTileCirclesAroundMineCenters:
  let
    world = mineFixture()
    mine = world.buildings[world.buildingIndex(FirstMineId)]
    before = Game(world: world).stateHash()
    cells = world.placementCells(0, tile2(20, 20),
      BuildingTable[TownHallBuilding].footprint, margin = 0,
      kind = TownHallBuilding)
    red = cells.clearanceTiles(world)
  doAssert TownHallMineRadius == 5
  doAssert red == world.expectedCircle(mine)
  doAssert red.len == 81
  let center = tile2(mine.origin.x.int32 + 1, mine.origin.y.int32 + 1)
  for direction in [-1'i32, 1'i32]:
    doAssert world.map.tileIndex(center.x.int32 + 5 * direction,
      center.y.int32) in red
    doAssert world.map.tileIndex(center.x.int32,
      center.y.int32 + 5 * direction) in red
    doAssert world.map.tileIndex(center.x.int32 + 6 * direction,
      center.y.int32) notin red
    doAssert world.map.tileIndex(center.x.int32,
      center.y.int32 + 6 * direction) notin red
    for otherDirection in [-1'i32, 1'i32]:
      doAssert world.map.tileIndex(center.x.int32 + 3 * direction,
        center.y.int32 + 4 * otherDirection) in red,
        "The 3-4-5 diagonal lies exactly on the circular boundary"
      doAssert world.map.tileIndex(center.x.int32 + 4 * direction,
        center.y.int32 + 4 * otherDirection) notin red,
        "The old square's diagonal corners must remain clear"
  doAssert Game(world: world).stateHash() == before

block redCellsExactlyMatchTownHallClearance:
  let
    world = mineFixture()
    size = BuildingTable[TownHallBuilding].footprint
    red = world.placementCells(0, tile2(20, 20), size, margin = 0,
      kind = TownHallBuilding).clearanceTiles(world)
    mine = world.buildings[world.buildingIndex(FirstMineId)]
  for y in mine.origin.y.int32 - TownHallMineRadius - size.depth - 1 ..
      mine.origin.y.int32 + mine.footprint.depth + TownHallMineRadius + 1:
    for x in mine.origin.x.int32 - TownHallMineRadius - size.width - 1 ..
        mine.origin.x.int32 + mine.footprint.width + TownHallMineRadius + 1:
      var overlaps = false
      for dy in 0'i32 ..< size.depth:
        for dx in 0'i32 ..< size.width:
          overlaps = overlaps or world.map.tileIndex(x + dx, y + dy) in red
      doAssert world.canPlace(TownHallBuilding, x, y) != overlaps

block mineZonesOnlyApplyToTownHallsAndLivingMines:
  let
    world = mineFixture()
    mine = world.buildingIndex(FirstMineId)
    origin = world.buildings[mine].origin
  for kind in BuildingKind:
    if kind == TownHallBuilding:
      continue
    let cells = world.placementCells(0, origin,
      BuildingTable[kind].footprint, kind = kind)
    doAssert cells.clearanceTiles(world).len == 0
  world.buildings[mine].goldLeft = 0
  doAssert world.placementCells(0, origin, (1'i32, 1'i32),
    kind = TownHallBuilding).clearanceTiles(world).len > 0
  world.buildings[mine].state = BuildingDying
  doAssert world.placementCells(0, origin, (1'i32, 1'i32),
    kind = TownHallBuilding).clearanceTiles(world).len == 0
  world.buildings[mine].state = BuildingComplete
  world.buildings[mine].hp = 0
  doAssert world.placementCells(0, origin, (1'i32, 1'i32),
    kind = TownHallBuilding).clearanceTiles(world).len == 0

block unexploredMinesStayHiddenWhileExploredMinesShowFullBuffer:
  let
    world = mineFixture()
    mine = world.buildings[world.buildingIndex(FirstMineId)]
    probe = tile2(mine.origin.x.int32 + 1 - TownHallMineRadius,
      mine.origin.y.int32 + 1)
    probeIndex = world.map.tileIndex(probe)
    mineIndex = world.map.tileIndex(mine.origin)
  for stamp in world.visibleStamp[0].mitems:
    stamp = 0
  for i in 0 ..< world.explored[0].len:
    world.explored[0][i] = 0
  world.visibleStamp[0][probeIndex] = world.visionGeneration[0]
  # Unexplored mine must not leak its exclusion ring.
  doAssert not world.buildingExplored(0, mine)
  let hidden = world.placementCells(0, probe, (1'i32, 1'i32),
    margin = 0, kind = TownHallBuilding)
  doAssert hidden.len == 1 and not hidden[0].mineClearance
  # Once any tile of the mine is explored (even in fog of war), its full
  # exclusion ring is shown so multi-mine Town Hall placement is never blind.
  world.explored[0][mineIndex] = 1
  doAssert not world.buildingVisible(0, mine)
  doAssert world.buildingExplored(0, mine)
  let revealed = world.placementCells(0, probe, (1'i32, 1'i32),
    margin = 0, kind = TownHallBuilding)
  var expectedCount = 0
  for y in 0'i32 ..< world.map.side:
    for x in 0'i32 ..< world.map.side:
      if inMineExclusion(x, y, mine.origin, mine.footprint):
        inc expectedCount
  doAssert revealed.clearanceTiles(world).len == expectedCount
  var foundProbe = false
  for item in revealed:
    if item.tile == probe:
      doAssert item.mineClearance
      foundProbe = true
  doAssert foundProbe

block overlappingZonesAndLocalGridEmitEachCellOnce:
  let
    world = mineFixture()
    first = world.buildings[world.buildingIndex(FirstMineId)]
  var second = first
  second.id += 1
  second.origin.x += 5
  world.buildings.add second
  let
    cells = world.placementCells(0, first.origin,
      BuildingTable[TownHallBuilding].footprint, margin = 5,
      kind = TownHallBuilding)
    red = cells.clearanceTiles(world)
  doAssert red == world.expectedCircle(first) + world.expectedCircle(second)

block mineCirclesAreClippedAtMapEdges:
  let world = mineFixture()
  world.buildings[world.buildingIndex(FirstMineId)].origin = tile2(0, 0)
  let
    mine = world.buildings[world.buildingIndex(FirstMineId)]
    cells = world.placementCells(0, tile2(20, 20),
      BuildingTable[TownHallBuilding].footprint, margin = 0,
      kind = TownHallBuilding)
    red = cells.clearanceTiles(world)
  doAssert red == world.expectedCircle(mine)
  for item in cells:
    doAssert world.map.inGrid(item.tile)

echo "Placement cells match blockers, sight and exact Town Hall mine clearance"
