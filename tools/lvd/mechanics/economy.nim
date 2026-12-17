## Deterministic tickWorld economy probes for gold mining and wood chopping.
import
  std/[json, strutils],
  polyworld/rngs,
  ../../../games/light_vs_dark/[bots, content, maps, sim],
  ../../../games/light_vs_dark/tests/[constructionfixture, trafficfixture]

const
  GoldWarmupTicks* = 50'i32 * TickRate   # 1,200 ticks
  GoldMeasureTicks* = 300'i32 * TickRate # 7,200 ticks (5 sim minutes)
  WoodDepletionTicks* = 300'i32 * TickRate

proc worldStateHex(w: World): string =
  toHex(stateHash(Game(world: w))).toLowerAscii()

proc measureGoldTrial(
    fixtureId: string,
    distanceLabel: int32,
    hallOrigin, mineOrigin: Tile2,
    workers, seed, mirror: int32
): JsonNode =
  var m = openTrafficMap(players = 2)
  # Place opponent Hall in opposite corner well clear of the test mine.
  m.hallOrigin = @[hallOrigin, tile2(3, 3)]
  m.mines = @[MineSpot(id: FirstMineId, origin: mineOrigin, gold: 1_000_000)]
  let w = newWorld(m, GoldWarmupTicks + GoldMeasureTicks + TickRate)
  w.rng = initRng(seed)

  # Remove default opening peons while keeping buildings and lookup tables intact.
  w.units.setLen(0)
  for slot in w.unitSlot.mitems: slot = -1
  for tile in w.occupancy.mitems: tile = 0

  var hallIdx = -1
  var mineIdx = -1
  for i, b in w.buildings:
    if b.kind == TownHallBuilding and b.owner == 0: hallIdx = i
    elif b.kind == GoldMineBuilding: mineIdx = i
  doAssert hallIdx >= 0 and mineIdx >= 0
  let hall = w.buildings[hallIdx]
  let mine = w.buildings[mineIdx]

  # Assert legal placement via engine exclusion rule.
  for fy in 0'i32 ..< hall.footprint.depth:
    for fx in 0'i32 ..< hall.footprint.width:
      doAssert not inMineExclusion(
        hall.origin.x.int32 + fx, hall.origin.y.int32 + fy,
        mine.origin, mine.footprint
      ), "Illegal Hall placement inside mine exclusion: " & fixtureId

  let routeCost = w.miningRouteCost(hall, mine)
  doAssert routeCost >= 0, "Unreachable mine route for " & fixtureId
  let botCap = w.miningCapacity(0, routeCost)

  # Spawn workers around Hall perimeter and issue ordinary harvest orders.
  for _ in 0'i32 ..< workers:
    let spawnTile = w.freeTileAround(hall.origin, hall.footprint)
    doAssert spawnTile != NoTile, "No free spawn tile around Hall"
    let uid = w.spawnUnit(0, PeonUnit, spawnTile)
    doAssert w.applyHarvest(0, uid, mine.id, 0)
  w.rebuildVision()

  var
    goldAtWarmup = 0'i64
    mineGoldAtWarmup = 0'i32
    firstDepositTick = 0'i32
    completedDeposits = 0'i32
    mineEntries = 0'i32
    mineOccupiedTicks = 0'i32
    queueWorkerTicks = 0'i32
    blockedExitTicks = 0'i32
    prevGathered = 0'i64
    prevInside = newSeq[bool](workers)
    prevGold = 0'i64

  let totalTicks = GoldWarmupTicks + GoldMeasureTicks
  for tick in 1'i32 .. totalTicks:
    w.tickWorld(nil)
    let curGathered = w.players[0].goldGathered
    if curGathered > prevGathered and firstDepositTick == 0:
      firstDepositTick = tick
    if tick == GoldWarmupTicks:
      goldAtWarmup = curGathered
      mineGoldAtWarmup = w.buildings[mineIdx].goldLeft
      prevGold = curGathered
      for i, u in w.units:
        if u.owner == 0 and u.kind == PeonUnit and i < prevInside.len:
          prevInside[i] = (u.state == UnitInMine)
    elif tick > GoldWarmupTicks:
      if curGathered > prevGold:
        completedDeposits += int32((curGathered - prevGold) div GoldPerTrip)
        prevGold = curGathered
      let mRef = w.buildings[mineIdx]
      if mRef.minersInside > 0:
        inc mineOccupiedTicks
      for i, u in w.units:
        if u.owner != 0 or u.kind != PeonUnit: continue
        let inside = u.state == UnitInMine
        if i < prevInside.len:
          if inside and not prevInside[i]:
            inc mineEntries
          prevInside[i] = inside
        if inside and u.stateTicks == 0:
          inc blockedExitTicks
        elif u.state == UnitToMine and mRef.minersInside > 0 and
            adjacentToFootprint(mRef.origin, mRef.footprint, u.tile.x.int32, u.tile.y.int32):
          inc queueWorkerTicks
    prevGathered = curGathered

  let goldGathered = w.players[0].goldGathered - goldAtWarmup
  let mineGoldRemoved = int64(mineGoldAtWarmup - w.buildings[mineIdx].goldLeft)
  let caseId = "gold:" & fixtureId & ":n" & $workers & ":s" & $seed & ":m" & $mirror
  %*{
    "case_id": caseId,
    "fixture_id": fixtureId,
    "inputs": {
      "distance_tiles": distanceLabel,
      "hall_origin": [hallOrigin.x.int32, hallOrigin.y.int32],
      "mine_origin": [mineOrigin.x.int32, mineOrigin.y.int32],
      "route_cost": routeCost,
      "workers": workers
    },
    "seed": seed,
    "mirror": mirror,
    "warmup_ticks": GoldWarmupTicks,
    "measurement_ticks": GoldMeasureTicks,
    "stop_reason": "completed",
    "final_state_hash": worldStateHex(w),
    "metrics": {
      "gold_gathered": goldGathered,
      "mine_gold_removed": mineGoldRemoved,
      "completed_deposits": completedDeposits,
      "first_deposit_tick": firstDepositTick,
      "mine_entries": mineEntries,
      "mine_occupied_ticks": mineOccupiedTicks,
      "queue_worker_ticks": queueWorkerTicks,
      "blocked_exit_ticks": blockedExitTicks,
      "bot_capacity_estimate": botCap
    }
  }

proc runGoldScaling*(fast = false): JsonNode =
  ## Runs controlled 1..12 miner sweeps across distances 3..12, 14 plus tight diagonal.
  result = newJArray()
  let mineOrigin = tile2(40, 40)
  let seeds = if fast: @[73021'i32] else: @[73021'i32, 73022'i32]
  let mirrors = @[0'i32, 1'i32]

  # Axial distances 3..12 and 14 (d=3 is the closest legal axial Hall placement).
  let distances = @[3'i32, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14]
  for d in distances:
    let maxWorkers = if d <= 8: 10'i32 elif d <= 10: 12'i32 else: 16'i32
    for workers in 1'i32 .. maxWorkers:
      for seed in seeds:
        for mirror in mirrors:
          let hallOrigin =
            if mirror == 0: tile2(35 - d, 40) # West of mine: east edge (35-d)+4, gap to 39 = d
            else: tile2(44 + d, 40)           # East of mine: west edge (44+d)-1, gap to 43 = d
          result.add measureGoldTrial(
            "axial_d" & $d, d, hallOrigin, mineOrigin, workers, seed, mirror
          )

  # Tightest legal diagonal expansion placement (verified via inMineExclusion).
  # Mine at (40,40) footprint 3x3 -> center (41.5, 41.5).
  # Hall 4x3 at (34, 36): corner tile (37, 38) has center (37.5, 38.5) -> dx=-4, dy=-3 -> r^2=25 (excluded!).
  # Hall 4x3 at (33, 36): corner tile (36, 38) -> dx=-5, dy=-3 -> r^2=34 > 25 (LEGAL!).
  # Hall 4x3 at (34, 35): corner tile (37, 37) -> dx=-4, dy=-4 -> r^2=32 > 25 (LEGAL!).
  for workers in 1'i32 .. 8'i32:
    for seed in seeds:
      for mirror in mirrors:
        let hallOrigin =
          if mirror == 0: tile2(34, 35)
          else: tile2(45, 45)
        result.add measureGoldTrial(
          "tight_diagonal", 4, hallOrigin, mineOrigin, workers, seed, mirror
        )

proc makeForestMap(hallOrigin: Tile2, forestMinX, forestMaxX, forestMinY, forestMaxY: int32): MapData =
  result = openTrafficMap(players = 2)
  result.mines.setLen(0)
  result.hallOrigin = @[hallOrigin, tile2(72, 72)]
  for y in forestMinY .. forestMaxY:
    for x in forestMinX .. forestMaxX:
      let idx = result.tileIndex(x, y)
      result.treeWood[idx] = WoodPerTree

proc measureWoodDepletionTrial(
    depotKind: BuildingKind,
    distanceTiles, workers, seed: int32
): JsonNode =
  let hallOrigin = tile2(16, 40)
  var forestStartX: int32
  var depotOrigin: Tile2
  if depotKind == TownHallBuilding:
    depotOrigin = hallOrigin
    # Hall occupies x=16..19; forest starts at 19 + distanceTiles + 1 = 20 + distanceTiles.
    forestStartX = hallOrigin.x.int32 + BuildingTable[TownHallBuilding].footprint.width + distanceTiles
  else:
    # Place Lumber Mill (2x2) adjacent to forest distance; keep Hall far away at (3, 3)
    # so workers always drop off wood at the Lumber Mill.
    depotOrigin = tile2(18, 40)
    forestStartX = depotOrigin.x.int32 + BuildingTable[LumberMillBuilding].footprint.width + distanceTiles

  let actualHall = if depotKind == TownHallBuilding: hallOrigin else: tile2(3, 3)
  let m = makeForestMap(actualHall, forestStartX, forestStartX + 14, 24, 56)
  let w = newWorld(m, WoodDepletionTicks + TickRate)
  w.rng = initRng(seed)
  w.units.setLen(0)
  for slot in w.unitSlot.mitems: slot = -1
  for tile in w.occupancy.mitems: tile = 0

  var depotFootprint = BuildingTable[depotKind].footprint
  if depotKind == LumberMillBuilding:
    discard w.addFixtureBuilding(0, LumberMillBuilding, depotOrigin.x.int32, depotOrigin.y.int32)

  let initialTreeIdx = w.map.tileIndex(forestStartX, 41)
  doAssert w.treeWood[initialTreeIdx] == WoodPerTree

  for _ in 0'i32 ..< workers:
    let sp = w.freeTileAround(depotOrigin, depotFootprint)
    doAssert sp != NoTile
    let uid = w.spawnUnit(0, PeonUnit, sp)
    doAssert w.applyHarvest(0, uid, initialTreeIdx, 1)
  w.rebuildVision()

  var
    firstDepositTick = 0'i32
    wood30s, wood60s, wood120s, wood300s: int64
    treesFelled = 0'i32
    initialTrees = 0'i32
  for v in w.treeWood:
    if v > 0: inc initialTrees

  for tick in 1'i32 .. WoodDepletionTicks:
    w.tickWorld(nil)
    let cur = w.players[0].woodGathered
    if cur > 0 and firstDepositTick == 0:
      firstDepositTick = tick
    if tick == 30 * TickRate: wood30s = cur
    elif tick == 60 * TickRate: wood60s = cur
    elif tick == 120 * TickRate: wood120s = cur
    elif tick == 300 * TickRate: wood300s = cur

  var remainingTrees = 0'i32
  for v in w.treeWood:
    if v > 0: inc remainingTrees
  treesFelled = initialTrees - remainingTrees

  let depotName = if depotKind == TownHallBuilding: "hall" else: "mill"
  %*{
    "case_id": "wood:depletion:" & depotName & ":d" & $distanceTiles & ":n" & $workers & ":s" & $seed,
    "fixture_id": "wood_depletion_" & depotName,
    "inputs": {
      "depot": $depotKind,
      "distance_tiles": distanceTiles,
      "workers": workers
    },
    "seed": seed,
    "mirror": 0,
    "warmup_ticks": 0,
    "measurement_ticks": WoodDepletionTicks,
    "stop_reason": "completed",
    "final_state_hash": worldStateHex(w),
    "metrics": {
      "wood_30s": wood30s,
      "wood_60s": wood60s,
      "wood_120s": wood120s,
      "wood_300s": wood300s,
      "first_deposit_tick": firstDepositTick,
      "trees_felled": treesFelled
    }
  }

proc measureSharedTreePlateau(workers, seed: int32): JsonNode =
  ## Measures exact depletion ticks for N synchronized choppers sharing one isolated tree.
  let hallOrigin = tile2(16, 40)
  let treeX = 24'i32
  let treeY = 41'i32
  let m = makeForestMap(hallOrigin, treeX, treeX, treeY, treeY)
  let w = newWorld(m, 120 * TickRate)
  w.rng = initRng(seed)
  w.units.setLen(0)
  for slot in w.unitSlot.mitems: slot = -1
  for tile in w.occupancy.mitems: tile = 0

  let treeIdx = w.map.tileIndex(treeX, treeY)
  # Spawn all workers directly adjacent to the isolated tree so chopping starts simultaneously.
  let ring = [
    tile2(treeX - 1, treeY), tile2(treeX + 1, treeY),
    tile2(treeX, treeY - 1), tile2(treeX, treeY + 1),
    tile2(treeX - 1, treeY - 1), tile2(treeX - 1, treeY + 1),
    tile2(treeX + 1, treeY - 1), tile2(treeX + 1, treeY + 1)
  ]
  doAssert workers in 1'i32 .. ring.len.int32
  for i in 0'i32 ..< workers:
    let uid = w.spawnUnit(0, PeonUnit, ring[i])
    doAssert w.applyHarvest(0, uid, treeIdx, 1)
  w.rebuildVision()

  var depletedTick = 0'i32
  var depositedTick = 0'i32
  for tick in 1'i32 .. 120 * TickRate:
    w.tickWorld(nil)
    if depletedTick == 0 and w.treeWood[treeIdx] == 0:
      depletedTick = tick
    if depositedTick == 0 and w.players[0].woodGathered >= WoodPerTree:
      depositedTick = tick
      break

  %*{
    "case_id": "wood:shared_tree:n" & $workers & ":s" & $seed,
    "fixture_id": "wood_shared_tree",
    "inputs": {
      "depot": "TownHallBuilding",
      "distance_tiles": 4,
      "workers": workers
    },
    "seed": seed,
    "mirror": 0,
    "warmup_ticks": 0,
    "measurement_ticks": 120 * TickRate,
    "stop_reason": if depletedTick > 0: "depleted" else: "timeout",
    "final_state_hash": worldStateHex(w),
    "metrics": {
      "tree_depleted_tick": depletedTick,
      "all_wood_deposited_tick": depositedTick,
      "wood_gathered": w.players[0].woodGathered
    }
  }

proc runWoodScaling*(fast = false): JsonNode =
  result = newJArray()
  let seed = 73021'i32
  let distances = if fast: @[4'i32, 8, 12] else: @[4'i32, 6, 8, 10, 12]
  let workerCounts = if fast: @[1'i32, 2, 4, 6, 8] else: @[1'i32, 2, 3, 4, 5, 6, 7, 8]
  for depot in [TownHallBuilding, LumberMillBuilding]:
    for d in distances:
      for n in workerCounts:
        result.add measureWoodDepletionTrial(depot, d, n, seed)
  for n in 1'i32 .. 8'i32:
    result.add measureSharedTreePlateau(n, seed)
