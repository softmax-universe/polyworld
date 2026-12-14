## Fidelity tests and real-match benchmarks for `lvd.render-track` (`rendertrack.nim`).
##
## Imported by `tests/unit_tests.nim` for fast CI verification (round-trip fidelity,
## backward-scrub fog-of-war non-leakage, error validation, and smoke benchmark).
## Run directly (`nim r -d:release games/light_vs_dark/tests/test_rendertrack.nim`)
## to execute the full real-match benchmark matrix across duel/pairs/battle/heavy-6p.

import
  std/[math, os, strformat, tables],
  ../[content, game, maps, presets, replays, rendertrack, sim]

when isMainModule:
  import std/[algorithm, monotimes, random]

proc loadBotSource(name = "base"): string =
  let candidate = currentSourcePath().parentDir / ".." / "players" / (name & ".bas")
  if fileExists(candidate):
    return readFile(candidate)
  let fallback = currentSourcePath().parentDir / ".." / ".." / ".." / "coworld" / "lvd" / "players" / "base.bas"
  if fileExists(fallback):
    return readFile(fallback)
  "end\n"

proc assertFramesEqual(
    expected, actual: RenderFrame,
    posScale: uint16,
    context: string
) =
  doAssert actual.tick == expected.tick, context & ": tick mismatch"
  doAssert actual.over == expected.over, context & ": over mismatch"
  doAssert actual.winner == expected.winner, context & ": winner mismatch"
  doAssert actual.choppedTreeCount == expected.choppedTreeCount,
    context & ": choppedTreeCount mismatch"
  doAssert actual.players == expected.players, context & ": players mismatch"

  let posTol = 1.0'f32 / float32(posScale) + 1e-5'f32
  let angTol = (2.0'f32 * PI.float32) / 256.0'f32 + 1e-4'f32

  doAssert actual.units.len == expected.units.len,
    &"{context}: unit count {actual.units.len} != {expected.units.len}"
  for i in 0 ..< expected.units.len:
    let
      a = actual.units[i]
      e = expected.units[i]
    doAssert a.id == e.id, context & ": unit id mismatch"
    doAssert a.owner == e.owner, context & ": unit owner mismatch"
    doAssert a.kind == e.kind, context & ": unit kind mismatch"
    doAssert abs(a.x - e.x) <= posTol, context & ": unit x mismatch"
    doAssert abs(a.z - e.z) <= posTol, context & ": unit z mismatch"
    var angDiff = abs(a.facing - e.facing)
    if angDiff > PI.float32:
      angDiff = 2.0'f32 * PI.float32 - angDiff
    doAssert angDiff <= angTol, context & ": unit facing mismatch"
    doAssert a.hp == e.hp, context & ": unit hp mismatch"
    doAssert a.maxHp == e.maxHp, context & ": unit maxHp mismatch"
    doAssert a.mana == e.mana, context & ": unit mana mismatch"
    doAssert a.animSlot == e.animSlot, context & ": unit animSlot mismatch"
    doAssert a.animPhase == e.animPhase,
      &"{context}: unit {a.id} animPhase {a.animPhase} != {e.animPhase} (slot={a.animSlot})"
    doAssert a.carryPack == e.carryPack, context & ": unit carryPack mismatch"
    doAssert a.flags == e.flags, context & ": unit flags mismatch"

  doAssert actual.buildings == expected.buildings, context & ": buildings mismatch"
  doAssert actual.projectiles.len == expected.projectiles.len,
    context & ": projectile count mismatch"
  for i in 0 ..< expected.projectiles.len:
    let
      a = actual.projectiles[i]
      e = expected.projectiles[i]
    doAssert a.id == e.id and a.owner == e.owner and a.kind == e.kind and
      a.ageTicks == e.ageTicks, context & ": projectile meta mismatch"
    doAssert abs(a.x - e.x) < 1e-4'f32 and abs(a.y - e.y) < 1e-4'f32 and
      abs(a.z - e.z) < 1e-4'f32, context & ": projectile pos mismatch"
    doAssert abs(a.vx - e.vx) < 1e-4'f32 and abs(a.vy - e.vy) < 1e-4'f32 and
      abs(a.vz - e.vz) < 1e-4'f32, context & ": projectile vel mismatch"

  doAssert actual.sightBits == expected.sightBits, context & ": sightBits mismatch"

echo "Testing RenderTrack round-trip fidelity, backward-scrub fog, and validation"
block roundTripAndBackwardFogParity:
  let botSrc = loadBotSource("base")
  var cfg = defaultConfig(2)
  cfg.seed = 2026
  cfg.maxTicks = 1200
  initializeLocalMatch(cfg, @[botSrc, botSrc])
  defer:
    run = nil
  # Give both seats extra opening resources so construction stages & woodcutting happen early.
  for seat in 0 ..< run.world.players.len:
    run.world.players[seat].gold += 1500
    run.world.players[seat].wood += 1000

  var sha: array[32, byte]
  for i in 0 ..< 32:
    sha[i] = byte((i * 17 + 5) and 0xFF)

  let
    rec = initRenderTrackRecorder(run.world, sha)
    side = int(run.world.map.side)
    tiles = side * side

  # Save exact ground-truth snapshots at selected ticks spanning multiple 24-tick chunks.
  let sampleTicks = [0'i32, 1, 12, 23, 24, 25, 48, 71, 72, 240, 480, 720, 960, 1199]
  var
    expectedFrames: Table[int32, RenderFrame]
    expectedExplored: Table[int32, seq[seq[uint8]]]
    expectedTrees: Table[int32, seq[TileEdit]]
    sawFoundation = false
    sawWalls = false
    sawChoppedTree = false

  rec.recordTick(run.world)
  expectedFrames[0] = captureRenderFrame(run.world)
  expectedExplored[0] = run.world.explored
  expectedTrees[0] = run.world.terrainEdits

  for tick in 1'i32 ..< 1200'i32:
    advanceGame(verifyHash = false, recordMetrics = false)
    rec.recordTick(run.world)
    if run.world.terrainEdits.len > 0:
      sawChoppedTree = true
    for b in run.world.buildings:
      if b.state == BuildingUnderConstruction:
        if b.buildTotal > 0 and b.buildTicks <= b.buildTotal div 2:
          sawWalls = true
        else:
          sawFoundation = true
    if tick in sampleTicks:
      expectedFrames[tick] = captureRenderFrame(run.world)
      expectedExplored[tick] = run.world.explored
      expectedTrees[tick] = run.world.terrainEdits

  let bytes = finishRenderTrack(rec)
  let track = openRenderTrack(bytes)

  doAssert track.schemaVersion == RenderTrackSchemaVersion
  doAssert track.gameVersion == ReplayGameVersion
  doAssert track.tapeSha256 == sha
  doAssert track.mapSeed == cast[uint32](cfg.seed)
  doAssert int(track.mapSize) == side
  doAssert int(track.seatCount) == 2
  doAssert int(track.tickRateHz) == int(TickRate)
  doAssert track.totalTicks == 1200
  doAssert track.chunkTicks == DefaultChunkTicks
  doAssert track.chunkOffsets.len == 50
  doAssert track.appearanceCatalog.len >= 2
  doAssert track.activityBins.len > 0

  # Verify zigzag random-order decoding (late -> early -> boundary -> late) catches any leak.
  let zigzagOrder = [1199'i32, 0, 720, 23, 24, 25, 960, 12, 480, 1, 72, 71, 240, 48, 0]
  for t in zigzagOrder:
    let frame = track.decodeRenderFrame(t)
    assertFramesEqual(expectedFrames[t], frame, track.posScale, "tick=" & $t)

    # Verify exact per-seat sight & exploration with zero future leaks on backward seeks!
    for seat in 0 ..< 2:
      for tileIdx in 0 ..< tiles:
        let
          expExplored = expectedExplored[t][seat][tileIdx] != 0
          gotExplored = track.isTileExplored(seat, tileIdx, t)
        doAssert gotExplored == expExplored,
          &"Exploration mismatch/future-leak at tick={t} seat={seat} tile={tileIdx}: got={gotExplored} exp={expExplored}"

    # Verify exact monotonic chopped trees prefix.
    let expEdits = expectedTrees[t]
    doAssert frame.choppedTreeCount == int32(expEdits.len)
    for i in 0 ..< expEdits.len:
      doAssert track.choppedTrees[i].tick == expEdits[i].tick
      doAssert int32(track.choppedTrees[i].tileIdx) == expEdits[i].index

  # Explicitly assert that later ticks actually explored MORE tiles than tick 0,
  # proving the backward-scrub non-leak assertion above was non-vacuous.
  var explored0, exploredEnd = 0
  for tileIdx in 0 ..< tiles:
    if track.isTileExplored(0, tileIdx, 0): inc explored0
    if track.isTileExplored(0, tileIdx, 1199): inc exploredEnd
  doAssert exploredEnd > explored0, "Expected bots to explore additional tiles over 1200 ticks"
  doAssert sawFoundation and sawWalls,
    "Expected live bot match to exercise both Foundation and Walls construction stages"
  doAssert sawChoppedTree or expectedTrees[1199].len == 0

  # Header & version rejection checks.
  var badMagic = bytes
  badMagic[0] = byte('X')
  var raised = false
  try: discard openRenderTrack(badMagic)
  except RenderTrackError: raised = true
  doAssert raised, "Corrupted magic must fail"

  var badGameVer = bytes
  let wrongVer = ReplayGameVersion + 1'u16
  badGameVer[10] = byte(wrongVer and 0xFF'u16)
  badGameVer[11] = byte((wrongVer shr 8) and 0xFF'u16)
  raised = false
  try: discard openRenderTrack(badGameVer)
  except RenderTrackError: raised = true
  doAssert raised, "Wrong gameVersion must fail"

echo "PASS RenderTrack round-trip fidelity, backward-scrub fog parity, and validation"

when isMainModule:
  proc nowMs(): float64 =
    float64(getMonoTime().ticks) / 1_000_000.0

  proc percentile(sorted: openArray[float64], p: float64): float64 =
    if sorted.len == 0:
      return 0.0
    let idx = clamp(int(floor(p * float64(sorted.len - 1))), 0, sorted.high)
    sorted[idx]

  type BenchResult = object
    name: string
    players: int
    mapSize: int
    ticks: int
    peakUnits: int
    peakBuildings: int
    choppedTrees: int
    simMs: float64
    recMs: float64
    finishMs: float64
    openMs: float64
    stats: RenderTrackStats
    coldP50Ms: float64
    coldP95Ms: float64
    coldMaxMs: float64
    zigzagP50Ms: float64
    zigzagP95Ms: float64
    zigzagMaxMs: float64
    estEntityCompBytes: int
    estSightCompBytes: int

  proc runScenarioBenchmark(
      name: string,
      cfg: LvdConfig,
      botSrc: string,
      maxRunTicks: int32,
      heavyBoost = false
  ): BenchResult =
    var sources = newSeq[string](cfg.playerCount)
    for i in 0 ..< cfg.playerCount:
      sources[i] = botSrc
    initializeLocalMatch(cfg, sources)
    defer:
      run = nil

    if heavyBoost:
      # Give every seat rich starting resources and extra starting military/workers
      # so large 6-player armies clash continuously across the battlefield.
      for seat in 0'i32 ..< int32(run.world.players.len):
        run.world.players[seat].gold += 8000
        run.world.players[seat].wood += 4000
        let hall = run.world.map.hallOrigin[seat]
        for k in [SoldierUnit, SoldierUnit, ArcherUnit, ArcherUnit, KnightUnit, PeonUnit]:
          let spawn = run.world.freeTileAround(hall, BuildingTable[TownHallBuilding].footprint)
          if run.world.map.inGrid(spawn):
            discard run.world.spawnUnit(seat, k, spawn)
            run.world.players[seat].foodUsed += unitOf(seat, k).food
        run.world.players[seat].foodCap += 24
      run.world.rebuildVision()

    let rec = initRenderTrackRecorder(run.world)
    var
      simMs = 0.0
      recMs = 0.0
      peakUnits = run.world.units.len
      peakBuildings = run.world.buildings.len

    let tRec0 = nowMs()
    rec.recordTick(run.world)
    recMs += nowMs() - tRec0

    for tick in 1'i32 ..< maxRunTicks:
      if run.world.over:
        break
      let tSim = nowMs()
      advanceGame(verifyHash = false, recordMetrics = false)
      simMs += nowMs() - tSim
      let tRec = nowMs()
      rec.recordTick(run.world)
      recMs += nowMs() - tRec
      if run.world.units.len > peakUnits: peakUnits = run.world.units.len
      if run.world.buildings.len > peakBuildings: peakBuildings = run.world.buildings.len

    let tFin = nowMs()
    let bytes = finishRenderTrack(rec)
    let finishMs = nowMs() - tFin

    let tOpen = nowMs()
    let track = openRenderTrack(bytes)
    let openMs = nowMs() - tOpen

    # Measure 100 cold single-chunk decodes (clearing cache before each decode).
    var rng = initRand(424242)
    var coldTimes = newSeqOfCap[float64](100)
    let chunkCount = track.chunkOffsets.len
    for _ in 0 ..< 100:
      let cIdx = rng.rand(chunkCount - 1)
      let targetTick = track.chunkOffsets[cIdx].startTick +
        int32(rng.rand(max(0, int(track.chunkOffsets[cIdx].tickCount) - 1)))
      track.clearChunkCache()
      let t0 = nowMs()
      let f = track.decodeRenderFrame(targetTick)
      coldTimes.add(nowMs() - t0)
      doAssert f.tick == targetTick
    coldTimes.sort()

    # Measure 100 random zigzag seeks (with normal LRU cache active).
    track.clearChunkCache()
    var zigzagTimes = newSeqOfCap[float64](100)
    for _ in 0 ..< 100:
      let targetTick = int32(rng.rand(max(0, int(track.totalTicks) - 1)))
      let t0 = nowMs()
      let f = track.decodeRenderFrame(targetTick)
      zigzagTimes.add(nowMs() - t0)
      doAssert f.tick == targetTick
    zigzagTimes.sort()

    # Estimate proportional compressed split between entity vs sight inside chunks.
    let rawChunkTotal = max(1, rec.stats.rawEntityBytes + rec.stats.rawSightAnchorBytes + rec.stats.rawSightDeltaBytes)
    let estEntityComp = int(round(float64(rec.stats.chunksCompressedBytes) *
      float64(rec.stats.rawEntityBytes) / float64(rawChunkTotal)))
    let estSightComp = rec.stats.chunksCompressedBytes - estEntityComp

    result = BenchResult(
      name: name,
      players: cfg.playerCount,
      mapSize: int(track.mapSize),
      ticks: int(track.totalTicks),
      peakUnits: peakUnits,
      peakBuildings: peakBuildings,
      choppedTrees: track.choppedTrees.len,
      simMs: simMs,
      recMs: recMs,
      finishMs: finishMs,
      openMs: openMs,
      stats: rec.stats,
      coldP50Ms: percentile(coldTimes, 0.50),
      coldP95Ms: percentile(coldTimes, 0.95),
      coldMaxMs: coldTimes[^1],
      zigzagP50Ms: percentile(zigzagTimes, 0.50),
      zigzagP95Ms: percentile(zigzagTimes, 0.95),
      zigzagMaxMs: zigzagTimes[^1],
      estEntityCompBytes: estEntityComp,
      estSightCompBytes: estSightComp
    )

  proc printBenchResult(r: BenchResult) =
    let
      rawTotal = r.stats.metaUncompressedBytes + r.stats.chunksUncompressedBytes
      compTotal = r.stats.totalCompressedBytes
      ratio = if compTotal > 0: float64(rawTotal) / float64(compTotal) else: 0.0
      recPct = if r.simMs > 0: 100.0 * r.recMs / r.simMs else: 0.0
      totalRecPct = if r.simMs > 0: 100.0 * (r.recMs + r.finishMs) / r.simMs else: 0.0
    echo &"\n=== RenderTrack Benchmark: {r.name} ({r.players}p, {r.mapSize}x{r.mapSize}, {r.ticks} ticks, peak {r.peakUnits} units / {r.peakBuildings} bldgs, {r.choppedTrees} trees chopped) ==="
    echo &"  Raw total:        {float64(rawTotal) / 1048576.0:.2f} MiB ({rawTotal} B)"
    echo &"  Compressed total: {float64(compTotal) / 1048576.0:.3f} MiB ({float64(compTotal) / 1024.0:.1f} KiB, {ratio:.1f}x ratio)"
    echo &"    - Header+Index: {float64(r.stats.headerFixedBytes + r.stats.chunkIndexBytes) / 1024.0:.1f} KiB"
    echo &"    - Meta/Explor:  {float64(r.stats.metaCompressedBytes) / 1024.0:.1f} KiB compressed ({float64(r.stats.metaUncompressedBytes) / 1024.0:.1f} KiB raw: explored={float64(r.stats.rawMetaExploredBytes) / 1024.0:.1f} KiB, other={float64(r.stats.rawMetaOtherBytes) / 1024.0:.1f} KiB)"
    echo &"    - Chunks total: {float64(r.stats.chunksCompressedBytes) / 1024.0:.1f} KiB compressed ({float64(r.stats.chunksUncompressedBytes) / 1048576.0:.2f} MiB raw)"
    echo &"        raw split:  entities={float64(r.stats.rawEntityBytes) / 1048576.0:.2f} MiB, sightAnchors={float64(r.stats.rawSightAnchorBytes) / 1048576.0:.2f} MiB, sightDeltas={float64(r.stats.rawSightDeltaBytes) / 1048576.0:.2f} MiB"
    echo &"  Timing:"
    echo &"    - Sim time:     {r.simMs:.1f} ms | recordTick: {r.recMs:.1f} ms ({recPct:.1f}% of sim) | finish+zip: {r.finishMs:.1f} ms (total rec {totalRecPct:.1f}%)"
    echo &"    - openTrack:    {r.openMs:.2f} ms"
    echo &"    - Cold chunk:   p50={r.coldP50Ms:.3f} ms, p95={r.coldP95Ms:.3f} ms, max={r.coldMaxMs:.3f} ms"
    echo &"    - 100 zigzags:  p50={r.zigzagP50Ms:.3f} ms, p95={r.zigzagP95Ms:.3f} ms, max={r.zigzagMaxMs:.3f} ms"

  let
    baseBot = loadBotSource("base")
    beliyBot = loadBotSource("beliy")
    jamesBot = loadBotSource("james-botts-dec-7")
    # Keep the heavy benchmark workload stable when the bundled bot changes.
    macroBot = staticRead("fixtures/macromackie-dec-5.bas")
  var results: seq[BenchResult]

  # 1. duel (2p, SpokeLayout, up to 28,800 ticks)
  block:
    var cfg = defaultConfig(2)
    cfg.seed = 2026
    cfg.maxTicks = 28_800
    results.add runScenarioBenchmark("duel-2p", cfg, baseBot, 28_800)

  # 2. pairs (4p 2v2, SpokeLayout, up to 28,800 ticks)
  block:
    var cfg = defaultConfig(4)
    cfg.seed = 2027
    cfg.setTeamCount(2)
    cfg.maxTicks = 28_800
    results.add runScenarioBenchmark("pairs-4p", cfg, baseBot, 28_800)

  # 3. battle (6p 3v3, NvnLayout Battle Map, up to 28,800 ticks)
  block:
    var cfg = defaultConfig(6)
    cfg.seed = 2028
    cfg.useBattleMap()
    cfg.maxTicks = 28_800
    results.add runScenarioBenchmark("battle-6p", cfg, baseBot, 28_800)

  # 4. heavy-6p-combat (6p 3v3 Battle Map, competitive bots + boosted armies)
  block:
    var cfg = defaultConfig(6)
    cfg.seed = 2029
    cfg.useBattleMap()
    cfg.maxTicks = 28_800
    # Use strong competitive bot if available for maximum unit/combat density.
    let combatBot = if macroBot.len > 100: macroBot elif beliyBot.len > 100: beliyBot elif jamesBot.len > 100: jamesBot else: baseBot
    results.add runScenarioBenchmark("heavy-6p-combat", cfg, combatBot, 28_800, heavyBoost = true)

  for r in results:
    printBenchResult(r)
    doAssert r.coldP95Ms < 15.0, &"Unexpectedly slow cold chunk decode in {r.name}: {r.coldP95Ms:.2f} ms"
