## Placement colors follow live blockers and cannot expose fogged occupancy.
import trafficfixture, ../placementgrid, polyworld/pathing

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

block onlyTheOwnedBuilderIsIgnored:
  let
    world = fixture()
    at = tile2(33, 30)
    builder = world.spawnUnit(0, PeonUnit, at)
  doAssert world.cell(at).kind == OccupiedPlacementCell
  doAssert world.cell(at, builder).kind == OpenPlacementCell
  let other = world.spawnUnit(0, PeonUnit, at)
  world.occupancy[world.map.tileIndex(at)] = builder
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

block marginsAreLocalAndNeverRevealUnseenCells:
  let
    world = fixture()
    at = tile2(33, 30)
    hidden = tile2(50, 50)
  world.explored[0][world.map.tileIndex(hidden)] = 1
  world.blocker[world.map.tileIndex(hidden)] = TreeBlocker
  doAssert world.explored(0, hidden.x, hidden.y)
  doAssert not world.visible(0, hidden)
  doAssert world.placementCells(0, hidden, (2'i32, 2'i32), margin = 0).len == 0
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

echo "Placement cells match live blockers, builder rules and current sight"
