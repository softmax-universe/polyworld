## Deterministic tickWorld Tower & Repair Hold probes.
import
  std/[json, strutils],
  polyworld/rngs,
  ../../../games/light_vs_dark/[content, maps, sim],
  ../../../games/light_vs_dark/tests/[constructionfixture, trafficfixture]

const RepairHorizonTicks* = 90'i32 * TickRate # 2,160 ticks (90s siege test)

proc worldStateHex(w: World): string =
  toHex(stateHash(Game(world: w))).toLowerAscii()

proc measureTowerHoldTrial(
    towerUpgrade: TowerUpgrade,
    towerPlating: int32,
    repairers: int32,
    attackerKind: UnitKind,
    attackResearch: ResearchKind,
    attackLevel: int32,
    attackerCount: int32,
    bankGold, bankWood: int32,
    seed, mirror: int32
): JsonNode =
  let w = trafficFixture(0, "open", withMine = false).world
  w.maximumTicks = RepairHorizonTicks + TickRate
  w.rng = initRng(seed)

  let defOwner = mirror
  let atkOwner = 1'i32 - mirror
  w.players[defOwner].gold = bankGold
  w.players[defOwner].wood = bankWood
  w.players[defOwner].researchLevels[RunedPlating] = towerPlating
  if attackLevel > 0:
    w.players[atkOwner].researchLevels[attackResearch] = attackLevel

  # Move Halls far away to avoid any interference.
  for b in w.buildings.mitems:
    if b.kind != TownHallBuilding: continue
    for blk in w.blocker.mitems:
      if blk == b.id: blk = 0
    b.origin = tile2(if b.owner == 0: 2 else: 74, 2)
    for fy in 0 ..< b.footprint.depth:
      for fx in 0 ..< b.footprint.width:
        w.blocker[w.map.tileIndex(b.origin.x.int32 + fx, b.origin.y.int32 + fy)] = b.id

  let towerX = if defOwner == 0: 36'i32 else: 42'i32
  let towerY = 40'i32
  let towerId = w.addFixtureBuilding(defOwner, TowerBuilding, towerX, towerY, upgrade = towerUpgrade)
  let towerMaxHp = w.buildings[w.buildingIndex(towerId)].maxHp

  # Place repairers on the protected rear perimeter of the 2x2 tower.
  let rearX = if defOwner == 0: towerX - 1 else: towerX + 2
  let sideOffsets = [
    tile2(rearX, towerY), tile2(rearX, towerY + 1),
    tile2(towerX, towerY - 1), tile2(towerX + 1, towerY - 1),
    tile2(towerX, towerY + 2), tile2(towerX + 1, towerY + 2)
  ]
  var repairerIds: seq[int32]
  for i in 0'i32 ..< repairers:
    let pid = w.spawnUnit(defOwner, PeonUnit, sideOffsets[i])
    doAssert w.applyHoldPosition(defOwner, pid, true)
    repairerIds.add pid

  # Place attackers facing the tower cleanly within walk/fire range.
  let atkStartX =
    if attackerKind == CatapultUnit:
      (if defOwner == 0: towerX + 7 else: towerX - 6)
    elif attackerKind == ArcherUnit:
      (if defOwner == 0: towerX + 5 else: towerX - 4)
    else:
      (if defOwner == 0: towerX + 4 else: towerX - 3)
  var attackerIds: seq[int32]
  for i in 0'i32 ..< attackerCount:
    let lane = (i mod 7) - min(6'i32, attackerCount - 1) div 2
    let depth = i div 7
    let ax = if defOwner == 0: atkStartX + depth else: atkStartX - depth
    let ay = towerY + lane
    let aid = w.spawnUnit(atkOwner, attackerKind, tile2(ax, ay))
    let u = w.units[w.unitIndex(aid)]
    u.selfPreservation = true
    attackerIds.add aid

  w.rebuildVision()
  for aid in attackerIds:
    discard w.applyAttack(atkOwner, aid, towerId)

  var
    minTowerHp = towerMaxHp
    towerDeathTick = 0'i32
    endTick = RepairHorizonTicks
    stopReason = "timeout"

  let repairHook: proc(world: World) {.closure.} =
    proc(world: World) =
      let tIdx = world.buildingIndex(towerId)
      if tIdx < 0 or world.buildings[tIdx].hp <= 0:
        return
      if world.buildings[tIdx].hp < world.buildings[tIdx].maxHp:
        for pid in repairerIds:
          let pIdx = world.unitIndex(pid)
          if pIdx < 0: continue
          let u = world.units[pIdx]
          if u.hp > 0 and u.state notin {UnitToRepair, UnitRepairing, UnitDying}:
            discard world.applyRepair(defOwner, pid, towerId)

  for tick in 1'i32 .. RepairHorizonTicks:
    w.tickWorld(repairHook)
    let tIdx = w.buildingIndex(towerId)
    let curTowerHp = if tIdx >= 0 and w.buildings[tIdx].state != BuildingDying: w.buildings[tIdx].hp else: 0'i32
    if curTowerHp < minTowerHp: minTowerHp = curTowerHp
    var aliveAtk = 0'i32
    for aid in attackerIds:
      let aIdx = w.unitIndex(aid)
      if aIdx >= 0 and w.units[aIdx].hp > 0 and w.units[aIdx].state != UnitDying:
        inc aliveAtk
    if curTowerHp <= 0:
      towerDeathTick = tick
      endTick = tick
      stopReason = "eliminated"
      break
    if aliveAtk == 0:
      endTick = tick
      stopReason = "completed"
      break

  let tIdx = w.buildingIndex(towerId)
  let towerAlive = tIdx >= 0 and w.buildings[tIdx].hp > 0 and w.buildings[tIdx].state != BuildingDying
  let towerEndHp = if towerAlive: w.buildings[tIdx].hp else: 0'i32
  var atkLeft = 0'i32
  for aid in attackerIds:
    let aIdx = w.unitIndex(aid)
    if aIdx >= 0 and w.units[aIdx].hp > 0 and w.units[aIdx].state != UnitDying:
      inc atkLeft
  var repLeft = 0'i32
  for pid in repairerIds:
    let pIdx = w.unitIndex(pid)
    if pIdx >= 0 and w.units[pIdx].hp > 0 and w.units[pIdx].state != UnitDying:
      inc repLeft

  let bankTag = if bankGold >= 10_000: "funded" else: "finite"
  let caseId = "repair:" & $towerUpgrade & ":p" & $towerPlating & ":r" & $repairers &
    ":" & $attackerKind & "_l" & $attackLevel & "_n" & $attackerCount & ":" & bankTag &
    ":s" & $seed & ":m" & $mirror
  %*{
    "case_id": caseId,
    "fixture_id": "tower_repair_hold_" & bankTag,
    "inputs": {
      "tower_upgrade": $towerUpgrade,
      "tower_plating": towerPlating,
      "repairers": repairers,
      "attacker_unit": $attackerKind,
      "attack_research": $attackResearch,
      "attack_level": attackLevel,
      "attacker_count": attackerCount,
      "bank_gold": bankGold,
      "bank_wood": bankWood
    },
    "seed": seed,
    "mirror": mirror,
    "warmup_ticks": 0,
    "measurement_ticks": endTick,
    "stop_reason": stopReason,
    "final_state_hash": worldStateHex(w),
    "metrics": {
      "tower_survived": towerAlive,
      "tower_max_hp": towerMaxHp,
      "tower_min_hp": minTowerHp,
      "tower_end_hp": towerEndHp,
      "tower_death_tick": towerDeathTick,
      "attackers_left": atkLeft,
      "repairers_left": repLeft,
      "gold_spent_repair": bankGold - w.players[defOwner].gold,
      "wood_spent_repair": bankWood - w.players[defOwner].wood
    }
  }

proc runTowerRepairProbes*(fast = false): JsonNode =
  result = newJArray()
  let seeds = if fast: @[73021'i32] else: @[73021'i32, 73022'i32]
  let mirrors = @[0'i32, 1'i32]

  # Core Guard Tower P0/P1/P2 repair equilibrium matrix (bracketing theoretical N*(K)).
  type ProbeSpec = object
    tower: TowerUpgrade
    plating: int32
    repairers: seq[int32]
    attacker: UnitKind
    research: ResearchKind
    atkLv: int32
    counts: seq[int32]
    finiteToo: bool

  let specs = @[
    ProbeSpec(tower: GuardTowerUpgrade, plating: 0, repairers: @[0'i32, 1, 2],
      attacker: SoldierUnit, research: TemperedEdges, atkLv: 0,
      counts: @[4'i32, 8, 9, 12, 16, 20, 24], finiteToo: true),
    ProbeSpec(tower: GuardTowerUpgrade, plating: 0, repairers: @[0'i32, 1, 2],
      attacker: SoldierUnit, research: TemperedEdges, atkLv: 2,
      counts: @[3'i32, 5, 6, 8, 10, 12, 16, 20], finiteToo: true),
    ProbeSpec(tower: GuardTowerUpgrade, plating: 1, repairers: @[0'i32, 1],
      attacker: SoldierUnit, research: TemperedEdges, atkLv: 2,
      counts: @[5'i32, 8, 10, 12, 16, 20], finiteToo: false),
    ProbeSpec(tower: GuardTowerUpgrade, plating: 0, repairers: @[0'i32, 1, 2],
      attacker: ArcherUnit, research: KeenflightArrows, atkLv: 0,
      counts: @[2'i32, 3, 4, 6, 8, 10], finiteToo: false),
    ProbeSpec(tower: GuardTowerUpgrade, plating: 0, repairers: @[0'i32, 1],
      attacker: KnightUnit, research: TemperedEdges, atkLv: 0,
      counts: @[4'i32, 6, 8, 10], finiteToo: false),
    ProbeSpec(tower: GuardTowerUpgrade, plating: 0, repairers: @[0'i32, 1, 2, 4],
      attacker: CatapultUnit, research: TemperedEdges, atkLv: 0,
      counts: @[1'i32, 2], finiteToo: false),
    ProbeSpec(tower: CannonTowerUpgrade, plating: 0, repairers: @[0'i32, 1, 2],
      attacker: SoldierUnit, research: TemperedEdges, atkLv: 2,
      counts: @[4'i32, 6, 8, 12], finiteToo: false),
    ProbeSpec(tower: CannonTowerUpgrade, plating: 0, repairers: @[0'i32, 1],
      attacker: KnightUnit, research: TemperedEdges, atkLv: 0,
      counts: @[3'i32, 5, 8], finiteToo: false),
    ProbeSpec(tower: GuardTowerUpgrade, plating: 0, repairers: @[0'i32, 1],
      attacker: SpiderUnit, research: TemperedEdges, atkLv: 0,
      counts: @[4'i32, 6, 8], finiteToo: false),
    ProbeSpec(tower: GuardTowerUpgrade, plating: 0, repairers: @[0'i32, 1, 2],
      attacker: SummonUnit, research: TemperedEdges, atkLv: 0,
      counts: @[1'i32, 2], finiteToo: false)
  ]

  for sp in specs:
    for rep in sp.repairers:
      for cnt in sp.counts:
        for seed in seeds:
          for mirror in mirrors:
            result.add measureTowerHoldTrial(
              sp.tower, sp.plating, rep, sp.attacker, sp.research, sp.atkLv,
              cnt, 50_000, 50_000, seed, mirror
            )
        if sp.finiteToo and rep == 1 and cnt in [8'i32, 12]:
          result.add measureTowerHoldTrial(
            sp.tower, sp.plating, rep, sp.attacker, sp.research, sp.atkLv,
            cnt, 60, 60, seeds[0], 0
          )
