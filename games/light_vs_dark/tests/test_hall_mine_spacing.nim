## Town halls cannot cover cells in a mine's five-tile circular exclusion zone.
import trafficfixture, constructionfixture

proc fixture(): tuple[world: World, peon: Unit, mine: Building] =
  ## Supplies a funded expansion builder while the original hall still stands.
  result.world = trafficFixture(0, "open").world
  result.world.players[0].gold = 10000
  result.world.players[0].wood = 10000
  let id = result.world.spawnUnit(0, PeonUnit, tile2(20, 20))
  result.peon = result.world.units[result.world.unitIndex(id)]
  result.mine = result.world.buildings[result.world.buildingIndex(FirstMineId)]

proc nearestOffset(mine: Building, dx, dy: int32): Tile2 =
  ## Places the nearest Hall cell at the requested offset from a 3x3 mine center.
  let
    hall = BuildingTable[TownHallBuilding].footprint
    center = tile2(mine.origin.x.int32 + 1, mine.origin.y.int32 + 1)
    x =
      if dx < 0: center.x.int32 + dx - hall.width + 1
      elif dx > 0: center.x.int32 + dx
      else: mine.origin.x.int32
    y =
      if dy < 0: center.y.int32 + dy - hall.depth + 1
      elif dy > 0: center.y.int32 + dy
      else: mine.origin.y.int32
  doAssert mine.footprint == (3'i32, 3'i32)
  tile2(x, y)

block circleBoundariesUseTheNearestFootprintCell:
  let (w, worker, mine) = fixture()
  for sx in [-1'i32, 1'i32]:
    for sy in [-1'i32, 1'i32]:
      for point in [(5'i32, 0'i32, false), (6'i32, 0'i32, true),
          (0'i32, 5'i32, false), (0'i32, 6'i32, true),
          (3'i32, 4'i32, false), (4'i32, 3'i32, false),
          (4'i32, 4'i32, true), (2'i32, 4'i32, false),
          (2'i32, 5'i32, true)]:
        let
          origin = mine.nearestOffset(sx * point[0], sy * point[1])
          allowed = point[2]
        doAssert w.canPlace(TownHallBuilding, origin.x, origin.y) == allowed
        doAssert w.canPlace(0, TownHallBuilding, origin.x, origin.y,
          worker.id) == allowed
        doAssert w.canQueueBuild(0, worker.id, TownHallBuilding.ord.int32,
          origin.x, origin.y) == allowed
  let forbidden = mine.nearestOffset(-5, 0)
  w.place(worker, forbidden)
  doAssert not w.canPlace(0, TownHallBuilding, forbidden.x, forbidden.y,
    worker.id), "Standing inside a blueprint cannot bypass mine spacing"

block rejectedBuildsPreserveOrdersResourcesAndWorld:
  let
    (w, worker, mine) = fixture()
    origin = mine.nearestOffset(-5, 0)
  doAssert w.applyMove(0, worker.id, 22, 20)
  doAssert w.applyMove(0, worker.id, 24, 20, append = true)
  let before = Game(world: w).stateHash()
  for append in [false, true]:
    doAssert not w.applyBuild(0, worker.id, TownHallBuilding.ord.int32,
      origin.x, origin.y, append = append)
    doAssert Game(world: w).stateHash() == before
  let permitted = mine.nearestOffset(-6, 0)
  doAssert w.applyBuild(0, worker.id, TownHallBuilding.ord.int32,
    permitted.x, permitted.y)
  discard w.awaitFoundation(0, TownHallBuilding, permitted.x, permitted.y)
  doAssert w.players[0].gold == 10000 - BuildingTable[TownHallBuilding].gold
  doAssert w.players[0].wood == 10000 - BuildingTable[TownHallBuilding].wood

block queuedPlansUseTheSameClearance:
  let
    (w, worker, mine) = fixture()
    valid = mine.nearestOffset(4, 4)
    invalid = mine.nearestOffset(3, 4)
    count = w.buildings.len
  w.players[0].gold = 0
  w.players[0].wood = 0
  doAssert w.applyMove(0, worker.id, 22, 20)
  doAssert w.applyBuild(0, worker.id, TownHallBuilding.ord.int32,
    valid.x, valid.y, append = true)
  doAssert worker.orderQueue.len == 1 and w.buildings.len == count
  worker.orderQueue[0].second = invalid.x.int32
  worker.orderQueue[0].third = invalid.y.int32
  doAssert w.applyMove(0, worker.id, 24, 20, append = true)
  for tick in 0 ..< TickRate * 10: w.tickWorld(nil)
  doAssert worker.orderQueue.len == 0 and worker.tile == tile2(24, 20),
    "An invalidated build must skip instead of waiting forever for resources"
  doAssert w.buildings.len == count
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0

block diagonalPlansCanStartOutsideTheCircle:
  for append in [false, true]:
    let
      (w, worker, mine) = fixture()
      origin = mine.nearestOffset(4, 4)
      count = w.buildings.len
      price = BuildingTable[TownHallBuilding]
    doAssert w.applyBuild(0, worker.id, TownHallBuilding.ord.int32,
      origin.x, origin.y, append = append)
    doAssert w.buildings.len == count
    let prepaid = int32(not append)
    doAssert w.players[0].gold == 10000 - prepaid * price.gold
    doAssert w.players[0].wood == 10000 - prepaid * price.wood
    discard w.awaitFoundation(0, TownHallBuilding, origin.x, origin.y)
    doAssert w.buildings.len == count + 1
    doAssert w.buildings[^1].origin == origin
    doAssert w.players[0].gold == 10000 - price.gold
    doAssert w.players[0].wood == 10000 - price.wood

block onlyTownHallsAreRestrictedAndDepletedMinesStillCount:
  let
    (w, worker, mine) = fixture()
    origin = mine.nearestOffset(-2, 0)
    index = w.buildingIndex(mine.id)
  for kind in [FarmBuilding, LumberMillBuilding]:
    doAssert w.canPlace(0, kind, origin.x, origin.y, worker.id)
  w.buildings[index].goldLeft = 0
  doAssert not w.canPlace(TownHallBuilding, origin.x, origin.y)
  w.buildings[index].state = BuildingDying
  w.buildings[index].hp = 0
  doAssert w.canPlace(TownHallBuilding, origin.x, origin.y)

echo "Town hall mine spacing: boundaries, previews, commands and queues passed"
