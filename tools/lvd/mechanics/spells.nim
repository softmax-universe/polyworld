## Deterministic tickWorld probes for spells, summon decay, and rule transitions.
import
  std/[json, strutils],
  fixxy,
  polyworld/rngs,
  ../../../games/light_vs_dark/[content, sim],
  ../../../games/light_vs_dark/tests/[constructionfixture, trafficfixture]

proc worldStateHex(w: World): string =
  toHex(stateHash(Game(world: w))).toLowerAscii()

proc emptyOpenWorld(maxTicks, seed: int32): World =
  let w = trafficFixture(0, "open", withMine = false).world
  w.maximumTicks = maxTicks
  w.rng = initRng(seed)
  w

proc probeFleshBindWounds(): JsonNode =
  result = newJArray()
  for missing in 1'i32 .. FleshBindMaxHeal:
    let w = emptyOpenWorld(120, 73021)
    w.players[0].researchLevels[FleshBindResearch] = 1
    let clericId = w.spawnUnit(0, ClericUnit, tile2(30, 40))
    let patientId = w.spawnUnit(0, SoldierUnit, tile2(32, 40))
    let cleric = w.units[w.unitIndex(clericId)]
    let patient = w.units[w.unitIndex(patientId)]
    cleric.mana = CasterStartingMana
    cleric.autoHeal = false
    cleric.holdFire = true
    patient.hp = unitOf(0, SoldierUnit).hp - missing
    w.rebuildVision()
    let manaBefore = cleric.mana
    let hpBefore = patient.hp
    let accepted = w.applyCast(0, clericId, FleshBindSpell.ord.int32, patientId, 0)
    result.add %*{
      "case_id": "spell:flesh_bind:wound_" & $missing,
      "fixture_id": "flesh_bind_wound",
      "inputs": {"missing_hp": missing, "start_mana": CasterStartingMana},
      "seed": 73021,
      "mirror": 0,
      "warmup_ticks": 0,
      "measurement_ticks": 1,
      "stop_reason": "completed",
      "final_state_hash": worldStateHex(w),
      "metrics": {
        "accepted": accepted,
        "hp_restored": patient.hp - hpBefore,
        "mana_spent": manaBefore - cleric.mana,
        "heal_cooldown_ticks": cleric.healCooldown
      }
    }

proc probeFleshBindHoldFire(): JsonNode =
  result = newJArray()
  for startMana in [CasterStartingMana, CasterMaxMana]:
    for holdFire in [true, false]:
      let horizon = 60'i32 * TickRate
      let w = emptyOpenWorld(horizon + TickRate, 73021)
      w.players[0].researchLevels[FleshBindResearch] = 1
      let clericId = w.spawnUnit(0, ClericUnit, tile2(30, 40))
      let patientId = w.spawnUnit(0, SoldierUnit, tile2(31, 40))
      let dummyId = w.spawnUnit(1, SummonUnit, tile2(32, 40))
      let cleric = w.units[w.unitIndex(clericId)]
      let patient = w.units[w.unitIndex(patientId)]
      let dummy = w.units[w.unitIndex(dummyId)]
      cleric.mana = startMana
      cleric.autoHeal = true
      cleric.autoRaise = false
      cleric.holdFire = holdFire
      patient.holdFire = true
      dummy.holdFire = true
      dummy.mana = CasterMaxMana
      doAssert w.applyHoldPosition(0, clericId, true)
      doAssert w.applyHoldPosition(0, patientId, true)
      doAssert w.applyHoldPosition(1, dummyId, true)
      w.rebuildVision()

      let dummyStartHp = dummy.hp
      var healed10s = 0'i32
      for tick in 1'i32 .. horizon:
        # Inflict controlled steady wounds (10 HP every 12 ticks = 20 HPS) without killing patient.
        let pIdx = w.unitIndex(patientId)
        if tick mod 12 == 1 and pIdx >= 0 and w.units[pIdx].hp > 25:
          w.units[pIdx].hp -= 20
        w.tickWorld(nil)
        if tick == 10 * TickRate:
          let cIdx = w.unitIndex(clericId)
          if cIdx >= 0: healed10s = w.units[cIdx].healingDoneHp

      let cIdx = w.unitIndex(clericId)
      let dIdx = w.unitIndex(dummyId)
      let totalHealed = if cIdx >= 0: w.units[cIdx].healingDoneHp else: 0'i32
      let manaEnd = if cIdx >= 0: w.units[cIdx].mana else: 0'i32
      let dummyHpLost = if dIdx >= 0: dummyStartHp - w.units[dIdx].hp else: dummyStartHp
      result.add %*{
        "case_id": "spell:flesh_bind:sustain:m" & $startMana & ":hf_" & $holdFire,
        "fixture_id": "flesh_bind_hold_fire",
        "inputs": {"start_mana": startMana, "hold_fire": holdFire},
        "seed": 73021,
        "mirror": 0,
        "warmup_ticks": 0,
        "measurement_ticks": horizon,
        "stop_reason": "completed",
        "final_state_hash": worldStateHex(w),
        "metrics": {
          "burst_healed_10s": healed10s,
          "total_healed_60s": totalHealed,
          "mana_end": manaEnd,
          "enemy_bolt_damage_dealt": dummyHpLost
        }
      }

proc probePoisonClouds(): JsonNode =
  result = newJArray()
  for clouds in [1'i32, 2, 3, 4, 6, 8]:
    for staggered in [false, true]:
      if staggered and clouds notin [2'i32, 4]:
        continue
      let horizon = PoisonCloudDurationTicks + SpellWindupTicks + (if staggered: PoisonCloudCooldownTicks * clouds else: 24'i32) + 48'i32
      let w = emptyOpenWorld(horizon + TickRate, 73021)
      w.players[0].researchLevels[PoisonCloudResearch] = 1
      let targetTile = tile2(42, 40)
      # Enemy high-HP stationary target and friendly Barracks overlapping the 3x3 cloud radius.
      let victimId = w.spawnUnit(1, SummonUnit, targetTile)
      let victim = w.units[w.unitIndex(victimId)]
      victim.holdFire = true
      doAssert w.applyHoldPosition(1, victimId, true)
      let friendlyBldgId = w.addFixtureBuilding(0, BarracksBuilding, 43, 39)
      let bldgStartHp = w.buildings[w.buildingIndex(friendlyBldgId)].hp
      let victimStartHp = victim.hp

      var casterIds: seq[int32]
      for i in 0'i32 ..< clouds:
        let cid = w.spawnUnit(0, MageUnit, tile2(36, 36 + i))
        let u = w.units[w.unitIndex(cid)]
        u.mana = CasterMaxMana
        u.holdFire = true
        doAssert w.applyHoldPosition(0, cid, true)
        casterIds.add cid
      w.rebuildVision()

      var castsAccepted = 0'i32
      if not staggered:
        for cid in casterIds:
          if w.applyCast(0, cid, PoisonCloudSpell.ord.int32, targetTile.x.int32, targetTile.y.int32):
            inc castsAccepted

      var peakOverlap = 0'i32
      var victimDeathTick = 0'i32
      for tick in 1'i32 .. horizon:
        if staggered:
          for i, cid in casterIds:
            if tick == 1 + i.int32 * PoisonCloudCooldownTicks:
              if w.applyCast(0, cid, PoisonCloudSpell.ord.int32, targetTile.x.int32, targetTile.y.int32):
                inc castsAccepted
        w.tickWorld(nil)
        var activeClouds = 0'i32
        for eff in w.spellEffects:
          if eff.kind == PoisonCloudSpell: inc activeClouds
        peakOverlap = max(peakOverlap, activeClouds)
        let vIdx = w.unitIndex(victimId)
        if victimDeathTick == 0 and (vIdx < 0 or w.units[vIdx].hp <= 0 or w.units[vIdx].state == UnitDying):
          victimDeathTick = tick

      let vIdx = w.unitIndex(victimId)
      let victimEndHp = if vIdx >= 0 and w.units[vIdx].state != UnitDying: w.units[vIdx].hp else: 0'i32
      let bIdx = w.buildingIndex(friendlyBldgId)
      let bldgEndHp = if bIdx >= 0: w.buildings[bIdx].hp else: 0'i32
      let mode = if staggered: "staggered" else: "aligned"
      result.add %*{
        "case_id": "spell:poison_cloud:" & mode & ":k" & $clouds,
        "fixture_id": "poison_cloud_stack",
        "inputs": {"clouds": clouds, "staggered": staggered},
        "seed": 73021,
        "mirror": 0,
        "warmup_ticks": 0,
        "measurement_ticks": horizon,
        "stop_reason": "completed",
        "final_state_hash": worldStateHex(w),
        "metrics": {
          "casts_accepted": castsAccepted,
          "peak_overlap_clouds": peakOverlap,
          "victim_damage_taken": victimStartHp - victimEndHp,
          "victim_death_tick": victimDeathTick,
          "friendly_building_damage_taken": bldgStartHp - bldgEndHp
        }
      }

proc probeSummonLifetimes(): JsonNode =
  ## Runs full summon lifetimes through 420s (10,080 ticks) to observe post-234.7s HP decay.
  result = newJArray()
  const Horizon = 420'i32 * TickRate # 10,080 ticks
  for (spell, summonKind, label) in [
    (RaiseDeadSpell, SkeletonUnit, "skeleton"),
    (SpidersSpell, SpiderUnit, "spider"),
    (DaemonSpell, SummonUnit, "daemon")
  ]:
    let clericCounts = if spell == DaemonSpell: @[0'i32, 1, 2] else: @[0'i32]
    for clerics in clericCounts:
      let w = emptyOpenWorld(Horizon + 100, 73021)
      w.players[0].researchLevels[spellResearch(spell)] = 1
      if clerics > 0:
        w.players[0].researchLevels[FleshBindResearch] = 1
      let casterKind = spellCaster(spell)
      let cid = w.spawnUnit(0, casterKind, tile2(40, 40))
      let caster = w.units[w.unitIndex(cid)]
      caster.mana = CasterMaxMana
      caster.holdFire = true
      caster.autoHeal = false
      caster.autoRaise = false
      doAssert w.applyHoldPosition(0, cid, true)

      if spell == RaiseDeadSpell:
        let corpseId = w.spawnUnit(0, SoldierUnit, tile2(41, 40))
        let corpse = w.units[w.unitIndex(corpseId)]
        w.damageEntity(corpseId, corpse.hp)
        corpse.deathTicks = CorpseTicks - CorpseDelayTicks

      var clericIds: seq[int32]
      for i in 0'i32 ..< clerics:
        let hid = w.spawnUnit(0, ClericUnit, tile2(38, 40 + i))
        let hu = w.units[w.unitIndex(hid)]
        hu.mana = CasterStartingMana
        hu.autoHeal = true
        hu.autoRaise = false
        hu.holdFire = true
        doAssert w.applyHoldPosition(0, hid, true)
        clericIds.add hid

      w.rebuildVision()
      doAssert w.applyCast(0, cid, spell.ord.int32, 0, 0)
      for _ in 0 ..< SpellWindupTicks:
        w.tickWorld(nil)

      var trackedId = NoEntity
      var summonedCount = 0'i32
      for u in w.units:
        if u.owner == 0 and u.kind == summonKind and u.hp > 0:
          inc summonedCount
          if trackedId == NoEntity:
            trackedId = u.id
          doAssert w.applyHoldPosition(0, u.id, true)
      doAssert trackedId != NoEntity, "Summon failed to spawn for " & label

      let spawnTick = w.tick
      let maxHp = unitOf(0, summonKind).hp
      var
        firstHpLossDelta = 0'i32
        deathDelta = 0'i32
        hp180s = 0'i32
        hp240s = 0'i32
        hp300s = 0'i32
        hp420s = 0'i32
        mana180s = 0'i32
        mana240s = 0'i32

      for step in 1'i32 .. Horizon:
        w.tickWorld(nil)
        let idx = w.unitIndex(trackedId)
        let alive = idx >= 0 and w.units[idx].hp > 0 and w.units[idx].state != UnitDying
        let curHp = if alive: w.units[idx].hp else: 0'i32
        let curMana = if alive: w.units[idx].mana else: 0'i32
        if firstHpLossDelta == 0 and curHp < maxHp:
          firstHpLossDelta = w.tick - spawnTick
        if deathDelta == 0 and not alive:
          deathDelta = w.tick - spawnTick
        if step == 180 * TickRate:
          hp180s = curHp
          mana180s = curMana
        elif step == 240 * TickRate:
          hp240s = curHp
          mana240s = curMana
        elif step == 300 * TickRate:
          hp300s = curHp
        elif step == 420 * TickRate:
          hp420s = curHp

      var totalHealed = 0'i32
      for hid in clericIds:
        let idx = w.unitIndex(hid)
        if idx >= 0: totalHealed += w.units[idx].healingDoneHp

      result.add %*{
        "case_id": "spell:summon_decay:" & label & ":clerics_" & $clerics,
        "fixture_id": "summon_lifetime_420s",
        "inputs": {"spell": $spell, "summon_unit": $summonKind, "clerics": clerics},
        "seed": 73021,
        "mirror": 0,
        "warmup_ticks": spawnTick,
        "measurement_ticks": Horizon,
        "stop_reason": if deathDelta > 0: "eliminated" else: "completed",
        "final_state_hash": worldStateHex(w),
        "metrics": {
          "summoned_count": summonedCount,
          "max_hp": maxHp,
          "first_hp_loss_ticks": firstHpLossDelta,
          "death_ticks": deathDelta,
          "hp_at_180s": hp180s,
          "mana_at_180s": mana180s,
          "hp_at_240s": hp240s,
          "mana_at_240s": mana240s,
          "hp_at_300s": hp300s,
          "hp_at_420s": hp420s,
          "survived_420s": deathDelta == 0,
          "cleric_healing_done": totalHealed
        }
      }

proc probeManaThresholds(): JsonNode =
  result = newJArray()
  for (spell, summonKind, levels) in [
    (RaiseDeadSpell, SkeletonUnit, @[69'i32, 70, 139, 140, 209, 210]),
    (SpidersSpell, SpiderUnit, @[59'i32, 60, 119, 120, 179, 180, 239, 240]),
    (DaemonSpell, SummonUnit, @[254'i32, 255])
  ]:
    for manaVal in levels:
      let w = emptyOpenWorld(60, 73021)
      w.players[0].researchLevels[spellResearch(spell)] = 1
      let cid = w.spawnUnit(0, spellCaster(spell), tile2(40, 40))
      let caster = w.units[w.unitIndex(cid)]
      caster.mana = manaVal
      caster.holdFire = true
      caster.autoHeal = false
      caster.autoRaise = false
      if spell == RaiseDeadSpell:
        for dx in -1'i32 .. 1'i32:
          let corId = w.spawnUnit(0, SoldierUnit, tile2(40 + dx, 39))
          let cor = w.units[w.unitIndex(corId)]
          w.damageEntity(corId, cor.hp)
          cor.deathTicks = CorpseTicks - CorpseDelayTicks
      w.rebuildVision()
      let accepted = w.applyCast(0, cid, spell.ord.int32, 0, 0)
      if accepted:
        for _ in 0 ..< SpellWindupTicks:
          w.tickWorld(nil)
      var spawned = 0'i32
      for u in w.units:
        if u.owner == 0 and u.kind == summonKind and u.hp > 0:
          inc spawned
      result.add %*{
        "case_id": "spell:mana_threshold:" & $spell & ":m" & $manaVal,
        "fixture_id": "summon_mana_threshold",
        "inputs": {"spell": $spell, "start_mana": manaVal},
        "seed": 73021,
        "mirror": 0,
        "warmup_ticks": 0,
        "measurement_ticks": SpellWindupTicks,
        "stop_reason": "completed",
        "final_state_hash": worldStateHex(w),
        "metrics": {
          "accepted": accepted,
          "spawned_count": spawned,
          "mana_after": w.units[w.unitIndex(cid)].mana
        }
      }

proc probeRuleWitnesses(): JsonNode =
  ## Verifies D10-D12 mechanical witnesses: Phoenix Hall cycle, Surrender transfer,
  ## Soldier contact slow on Knights, and Hold Position auto-repair suppression.
  result = newJArray()

  # 1. Phoenix Hall foundation reset & full-refund cancellation cycle (R01 / R02)
  block:
    let w = emptyOpenWorld(1000, 73021)
    w.players[0].gold = 3000
    w.players[0].wood = 2000
    let peonId = w.spawnUnit(0, PeonUnit, tile2(25, 40))
    var hallId = NoEntity
    for b in w.buildings:
      if b.owner == 0 and b.kind == TownHallBuilding:
        hallId = b.id
        break
    doAssert hallId != NoEntity
    w.damageEntity(hallId, 10_000, attacker = 1)
    w.tickWorld(nil)
    let deadlineAfterLoss = w.hallDefeatTicksRemaining(0)
    let goldBeforeBuild = w.players[0].gold
    let woodBeforeBuild = w.players[0].wood
    doAssert w.applyBuild(0, peonId, TownHallBuilding.ord.int32, 26, 40)
    let foundId = w.awaitFoundation(0, TownHallBuilding, 26, 40)
    let foundHp = w.buildings[w.buildingIndex(foundId)].hp
    let deadlineWithFoundation = w.hallDefeatTicksRemaining(0)
    doAssert w.applyCancel(0, foundId)
    w.tickWorld(nil)
    let deadlineAfterCancel = w.hallDefeatTicksRemaining(0)
    result.add %*{
      "case_id": "rule:phoenix_hall_cancel_cycle",
      "fixture_id": "rule_witness",
      "inputs": {"building": "TownHallBuilding"},
      "seed": 73021,
      "mirror": 0,
      "warmup_ticks": 0,
      "measurement_ticks": w.tick,
      "stop_reason": "completed",
      "final_state_hash": worldStateHex(w),
      "metrics": {
        "deadline_after_loss": deadlineAfterLoss,
        "foundation_initial_hp": foundHp,
        "deadline_with_foundation": deadlineWithFoundation,
        "gold_net_delta_after_cancel": w.players[0].gold - goldBeforeBuild,
        "wood_net_delta_after_cancel": w.players[0].wood - woodBeforeBuild,
        "deadline_after_cancel": deadlineAfterCancel
      }
    }

  # 2. Test inheritance at the unit cap with a living ally and a rival.
  block:
    let w = newWorld(openTrafficMap(3), 100,
      DiplomacySettings(teams: @[0'i32, 0, 1]))
    var count = w.unitCount(0)
    for y in 15'i32 .. 44'i32:
      for x in 15'i32 .. 24'i32:
        if count >= UnitsPerPlayer: break
        discard w.spawnUnit(0, SoldierUnit, tile2(x, y))
        w.players[0].foodUsed += unitOf(0, SoldierUnit).food
        inc count
    let
      before0 = w.unitCount(0)
      before1 = w.unitCount(1)
      before2 = w.unitCount(2)
    doAssert before0 == UnitsPerPlayer and before1 > 0
    doAssert w.applySurrender(1)
    let after0 = w.unitCount(0)
    result.add %*{
      "case_id": "rule:surrender_cap_bypass",
      "fixture_id": "rule_witness",
      "inputs": {"teams": [0, 0, 1], "initial_units_p1": before1},
      "seed": 73021,
      "mirror": 0,
      "warmup_ticks": 0,
      "measurement_ticks": 1,
      "stop_reason": "completed",
      "final_state_hash": worldStateHex(w),
      "metrics": {
        "p0_units_before": before0,
        "p0_units_after_surrender": after0,
        "rival_units_gained": w.unitCount(2) - before2,
        "exceeded_unit_cap": after0 > UnitsPerPlayer
      }
    }

  # Measure the data players can query. An observation kind alone says
  # nothing about whether an out-of-sight change is disclosed.
  when declared(knownTreeWood) and declared(knownMineGold) and declared(knownTileOpen):
    var map = openTrafficMap()
    let tree = map.tileIndex(52, 39)
    map.treeWood[tree] = int16(WoodPerChop)
    let
      w = newWorld(map, TickRate * 15)
      mine = w.buildingIndex(FirstMineId)
    proc readings(): JsonNode =
      %*{
        "mine_gold": w.knownMineGold(0, w.buildings[mine]),
        "tree_wood": w.knownTreeWood(0, tree),
        "tree_passable": w.knownTileOpen(0, 52, 39),
        "farm_passable": w.knownTileOpen(0, 53, 34)
      }
    let initial = readings()
    let
      farm = w.buildingIndex(w.addFixtureBuilding(1, FarmBuilding, 53, 34))
      miner = w.spawnUnit(1, PeonUnit, tile2(56, 39))
      chopper = w.spawnUnit(1, PeonUnit, tile2(52, 40))
    doAssert w.applyHarvest(1, miner, FirstMineId, 0)
    doAssert w.applyHarvest(1, chopper, tree, 1)
    for tick in 0 ..< ChopSwingTicks + TickRate:
      w.tickWorld(nil)
      if w.treeWood[tree] == 0: break
    doAssert w.treeWood[tree] == 0 and w.buildings[mine].goldLeft < map.mines[0].gold
    doAssert not w.visible(0, 52, 39) and not w.buildingVisible(0, w.buildings[farm])
    doAssert not w.buildingVisible(0, w.buildings[mine])
    let hidden = readings()
    discard w.spawnUnit(0, PeonUnit, tile2(54, 37))
    w.rebuildVision()
    doAssert w.visible(0, 52, 39) and w.buildingVisible(0, w.buildings[farm])
    doAssert w.buildingVisible(0, w.buildings[mine])
    result.add %*{
      "case_id": "rule:fog_visibility",
      "fixture_id": "rule_witness",
      "inputs": {"observer": 0, "opponent": 1},
      "seed": map.seed,
      "mirror": 0,
      "warmup_ticks": 0,
      "measurement_ticks": w.tick,
      "stop_reason": "completed",
      "final_state_hash": worldStateHex(w),
      "metrics": {"initial": initial, "hidden": hidden, "scouted": readings()}
    }

  # 3. Soldier contact slow on Knight (C05)
  block:
    proc runKnight(withSoldier: bool): int32 =
      let w = emptyOpenWorld(120, 73021)
      w.players[0].researchLevels[WindrunnerTraining] = 2
      let kid = w.spawnUnit(0, KnightUnit, tile2(20, 40))
      let k = w.units[w.unitIndex(kid)]
      k.body.facing = FixedZero
      k.holdFire = true
      if withSoldier:
        let sid = w.spawnUnit(1, SoldierUnit, tile2(21, 40))
        doAssert w.applyHoldPosition(1, sid, true)
      w.rebuildVision()
      let startX = int32(k.body.pos.x)
      doAssert w.applyMove(0, kid, 50, 40)
      for _ in 0 ..< 48:
        w.tickWorld(nil)
      int32(w.units[w.unitIndex(kid)].body.pos.x) - startX

    let baseDist = runKnight(false)
    let slowedDist = runKnight(true)
    result.add %*{
      "case_id": "rule:soldier_contact_knight_slow",
      "fixture_id": "rule_witness",
      "inputs": {"windrunner_level": 2, "ticks": 48},
      "seed": 73021,
      "mirror": 0,
      "warmup_ticks": 0,
      "measurement_ticks": 48,
      "stop_reason": "completed",
      "final_state_hash": "0",
      "metrics": {
        "baseline_distance_raw": baseDist,
        "contact_distance_raw": slowedDist
      }
    }

  # 4. Hold Position suppresses auto-repair while preserving explicit repair (T07)
  block:
    proc runRepairCheck(holdPos, explicitOrder: bool): int32 =
      let w = emptyOpenWorld(120, 73021)
      w.players[0].gold = 5000
      w.players[0].wood = 5000
      let tid = w.addFixtureBuilding(0, TowerBuilding, 30, 40, upgrade = GuardTowerUpgrade)
      w.buildings[w.buildingIndex(tid)].hp = 100
      let pid = w.spawnUnit(0, PeonUnit, tile2(29, 40))
      if holdPos:
        doAssert w.applyHoldPosition(0, pid, true)
      if explicitOrder:
        doAssert w.applyRepair(0, pid, tid)
      w.rebuildVision()
      for _ in 0 ..< 72:
        w.tickWorld(nil)
      w.buildings[w.buildingIndex(tid)].hp - 100

    result.add %*{
      "case_id": "rule:hold_position_repair_behavior",
      "fixture_id": "rule_witness",
      "inputs": {"ticks": 72},
      "seed": 73021,
      "mirror": 0,
      "warmup_ticks": 0,
      "measurement_ticks": 72,
      "stop_reason": "completed",
      "final_state_hash": "0",
      "metrics": {
        "auto_repair_normal_hp": runRepairCheck(false, false),
        "auto_repair_hold_position_hp": runRepairCheck(true, false),
        "explicit_repair_hold_position_hp": runRepairCheck(true, true)
      }
    }

proc runSpellAndRuleProbes*(): JsonNode =
  result = newJArray()
  for item in probeFleshBindWounds(): result.add item
  for item in probeFleshBindHoldFire(): result.add item
  for item in probePoisonClouds(): result.add item
  for item in probeSummonLifetimes(): result.add item
  for item in probeManaThresholds(): result.add item
  for item in probeRuleWitnesses(): result.add item
