## Idle combat must use real sight, pathing and damage, not just target assignment.
import std/unittest
import trafficfixture, constructionfixture

proc run(w: World, ticks: int) =
  for _ in 0 ..< ticks: w.tickWorld(nil)

proc addQuietUnit(w: World, owner: int32, kind: UnitKind, x, y: int32): Unit =
  let id = w.spawnUnit(owner, kind, tile2(x, y))
  result = w.units[w.unitIndex(id)]
  result.holdFire = true

suite "Idle military combat":
  test "uncommanded soldier approaches and damages a unit or structure":
    for building in [false, true]:
      let w = trafficFixture(0, "open").world
      let id = w.spawnUnit(0, SoldierUnit, tile2(40, 30))
      let u = w.units[w.unitIndex(id)]
      let target = if building: w.addFixtureBuilding(1, FarmBuilding, 44, 30)
                   else: w.spawnUnit(1, SoldierUnit, tile2(44, 30))
      if not building: w.units[w.unitIndex(target)].holdPosition = true
      let hp = if building: w.buildings[w.buildingIndex(target)].hp
               else: w.units[w.unitIndex(target)].hp
      let start = u.body.pos
      w.rebuildVision()
      doAssert unitOf(0, SoldierUnit).rangeTiles < 4
      doAssert unitOf(0, SoldierUnit).sightTiles >= 4
      w.run(TickRate.int * 5)
      check u.body.pos != start
      check u.targetId == target
      check u.state == UnitAttacking
      check (if building: w.buildings[w.buildingIndex(target)].hp
             else: w.units[w.unitIndex(target)].hp) < hp

  test "military units outrank workers, towers and other buildings":
    for attackMove in [false, true]:
      for rank in 0 .. 3:
        let
          w = trafficFixture(0, "open").world
          farm = w.addFixtureBuilding(1, FarmBuilding, 39, 27)
          id = w.spawnUnit(0, ArcherUnit, tile2(40, 30))
          archer = w.units[w.unitIndex(id)]
        var expected = farm
        if rank <= 2:
          expected = w.addFixtureBuilding(1, TowerBuilding, 42, 33)
        if rank <= 1:
          let worker = w.addQuietUnit(1, PeonUnit, 42, 30)
          worker.hp = 1
          expected = worker.id
        if rank == 0:
          expected = w.addQuietUnit(1, SoldierUnit, 44, 30).id
        if attackMove:
          doAssert w.applyAttackMove(0, id, 40, 38)
        w.rebuildVision()
        if expected.isUnitId:
          require w.unitVisible(0, w.units[w.unitIndex(expected)])
        else:
          require w.buildingVisible(0, w.buildings[w.buildingIndex(expected)])
        w.run(AcquireStagger.int)
        checkpoint "attack-move: " & $attackMove & ", highest available rank: " & $rank
        check archer.targetId == expected

  test "an archer switches off a farm and closes to fire on a worker just beyond range":
    for attackMove in [false, true]:
      let
        w = trafficFixture(0, "open").world
        farm = w.addFixtureBuilding(1, FarmBuilding, 38, 27)
        id = w.spawnUnit(0, ArcherUnit, tile2(40, 30))
        archer = w.units[w.unitIndex(id)]
        stats = unitOf(0, ArcherUnit)
      if attackMove:
        doAssert w.applyAttackMove(0, id, 40, 38)
      w.rebuildVision()
      w.run(AcquireStagger.int)
      require archer.targetId == farm and archer.state == UnitAttacking
      doAssert w.applyMove(0, id, 40, 39, append = true)
      let
        start = archer.body.pos
        worker = w.addQuietUnit(1, PeonUnit, archer.tile.x.int32 + 5, archer.tile.y.int32)
      w.rebuildVision()
      require w.unitVisible(0, worker)
      require not archer.targetInAttackRange(worker, stats.rangeTiles)
      require length(worker.body.pos - start) <= rangedUnitRadius(stats.rangeTiles) * 1.25'fx
      # Let an already committed farm shot finish before the next target sweep.
      w.run(attackWindupTicks(ArcherUnit) + AcquireStagger * 2)
      require archer.targetId == worker.id
      check archer.state == UnitChasing
      var shotAtWorker = false
      for _ in 0 ..< 6 * TickRate.int:
        w.tickWorld(nil)
        for shot in w.projectiles:
          if shot.sourceId == id and shot.targetId == worker.id:
            shotAtWorker = true
            break
        if shotAtWorker: break
      check shotAtWorker
      check archer.body.pos.x > start.x
      check archer.orderQueue.len == 1

  test "an archer only passes over a building for a worker within its pursuit margin":
    for haveFarm in [false, true]:
      let
        w = trafficFixture(0, "open").world
        farm = if haveFarm: w.addFixtureBuilding(1, FarmBuilding, 38, 27) else: NoEntity
        id = w.spawnUnit(0, ArcherUnit, tile2(40, 30))
        archer = w.units[w.unitIndex(id)]
      if haveFarm:
        w.rebuildVision()
        w.run(AcquireStagger.int)
        require archer.targetId == farm and archer.state == UnitAttacking
      let
        worker = w.addQuietUnit(1, PeonUnit, 46, 30)
        start = w.tick
        expected = if haveFarm: farm else: worker.id
      w.rebuildVision()
      require w.unitVisible(0, worker)
      require length(worker.body.pos - archer.body.pos) >
        rangedUnitRadius(unitOf(0, ArcherUnit).rangeTiles) * 1.25'fx
      var fired = false
      for _ in 0 ..< 6 * TickRate.int:
        w.tickWorld(nil)
        for shot in w.projectiles:
          if shot.sourceId == id and shot.launchTick > start:
            check shot.targetId == expected
            fired = true
            break
        if fired: break
      check fired and archer.targetId == expected

  test "idle infantry leave their post for a visible worker ahead of an adjacent building":
    let
      w = trafficFixture(0, "open").world
      farm = w.addFixtureBuilding(1, FarmBuilding, 38, 29)
      id = w.spawnUnit(0, SoldierUnit, tile2(40, 30))
      soldier = w.units[w.unitIndex(id)]
      worker = w.addQuietUnit(1, PeonUnit, 40 + unitOf(0, SoldierUnit).sightTiles, 30)
      start = soldier.body.pos
    w.rebuildVision()
    require w.unitVisible(0, worker)
    w.run(AcquireStagger.int + 12)
    check soldier.targetId == worker.id
    check soldier.body.pos.x > start.x
    check w.buildings[w.buildingIndex(farm)].hp == BuildingTable[FarmBuilding].hp

  test "a direct attack order still focuses a building near a higher-priority unit":
    let
      w = trafficFixture(0, "open").world
      farm = w.addFixtureBuilding(1, FarmBuilding, 39, 27)
      id = w.spawnUnit(0, ArcherUnit, tile2(40, 30))
      archer = w.units[w.unitIndex(id)]
      worker = w.addQuietUnit(1, PeonUnit, 42, 30)
    w.rebuildVision()
    doAssert w.applyAttack(0, id, farm)
    w.run(TickRate.int * 3)
    check archer.targetId == farm
    check w.buildings[w.buildingIndex(farm)].hp < BuildingTable[FarmBuilding].hp
    check worker.hp == unitOf(1, PeonUnit).hp

  test "finished move releases idle combat without diverting the active move":
    let w = trafficFixture(0, "open").world
    let id = w.spawnUnit(0, SoldierUnit, tile2(38, 30))
    let target = w.spawnUnit(1, SoldierUnit, tile2(44, 30))
    let u = w.units[w.unitIndex(id)]
    let enemy = w.units[w.unitIndex(target)]
    enemy.holdPosition = true
    let hp = enemy.hp
    w.rebuildVision()
    doAssert w.applyMove(0, id, 40, 30)
    var arrived = false
    for _ in 0 ..< TickRate.int * 5:
      w.tickWorld(nil)
      if u.state == UnitIdle:
        arrived = true
        break
      check u.state == UnitMoving
      check u.targetId == NoEntity
      check enemy.hp == hp
    require arrived
    check not u.holdPosition
    w.run(TickRate.int * 5)
    check u.targetId == target
    check enemy.hp < hp

  test "idle melee retaliates against a visible shooter before a closer building":
    let w = trafficFixture(0, "open").world
    let site = w.addFixtureBuilding(1, FarmBuilding, 42, 30)
    let id = w.spawnUnit(0, SoldierUnit, tile2(40, 30))
    let attacker = w.spawnUnit(1, ArcherUnit, tile2(40, 34))
    let u = w.units[w.unitIndex(id)]
    let enemy = w.units[w.unitIndex(attacker)]
    let start = u.body.pos
    let hp = enemy.hp
    w.rebuildVision()
    doAssert w.applyAttack(1, attacker, id)
    # Wait for an actual hit (weapons can miss), then release explicit hold.
    u.holdPosition = true
    for _ in 0 ..< TickRate.int * 4:
      w.tickWorld(nil)
      if u.hp < unitOf(0, SoldierUnit).hp: break
    require u.hp < unitOf(0, SoldierUnit).hp
    u.holdPosition = false
    require u.state == UnitIdle
    w.run(AcquireStagger.int)
    check u.targetId == attacker
    check w.buildings[w.buildingIndex(site)].hp == BuildingTable[FarmBuilding].hp
    w.run(TickRate.int * 3)
    check u.body.pos != start
    check enemy.hp < hp

  test "Shift successors stay ahead of acquisition even under fire":
    let w = trafficFixture(0, "open").world
    let id = w.spawnUnit(0, SoldierUnit, tile2(38, 30))
    let target = w.spawnUnit(1, ArcherUnit, tile2(42, 34))
    let u = w.units[w.unitIndex(id)]
    w.rebuildVision()
    doAssert w.applyAttack(1, target, id)
    doAssert w.applyMove(0, id, 40, 30)
    doAssert w.applyMove(0, id, 44, 30, append = true)
    var first, final = false
    for _ in 0 ..< TickRate.int * 6:
      w.tickWorld(nil)
      check u.targetId == NoEntity
      check u.state in {UnitMoving, UnitIdle}
      if u.state == UnitIdle and u.orderQueue.len == 1: first = true
      if u.state == UnitIdle and u.orderQueue.len == 0:
        final = true
        break
    require first and final
    require u.hp < unitOf(0, SoldierUnit).hp
    w.run(TickRate.int * 2)
    check u.targetId == target

  test "a queued move runs before acquiring another target after an automatic kill":
    let
      w = trafficFixture(0, "open").world
      farm = w.addFixtureBuilding(1, FarmBuilding, 39, 27)
      id = w.spawnUnit(0, ArcherUnit, tile2(40, 30))
      archer = w.units[w.unitIndex(id)]
    w.rebuildVision()
    w.run(AcquireStagger.int)
    require archer.autoAttacking and archer.targetId == farm
    doAssert w.applyMove(0, id, 43, 33, append = true)
    let worker = w.addQuietUnit(1, PeonUnit, 42, 30)
    w.rebuildVision()
    require w.unitVisible(0, worker)
    w.damageEntity(farm, w.buildings[w.buildingIndex(farm)].hp)
    w.run(2)
    check archer.state == UnitMoving and archer.targetId == NoEntity
    check archer.goal == tile2(43, 33) and archer.orderQueue.len == 0

  test "allies, neutral targets, hidden targets and distant visible threats are excluded":
    for scenario in ["allied", "neutral", "hidden", "distant"]:
      let w = trafficFixture(0, "open").world
      let id = w.spawnUnit(0, SoldierUnit, tile2(40, 30))
      let target = w.spawnUnit(1, SoldierUnit,
        tile2((if scenario in ["hidden", "distant"]: 48 else: 44), 30))
      let u = w.units[w.unitIndex(id)]
      let enemy = w.units[w.unitIndex(target)]
      enemy.holdPosition = true
      if scenario == "allied":
        w.diplomacy.pairs[w.diplomacy.pairIndex(0, 1)].state = Allied
      elif scenario == "neutral":
        w.diplomacy.pairs[w.diplomacy.pairIndex(0, 1)].state = Neutral
      elif scenario == "distant":
        discard w.spawnUnit(0, PeonUnit, tile2(48, 28))
        enemy.targetId = id
        enemy.state = UnitAttacking
        enemy.cooldown = 1000
        enemy.repathCooldown = 1000
      w.rebuildVision()
      if scenario == "hidden": check not w.visible(0, enemy.tile)
      if scenario == "distant": check w.visible(0, enemy.tile)
      let start = u.body.pos
      w.run(AcquireStagger.int * 2)
      check u.state == UnitIdle
      check u.targetId == NoEntity
      check u.body.pos == start

  test "explicit hold and idle peons do not auto acquire; Stop clears orders not stance":
    for kind in [PeonUnit, SoldierUnit]:
      let w = trafficFixture(0, "open").world
      let id = w.spawnUnit(0, kind, tile2(40, 30))
      let enemy = w.spawnUnit(1, SoldierUnit, tile2(43, 30))
      w.units[w.unitIndex(enemy)].holdPosition = true
      let u = w.units[w.unitIndex(id)]
      if kind == SoldierUnit: u.holdPosition = true
      w.rebuildVision()
      w.run(TickRate.int)
      check u.state == UnitIdle and u.targetId == NoEntity
      check u.tile == tile2(40, 30)
      doAssert w.applyCancel(0, id)
      check not u.holdPosition
      w.run(TickRate.int)
      if kind == SoldierUnit: check u.targetId == enemy
      else: check u.targetId == NoEntity

  test "the selected target in a tie cannot be chased through solid terrain":
    let w = trafficFixture(0, "open").world
    let id = w.spawnUnit(0, SoldierUnit, tile2(40, 30))
    let first = w.spawnUnit(1, SoldierUnit, tile2(44, 30))
    let second = w.spawnUnit(1, SoldierUnit, tile2(40, 34))
    for target in [first, second]: w.units[w.unitIndex(target)].holdPosition = true
    w.rebuildVision()
    w.run(AcquireStagger.int)
    let target = w.units[w.unitIndex(id)].targetId
    require target in [first, second]
    let tile = w.units[w.unitIndex(target)].tile
    # Enclose the chosen victim in terrain; chase must use ordinary pathing.
    for y in -2'i32 .. 2:
      for x in -2'i32 .. 2:
        if abs(x) == 2 or abs(y) == 2:
          w.blocker[w.map.tileIndex(tile.x + x, tile.y + y)] = TreeBlocker
    w.run(TickRate.int * 5)
    check w.units[w.unitIndex(target)].hp == unitOf(1, SoldierUnit).hp
    check w.tileOpen(w.units[w.unitIndex(id)].tile)

  test "ranged attack-move retreats from melee then shoots and resumes its queue":
    for kind in [ArcherUnit, MageUnit]:
      let
        w = trafficFixture(0, "open").world
        id = w.spawnUnit(0, kind, tile2(40, 30))
        enemyId = w.spawnUnit(1, SoldierUnit, tile2(41, 30))
        unit = w.units[w.unitIndex(id)]
        enemy = w.units[w.unitIndex(enemyId)]
        start = unit.body.pos
      enemy.body.pos.x -= 0.35'fx
      w.rebuildVision()
      unit.cooldown = attackWindupTicks(SoldierUnit) + 8
      doAssert w.applyAttackMove(0, id, 45, 30)
      doAssert w.applyMove(0, id, 45, 32, append = true)
      doAssert w.applyAttack(1, enemyId, id)
      w.run(1 + attackWindupTicks(SoldierUnit))
      check unit.hasGoal and unit.goal.x < 40 and unit.targetId == enemyId
      check unit.attackMoveGoal == tile2(45, 30) and unit.orderQueue.len == 1
      doAssert w.applyCancel(1, enemyId)
      enemy.holdPosition = true
      let replica = w.clone()
      var fired = false
      for _ in 0 ..< (4 * TickRate).int:
        w.tickWorld(nil)
        replica.tickWorld(nil)
        check Game(world: w).stateHash() == Game(world: replica).stateHash()
        for shot in w.projectiles:
          if shot.sourceId == id:
            fired = true
            check shot.targetId == enemyId
            check unit.body.pos.x < start.x - 0.75'fx
        if fired: break
      require fired
      w.damageEntity(enemyId, enemy.hp)
      w.run((3 * TickRate).int)
      check unit.goal == tile2(45, 30) and unit.orderQueue.len == 1

  test "ranged fire never starts a retreat and a new move cancels melee retreat":
    let
      w = trafficFixture(0, "open").world
      id = w.spawnUnit(0, ArcherUnit, tile2(40, 30))
      shooter = w.spawnUnit(1, ArcherUnit, tile2(42, 30))
      soldier = w.spawnUnit(1, SoldierUnit, tile2(41, 30))
      unit = w.units[w.unitIndex(id)]
      start = unit.body.pos
    w.units[w.unitIndex(soldier)].holdPosition = true
    w.rebuildVision()
    doAssert w.applyAttack(0, id, shooter)
    doAssert w.applyAttack(1, shooter, id)
    w.run((3 * TickRate).int)
    check unit.body.pos == start
    w.units[w.unitIndex(soldier)].body.pos.x -= 0.35'fx
    doAssert w.applyAttack(1, soldier, id)
    w.run(1 + attackWindupTicks(SoldierUnit))
    require unit.hasGoal and unit.goal.x < 40
    doAssert w.applyMove(0, id, 40, 33)
    check unit.state == UnitMoving and unit.goal == tile2(40, 33)
    # Fire-on-move pauses the archer for each shot on the way.
    for _ in 0 ..< 4 * TickRate:
      w.tickWorld(nil)
      if unit.tile == tile2(40, 33): break
    check unit.tile == tile2(40, 33)

  test "boxed-in archer keeps firing instead of running through the attacker":
    let
      w = trafficFixture(0, "open").world
      id = w.spawnUnit(0, ArcherUnit, tile2(40, 30))
      enemy = w.spawnUnit(1, SoldierUnit, tile2(41, 30))
      unit = w.units[w.unitIndex(id)]
      start = unit.body.pos
    w.units[w.unitIndex(enemy)].body.pos.x -= 0.35'fx
    for y in 29'i32 .. 31'i32:
      for x in 39'i32 .. 41'i32:
        if (x, y) notin [(40'i32, 30'i32), (41'i32, 30'i32)]:
          w.blocker[w.map.tileIndex(x, y)] = TreeBlocker
    w.rebuildVision()
    doAssert w.applyAttack(0, id, enemy)
    doAssert w.applyAttack(1, enemy, id)
    w.run(1 + attackWindupTicks(ArcherUnit))
    check unit.state == UnitAttacking and not unit.hasGoal
    check unit.body.pos == start
    check w.projectiles.len == 1
