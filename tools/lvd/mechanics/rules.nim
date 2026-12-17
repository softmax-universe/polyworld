## Compiled Light vs Dark mechanics rules, ABI, and derived tables.
## Every constant and effective stat is read directly from the game modules.
import
  std/[algorithm, json, math, strutils],
  fixxy,
  polyworld/rngs,
  ../../../games/light_vs_dark/[
    bots, content, diplomacies, mappings, maps, passiveresearch, replays, sim, versions
  ],
  ../../../games/light_vs_dark/tests/[constructionfixture, trafficfixture]

type Rational = tuple[num, den: int64]

proc simplify(num, den: int64): Rational =
  if den == 0:
    return (0'i64, 1'i64)
  if num == 0:
    return (0'i64, 1'i64)
  let g = gcd(abs(num), abs(den))
  if den < 0:
    (-num div g, -den div g)
  else:
    (num div g, den div g)

proc mulRat(a, b: Rational): Rational =
  simplify(a.num * b.num, a.den * b.den)

proc expectedUnitRoll(damageTenths: int32): Rational =
  ## Stochastic rounding preserves the exact tenth value as expectation.
  simplify(damageTenths.int64, CombatStatScale.int64)

proc expectedTowerRoll(damageTenths: int32): Rational =
  ## Mirrors sim.nim's towerAttackDamage: roundCombatDamage then uniform [ceil(m/2), m].
  if damageTenths <= 0:
    return (0'i64, 1'i64)
  let
    lowMax = (damageTenths div CombatStatScale).int64
    frac = (damageTenths mod CombatStatScale).int64
    highMax = lowMax + 1
  proc meanForMax(m: int64): Rational =
    if m <= 0:
      return (0'i64, 1'i64)
    let lo = (m + 1) div 2
    simplify(lo + m, 2)
  let
    mLow = meanForMax(lowMax)
    mHigh = meanForMax(highMax)
    pHigh = simplify(frac, CombatStatScale.int64)
    pLow = simplify(CombatStatScale.int64 - frac, CombatStatScale.int64)
    tLow = mulRat(pLow, mLow)
    tHigh = mulRat(pHigh, mHigh)
  simplify(tLow.num * tHigh.den + tHigh.num * tLow.den, tLow.den * tHigh.den)

proc ceilDivPos(num, den: int64): int64 =
  if num <= 0 or den <= 0: 0'i64
  else: (num + den - 1) div den

proc addBuildingClosure(kind: BuildingKind, required: var set[BuildingKind]) =
  if kind in required:
    return
  required.incl kind
  for dep in BuildingTable[kind].requires:
    addBuildingClosure(dep, required)

proc detectCentralMineGold(): int32 =
  ## Reads actual central mine stock from map generation without mutating maps.nim.
  let m = generateMap(DefaultSeed)
  result = ExpansionMineGold
  for spot in m.mines:
    if spot.gold > 0 and spot.gold < result:
      result = spot.gold

proc measureProjectileFlight(): JsonNode =
  ## Measures exact projectile flight ticks through tickWorld across legal distances.
  result = newJArray()
  # Catapult stones over legal attack-ground distances 4..8 plus max corner 8.5.
  for dist in [4'i32, 5, 6, 7, 8]:
    let w = trafficFixture(0, "open", withMine = false).world
    w.rng = initRng(73021)
    let catId = w.spawnUnit(0, CatapultUnit, tile2(20, 40))
    w.units[w.unitIndex(catId)].body.facing = FixedZero
    w.rebuildVision()
    doAssert w.applyAttackGround(0, catId, 20 + dist, 40)
    var flight = -1'i32
    var launchTick = -1'i32
    var impactTick = -1'i32
    var actualDistRaw = 0'i32
    for _ in 0 ..< 48:
      w.tickWorld(nil)
      if w.projectiles.len > 0 and w.projectiles[0].impactTick > 0:
        let shot = w.projectiles[0]
        launchTick = w.tick
        impactTick = shot.impactTick
        flight = shot.impactTick - w.tick
        actualDistRaw = int32(length(shot.destination - shot.origin))
        break
    doAssert flight > 0, "Catapult failed to launch at distance " & $dist
    result.add %*{
      "projectile": "SiegeStone",
      "attacker": "CatapultUnit",
      "distance_tiles": dist,
      "distance_raw": actualDistRaw,
      "launch_tick": launchTick,
      "impact_tick": impactTick,
      "flight_ticks": flight
    }

  # Diagonal max-range catapult stone (~8.485 tiles, dx=6 dy=6).
  block:
    let w = trafficFixture(0, "open", withMine = false).world
    w.rng = initRng(73021)
    let catId = w.spawnUnit(0, CatapultUnit, tile2(20, 40))
    w.units[w.unitIndex(catId)].body.facing = FixedZero
    w.rebuildVision()
    doAssert w.applyAttackGround(0, catId, 26, 46)
    var flight = -1'i32
    var launchTick = -1'i32
    var impactTick = -1'i32
    var actualDistRaw = 0'i32
    for _ in 0 ..< 60:
      w.tickWorld(nil)
      if w.projectiles.len > 0 and w.projectiles[0].impactTick > 0:
        let shot = w.projectiles[0]
        launchTick = w.tick
        impactTick = shot.impactTick
        flight = shot.impactTick - w.tick
        actualDistRaw = int32(length(shot.destination - shot.origin))
        break
    doAssert flight > 0, "Catapult failed diagonal launch"
    result.add %*{
      "projectile": "SiegeStone",
      "attacker": "CatapultUnit",
      "distance_tiles": 8,
      "label": "diagonal_6_6",
      "distance_raw": actualDistRaw,
      "launch_tick": launchTick,
      "impact_tick": impactTick,
      "flight_ticks": flight
    }

  # UnitArrow (Archer) distances 1..4.
  for dist in 1'i32 .. 4'i32:
    let w = trafficFixture(0, "open", withMine = false).world
    w.rng = initRng(73021)
    let aId = w.spawnUnit(0, ArcherUnit, tile2(20, 40))
    let tId = w.spawnUnit(1, SoldierUnit, tile2(20 + dist, 40))
    doAssert w.applyHoldPosition(0, aId, true)
    doAssert w.applyHoldPosition(1, tId, true)
    w.rebuildVision()
    doAssert w.applyAttack(0, aId, tId)
    var flight = -1'i32
    var actualDistRaw = 0'i32
    for _ in 0 ..< 24:
      w.tickWorld(nil)
      for shot in w.projectiles:
        if shot.kind == UnitArrow and shot.impactTick > 0:
          flight = shot.impactTick - w.tick
          actualDistRaw = int32(length(shot.destination - shot.origin))
          break
      if flight > 0: break
    doAssert flight > 0, "Archer failed to launch at distance " & $dist
    result.add %*{
      "projectile": "UnitArrow",
      "attacker": "ArcherUnit",
      "distance_tiles": dist,
      "distance_raw": actualDistRaw,
      "flight_ticks": flight
    }

  # TowerArrow (GuardTower) distances 2, 4, 6 and CannonShell (CannonTower) distances 3, 5, 7.
  for (upgrade, projName, dists) in [
    (GuardTowerUpgrade, "TowerArrow", @[2'i32, 4, 6]),
    (CannonTowerUpgrade, "CannonShell", @[3'i32, 5, 7])
  ]:
    for dist in dists:
      let w = trafficFixture(0, "open", withMine = false).world
      w.rng = initRng(73021)
      discard w.addFixtureBuilding(0, TowerBuilding, 20, 40, upgrade = upgrade)
      let tId = w.spawnUnit(1, SoldierUnit, tile2(21 + dist, 40))
      doAssert w.applyHoldPosition(1, tId, true)
      w.rebuildVision()
      var flight = -1'i32
      var actualDistRaw = 0'i32
      for _ in 0 ..< 30:
        w.tickWorld(nil)
        for shot in w.projectiles:
          if shot.impactTick > 0:
            flight = shot.impactTick - w.tick
            actualDistRaw = int32(length(shot.destination - shot.origin))
            break
        if flight > 0: break
      doAssert flight > 0, projName & " failed to launch at distance " & $dist
      result.add %*{
        "projectile": projName,
        "attacker": $upgrade,
        "distance_tiles": dist,
        "distance_raw": actualDistRaw,
        "flight_ticks": flight
      }

proc computeMiningEstimates(): tuple[estimates: JsonNode, legalOffsets: JsonNode] =
  ## Evaluates engine canPlace, miningRouteCost, and miningCapacity across exact geometries.
  result.estimates = newJArray()
  result.legalOffsets = newJArray()
  let mineOrigin = tile2(40, 40)

  proc probePlacement(hx, hy: int32): tuple[legal: bool, routeCost, capacity: int32,
      laneToMine, laneToHall: Tile2] =
    var m = openTrafficMap(players = 2)
    m.mines = @[MineSpot(id: FirstMineId, origin: mineOrigin, gold: 1_000_000)]
    let w = newWorld(m, 1000)
    w.units.setLen(0)
    for slot in w.unitSlot.mitems: slot = -1
    for tile in w.occupancy.mitems: tile = 0
    if not w.canPlace(TownHallBuilding, hx, hy):
      return (false, -1'i32, 0'i32, NoTile, NoTile)
    let hallId = w.addFixtureBuilding(0, TownHallBuilding, hx, hy)
    let hall = w.buildings[w.buildingIndex(hallId)]
    let mine = w.buildings[w.buildingIndex(FirstMineId)]
    let rc = w.miningRouteCost(hall, mine)
    let cap = w.miningCapacity(0, rc)
    let toMine = w.goldLaneNode(hall, mine, true)
    let toHall = w.goldLaneNode(hall, mine, false)
    (true, rc, cap, toMine, toHall)

  # Exact axial West-of-mine placements spanning perimeter distances 4..12 and 14.
  # Hall footprint is 4x3; mine origin is (40,40) footprint 3x3.
  # Perimeter gap = mine.x - (hx + 4). With hx = 40 - 4 - gap = 36 - gap:
  # Wait: perimeter tiles are at hx+4 (east edge of hall) and mine.x-1 (west edge of mine),
  # so routeCost = (mine.x - 1 - (hx + 4)) * OrthogonalCost = (gap - 1) * 128 when gap >= 1.
  # Sweep hx to capture every exact integer orthogonal distance d = routeCost / 128 in 4..14.
  for d in [3'i32, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14]:
    # Try hx so perimeter route cost equals d * 128.
    let hx = mineOrigin.x.int32 - 4 - (d + 1)
    let hy = mineOrigin.y.int32
    let info = probePlacement(hx, hy)
    if info.legal:
      result.estimates.add %*{
        "fixture": "axial_west_d" & $d,
        "hall_origin": [hx, hy],
        "mine_origin": [mineOrigin.x.int32, mineOrigin.y.int32],
        "distance_tiles_target": d,
        "route_cost": info.routeCost,
        "bot_capacity_estimate": info.capacity,
        "lane_to_mine": [info.laneToMine.x.int32, info.laneToMine.y.int32],
        "lane_to_hall": [info.laneToHall.x.int32, info.laneToHall.y.int32]
      }

  # Scan all offsets within [-12..12] x [-12..12] around mineOrigin to find the exact
  # closest legal axial and diagonal Town Hall placements (verifying inMineExclusion!).
  type OffsetCand = object
    dx, dy, routeCost, capacity: int32
  var cands: seq[OffsetCand]
  for dy in -12'i32 .. 12'i32:
    for dx in -12'i32 .. 12'i32:
      let hx = mineOrigin.x.int32 + dx
      let hy = mineOrigin.y.int32 + dy
      # Quick filter via engine inMineExclusion before creating a world.
      var excluded = false
      let hallSize = BuildingTable[TownHallBuilding].footprint
      let mineSize = BuildingTable[GoldMineBuilding].footprint
      for fy in 0'i32 ..< hallSize.depth:
        for fx in 0'i32 ..< hallSize.width:
          if inMineExclusion(hx + fx, hy + fy, mineOrigin, mineSize):
            excluded = true
            break
        if excluded: break
      if excluded: continue
      # Only retain ring near exclusion boundary (within 2 tiles of exclusion).
      var nearBoundary = false
      for fy in -1'i32 .. hallSize.depth:
        for fx in -1'i32 .. hallSize.width:
          if inMineExclusion(hx + fx, hy + fy, mineOrigin, mineSize):
            nearBoundary = true
            break
        if nearBoundary: break
      if not nearBoundary: continue
      let info = probePlacement(hx, hy)
      if info.legal and info.routeCost >= 0:
        cands.add OffsetCand(dx: dx, dy: dy, routeCost: info.routeCost, capacity: info.capacity)

  cands.sort(proc(a, b: OffsetCand): int =
    result = cmp(a.routeCost, b.routeCost)
    if result == 0: result = cmp(a.dx, b.dx)
    if result == 0: result = cmp(a.dy, b.dy))
  for c in cands:
    result.legalOffsets.add %*{
      "dx": c.dx,
      "dy": c.dy,
      "route_cost": c.routeCost,
      "bot_capacity_estimate": c.capacity
    }

proc computeHealCosts(): JsonNode =
  var byWound = newJArray()
  for hp in 1'i32 .. FleshBindMaxHeal:
    byWound.add %*{
      "missing_hp": hp,
      "mana_cost": fleshBindManaCost(hp)
    }
  var byMana = newJArray()
  for mana in 0'i32 .. 10'i32:
    byMana.add %*{
      "mana": mana,
      "affordable_hp": fleshBindAffordableHp(mana)
    }
  # Exact DP V(M): maximum total HP restorable from starting mana M across optimal wound sizes.
  var dp = newSeq[int32](CasterMaxMana + 1)
  for m in 1'i32 .. CasterMaxMana:
    var best = dp[m - 1]
    for h in 1'i32 .. FleshBindMaxHeal:
      let cost = fleshBindManaCost(h)
      if cost <= m:
        best = max(best, dp[m - cost] + h)
    dp[m] = best
  %*{
    "by_missing_hp": byWound,
    "by_mana": byMana,
    "optimal_burst_hp_at_start_mana": dp[CasterStartingMana],
    "optimal_burst_hp_at_max_mana": dp[CasterMaxMana],
    "full_cast_burst_hp_at_start_mana": (CasterStartingMana div fleshBindManaCost(FleshBindMaxHeal)) * FleshBindMaxHeal +
      min(FleshBindMaxHeal, fleshBindAffordableHp(CasterStartingMana mod fleshBindManaCost(FleshBindMaxHeal))),
    "full_cast_burst_hp_at_max_mana": (CasterMaxMana div fleshBindManaCost(FleshBindMaxHeal)) * FleshBindMaxHeal +
      min(FleshBindMaxHeal, fleshBindAffordableHp(CasterMaxMana mod fleshBindManaCost(FleshBindMaxHeal)))
  }

proc exportRulesAndDerived*(): JsonNode =
  let centralMineGold = detectCentralMineGold()
  let limits = overlordLimits()

  # Units table
  var unitsNode = newJObject()
  for kind in UnitKind:
    let s = unitOf(0, kind)
    let zeroLevels = default(array[ResearchKind, int32])
    var reqs = newJArray()
    for b in BuildingKind:
      if b in s.requires:
        reqs.add %($b)
    unitsNode[$kind] = %*{
      "ordinal": kind.ord,
      "gold": s.gold,
      "wood": s.wood,
      "train_ticks": s.trainTicks,
      "hp": s.hp,
      "armor_tenths": s.armorTenths,
      "basic_tenths": s.basicTenths,
      "piercing_tenths": s.piercingTenths,
      "splash_hp": s.splash,
      "miss_percent": s.missPercent,
      "cooldown_ticks": s.cooldownTicks,
      "windup_ticks": attackWindupTicks(kind),
      "range_tiles": s.rangeTiles,
      "sight_tiles": s.sightTiles,
      "food": s.food,
      "trained_at": $s.trainedAt,
      "requires": reqs,
      "is_summon": kind.isSummon,
      "is_trainable": kind.isTrainable,
      "is_caster": kind.isCaster,
      "is_ranged": kind.isRanged,
      "can_attack_on_move": kind.canAttackOnMove,
      "can_dodge_catapult": canDodgeCatapultShots(kind),
      "max_mana": maxMana(kind),
      "move_rating": unitMoveRating(kind, false),
      "loaded_move_rating": unitMoveRating(kind, true),
      "move_milli_tiles": unitMoveMilliTiles(kind, false, 0),
      "loaded_move_milli_tiles": unitMoveMilliTiles(kind, true, 0),
      "move_raw": int32(passiveMoveSpeed(0, kind, zeroLevels, false)),
      "loaded_move_raw": int32(passiveMoveSpeed(0, kind, zeroLevels, true))
    }

  # Buildings table
  var buildingsNode = newJObject()
  for kind in BuildingKind:
    let s = BuildingTable[kind]
    var reqs = newJArray()
    for b in BuildingKind:
      if b in s.requires:
        reqs.add %($b)
    buildingsNode[$kind] = %*{
      "ordinal": kind.ord,
      "gold": s.gold,
      "wood": s.wood,
      "build_ticks": s.buildTicks,
      "hp": s.hp,
      "width": s.footprint.width,
      "depth": s.footprint.depth,
      "sight_tiles": s.sightTiles,
      "food_provided": s.foodProvided,
      "drop_off_gold": s.dropOffGold,
      "drop_off_wood": s.dropOffWood,
      "buildable": kind <= BuildableHigh,
      "requires": reqs
    }

  # Tower upgrades table (using real Building for towerAttackCircle)
  var towersNode = newJObject()
  let baseTower = BuildingTable[TowerBuilding]
  for kind in TowerUpgrade:
    let u = towerUpgradeStats(kind)
    let sampleBuilding = Building(
      kind: TowerBuilding,
      origin: tile2(20, 20),
      footprint: baseTower.footprint,
      towerUpgrade: kind
    )
    let (_, centerRad) = towerAttackCircle(sampleBuilding)
    var reqs = newJArray()
    for b in BuildingKind:
      if b in u.requires:
        reqs.add %($b)
    towersNode[$kind] = %*{
      "ordinal": kind.ord,
      "name": towerUpgradeName(kind),
      "gold": u.gold,
      "wood": u.wood,
      "total_gold": baseTower.gold + u.gold,
      "total_wood": baseTower.wood + u.wood,
      "ticks": u.ticks,
      "hp": u.hp,
      "armor_tenths": u.armor * CombatStatScale,
      "basic_tenths": u.basic * CombatStatScale,
      "piercing_tenths": u.piercing * CombatStatScale,
      "splash_divisor": u.splashDivisor,
      "damage": u.damage,
      "splash": u.splash,
      "cooldown_ticks": u.cooldownTicks,
      "range_tiles": u.rangeTiles,
      "min_range_tiles": u.minRangeTiles,
      "min_range_raw": int32(fixed(u.minRangeTiles)),
      "center_range_raw": if kind == NoTowerUpgrade: 0'i32 else: int32(centerRad),
      "requires": reqs
    }

  # Research table
  var researchNode = newJObject()
  for kind in ResearchKind:
    var lvls = newJArray()
    for lv in 1'i32 .. researchMaxLevel(kind):
      let rs = researchStats(kind, lv)
      lvls.add %*{"level": lv, "gold": rs.gold, "wood": rs.wood, "ticks": rs.ticks}
    researchNode[$kind] = %*{
      "ordinal": kind.ord,
      "name": researchName(kind),
      "producer": $researchBuilding(kind),
      "max_level": researchMaxLevel(kind),
      "levels": lvls
    }

  # Spells table
  var spellsNode = newJObject()
  for kind in SpellKind:
    let sp = spellStats(kind)
    let (windup, cooldown, manaModel, rangeMetric, effectNode) =
      case kind
      of RaiseDeadSpell:
        (SpellWindupTicks, 0'i32, "per_corpse", "euclidean_tile_squared", %*{
          "mana_per_corpse": RaiseDeadManaPerCorpse,
          "summons_unit": "SkeletonUnit",
          "corpse_delay_ticks": CorpseDelayTicks,
          "corpse_ticks": CorpseTicks
        })
      of DarkVisionSpell:
        (SpellWindupTicks, 0'i32, "flat", "any_map_tile", %*{
          "radius_tiles": DarkVisionRadius,
          "duration_ticks": 1
        })
      of FleshBindSpell:
        (0'i32, FleshBindCooldownTicks, "ceil_tenths_per_hp", "chebyshev_or_unit", %*{
          "max_heal_hp": FleshBindMaxHeal,
          "mana_per_hp_tenths": FleshBindManaPerHpTenths,
          "mana_scale": FleshBindManaScale,
          "effect_ticks": FleshBindEffectTicks
        })
      of SpidersSpell:
        (SpellWindupTicks, 0'i32, "per_creature", "adjacent_free_tile", %*{
          "mana_per_spider": sp.mana,
          "max_per_cast": 4,
          "summons_unit": "SpiderUnit"
        })
      of PoisonCloudSpell:
        (SpellWindupTicks, PoisonCloudCooldownTicks, "flat", "chebyshev_explored", %*{
          "radius_tiles": PoisonCloudRadius,
          "damage_per_pulse": PoisonCloudDamage,
          "interval_ticks": PoisonCloudIntervalTicks,
          "duration_ticks": PoisonCloudDurationTicks,
          "pulses": PoisonCloudDurationTicks div PoisonCloudIntervalTicks
        })
      of DaemonSpell:
        (SpellWindupTicks, 0'i32, "flat", "adjacent_free_tile", %*{
          "summons_unit": "SummonUnit"
        })
    spellsNode[$kind] = %*{
      "ordinal": kind.ord,
      "name": spellName(kind),
      "caster": $sp.caster,
      "research": $sp.research,
      "range_tiles": sp.rangeTiles,
      "range_metric": rangeMetric,
      "minimum_mana": sp.mana,
      "mana_model": manaModel,
      "windup_ticks": windup,
      "cooldown_ticks": cooldown,
      "effect": effectNode
    }

  # Complete ABI maps
  proc enumMap[T: enum](): JsonNode =
    result = newJObject()
    for v in T:
      result[$v] = %(v.ord)

  let abiNode = %*{
    "observed_kinds": {
      "ObservedBuilding": ObservedBuilding,
      "ObservedUnit": ObservedUnit,
      "ObservedMine": ObservedMine,
      "ObservedTree": ObservedTree,
      "ObservedCorpse": ObservedCorpse
    },
    "observed_flags": {
      "FlagIdle": FlagIdle,
      "FlagUnderConstruction": FlagUnderConstruction,
      "FlagOrderFailed": FlagOrderFailed,
      "FlagDropOff": FlagDropOff,
      "FlagCarrying": FlagCarrying,
      "FlagNeedsBuilder": FlagNeedsBuilder
    },
    "relations": enumMap[RelationState](),
    "map_pings": enumMap[MapPingKind](),
    "unit_kinds": enumMap[UnitKind](),
    "unit_states": enumMap[UnitState](),
    "building_kinds": enumMap[BuildingKind](),
    "tower_upgrades": enumMap[TowerUpgrade](),
    "research_kinds": enumMap[ResearchKind](),
    "spell_kinds": enumMap[SpellKind](),
    "projectile_kinds": enumMap[ProjectileKind](),
    "resource_kinds": {
      "Gold": 0,
      "Wood": 1
    },
    "replay_actions": {
      "ActionMove": int(ActionMove),
      "ActionAttack": int(ActionAttack),
      "ActionHarvest": int(ActionHarvest),
      "ActionBuild": int(ActionBuild),
      "ActionTrain": int(ActionTrain),
      "ActionSetRally": int(ActionSetRally),
      "ActionCancel": int(ActionCancel),
      "ActionAttackMove": int(ActionAttackMove),
      "ActionDiplomacy": int(ActionDiplomacy),
      "ActionResearch": int(ActionResearch),
      "ActionDeposit": int(ActionDeposit),
      "ActionChat": int(ActionChat),
      "ActionPing": int(ActionPing),
      "ActionRepair": int(ActionRepair),
      "ActionCast": int(ActionCast),
      "ActionUpgradeTower": int(ActionUpgradeTower),
      "ActionClearRally": int(ActionClearRally),
      "ActionCancelTraining": int(ActionCancelTraining),
      "ActionAttackGround": int(ActionAttackGround),
      "ActionHoldFire": int(ActionHoldFire),
      "ActionHoldPosition": int(ActionHoldPosition),
      "ActionSurrender": int(ActionSurrender),
      "ActionFireOnMove": int(ActionFireOnMove),
      "ActionAutoHeal": int(ActionAutoHeal),
      "ActionAutoRaise": int(ActionAutoRaise),
      "ActionSelfPreservation": int(ActionSelfPreservation),
      "ActionCancelQueuedBuild": int(ActionCancelQueuedBuild),
      "ActionRepeatTraining": int(ActionRepeatTraining),
      "ActionCancelResearch": int(ActionCancelResearch)
    },
    "entity_id_ranges": {
      "NoEntity": NoEntity,
      "FirstMineId": FirstMineId,
      "LastMineId": LastMineId,
      "FirstBuildingId": FirstBuildingId,
      "LastBuildingId": LastBuildingId,
      "FirstUnitId": FirstUnitId,
      "LastUnitId": LastUnitId
    },
    "overlord_limits": {
      "max_strings": limits.maxStrings,
      "max_string_length": limits.maxStringLength,
      "max_string_bytes": limits.maxStringBytes,
      "max_source_bytes": limits.maxSourceBytes,
      "max_code_instructions": limits.maxCodeInstructions,
      "max_arrays": limits.maxArrays,
      "max_array_elements": limits.maxArrayElements,
      "max_globals": limits.maxGlobals,
      "max_host_data": limits.maxHostData,
      "max_host_functions": limits.maxHostFunctions,
      "max_routines": limits.maxRoutines,
      "max_parameters": limits.maxParameters,
      "max_registers": limits.maxRegisters,
      "max_syntax_depth": limits.maxSyntaxDepth,
      "max_call_depth": limits.maxCallDepth,
      "max_memory_bytes": limits.maxMemoryBytes,
      "max_instructions": limits.maxInstructions,
      "max_work_units": limits.maxWorkUnits,
      "max_print_bytes": limits.maxPrintBytes
    }
  }

  let rulesNode = %*{
    "clock": {
      "tick_rate": TickRate,
      "decision_ticks": DecisionTicks,
      "vision_ticks": VisionTicks,
      "command_delay_ticks": BotCommandDelayTicks,
      "max_command_delay_ticks": MaxBotCommandDelayTicks,
      "default_match_ticks": DefaultSeconds * TickRate,
      "max_match_ticks": int(MaxMatchTicks),
      "live_speed_num": LiveMatchSpeedNumerator,
      "live_speed_den": LiveMatchSpeedDenominator,
      "wc1_fast_tps": Wc1FastTicksPerSecond,
      "map_ping_ticks": MapPingTicks
    },
    "scales": {
      "fixed_scale": int32(FixedOne),
      "combat_stat_scale": CombatStatScale,
      "orthogonal_cost": OrthogonalCost,
      "diagonal_cost": DiagonalCost,
      "unit_move_speed_percent": UnitMoveSpeedPercent
    },
    "economy": {
      "starting_gold": StartingGold,
      "starting_wood": StartingWood,
      "starting_peons": StartingPeons,
      "gold_per_trip": GoldPerTrip,
      "mine_ticks": MineTicks,
      "miners_per_mine": MinersPerMine,
      "deposit_ticks": DepositTicks,
      "wood_per_trip": WoodPerTrip,
      "wood_per_tree": int32(WoodPerTree),
      "wood_per_chop": WoodPerChop,
      "chop_swing_ticks": ChopSwingTicks,
      "chop_ticks": ChopTicks,
      "hall_mine_radius": TownHallMineRadius,
      "generated_mine_gap": GeneratedMineGap,
      "main_mine_gold": MainMineGold,
      "expansion_mine_gold": ExpansionMineGold,
      "central_mine_gold": centralMineGold,
      "food_cap": FoodCapMax,
      "unit_cap": UnitsPerPlayer,
      "queue_slots": QueueSlots,
      "max_unit_orders": MaxUnitOrders,
      "path_budget_per_player_tick": PathBudgetPerPlayerTick,
      "max_path_expansions": MaxPathExpansions
    },
    "units": unitsNode,
    "buildings": buildingsNode,
    "tower_upgrades": towersNode,
    "research": researchNode,
    "spells": spellsNode,
    "magic": {
      "caster_max_mana": CasterMaxMana,
      "caster_starting_mana": CasterStartingMana,
      "caster_mana_regen_ticks": CasterManaRegenTicks,
      "warlock_mana_regen_ticks": WarlockManaRegenTicks,
      "caster_attack_mana_cost": CasterAttackManaCost,
      "spell_windup_ticks": SpellWindupTicks,
      "summon_decay_ticks": SummonDecayTicks,
      "summon_decay_damage": SummonDecayDamage,
      "corpse_delay_ticks": CorpseDelayTicks,
      "corpse_ticks": CorpseTicks,
      "raise_dead_mana_per_corpse": RaiseDeadManaPerCorpse,
      "flesh_bind_max_heal": FleshBindMaxHeal,
      "flesh_bind_mana_per_hp_tenths": FleshBindManaPerHpTenths,
      "flesh_bind_mana_scale": FleshBindManaScale,
      "flesh_bind_cooldown_ticks": FleshBindCooldownTicks,
      "poison_cloud_radius": PoisonCloudRadius,
      "poison_cloud_damage": PoisonCloudDamage,
      "poison_cloud_interval_ticks": PoisonCloudIntervalTicks,
      "poison_cloud_duration_ticks": PoisonCloudDurationTicks,
      "poison_cloud_cooldown_ticks": PoisonCloudCooldownTicks,
      "dark_vision_radius": DarkVisionRadius
    },
    "combat": {
      "attack_miss_percent": AttackMissPercent,
      "soldier_sword_reach_raw": int32(SoldierSwordReach),
      "catapult_min_range_tiles": CatapultMinRangeTiles,
      "catapult_splash_radius_raw": int32(CatapultSplashRadius),
      "catapult_dodge_radius_raw": int32(CatapultDodgeRadius),
      "catapult_windup_ticks": CatapultWindupTicks,
      "worker_repair_hp": WorkerRepairHp,
      "worker_repair_gold": WorkerRepairGold,
      "worker_repair_wood": WorkerRepairWood,
      "worker_repair_ticks": WorkerRepairTicks,
      "soldier_contact_rider_speed_percent": SoldierContactRiderSpeedPercent,
      "soldier_contact_slow_ticks": SoldierContactSlowTicks,
      "research_damage_per_tier": ResearchDamagePerTier,
      "archer_damage_per_tier": ArcherDamagePerTier,
      "soldier_te2_bonus_tenths": SoldierTemperedEdgesTierTwoBonusTenths,
      "research_armor_per_tier": ResearchArmorPerTier,
      "building_armor_levels": BuildingArmorLevels,
      "worker_armor_levels": WorkerArmorLevels,
      "cavalry_research_levels": CavalryResearchLevels,
      "tower_stagger": TowerStagger,
      "acquire_stagger": AcquireStagger
    },
    "victory": {
      "hall_defeat_grace_ticks": TownHallDefeatGraceTicks,
      "default_match_ticks": DefaultSeconds * TickRate,
      "max_match_ticks": int(MaxMatchTicks)
    },
    "abi": abiNode
  }

  # Derived unit levels (independent upgrade axes!)
  var unitLevelsNode = newJArray()
  for kind in UnitKind:
    let maxAttack =
      if kind == ArcherUnit: researchMaxLevel(KeenflightArrows)
      elif kind in {SoldierUnit, KnightUnit, ClericUnit, MageUnit}: researchMaxLevel(TemperedEdges)
      else: 0'i32
    let attackResearch =
      if kind == ArcherUnit: "KeenflightArrows"
      elif kind in {SoldierUnit, KnightUnit, ClericUnit, MageUnit}: "TemperedEdges"
      else: "none"
    let maxArmor =
      if kind == PeonUnit: WorkerArmorLevels
      else: researchMaxLevel(RunedPlating)
    let maxSpeed =
      if kind == KnightUnit: researchMaxLevel(WindrunnerTraining)
      else: 0'i32
    for atkLv in 0'i32 .. maxAttack:
      for armLv in 0'i32 .. maxArmor:
        for spdLv in 0'i32 .. maxSpeed:
          var lvls = default(array[ResearchKind, int32])
          if attackResearch == "KeenflightArrows": lvls[KeenflightArrows] = atkLv
          elif attackResearch == "TemperedEdges": lvls[TemperedEdges] = atkLv
          lvls[RunedPlating] = armLv
          lvls[WindrunnerTraining] = spdLv
          let eff = passiveUnitStats(0, kind, lvls)
          let mv = passiveMoveSpeed(0, kind, lvls, false)
          let mvLoad = passiveMoveSpeed(0, kind, lvls, true)
          let hitProb = simplify(100 - eff.missPercent, 100)
          let zeroDmg = expectedUnitRoll(mitigatedDamageTenths(eff.basicTenths, eff.piercingTenths, 0))
          let expHit = mulRat(zeroDmg, hitProb)
          let dps = mulRat(expHit, simplify(TickRate.int64, eff.cooldownTicks.int64))
          unitLevelsNode.add %*{
            "unit": $kind,
            "attack_research": attackResearch,
            "attack_level": atkLv,
            "armor_level": armLv,
            "speed_level": spdLv,
            "hp": eff.hp,
            "basic_tenths": eff.basicTenths,
            "piercing_tenths": eff.piercingTenths,
            "armor_tenths": eff.armorTenths,
            "move_milli_tiles": unitMoveMilliTiles(kind, false, spdLv),
            "move_raw": int32(mv),
            "loaded_move_raw": int32(mvLoad),
            "cooldown_ticks": eff.cooldownTicks,
            "zero_armor_dps_num": dps.num,
            "zero_armor_dps_den": dps.den
          }

  # Derived building levels via real World.buildingArmor()
  var buildingLevelsNode = newJArray()
  block:
    let w = trafficFixture(0, "open", withMine = false).world
    for bKind in BuildingKind:
      if bKind == GoldMineBuilding:
        buildingLevelsNode.add %*{
          "building": $bKind,
          "tower_upgrade": "NoTowerUpgrade",
          "armor_level": 0,
          "hp": BuildingTable[bKind].hp,
          "armor_tenths": 0
        }
        continue
      let upgrades =
        if bKind == TowerBuilding: @[NoTowerUpgrade, GuardTowerUpgrade, CannonTowerUpgrade]
        else: @[NoTowerUpgrade]
      for upg in upgrades:
        for armLv in 0'i32 .. BuildingArmorLevels:
          w.players[0].researchLevels[RunedPlating] = armLv
          let hpVal = if bKind == TowerBuilding: towerUpgradeStats(upg).hp else: BuildingTable[bKind].hp
          let bObj = Building(
            owner: 0, kind: bKind, state: BuildingComplete,
            hp: hpVal, maxHp: hpVal, towerUpgrade: upg
          )
          let arm = w.buildingArmor(bObj)
          buildingLevelsNode.add %*{
            "building": $bKind,
            "tower_upgrade": $upg,
            "armor_level": armLv,
            "hp": hpVal,
            "armor_tenths": arm * CombatStatScale
          }

  # Exhaustive damage matrix: every combat attacker profile x every defender armor profile
  type AttackerProfile = object
    id, kind, research: string
    level: int32
    isTower: bool
    basicTenths, piercingTenths, missPercent, cooldownTicks: int32
  type DefenderProfile = object
    id, kind: string
    armorLevel, hp, armorTenths: int32

  var attackers: seq[AttackerProfile]
  for kind in UnitKind:
    let maxAttack =
      if kind == ArcherUnit: researchMaxLevel(KeenflightArrows)
      elif kind in {SoldierUnit, KnightUnit, ClericUnit, MageUnit}: researchMaxLevel(TemperedEdges)
      else: 0'i32
    let researchNameStr =
      if kind == ArcherUnit: "KeenflightArrows"
      elif kind in {SoldierUnit, KnightUnit, ClericUnit, MageUnit}: "TemperedEdges"
      else: "none"
    for lv in 0'i32 .. maxAttack:
      var lvls = default(array[ResearchKind, int32])
      if researchNameStr == "KeenflightArrows": lvls[KeenflightArrows] = lv
      elif researchNameStr == "TemperedEdges": lvls[TemperedEdges] = lv
      let eff = passiveUnitStats(0, kind, lvls)
      attackers.add AttackerProfile(
        id: $kind & ":atk" & $lv,
        kind: $kind,
        research: researchNameStr,
        level: lv,
        isTower: false,
        basicTenths: eff.basicTenths,
        piercingTenths: eff.piercingTenths,
        missPercent: eff.missPercent,
        cooldownTicks: eff.cooldownTicks
      )
  for upg in [GuardTowerUpgrade, CannonTowerUpgrade]:
    let u = towerUpgradeStats(upg)
    attackers.add AttackerProfile(
      id: $upg & ":atk0",
      kind: $upg,
      research: "none",
      level: 0,
      isTower: true,
      basicTenths: u.basic * CombatStatScale,
      piercingTenths: u.piercing * CombatStatScale,
      missPercent: 0,
      cooldownTicks: u.cooldownTicks
    )

  var defenders: seq[DefenderProfile]
  for kind in UnitKind:
    let maxArmor = if kind == PeonUnit: WorkerArmorLevels else: researchMaxLevel(RunedPlating)
    for lv in 0'i32 .. maxArmor:
      var lvls = default(array[ResearchKind, int32])
      lvls[RunedPlating] = lv
      let eff = passiveUnitStats(0, kind, lvls)
      defenders.add DefenderProfile(
        id: $kind & ":arm" & $lv,
        kind: $kind,
        armorLevel: lv,
        hp: eff.hp,
        armorTenths: eff.armorTenths
      )
  for (label, bKind, upg) in [
    ("TowerBase", TowerBuilding, NoTowerUpgrade),
    ("GuardTowerUpgrade", TowerBuilding, GuardTowerUpgrade),
    ("CannonTowerUpgrade", TowerBuilding, CannonTowerUpgrade),
    ("TownHallBuilding", TownHallBuilding, NoTowerUpgrade),
    ("BarracksBuilding", BarracksBuilding, NoTowerUpgrade)
  ]:
    let w = trafficFixture(0, "open", withMine = false).world
    for lv in 0'i32 .. BuildingArmorLevels:
      w.players[0].researchLevels[RunedPlating] = lv
      let hpVal = if bKind == TowerBuilding: towerUpgradeStats(upg).hp else: BuildingTable[bKind].hp
      let bObj = Building(owner: 0, kind: bKind, state: BuildingComplete,
        hp: hpVal, maxHp: hpVal, towerUpgrade: upg)
      defenders.add DefenderProfile(
        id: label & ":arm" & $lv,
        kind: label,
        armorLevel: lv,
        hp: hpVal,
        armorTenths: w.buildingArmor(bObj) * CombatStatScale
      )

  var damageMatrix = newJArray()
  for atk in attackers:
    for defn in defenders:
      let rawTenths = mitigatedDamageTenths(atk.basicTenths, atk.piercingTenths, defn.armorTenths)
      let landed =
        if atk.isTower: expectedTowerRoll(rawTenths)
        else: expectedUnitRoll(rawTenths)
      let hitProb = simplify(100 - atk.missPercent, 100)
      let expHit = mulRat(landed, hitProb)
      let dps = mulRat(expHit, simplify(TickRate.int64, atk.cooldownTicks.int64))
      let htk =
        if landed.num > 0: ceilDivPos(defn.hp.int64 * landed.den, landed.num)
        else: 0'i64
      damageMatrix.add %*{
        "attacker_id": atk.id,
        "attacker": atk.kind,
        "attack_research": atk.research,
        "attack_level": atk.level,
        "is_tower": atk.isTower,
        "defender_id": defn.id,
        "defender": defn.kind,
        "defender_armor_level": defn.armorLevel,
        "defender_hp": defn.hp,
        "defender_armor_tenths": defn.armorTenths,
        "basic_tenths": atk.basicTenths,
        "piercing_tenths": atk.piercingTenths,
        "mitigated_tenths": rawTenths,
        "basic_absorbed": (atk.basicTenths > 0 and defn.armorTenths >= atk.basicTenths),
        "hit_prob_num": hitProb.num,
        "hit_prob_den": hitProb.den,
        "expected_landed_num": landed.num,
        "expected_landed_den": landed.den,
        "expected_hit_num": expHit.num,
        "expected_hit_den": expHit.den,
        "expected_dps_num": dps.num,
        "expected_dps_den": dps.den,
        "expected_htk_ceil": htk
      }

  # Tech paths (shared prerequisite closure, raw gold & wood)
  var techPaths = newJArray()
  for entry in [
    ("Soldiers", SoldierUnit, -1),
    ("Archers", ArcherUnit, -1),
    ("Knights", KnightUnit, -1),
    ("Catapults", CatapultUnit, -1),
    ("Clerics", ClericUnit, -1),
    ("FleshBind", ClericUnit, FleshBindResearch.ord),
    ("RaiseDead", ClericUnit, RaiseDeadResearch.ord),
    ("Mages", MageUnit, -1),
    ("PoisonCloud", MageUnit, PoisonCloudResearch.ord),
    ("Spiders", MageUnit, SpidersResearch.ord),
    ("Daemon", MageUnit, DaemonResearch.ord)
  ]:
    let u = unitOf(0, entry[1])
    var reqs: set[BuildingKind]
    addBuildingClosure(u.trainedAt, reqs)
    for r in u.requires:
      addBuildingClosure(r, reqs)
    var rGold = 0'i32
    var rWood = 0'i32
    var rTicks = 0'i32
    var rName = "none"
    if entry[2] >= 0:
      let rk = ResearchKind(entry[2])
      rName = $rk
      addBuildingClosure(researchBuilding(rk), reqs)
      let rs = researchStats(rk, 1)
      rGold = rs.gold
      rWood = rs.wood
      rTicks = rs.ticks
    var bGold = 0'i32
    var bWood = 0'i32
    var bNames = newJArray()
    for bk in BuildingKind:
      if bk in reqs:
        bNames.add %($bk)
        bGold += BuildingTable[bk].gold
        bWood += BuildingTable[bk].wood
    techPaths.add %*{
      "path": entry[0],
      "unit": $entry[1],
      "research": rName,
      "buildings": bNames,
      "building_gold": bGold,
      "building_wood": bWood,
      "research_gold": rGold,
      "research_wood": rWood,
      "unit_gold": u.gold,
      "unit_wood": u.wood,
      "total_unlock_gold": bGold + rGold,
      "total_unlock_wood": bWood + rWood,
      "first_unit_gold": bGold + rGold + u.gold,
      "first_unit_wood": bWood + rWood + u.wood,
      "research_ticks": rTicks
    }

  let (miningEstimates, legalOffsets) = computeMiningEstimates()
  let serviceCeil = simplify(GoldPerTrip.int64 * MinersPerMine.int64 * TickRate.int64, MineTicks.int64)

  let derivedNode = %*{
    "unit_levels": unitLevelsNode,
    "building_levels": buildingLevelsNode,
    "damage_matrix": damageMatrix,
    "tech_paths": techPaths,
    "projectile_flight": measureProjectileFlight(),
    "heal_costs": computeHealCosts(),
    "mining_service_ceiling_num": serviceCeil.num,
    "mining_service_ceiling_den": serviceCeil.den,
    "mining_estimates": miningEstimates,
    "legal_hall_offsets": legalOffsets
  }

  %*{
    "engine": {
      "game": ReplayGame,
      "game_ver": int(ReplayGameVersion),
      "replay_format": int(ReplayFormatVersion),
      "content_hash": toHex(contentHash()).toLowerAscii()
    },
    "rules": rulesNode,
    "derived": derivedNode
  }
