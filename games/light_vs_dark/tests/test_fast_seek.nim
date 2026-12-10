## Fast-forward replay seeking skips optional hashing/metrics without changing simulation state,
## and checkpoint cloning never duplicates immutable MapData.

import
  polyworld/tapes,
  ../[content, game, maps, replays, sim]

echo "Testing map-free world cloning and fast-seek advanceGame options"
block:
  let gameMap = generateMap(DefaultSeed, 2)
  gameMap.validateMap()
  let live = newGame(gameMap, 40)
  var players: seq[ReplayPlayerSetup]
  for i, origin in gameMap.hallOrigin:
    players.add ReplayPlayerSetup(
      id: int32(i), startX: int32(origin.x), startY: int32(origin.y)
    )
  live.recorder = initReplayRecorder(Setup(
    mapSeed: DefaultSeed,
    tickRate: uint16(TickRate),
    gridTiles: uint16(gameMap.side),
    decisionTicks: uint16(DecisionTicks),
    maximumTicks: 40'u32,
    mapHash: gameMap.hash,
    contentHash: contentHash(),
    players: players
  ))
  run = live
  for _ in 0 ..< 30:
    advanceGame()
  let
    recorded = live.recorder.data
    finalHash = live.stateHash()

  # Replay with verifyHash=false on intermediate ticks and verifyHash=true on final tick.
  var tampered = recorded
  tampered.hashes[9] = tampered.hashes[9] xor 1'u64
  initializeReplayMatch(tampered)
  let
    snap0 = cloneWorldWithoutMap(run.world)
    initialMetricsSamples = run.history.frames.len
  doAssert snap0.map.side == 0
  doAssert snap0.hasStrippedVisionCaches()
  doAssert run.world.map.side == gameMap.side
  var expectedVisible = newSeq[seq[bool]](run.world.players.len)
  var expectedExplored = newSeq[seq[bool]](run.world.players.len)
  for p in 0 ..< run.world.players.len:
    expectedVisible[p].setLen(gameMap.passable.len)
    expectedExplored[p].setLen(gameMap.passable.len)
    for y in 0'i32 ..< gameMap.side:
      for x in 0'i32 ..< gameMap.side:
        let idx = gameMap.tileIndex(x, y)
        expectedVisible[p][idx] = run.world.visible(int32(p), x, y)
        expectedExplored[p][idx] = run.world.explored(int32(p), x, y)
  for step in 1 .. 30:
    advanceGame(verifyHash = (step == 30), recordMetrics = false)
  doAssert run.world.tick == 30
  doAssert run.stateHash() == finalHash
  doAssert run.hashCheck.mismatches == 0
  doAssert run.history.frames.len == initialMetricsSamples

  # Restoring keeps the live world's immutable MapData intact, reconstructs exact
  # derived vision caches, and verifyHash=true catches mismatches.
  restoreWorldKeepingMap(run.world, snap0)
  doAssert run.world.tick == 0
  doAssert run.world.map.side == gameMap.side
  doAssert run.world.map.hash == gameMap.hash
  for p in 0 ..< run.world.players.len:
    for y in 0'i32 ..< gameMap.side:
      for x in 0'i32 ..< gameMap.side:
        let idx = gameMap.tileIndex(x, y)
        doAssert run.world.visible(int32(p), x, y) == expectedVisible[p][idx]
        doAssert run.world.explored(int32(p), x, y) == expectedExplored[p][idx]
  run.replayPlayer.syncCursor(0)
  for step in 1 .. 10:
    advanceGame(verifyHash = true, recordMetrics = false)
  doAssert run.hashCheck.mismatches == 1
  run = nil

echo "LvD fast-seek and map-free checkpoint tests passed"
