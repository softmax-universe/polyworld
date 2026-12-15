## Combat against real registered buildings with ordinary war and vision rules.
import std/unittest
import siegefixture

proc arena(players = 2): World =
  ## Isolates target selection from terrain generation and opening traffic.
  result = newWorld(openTrafficMap(players), 10000)
  for player in result.players.mitems:
    player.gold = 20000
    player.wood = 20000

proc run(w: World, ticks: int) =
  ## Advances combat without injecting any new commands.
  for _ in 0 ..< ticks: w.tickWorld(nil)

suite "Attack-move siege":
  test "a farther Worker takes priority over a nearby farm":
    let w = arena()
    let c = w.map.side div 2
    let farm = w.siegeStructure(1, FarmBuilding, c + 2, c)
    let soldier = w.spawnUnit(0, SoldierUnit, tile2(c, c))
    let decoy = w.spawnUnit(1, PeonUnit, tile2(c - 4, c))
    doAssert w.applyCancel(1, decoy)
    w.rebuildVision()
    doAssert w.buildingVisible(0, w.buildings[w.buildingIndex(farm)])
    doAssert w.visible(0, w.units[w.unitIndex(decoy)].tile)
    doAssert w.applyAttackMove(0, soldier, c + 7, c)
    w.run(AcquireStagger.int)
    check w.units[w.unitIndex(soldier)].targetId == decoy

  test "a visible military unit wins over a closer tower or worker":
    for gap in [3'i32, 5'i32]:
      let w = arena()
      let c = w.map.side div 2
      discard w.siegeStructure(1, FarmBuilding, c, c + 2)
      let tower = w.siegeStructure(1, TowerBuilding, c + 4, c)
      let soldier = w.spawnUnit(0, SoldierUnit, tile2(c, c))
      let enemy = w.spawnUnit(1, SoldierUnit, tile2(c - gap, c))
      discard w.spawnUnit(1, PeonUnit, tile2(c, c - 2))
      w.units[w.unitIndex(enemy)].holdPosition = true
      w.buildings[w.buildingIndex(tower)].cooldown = 1000
      w.rebuildVision()
      doAssert w.applyAttackMove(0, soldier, c + 7, c)
      # The initial sweep happens on the first tick, before pursuit.
      w.tickWorld(nil)
      check w.units[w.unitIndex(soldier)].targetId == enemy

  test "equally close targets are independent of entity order":
    var selected: Tile2
    for sign in [1'i32, -1]:
      let
        w = arena()
        c = w.map.side div 2
        id = w.spawnUnit(0, SoldierUnit, tile2(c, c))
        first = w.spawnUnit(1, SoldierUnit, tile2(c + 3 * sign, c))
        second = w.spawnUnit(1, SoldierUnit, tile2(c - 3 * sign, c))
      for target in [first, second]:
        w.units[w.unitIndex(target)].holdPosition = true
      w.rebuildVision()
      doAssert w.applyAttackMove(0, id, c, c + 7)
      w.run(AcquireStagger.int)
      let target = w.units[w.unitIndex(id)].targetId
      require target in [first, second]
      let tile = w.units[w.unitIndex(target)].tile
      if sign == 1: selected = tile
      else: check tile == selected

  test "attack-move switches from a worker to a soldier and reselects after a kill":
    let w = trafficFixture(0, "open").world
    let c = w.map.side div 2
    discard w.spawnUnit(1, PeonUnit, tile2(68, 68))
    w.players[1].gold = 20000
    w.players[1].wood = 20000
    let farm = w.siegeStructure(1, FarmBuilding, c + 2, c)
    let id = w.spawnUnit(0, ArcherUnit, tile2(c, c))
    let unit = w.units[w.unitIndex(id)]
    w.rebuildVision()
    doAssert w.applyAttackMove(0, id, c + 7, c)
    w.run(AcquireStagger.int)
    check unit.targetId == farm and unit.state == UnitAttacking
    let worker = w.spawnUnit(1, PeonUnit, tile2(c, c - 3))
    w.rebuildVision()
    # The archer finishes its shot at the farm before scanning for a better target.
    require unit.attackReleaseTick > w.tick
    w.run(int(unit.attackReleaseTick - w.tick))
    check unit.targetId == farm
    w.run(AcquireStagger.int)
    check unit.targetId == worker
    let enemy = w.spawnUnit(1, SoldierUnit, tile2(c - 3, c))
    w.units[w.unitIndex(enemy)].holdPosition = true
    w.rebuildVision()
    w.run(AcquireStagger.int)
    check unit.targetId == enemy and unit.attackMoveGoal == tile2(c + 7, c)
    w.damageEntity(enemy, w.units[w.unitIndex(enemy)].hp)
    w.run(1)
    check unit.targetId == worker

  test "a three-unit melee or ranged group focuses the weakest enemy in range":
    for kind in [SoldierUnit, ArcherUnit]:
      let
        w = trafficFixture(0, "open").world
        allies = [w.spawnUnit(0, kind, tile2(30, 30)),
          w.spawnUnit(0, kind, tile2(31, 30)),
          w.spawnUnit(0, kind, tile2(30, 31))]
        enemies = [w.spawnUnit(1, SoldierUnit, tile2(31, 31)),
          w.spawnUnit(1, SoldierUnit, tile2(32, 30)),
          w.spawnUnit(1, SoldierUnit, tile2(30, 32))]
      for id in enemies: w.units[w.unitIndex(id)].holdPosition = true
      if kind == SoldierUnit:
        # Keep the weak target in reach while the soldiers take their first steps.
        let positions = [fixedVec2(30.79'fx, 30.77'fx), fixedVec2(31.41'fx, 30.66'fx),
          fixedVec2(30.65'fx, 31.39'fx), fixedVec2(31.15'fx, 31.08'fx),
          fixedVec2(32.02'fx, 30.68'fx), fixedVec2(30.64'fx, 32.01'fx)]
        for i, id in allies:
          w.units[w.unitIndex(id)].body.pos = positions[i]
        for i, id in enemies:
          w.units[w.unitIndex(id)].body.pos = positions[allies.len + i]
      let weak = w.units[w.unitIndex(enemies[0])]
      weak.hp = 30
      w.rebuildVision()
      for id in allies:
        w.units[w.unitIndex(id)].cooldown = 100
        doAssert w.applyAttackMove(0, id, 38, 30)
      w.run(AcquireStagger.int)
      for id in allies:
        let ally = w.units[w.unitIndex(id)]
        check ally.targetId == weak.id
        ally.cooldown = 1
      w.run(1)
      for id in allies:
        let ally = w.units[w.unitIndex(id)]
        check ally.targetId == weak.id and ally.cooldown > 0
      check w.projectiles.len == 0 and weak.hp == 30
      w.run(attackWindupTicks(kind))
      if kind == ArcherUnit:
        require w.projectiles.len == allies.len
        var lastImpact = w.tick
        for shot in w.projectiles:
          check shot.sourceId in allies and shot.targetId == weak.id
          lastImpact = max(lastImpact, shot.impactTick)
        check weak.hp == 30
        w.run((lastImpact - w.tick).int)
      check weak.hp < 30
      for id in enemies[1 .. 2]:
        check w.units[w.unitIndex(id)].hp == unitOf(1, SoldierUnit).hp

  test "a ready attack-move shot uses fresh health between staggered scans":
    let
      w = trafficFixture(0, "open").world
      archer = w.spawnUnit(0, ArcherUnit, tile2(30, 30))
      first = w.spawnUnit(1, SoldierUnit, tile2(32, 30))
      second = w.spawnUnit(1, SoldierUnit, tile2(33, 30))
      unit = w.units[w.unitIndex(archer)]
    for id in [first, second]: w.units[w.unitIndex(id)].holdPosition = true
    w.rebuildVision()
    unit.cooldown = 100
    doAssert w.applyAttackMove(0, archer, 38, 30)
    w.run(1)
    check unit.targetId == first
    w.units[w.unitIndex(second)].hp = 20
    unit.cooldown = 1
    w.run(1)
    check unit.targetId == second and unit.cooldown > 0

  test "wounded melee retreats with cover and resumes with its queue":
    let
      w = trafficFixture(0, "open").world
      soldier = w.spawnUnit(0, SoldierUnit, tile2(30, 30))
      archer = w.spawnUnit(0, ArcherUnit, tile2(30, 31))
      enemy = w.spawnUnit(1, SoldierUnit, tile2(31, 30))
      unit = w.units[w.unitIndex(soldier)]
      ally = w.units[w.unitIndex(archer)]
    w.units[w.unitIndex(enemy)].body.pos.x -= 0.35'fx
    unit.hp = unitOf(0, SoldierUnit).hp div 5
    ally.hp = 1
    unit.cooldown = 1000
    ally.cooldown = 1000
    w.units[w.unitIndex(enemy)].holdPosition = true
    w.rebuildVision()
    doAssert w.applyAttackMove(0, soldier, 38, 30)
    doAssert w.applyMove(0, soldier, 39, 30, append = true)
    doAssert w.applyAttackMove(0, archer, 38, 31)
    w.run(AcquireStagger.int)
    check unit.state == UnitAttacking and not unit.attackMoveFallingBack
    dec unit.hp
    w.run(1)
    check unit.attackMoveFallingBack and unit.goal.x < 30
    check ally.state == UnitAttacking and ally.targetId == enemy
    let replica = w.clone()
    for _ in 0 ..< TickRate * 3:
      w.run(1)
      replica.run(1)
      check Game(world: w).stateHash() == Game(world: replica).stateHash()
    check unit.attackMoveFallingBack and not unit.hasGoal
    check unit.tile.x < 30 and unit.animation == IdleAnimation
    w.damageEntity(enemy, w.units[w.unitIndex(enemy)].hp)
    w.run(AcquireStagger.int)
    check not unit.attackMoveFallingBack and unit.goal == tile2(38, 30)
    check unit.attackMove and unit.orderQueue.len == 1

  test "a lone wounded melee unit keeps fighting":
    let
      w = trafficFixture(0, "open").world
      soldier = w.spawnUnit(0, SoldierUnit, tile2(30, 30))
      enemy = w.spawnUnit(1, SoldierUnit, tile2(31, 30))
      unit = w.units[w.unitIndex(soldier)]
    w.units[w.unitIndex(enemy)].body.pos.x -= 0.35'fx
    unit.hp = 1
    w.units[w.unitIndex(enemy)].holdPosition = true
    w.rebuildVision()
    doAssert w.applyAttackMove(0, soldier, 38, 30)
    w.run(AcquireStagger.int)
    check unit.state == UnitAttacking and unit.targetId == enemy
    check not unit.attackMoveFallingBack

  test "a direct attack keeps its explicitly ordered target":
    let w = arena()
    let c = w.map.side div 2
    let farm = w.siegeStructure(1, FarmBuilding, c + 2, c)
    let id = w.spawnUnit(0, ArcherUnit, tile2(c, c))
    let enemy = w.spawnUnit(1, SoldierUnit, tile2(c - 2, c))
    w.units[w.unitIndex(enemy)].holdPosition = true
    w.rebuildVision()
    doAssert w.applyAttack(0, id, farm)
    w.run(AcquireStagger.int * 2)
    check w.units[w.unitIndex(id)].targetId == farm

  test "hidden and nonhostile buildings are ineligible":
    for allied in [false, true]:
      let w = arena()
      let c = w.map.side div 2
      let farm = w.siegeStructure(1, FarmBuilding, c + (if allied: 2 else: 9), c)
      let soldier = w.spawnUnit(0, SoldierUnit, tile2(c, c))
      if allied:
        w.diplomacy.pairs[w.diplomacy.pairIndex(0, 1)].state = Allied
      w.rebuildVision()
      if not allied: check not w.buildingVisible(0, w.buildings[w.buildingIndex(farm)])
      doAssert w.applyAttackMove(0, soldier, c - 8, c)
      w.run(AcquireStagger.int)
      check w.units[w.unitIndex(soldier)].targetId == NoEntity
      check w.buildings[w.buildingIndex(farm)].hp == BuildingTable[FarmBuilding].hp

  test "a catapult sees farther than towers and destroys them at standoff":
    let
      w = arena()
      c = w.map.side div 2
      (towers, catapult) = w.siegeLane()
      unit = w.units[w.unitIndex(catapult)]
      firstCircle = w.buildings[w.buildingIndex(towers[0])].towerAttackCircle()
      secondCircle = w.buildings[w.buildingIndex(towers[1])].towerAttackCircle()
    check unitOf(0, CatapultUnit).sightTiles > BuildingTable[TowerBuilding].sightTiles
    check unitOf(0, CatapultUnit).rangeTiles > towerUpgradeStats(GuardTowerUpgrade).rangeTiles
    w.rebuildVision()
    check w.buildingVisible(0, w.buildings[w.buildingIndex(towers[0])])
    doAssert w.applyAttackMove(0, catapult, c + 14, c)
    var impacts: seq[int32]
    for _ in 0 ..< 2400:
      w.tickWorld(nil)
      require unit.hp == unitOf(0, CatapultUnit).hp
      for shot in w.projectileImpacts:
        if shot.sourceId == catapult:
          require shot.targetId in towers
          let circle = if shot.targetId == towers[0]: firstCircle else: secondCircle
          check length(shot.origin - circle.center) > circle.radius
          impacts.add shot.targetId
      if not w.entityAlive(towers[0]) and not w.entityAlive(towers[1]) and
          unit.tile.x >= c + 12:
        break
    check impacts == @[towers[0], towers[0], towers[1], towers[1]]
    for tower in towers:
      check not w.entityAlive(tower)
    check unit.tile.x >= c + 12

suite "Ranged retaliation vision":
  test "guard towers prefer military units over workers and buildings":
    let
      w = arena()
      c = w.map.side div 2
      towerId = w.siegeStructure(0, TowerBuilding, c, c)
      farm = w.siegeStructure(1, FarmBuilding, c - 3, c)
      opposingTower = w.siegeStructure(1, TowerBuilding, c + 4, c)
      worker = w.spawnUnit(1, PeonUnit, tile2(c - 1, c + 2))
      soldier = w.spawnUnit(1, SoldierUnit, tile2(c + 4, c + 2))
      tower = w.buildings[w.buildingIndex(towerId)]
    w.rebuildVision()
    for id in [soldier, worker]:
      require w.unitVisible(0, w.units[w.unitIndex(id)])
    for id in [opposingTower, farm]:
      require w.buildingVisible(0, w.buildings[w.buildingIndex(id)])
    check w.towerTarget(tower) == soldier
    w.damageEntity(soldier, w.units[w.unitIndex(soldier)].hp)
    check w.towerTarget(tower) == worker
    w.damageEntity(worker, w.units[w.unitIndex(worker)].hp)
    check w.towerTarget(tower) == opposingTower
    w.damageEntity(opposingTower, w.buildings[w.buildingIndex(opposingTower)].hp)
    check w.towerTarget(tower) == farm

  test "ranged shots reveal their source except for Daemon fire":
    for owner in 0'i32 .. 1'i32:
      for kind in UnitKind:
        if kind == PeonUnit: continue
        let w = trafficFixture(0, "open").world
        let c = w.map.side div 2
        let attacker = w.spawnUnit(owner, kind, tile2(c, c))
        let gap = if kind == CatapultUnit: 6'i32 else: 1'i32
        let victim = w.spawnUnit(1 - owner, PeonUnit, tile2(c + gap, c))
        w.units[w.unitIndex(victim)].hp = 10000
        doAssert w.applyCancel(1 - owner, victim)
        w.rebuildVision()
        doAssert w.applyAttack(owner, attacker, victim)
        for tick in 0 ..< TickRate * 3:
          w.tickWorld(nil)
          if kind == SummonUnit:
            if w.projectiles.len > 0: break
          elif unitOf(owner, kind).rangeTiles > 1:
            if w.rangedReveals.len > 0: break
          elif w.units[w.unitIndex(attacker)].cooldown > 0:
            break
        check w.units[w.unitIndex(attacker)].cooldown > 0
        if kind == SummonUnit:
          require w.projectiles.len == 1
          check w.projectiles[0].kind == FireShot
          check w.rangedReveals.len == 0
        elif unitOf(owner, kind).rangeTiles > 1:
          require w.rangedReveals.len == 1
          check w.rangedReveals[0].sourceId == attacker
          check w.rangedReveals[0].recipient == 1 - owner
          check w.rangedReveals[0].expiresTick == w.tick + RangedRevealTicks
        else:
          check w.rangedReveals.len == 0

  test "refresh, exact expiry, alliance changes and snapshot hash isolation":
    let w = arena(4)
    let c = w.map.side div 2
    let tower = w.siegeStructure(1, TowerBuilding, c + 6, c)
    let victim = w.spawnUnit(0, SoldierUnit, tile2(c, c))
    w.units[w.unitIndex(victim)].hp = 10000
    doAssert w.applyHoldPosition(0, victim, true)
    let alliance = w.diplomacy.pairIndex(0, 2)
    w.diplomacy.pairs[alliance].state = Allied
    w.rebuildVision()
    check not w.visible(2, c + 7, c)
    w.run(TowerStagger.int)
    require w.rangedReveals.len == 1
    let originalExpiry = w.rangedReveals[0].expiresTick
    check w.visible(0, c + 7, c)
    check w.visible(2, c + 7, c)
    check not w.visible(3, c + 7, c)
    let snapshot = w.clone()
    let baseline = Game(world: snapshot).stateHash()
    w.rangedReveals[0].expiresTick += 1
    check Game(world: w).stateHash() != baseline
    check Game(world: snapshot).stateHash() == baseline
    w.restore(snapshot)
    check Game(world: w).stateHash() == baseline
    w.run(towerUpgradeStats(GuardTowerUpgrade).cooldownTicks.int + TowerStagger.int)
    require w.rangedReveals.len == 1
    check w.rangedReveals[0].expiresTick > originalExpiry
    w.diplomacy.pairs[alliance].state = Neutral
    w.tickWorld(nil)
    check not w.visible(2, c + 7, c)
    w.diplomacy.pairs[alliance].state = Allied
    w.tickWorld(nil)
    check w.visible(2, c + 7, c)
    let expiry = w.rangedReveals[0].expiresTick
    # Silence the source after a real shot; no more refreshes.
    w.buildings[w.buildingIndex(tower)].cooldown = RangedRevealTicks * 10
    while w.tick < expiry - 1: w.tickWorld(nil)
    check w.visible(0, c + 7, c)
    check w.visible(2, c + 7, c)
    w.tickWorld(nil)
    check w.rangedReveals.len == 0
    check not w.visible(0, c + 7, c)
    check not w.visible(2, c + 7, c)
    check w.explored(0, c + 7, c)

  test "near tower fires but far tower does not reveal or fire":
    for gap in [3'i32, 9'i32]:
      let w = arena()
      let c = w.map.side div 2
      let tower = w.siegeStructure(1, TowerBuilding, c + gap, c)
      let victim = w.spawnUnit(0, PeonUnit, tile2(c, c))
      doAssert w.applyCancel(0, victim)
      w.rebuildVision()
      w.run(40)
      if gap <= towerUpgradeStats(GuardTowerUpgrade).rangeTiles:
        check w.units[w.unitIndex(victim)].hp < unitOf(0, PeonUnit).hp
        check w.rangedReveals.len == 1
      else:
        check w.units[w.unitIndex(victim)].hp == unitOf(0, PeonUnit).hp
        check w.rangedReveals.len == 0
        check w.buildings[w.buildingIndex(tower)].cooldown == 0
        check not w.buildingVisible(0, w.buildings[w.buildingIndex(tower)])

  test "missed ranged shots still reveal and idle cooldown does not refresh":
    let w = arena()
    let c = w.map.side div 2
    let attacker = w.spawnUnit(0, ArcherUnit, tile2(c, c))
    let victim = w.spawnUnit(1, PeonUnit, tile2(c + 4, c))
    w.units[w.unitIndex(victim)].hp = 10000
    doAssert w.applyHoldPosition(1, victim, true)
    w.rebuildVision()
    doAssert w.applyAttack(0, attacker, victim)
    var missedShotExpiry = 0'i32
    for _ in 0 ..< 1000:
      let hp = w.units[w.unitIndex(victim)].hp
      w.tickWorld(nil)
      for shot in w.projectileImpacts:
        if shot.sourceId == attacker and shot.targetId == victim and
            w.units[w.unitIndex(victim)].hp == hp:
          require w.rangedReveals.len == 1
          missedShotExpiry = shot.launchTick + RangedRevealTicks
          check w.rangedReveals[0].expiresTick == missedShotExpiry
          break
      if missedShotExpiry > 0: break
    require missedShotExpiry > 0
    w.run(1)
    require w.rangedReveals.len == 1
    check w.rangedReveals[0].expiresTick == missedShotExpiry

  test "hidden firing tower reveals its footprint and small area immediately":
    let w = arena()
    let c = w.map.side div 2
    let tower = w.siegeStructure(1, TowerBuilding, c + 6, c)
    let victim = w.spawnUnit(0, SoldierUnit, tile2(c, c))
    doAssert w.applyHoldPosition(0, victim, true)
    w.rebuildVision()
    check not w.buildingVisible(0, w.buildings[w.buildingIndex(tower)])
    let hp = w.units[w.unitIndex(victim)].hp
    for _ in 0 ..< TowerStagger:
      w.tickWorld(nil)
      if w.projectiles.len > 0: break
    require w.projectiles.len == 1
    let shot = w.projectiles[0]
    check shot.sourceId == tower and shot.targetId == victim
    check w.units[w.unitIndex(victim)].hp == hp
    check w.buildingVisible(0, w.buildings[w.buildingIndex(tower)])
    check w.visible(0, c + 9, c)
    check not w.visible(0, c + 10, c)
    w.run((shot.impactTick - w.tick).int)
    check w.units[w.unitIndex(victim)].hp < hp
    doAssert w.applyMove(0, victim, c - 10, c)
    w.run(180)
    check not w.buildingVisible(0, w.buildings[w.buildingIndex(tower)])
