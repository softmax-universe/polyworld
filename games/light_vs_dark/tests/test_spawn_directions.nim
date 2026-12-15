## Exercise real training completions and mirrored Battle Map openings.
import trafficfixture, constructionfixture, ../ordermarkers

proc ready(w: World, id: int32, kind: UnitKind) =
  let i = w.buildingIndex(id)
  doAssert w.applyTrain(w.buildings[i].owner, id, kind.ord.int32)
  w.buildings[i].trainTicks = 1

proc arena(): tuple[w: World, id: int32] =
  let w = trafficFixture(0, "open", withMine = false).world
  w.players[0].foodUsed = 0
  let id = w.addFixtureBuilding(0, BarracksBuilding, 13, 39)
  w.ready(id, SoldierUnit)
  (w, id)

block mirroredBarracks:
  for attack in [false, true]:
    for swap in [false, true]:
      let w = trafficFixture(0, "open", withMine = false).world
      for side in 0'i32 .. 1:
        let
          player = if swap: 1 - side else: side
          x = if side == 0: 14'i32 else: 65'i32
          goal = if side == 0: 34'i32 else: 45'i32
          id = w.addFixtureBuilding(player, BarracksBuilding, x - 1, 39)
        w.players[player].foodUsed = 0
        w.ready(id, SoldierUnit)
        doAssert w.applySetRally(player, id, goal, 40, attackMove = attack)
      w.tickWorld(nil)
      doAssert w.units.len == 2
      for u in w.units:
        let left = (u.owner == 0) != swap
        doAssert u.tile == (if left: tile2(16, 40) else: tile2(63, 40))
        doAssert u.goal == (if left: tile2(34, 40) else: tile2(45, 40))
        doAssert u.attackMove == attack
      for _ in 0 ..< TickRate * 30:
        w.tickWorld(nil)
        if w.units[0].state == UnitIdle or w.units[1].state == UnitIdle: break
      for u in w.units:
        doAssert u.state == UnitIdle
        doAssert u.tile == (if (u.owner == 0) != swap: tile2(34, 40) else: tile2(45, 40))

block clearedRallyPrefersCenterWithoutIssuingOrders:
  let (w, id) = arena()
  doAssert w.applySetRally(0, id, 4, 40)
  doAssert w.applyClearRally(0, id)
  w.tickWorld(nil)
  doAssert w.units[0].tile == tile2(16, 40)
  doAssert w.units[0].state == UnitIdle and not w.units[0].hasGoal

block occupiedAndBlockedExits:
  let (w, id) = arena()
  doAssert w.applySetRally(0, id, 34, 40)
  discard w.spawnUnit(0, PeonUnit, tile2(16, 40))
  w.blocker[w.map.tileIndex(16, 41)] = TreeBlocker
  w.tickWorld(nil)
  doAssert w.units[^1].tile == tile2(16, 39)

block skipSealedPocketAndPreviewTheActualExit:
  let (w, id) = arena()
  doAssert w.applySetRally(0, id, 34, 40)
  for tile in [tile2(16, 39), tile2(16, 41), tile2(17, 40)]:
    w.blocker[w.map.tileIndex(tile)] = TreeBlocker
  doAssert w.tileFree(16, 40)
  var cache: OrderTrailCache
  let trails = cache.selectedOrderTrails(w, [id], 0)
  doAssert trails.len == 1
  doAssert cache.selectedOrderTrails(w, [id], 0) == trails
  w.tickWorld(nil)
  doAssert w.units[0].tile == tile2(16, 42)
  doAssert trails[0].points[0] == fixedVec2(16.5'fx, 42.5'fx)

block surroundedWaitsUntilAnExitOpens:
  let (w, id) = arena()
  doAssert w.applySetRally(0, id, 34, 40)
  for y in 38'i32 .. 42:
    for x in 12'i32 .. 16:
      if w.tileOpen(x, y): w.blocker[w.map.tileIndex(x, y)] = TreeBlocker
  w.tickWorld(nil)
  doAssert w.units.len == 0 and w.players[0].foodUsed == 0
  doAssert w.productionSite(id).queueLength == 1
  w.blocker[w.map.tileIndex(12, 41)] = NoEntity
  w.tickWorld(nil)
  doAssert w.units.len == 1 and w.units[0].tile == tile2(12, 41)
  doAssert w.productionSite(id).queueLength == 0

block goldRallyUsesMineCenterEvenWhenClickingItsCorner:
  let w = trafficFixture(0, "miners").world
  w.players[0].foodUsed = 0
  doAssert w.applySetRally(0, FirstBuildingId, 57, 39)
  w.ready(FirstBuildingId, PeonUnit)
  w.tickWorld(nil)
  doAssert w.units[0].tile == tile2(24, 40)
  doAssert w.units[0].state == UnitToMine and w.units[0].sourceId == FirstMineId

block woodRallyFollowsReplacementTree:
  let
    w = trafficFixture(0, "miners").world
    original = tile2(30, 40)
    replacement = tile2(21, 30)
  w.players[0].foodUsed = 0
  for tile in [original, replacement]:
    w.treeWood[w.map.tileIndex(tile)] = WoodPerTree
    w.blocker[w.map.tileIndex(tile)] = TreeBlocker
  doAssert w.applySetRally(0, FirstBuildingId, original.x, original.y)
  w.ready(FirstBuildingId, PeonUnit)
  w.treeWood[w.map.tileIndex(original)] = 0
  w.blocker[w.map.tileIndex(original)] = NoEntity
  inc w.pathTerrainRevision
  w.tickWorld(nil)
  doAssert w.units[0].tile == tile2(21, 38)
  doAssert w.units[0].state == UnitToTree and w.units[0].targetTile == replacement
  doAssert w.units[0].harvestCenter == original

block woodRallyTracksClaimsEvenAfterPreview:
  let
    w = trafficFixture(0, "miners").world
    original = tile2(30, 40)
    alternate = tile2(30, 42)
  w.players[0].foodUsed = 0
  for tile in [original, alternate]:
    w.treeWood[w.map.tileIndex(tile)] = WoodPerTree
    w.blocker[w.map.tileIndex(tile)] = TreeBlocker
  doAssert w.applySetRally(0, FirstBuildingId, original.x, original.y)
  var cache: OrderTrailCache
  proc exitPoint(): FixedVec2 =
    cache.selectedOrderTrails(w, [FirstBuildingId], 0)[0].points[0]
  doAssert exitPoint() == fixedVec2(24.5'fx, 40.5'fx)
  let worker = w.spawnUnit(0, PeonUnit, tile2(28, 40))
  doAssert w.applyHarvest(0, worker, w.map.tileIndex(original), 1)
  doAssert exitPoint() == fixedVec2(24.5'fx, 42.5'fx)
  w.ready(FirstBuildingId, PeonUnit)
  w.tickWorld(nil)
  doAssert w.units[^1].tile == tile2(24, 42)
  doAssert w.units[^1].targetTile == alternate

block homeWorkersAndMiningLanesRotateTogether:
  let
    map = generateMap(2026, 2, MapSettings(layout: NvnLayout))
    w = newWorld(map, TickRate * 120)
  var
    mine: array[2, Building]
    hall: array[2, Building]
    workers: array[2, seq[Tile2]]
  for i, node in map.nodes:
    if node.kind == SpawnNode:
      mine[node.player] = w.buildings[w.buildingIndex(map.mines[i].id)]
  for b in w.buildings:
    if b.kind == TownHallBuilding: hall[b.owner] = b
  for u in w.units:
    doAssert u.kind == PeonUnit and u.state == UnitIdle
    workers[u.owner].add u.tile
    doAssert w.applyHarvest(u.owner, u.id, mine[u.owner].id, 0)
  let row = map.topRow + map.height div 2
  proc mirrored(t: Tile2): Tile2 = tile2(map.side - 1 - t.x, 2 * row - t.y)
  doAssert workers[0].len == StartingPeons and workers[1].len == StartingPeons
  for i, tile in workers[0]:
    doAssert tile.x == hall[0].origin.x + hall[0].footprint.width
    doAssert workers[1][i] == mirrored(tile)
  for outbound in [true, false]:
    doAssert w.goldLaneNode(hall[1], mine[1], outbound) ==
      mirrored(w.goldLaneNode(hall[0], mine[0], outbound))
  for _ in 0 ..< TickRate * 30:
    w.tickWorld(nil)
    if w.players[0].goldGathered > 0 or w.players[1].goldGathered > 0: break
  doAssert w.players[0].goldGathered > 0
  doAssert w.players[0].goldGathered == w.players[1].goldGathered
  for seconds in [30, 60]:
    while w.tick < TickRate * seconds: w.tickWorld(nil)
    doAssert w.players[0].goldGathered == w.players[1].goldGathered

echo "Directional training exits and mirrored openings passed"
