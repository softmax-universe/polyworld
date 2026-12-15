## Resolve simultaneous resource claims in the live tick, swapping both the
## worker creation order and the player slots at fixed physical positions.
import trafficfixture, constructionfixture

proc workers(w: World, sites: array[2, Tile2], reverse, swap: bool): array[2, Unit] =
  for i in 0'i32 .. 1:
    let
      side = if reverse: 1 - i else: i
      owner = if swap: 1 - side else: side
      id = w.spawnUnit(owner, PeonUnit, sites[side])
    result[side] = w.units[w.unitIndex(id)]

proc contestGold(seed: int32, reverse, swap: bool): int =
  let
    w = trafficFixture(0, "open").world
    mine = w.buildingIndex(FirstMineId)
    pair = w.workers([tile2(56, 40), tile2(60, 40)], reverse, swap)
  w.map.seed = seed
  w.buildings[mine].goldLeft = 7
  for u in w.units:
    doAssert w.applyHarvest(u.owner, u.id, FirstMineId, 0)
  w.tickWorld(nil)
  doAssert w.buildings[mine].goldLeft == 0
  doAssert w.buildings[mine].minersInside == 1
  result = ord(pair[1].state == UnitInMine)
  doAssert pair[result].state == UnitInMine and pair[result].carryGold == 7
  doAssert pair[1 - result].state == UnitIdle and pair[1 - result].carryGold == 0

block lastGoldHasNoPermanentWinner:
  var winners: set[0 .. 1]
  for seed in 1'i32 .. 8:
    let side = contestGold(seed, false, false)
    winners.incl side
    doAssert contestGold(seed, true, false) == side
    doAssert contestGold(seed, false, true) == side
    doAssert contestGold(seed, true, true) == side
  doAssert winners == {0 .. 1}

block earlierArrivalGetsFirstVacancy:
  let
    w = trafficFixture(0, "open").world
    mine = w.buildingIndex(FirstMineId)
    late = w.spawnUnit(0, PeonUnit, tile2(60, 40))
    waiting = w.spawnUnit(1, PeonUnit, tile2(56, 40))
    inside = w.spawnUnit(0, PeonUnit, tile2(58, 38))
  doAssert w.applyHarvest(0, inside, FirstMineId, 0)
  w.tickWorld(nil)
  doAssert w.applyHarvest(1, waiting, FirstMineId, 0)
  w.tickWorld(nil)
  doAssert w.units[w.unitIndex(waiting)].state == UnitToMine
  w.units[w.unitIndex(inside)].stateTicks = 1
  doAssert w.applyHarvest(0, late, FirstMineId, 0)
  w.tickWorld(nil)
  doAssert w.buildings[mine].minersInside == MinersPerMine
  doAssert w.units[w.unitIndex(waiting)].state == UnitInMine
  doAssert w.units[w.unitIndex(late)].state == UnitToMine

block enteringMineLeavesOtherOccupantOnTile:
  let
    w = trafficFixture(0, "open").world
    tile = tile2(56, 40)
    miner = w.spawnUnit(0, PeonUnit, tile)
    outside = w.spawnUnit(0, PeonUnit, tile)
  w.units[w.unitIndex(outside)].body.pos.x = 56.03'fx
  doAssert w.applyHarvest(0, miner, FirstMineId, 0)
  w.tickWorld(nil)
  doAssert w.units[w.unitIndex(miner)].state == UnitInMine
  doAssert w.occupancy[w.map.tileIndex(tile)] == outside
  doAssert not w.tileFree(tile.x, tile.y)

proc tree(w: World, tile: Tile2, stock: int32): int32 =
  result = w.map.tileIndex(tile)
  w.treeWood[result] = stock.int16
  w.blocker[result] = TreeBlocker

proc contestWood(reverse, swap, alternate: bool): int =
  let
    w = trafficFixture(0, "open").world
    target = tile2(35, 40)
    other = tile2(35, 43)
    tree = w.tree(target, 3)
    pair = w.workers([tile2(34, 40), tile2(36, 40)], reverse, swap)
  if alternate: discard w.tree(other, WoodPerTrip)
  for u in w.units:
    doAssert w.applyHarvest(u.owner, u.id, tree, 1)
    doAssert u.targetTile == target
  w.tickWorld(nil)
  if alternate:
    result = ord(pair[1].state == UnitChopping)
    doAssert pair[result].state == UnitChopping and pair[result].targetTile == target
    doAssert pair[1 - result].state == UnitToTree and pair[1 - result].targetTile == other
    return
  for u in pair:
    doAssert u.state == UnitChopping
    u.stateTicks = ChopTicks - FirstChopHitTicks + 1
  w.tickWorld(nil)
  doAssert w.treeWood[tree] == 0 and w.terrainEdits.len == 1
  result = ord(pair[1].carryWood == 2)
  doAssert pair[result].carryWood == 2 and pair[1 - result].carryWood == 1

block simultaneousTreeArrivalsAndFinalSwings:
  for alternate in [false, true]:
    let side = contestWood(false, false, alternate)
    doAssert contestWood(true, false, alternate) == side
    doAssert contestWood(false, true, alternate) == side
    doAssert contestWood(true, true, alternate) == side

proc chosenMill(reverse: bool): Tile2 =
  let
    w = trafficFixture(0, "open", withMine = false).world
    sites = [tile2(30, 40), tile2(50, 40)]
  for i in 0 .. 1:
    let site = sites[if reverse: 1 - i else: i]
    discard w.addFixtureBuilding(0, LumberMillBuilding, site.x, site.y)
  let mill = w.nearestDropOff(0, tile2(40, 40), true)
  w.tickWorld(nil)
  doAssert w.nearestDropOff(0, tile2(40, 40), true) == mill
  w.buildings[w.buildingIndex(mill)].origin

doAssert chosenMill(false) == chosenMill(true)
echo "Mine queues, wood sharing, and depot ties are independent of slot and creation order"
