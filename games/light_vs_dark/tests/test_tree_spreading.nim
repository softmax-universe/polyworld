import
  trafficfixture, ../[content, sim]

proc plantTree(w: World, x, y: int32): int32 =
  let idx = w.map.tileIndex(x, y)
  w.treeWood[idx] = 100'i16
  w.blocker[idx] = TreeBlocker
  inc w.pathTerrainRevision
  idx

block workersSpreadAcrossNearbyTrees:
  let world = trafficFixture(0, "open").world
  let
    treeA = world.plantTree(25, 25)
    treeB = world.plantTree(27, 25)
    w1 = world.spawnUnit(0, PeonUnit, tile2(22, 25))
    w2 = world.spawnUnit(0, PeonUnit, tile2(22, 26))
  doAssert world.applyHarvest(0, w1, treeA, 1)
  doAssert world.applyHarvest(0, w2, treeA, 1)
  let
    u1 = world.units[world.unitIndex(w1)]
    u2 = world.units[world.unitIndex(w2)]
  doAssert u1.targetTile == tile2(25, 25)
  doAssert u2.targetTile == tile2(27, 25),
    "second worker should spread to nearby uncontested tree"
  doAssert treeB == world.map.tileIndex(u2.targetTile)

block arrivingWorkerRedirectsWhenTreeIsOccupied:
  let world = trafficFixture(0, "open").world
  let
    treeA = world.plantTree(25, 25)
    treeB = world.plantTree(25, 27)
    w1 = world.spawnUnit(0, PeonUnit, tile2(24, 25))
    w2 = world.spawnUnit(0, PeonUnit, tile2(24, 26))
  # Put w1 already chopping treeA, and w2 walking directly into treeA.
  let
    u1 = world.units[world.unitIndex(w1)]
    u2 = world.units[world.unitIndex(w2)]
  u1.state = UnitChopping
  u1.targetTile = tile2(25, 25)
  u1.stateTicks = ChopTicks
  u2.state = UnitToTree
  u2.targetTile = tile2(25, 25)
  u2.harvestCenter = tile2(25, 25)
  world.tickWorld(nil)
  doAssert u2.targetTile == tile2(25, 27),
    "arriving worker should redirect away from occupied tree"
  doAssert u2.state == UnitToTree
  doAssert treeA != treeB

block fallbackWhenOnlyOneTreeAvailable:
  let world = trafficFixture(0, "open").world
  # Clear any trees from the open fixture and leave exactly one standing tree.
  for i in 0 ..< world.treeWood.len:
    if world.treeWood[i] > 0:
      world.treeWood[i] = 0
      if world.blocker[i] == TreeBlocker:
        world.blocker[i] = 0
  let
    onlyTree = world.plantTree(25, 25)
    w1 = world.spawnUnit(0, PeonUnit, tile2(24, 25))
    w2 = world.spawnUnit(0, PeonUnit, tile2(24, 26))
  doAssert world.applyHarvest(0, w1, onlyTree, 1)
  doAssert world.applyHarvest(0, w2, onlyTree, 1)
  for tick in 0 ..< 10:
    world.tickWorld(nil)
  let
    u1 = world.units[world.unitIndex(w1)]
    u2 = world.units[world.unitIndex(w2)]
  doAssert u1.targetTile == tile2(25, 25) and u1.state == UnitChopping
  doAssert u2.targetTile == tile2(25, 25) and u2.state == UnitChopping

block ignoresBuildingBlockedAndFarTrees:
  let world = trafficFixture(0, "open").world
  for i in 0 ..< world.treeWood.len:
    if world.treeWood[i] > 0:
      world.treeWood[i] = 0
      if world.blocker[i] == TreeBlocker:
        world.blocker[i] = 0
  # Occupied tree at (25, 25); blocked tree at (27, 25) hemmed in by trees/buildings;
  # distant tree at (29, 25) is 4 tiles away (> 3-tile radius).
  let
    treeA = world.plantTree(25, 25)
    blockedTree = world.plantTree(27, 25)
    farTree = world.plantTree(29, 25)
  for dy in -1'i32 .. 1'i32:
    for dx in -1'i32 .. 1'i32:
      if dx == 0 and dy == 0: continue
      let idx = world.map.tileIndex(27 + dx, 25 + dy)
      world.blocker[idx] = TreeBlocker
  let
    w1 = world.spawnUnit(0, PeonUnit, tile2(24, 25))
    w2 = world.spawnUnit(0, PeonUnit, tile2(24, 26))
    u1 = world.units[world.unitIndex(w1)]
    u2 = world.units[world.unitIndex(w2)]
  u1.state = UnitChopping
  u1.targetTile = tile2(25, 25)
  u1.stateTicks = ChopTicks
  u2.state = UnitToTree
  u2.targetTile = tile2(25, 25)
  u2.harvestCenter = tile2(25, 25)
  world.tickWorld(nil)
  doAssert u2.state == UnitChopping and u2.targetTile == tile2(25, 25),
    "worker should share treeA when nearby tree is building-blocked and other tree is >3 tiles away"
  doAssert treeA != blockedTree and treeA != farTree

echo "Worker tree spreading tests passed"
