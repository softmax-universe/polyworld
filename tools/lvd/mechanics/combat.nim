## Deterministic tickWorld 4..64 army-size, Lanchester, upgrade, and catapult sweeps.
import
  std/[json, strutils],
  fixxy,
  polyworld/rngs,
  ../../../games/light_vs_dark/[content, sim],
  ../../../games/light_vs_dark/tests/[trafficfixture],
  ../cost_analysis

const BattleHorizonTicks* = 180'i32 * TickRate

proc worldStateHex(w: World): string =
  toHex(stateHash(Game(world: w))).toLowerAscii()

type CombatSideSpec* = object
  kind*: UnitKind
  count*: int32
  levels*: array[ResearchKind, int32]
  gold*, wood*: int32

proc sideResources(kind: UnitKind, count: int32, researchGold = 0'i32): tuple[gold, wood: int32] =
  let u = unitOf(0, kind)
  (u.gold * count + researchGold, u.wood * count)

proc measureSkirmish*(
    caseId, fixtureId, controller: string,
    sideA, sideB: CombatSideSpec,
    seed, mirror: int32,
    chokeHalfWidth = 0'i32
): JsonNode =
  let w = trafficFixture(0, "open", withMine = false).world
  w.maximumTicks = BattleHorizonTicks + TickRate
  w.protectArenaHalls()
  if chokeHalfWidth > 0:
    # Build a 4-tile-deep corridor around x=38..42 leaving y in [40-half..40+half] open.
    for x in 38'i32 .. 42'i32:
      for y in 12'i32 .. 75'i32:
        if y < 40 - chokeHalfWidth or y > 40 + chokeHalfWidth:
          w.blocker[w.map.tileIndex(x, y)] = TreeBlocker
  w.rng = initRng(seed)

  let sides = [sideA, sideB]
  var ids: array[2, seq[int32]]
  var initHp: array[2, int32]

  for sIdx in 0 .. 1:
    let owner = (sIdx.int32 xor mirror)
    let spec = sides[sIdx]
    w.players[owner].researchLevels = spec.levels
    # Wide clean rank formation (up to 16 wide so armies up to 64 deploy in 4 neat rows).
    let width = min(16'i32, max(4'i32, (spec.count + 3) div 4))
    for rank in 0'i32 ..< spec.count:
      let lane = (rank mod width) - (min(width, spec.count) - 1) div 2
      let depth = rank div width
      let x = if owner == 0: 30'i32 - depth else: 50'i32 + depth
      let y = 40'i32 + lane
      let uid = w.spawnUnit(owner, spec.kind, tile2(x, y))
      let u = w.units[w.unitIndex(uid)]
      u.body.facing = if owner == 0: FixedZero else: FixedPi
      u.selfPreservation = true
      ids[sIdx].add uid
      initHp[sIdx] += u.hp

  w.rebuildVision()
  for sIdx in 0 .. 1:
    let owner = (sIdx.int32 xor mirror)
    let targetX = if owner == 0: 56'i32 else: 24'i32
    for uid in ids[sIdx]:
      doAssert w.applyAttackMove(owner, uid, targetX, 40)

  proc aliveStats(sIdx: int): tuple[n, hp: int32] =
    for uid in ids[sIdx]:
      let idx = w.unitIndex(uid)
      if idx >= 0 and w.units[idx].hp > 0 and w.units[idx].state != UnitDying:
        inc result.n
        result.hp += w.units[idx].hp

  var
    firstContactTick = 0'i32
    firstCasualtyTick = 0'i32
    endTick = BattleHorizonTicks
    aStats = aliveStats(0)
    bStats = aliveStats(1)

  # Sample early combat casualty rates at +48t, +96t, +144t after first contact for Lanchester fit.
  var contactSamples = newJArray()
  let sampleOffsets = [48'i32, 96, 144, 240]
  var nextSampleIdx = 0

  let orders: proc(world: World) {.closure.} =
    if controller == "kite": costMicro else: nil

  for tick in 1'i32 .. BattleHorizonTicks:
    w.tickWorld(orders)
    aStats = aliveStats(0)
    bStats = aliveStats(1)
    if firstContactTick == 0 and (aStats.hp < initHp[0] or bStats.hp < initHp[1]):
      firstContactTick = tick
    if firstCasualtyTick == 0 and (aStats.n < sideA.count or bStats.n < sideB.count):
      firstCasualtyTick = tick
    if firstContactTick > 0 and nextSampleIdx < sampleOffsets.len and
        tick - firstContactTick >= sampleOffsets[nextSampleIdx]:
      contactSamples.add %*{
        "dt": tick - firstContactTick,
        "a_alive": aStats.n,
        "b_alive": bStats.n,
        "a_hp": aStats.hp,
        "b_hp": bStats.hp
      }
      inc nextSampleIdx
    if aStats.n == 0 or bStats.n == 0 or w.over:
      endTick = tick
      break

  let outcome =
    if aStats.n == 0 and bStats.n == 0: "draw"
    elif bStats.n == 0: "A"
    elif aStats.n == 0: "B"
    else: "timeout"

  %*{
    "case_id": caseId,
    "fixture_id": fixtureId,
    "inputs": {
      "a_unit": $sideA.kind,
      "b_unit": $sideB.kind,
      "a_count": sideA.count,
      "b_count": sideB.count,
      "a_gold": sideA.gold,
      "a_wood": sideA.wood,
      "b_gold": sideB.gold,
      "b_wood": sideB.wood,
      "controller": controller
    },
    "seed": seed,
    "mirror": mirror,
    "warmup_ticks": 0,
    "measurement_ticks": endTick,
    "stop_reason": if outcome == "timeout": "timeout" else: "eliminated",
    "final_state_hash": worldStateHex(w),
    "metrics": {
      "outcome": outcome,
      "first_contact_tick": firstContactTick,
      "first_casualty_tick": firstCasualtyTick,
      "end_tick": endTick,
      "left_a": aStats.n,
      "left_b": bStats.n,
      "hp_a": aStats.hp,
      "hp_b": bStats.hp,
      "damage_dealt_a": initHp[1] - bStats.hp,
      "damage_dealt_b": initHp[0] - aStats.hp,
      "contact_samples": contactSamples
    }
  }

proc runLanchesterAndScalingSweeps*(fast = false): JsonNode =
  ## Runs controlled 4..64 Lanchester asymmetric mirrors + complete upgrade scaling curves
  ## + Catapult density/dodge sweeps.
  result = newJArray()
  let lanchesterSizes =
    if fast: @[4'i32, 8, 12, 16, 24, 32, 48, 64]
    else: @[4'i32, 6, 8, 10, 12, 16, 20, 24, 32, 40, 48, 56, 64]
  let seeds = if fast: @[73021'i32] else: @[73021'i32, 73022'i32, 73023'i32]
  let mirrors = @[0'i32, 1'i32]

  # 1. Asymmetric homogeneous mirrors (A = N, B = ceil(1.25*N)) in open field and
  #    a narrow 4-tile choke to contrast ranged focus fire vs melee frontage saturation.
  for kind in [SoldierUnit, ArcherUnit, KnightUnit]:
    for n in lanchesterSizes:
      let bigger = n + max(1'i32, n div 4)
      let ra = sideResources(kind, n)
      let rb = sideResources(kind, bigger)
      let sA = CombatSideSpec(kind: kind, count: n, gold: ra.gold, wood: ra.wood)
      let sB = CombatSideSpec(kind: kind, count: bigger, gold: rb.gold, wood: rb.wood)
      for seed in seeds:
        for mirror in mirrors:
          let cid = "lanchester:" & $kind & ":n" & $n & "_vs_" & $bigger & ":s" & $seed & ":m" & $mirror
          result.add measureSkirmish(cid, "lanchester_asym_mirror", "attack_move", sA, sB, seed, mirror)
  for kind in [SoldierUnit, ArcherUnit]:
    for n in @[8'i32, 16, 24, 32, 48]:
      let bigger = n + max(1'i32, n div 4)
      let ra = sideResources(kind, n)
      let rb = sideResources(kind, bigger)
      let sA = CombatSideSpec(kind: kind, count: n, gold: ra.gold, wood: ra.wood)
      let sB = CombatSideSpec(kind: kind, count: bigger, gold: rb.gold, wood: rb.wood)
      for seed in seeds:
        for mirror in mirrors:
          let cid = "lanchester_choke:" & $kind & ":n" & $n & "_vs_" & $bigger & ":s" & $seed & ":m" & $mirror
          result.add measureSkirmish(cid, "lanchester_choke_mirror", "attack_move", sA, sB, seed, mirror, chokeHalfWidth = 2)

  # 2. Complete upgrade break-even curves across 4..64 (nearest whole-unit budget parity,
  # wood=0.5g matching Polyworld convention, charging the next tier gold).
  type UpgradeSweep = object
    id: string
    kind: UnitKind
    research: ResearchKind
    tier: int32

  let upgSweeps = @[
    UpgradeSweep(id: "soldier_te1", kind: SoldierUnit, research: TemperedEdges, tier: 1),
    UpgradeSweep(id: "soldier_te2", kind: SoldierUnit, research: TemperedEdges, tier: 2),
    UpgradeSweep(id: "soldier_rp1", kind: SoldierUnit, research: RunedPlating, tier: 1),
    UpgradeSweep(id: "soldier_rp2", kind: SoldierUnit, research: RunedPlating, tier: 2),
    UpgradeSweep(id: "archer_ka1", kind: ArcherUnit, research: KeenflightArrows, tier: 1),
    UpgradeSweep(id: "archer_ka2", kind: ArcherUnit, research: KeenflightArrows, tier: 2),
    UpgradeSweep(id: "knight_rp2", kind: KnightUnit, research: RunedPlating, tier: 2)
  ]
  let upgSizes =
    if fast: @[4'i32, 6, 7, 8, 10, 12, 15, 16, 20, 24, 30, 32, 40, 48, 56, 64]
    else: @[4'i32, 5, 6, 7, 8, 9, 10, 11, 12, 14, 15, 16, 18, 20, 22, 24, 28, 30, 32, 36, 40, 44, 48, 52, 56, 60, 64]

  for sw in upgSweeps:
    let rs = researchStats(sw.research, sw.tier)
    let u = unitOf(0, sw.kind)
    let unitCost2 = 2 * u.gold + u.wood
    let resCost2 = 2 * rs.gold + rs.wood
    let extraUnits = (resCost2 + unitCost2 div 2) div unitCost2
    for n in upgSizes:
      var lvA = default(array[ResearchKind, int32])
      var lvB = default(array[ResearchKind, int32])
      lvA[sw.research] = sw.tier
      lvB[sw.research] = sw.tier - 1
      let ra = sideResources(sw.kind, n, rs.gold)
      let rb = sideResources(sw.kind, n + extraUnits, 0)
      let sA = CombatSideSpec(kind: sw.kind, count: n, levels: lvA, gold: ra.gold, wood: ra.wood)
      let sB = CombatSideSpec(kind: sw.kind, count: n + extraUnits, levels: lvB, gold: rb.gold, wood: rb.wood)
      let ctrl = if sw.kind == ArcherUnit: "kite" else: "attack_move"
      for seed in seeds:
        for mirror in mirrors:
          let cid = "upgrade_curve:" & sw.id & ":n" & $n & ":s" & $seed & ":m" & $mirror
          result.add measureSkirmish(cid, "upgrade_curve_" & sw.id, ctrl, sA, sB, seed, mirror)

  # 3. Cross-unit scaling: Archers vs Soldiers (equal cost) & Knights vs Soldiers (equal cost).
  let crossSizes = @[4'i32, 8, 16, 32, 64]
  for n in crossSizes:
    # Equal wood=0.5g budget: Soldier = 400g, Archer = 475g eq, Knight = 850g eq.
    let archerCount = max(1'i32, (n * 800 + 475) div 950)
    let ra = sideResources(ArcherUnit, archerCount)
    let rb = sideResources(SoldierUnit, n)
    for seed in seeds:
      for mirror in mirrors:
        result.add measureSkirmish(
          "cross:archers_vs_soldiers:n" & $n & ":s" & $seed & ":m" & $mirror,
          "cross_archers_vs_soldiers", "kite",
          CombatSideSpec(kind: ArcherUnit, count: archerCount, gold: ra.gold, wood: ra.wood),
          CombatSideSpec(kind: SoldierUnit, count: n, gold: rb.gold, wood: rb.wood),
          seed, mirror
        )
    let knightCount = max(1'i32, (n * 800 + 850) div 1700)
    let rk = sideResources(KnightUnit, knightCount)
    for seed in seeds:
      for mirror in mirrors:
        result.add measureSkirmish(
          "cross:knights_vs_soldiers:n" & $n & ":s" & $seed & ":m" & $mirror,
          "cross_knights_vs_soldiers", "attack_move",
          CombatSideSpec(kind: KnightUnit, count: knightCount, gold: rk.gold, wood: rk.wood),
          CombatSideSpec(kind: SoldierUnit, count: n, gold: rb.gold, wood: rb.wood),
          seed, mirror
        )

  # 4. Catapult splash density & dodge cliff probe.
  for dodge in [false, true]:
    for dist in [4'i32, 6, 8]:
      for targetCount in [1'i32, 4, 9]:
        let w = trafficFixture(0, "open", withMine = false).world
        w.maximumTicks = 480
        w.protectArenaHalls()
        w.rng = initRng(73021)
        let catId = w.spawnUnit(0, CatapultUnit, tile2(25, 40))
        w.units[w.unitIndex(catId)].body.facing = FixedZero
        var tids: seq[int32]
        let sideLen = if targetCount == 1: 1'i32 elif targetCount == 4: 2'i32 else: 3'i32
        var initHp = 0'i32
        for i in 0'i32 ..< targetCount:
          let gx = 25 + dist + (i mod sideLen)
          let gy = 40 + (i div sideLen) - sideLen div 2
          let tid = w.spawnUnit(1, SoldierUnit, tile2(gx, gy))
          let u = w.units[w.unitIndex(tid)]
          u.selfPreservation = dodge
          u.holdFire = true
          doAssert w.applyHoldPosition(1, tid, true)
          tids.add tid
          initHp += u.hp
        w.rebuildVision()
        doAssert w.applyAttackGround(0, catId, 25 + dist, 40)
        for _ in 0 ..< 80:
          w.tickWorld(nil)
        var leftN = 0'i32
        var leftHp = 0'i32
        for tid in tids:
          let idx = w.unitIndex(tid)
          if idx >= 0 and w.units[idx].hp > 0 and w.units[idx].state != UnitDying:
            inc leftN
            leftHp += w.units[idx].hp
        result.add %*{
          "case_id": "catapult:d" & $dist & ":t" & $targetCount & ":dodge_" & $dodge,
          "fixture_id": "catapult_splash_dodge",
          "inputs": {
            "distance_tiles": dist,
            "target_count": targetCount,
            "dodge_enabled": dodge
          },
          "seed": 73021,
          "mirror": 0,
          "warmup_ticks": 0,
          "measurement_ticks": 80,
          "stop_reason": "completed",
          "final_state_hash": worldStateHex(w),
          "metrics": {
            "targets_killed": targetCount - leftN,
            "total_damage_dealt": initHp - leftHp,
            "targets_left": leftN
          }
        }
