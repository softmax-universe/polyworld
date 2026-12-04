## Explicit attacks remember visible positions without tracking hidden enemies.
import trafficfixture

proc addUnit(w: World, owner: int32, kind: UnitKind, at: Tile2): Unit =
  ## Registers a stationary subject without automatic combat interference.
  let id = w.spawnUnit(owner, kind, at)
  result = w.units[w.unitIndex(id)]
  result.holdPosition = true

proc run(w: World, ticks: int32) =
  ## Advances normal vision, combat and movement without bot decisions.
  for tick in 0 ..< ticks:
    w.tickWorld(nil)

proc point(unit: Unit): FixedVec2 =
  ## Reconstructs the exact ordered destination from tile and offset.
  fixedVec2(fixed(unit.goal.x.int32) + FixedHalf,
    fixed(unit.goal.y.int32) + FixedHalf) + unit.goalOffset

block attackRemembersTheClickBeforeTheFirstTick:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(34, 30))
  enemy.body.pos += fixedVec2(0.2'fx, -0.15'fx)
  let lastSeen = enemy.body.pos
  w.rebuildVision()
  doAssert w.applyAttack(0, unit.id, enemy.id)
  doAssert unit.hasAttackLastSeen and unit.attackLastSeen == lastSeen
  w.place(enemy, tile2(65, 45))
  w.rebuildVision()
  doAssert not w.unitVisible(0, enemy)
  doAssert not w.applyAttack(0, unit.id, enemy.id)
  let start = unit.body.pos
  for tick in 0 ..< TickRate:
    if tick == TickRate div 2:
      w.place(enemy, tile2(65, 50))
    w.tickWorld(nil)
    doAssert unit.state == UnitChasing
    doAssert unit.targetId == enemy.id
    doAssert unit.pursuingLastSeen
    doAssert unit.attackLastSeen == lastSeen
    doAssert unit.point == lastSeen
    doAssert enemy.hp == unitOf(1, PeonUnit).hp
  doAssert length(unit.body.pos - lastSeen) < length(start - lastSeen)

block visibleSightRefreshesAndReacquiresTheSameEnemy:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(34, 30))
  w.rebuildVision()
  doAssert w.applyAttack(0, unit.id, enemy.id)
  w.place(enemy, tile2(33, 32))
  w.tickWorld(nil)
  let lastSeen = enemy.body.pos
  doAssert unit.attackLastSeen == lastSeen
  w.place(enemy, tile2(65, 45))
  w.run(TickRate div 2)
  doAssert unit.pursuingLastSeen and unit.attackLastSeen == lastSeen
  w.place(enemy, tile2(33, 28))
  w.tickWorld(nil)
  doAssert w.unitVisible(0, enemy)
  doAssert unit.targetId == enemy.id
  doAssert not unit.pursuingLastSeen
  doAssert unit.attackLastSeen == enemy.body.pos
  doAssert unit.goal == enemy.tile
  doAssert unit.point != lastSeen

block anotherFriendlyUnitCanRestoreSight:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(34, 30))
  w.rebuildVision()
  doAssert w.applyAttack(0, unit.id, enemy.id)
  w.place(enemy, tile2(50, 31))
  w.run(2)
  doAssert unit.pursuingLastSeen
  discard w.addUnit(0, PeonUnit, tile2(50, 29))
  w.tickWorld(nil)
  doAssert w.unitVisible(0, enemy)
  doAssert unit.targetId == enemy.id and not unit.pursuingLastSeen
  doAssert unit.attackLastSeen == enemy.body.pos
  doAssert unit.goal == enemy.tile

block reachingTheLastSeenPointReleasesTheNextOrder:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(34, 30))
  enemy.body.pos += fixedVec2(0.2'fx, -0.15'fx)
  let lastSeen = enemy.body.pos
  w.rebuildVision()
  doAssert w.applyAttack(0, unit.id, enemy.id)
  doAssert w.applyMove(0, unit.id, 30, 34, append = true)
  w.place(enemy, tile2(65, 45))
  var visited = false
  for tick in 0 ..< TickRate * 20:
    w.tickWorld(nil)
    if unit.state == UnitIdle and unit.orderQueue.len == 1:
      doAssert length(unit.body.pos - lastSeen) <= 0.001'fx
      doAssert not unit.hasAttackLastSeen and not unit.pursuingLastSeen
      visited = true
    if unit.state == UnitIdle and unit.orderQueue.len == 0:
      break
  doAssert visited
  doAssert unit.tile == tile2(30, 34)
  doAssert unit.state == UnitIdle and unit.orderQueue.len == 0
  doAssert not unit.orderFailed

block hiddenDeathDoesNotRevealAnEarlyOrderCompletion:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(34, 30))
    lastSeen = enemy.body.pos
  w.rebuildVision()
  doAssert w.applyAttack(0, unit.id, enemy.id)
  w.place(enemy, tile2(65, 45))
  w.rebuildVision()
  w.damageEntity(enemy.id, enemy.hp)
  w.run(TickRate)
  doAssert not w.entityAlive(enemy.id)
  doAssert unit.state == UnitChasing and unit.pursuingLastSeen
  doAssert unit.attackLastSeen == lastSeen and unit.point == lastSeen
  for tick in 0 ..< TickRate * 5:
    w.tickWorld(nil)
    if unit.state == UnitIdle:
      break
  doAssert unit.state == UnitIdle
  doAssert length(unit.body.pos - lastSeen) <= 0.1'fx
  doAssert not unit.hasAttackLastSeen

block enteringAMineKeepsThePursuitAndExitingReacquires:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, SoldierUnit, tile2(52, 40))
    enemy = w.addUnit(1, PeonUnit, tile2(56, 40))
    lastSeen = enemy.body.pos
  discard w.addUnit(0, PeonUnit, tile2(61, 43))
  w.rebuildVision()
  doAssert w.applyAttack(0, unit.id, enemy.id)
  doAssert w.applyHarvest(1, enemy.id, FirstMineId, 0)
  w.tickWorld(nil)
  doAssert enemy.state == UnitInMine
  w.tickWorld(nil)
  doAssert not w.entityAlive(enemy.id) and not w.unitVisible(0, enemy)
  doAssert unit.state == UnitChasing and unit.pursuingLastSeen
  doAssert unit.attackLastSeen == lastSeen
  var reacquired = false
  for tick in 0 ..< MineTicks + TickRate:
    w.tickWorld(nil)
    if enemy.state != UnitInMine and not unit.pursuingLastSeen:
      doAssert unit.targetId == enemy.id
      doAssert unit.hasAttackLastSeen
      doAssert w.unitVisible(0, enemy)
      reacquired = true
      break
  doAssert reacquired

block memoriesAreHashedClonedAndCancelled:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(34, 30))
  w.rebuildVision()
  doAssert w.applyAttack(0, unit.id, enemy.id)
  w.place(enemy, tile2(65, 45))
  w.run(2)
  let baseline = Game(world: w).stateHash()
  unit.attackLastSeen.x += FixedOne
  doAssert Game(world: w).stateHash() != baseline
  unit.attackLastSeen.x -= FixedOne
  unit.hasAttackLastSeen = false
  doAssert Game(world: w).stateHash() != baseline
  unit.hasAttackLastSeen = true
  unit.pursuingLastSeen = false
  doAssert Game(world: w).stateHash() != baseline
  unit.pursuingLastSeen = true
  doAssert Game(world: w).stateHash() == baseline
  let replica = w.clone()
  for tick in 0 ..< TickRate:
    w.tickWorld(nil)
    replica.tickWorld(nil)
    doAssert Game(world: w).stateHash() == Game(world: replica).stateHash()
  doAssert w.applyCancel(0, unit.id)
  doAssert not unit.hasAttackLastSeen and not unit.pursuingLastSeen
  doAssert unit.attackLastSeen == FixedVec2Zero
  doAssert replica.units[replica.unitIndex(unit.id)].hasAttackLastSeen

block catapultWindupRemembersSightWithoutTrackingThroughFog:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, CatapultUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(37, 30))
  unit.holdFire = true
  w.rebuildVision()
  doAssert w.applyAttack(0, unit.id, enemy.id)
  for tick in 0 ..< TickRate * 2:
    w.tickWorld(nil)
    if w.projectiles.len > 0:
      break
  doAssert w.projectiles.len == 1
  doAssert w.projectiles[0].impactTick == 0
  let orderedAim = w.projectiles[0].destination
  w.place(enemy, tile2(37, 31))
  w.tickWorld(nil)
  let lastSeen = enemy.body.pos
  doAssert unit.attackLastSeen == lastSeen
  w.place(enemy, tile2(65, 45))
  w.run(CatapultWindupTicks + 1)
  doAssert w.projectiles.len == 1
  doAssert w.projectiles[0].impactTick > w.tick
  doAssert w.projectiles[0].destination == orderedAim
  doAssert unit.hasAttackLastSeen and unit.pursuingLastSeen
  doAssert unit.attackLastSeen == lastSeen and unit.point == lastSeen

block automaticDefendersAndAttackMovesDoNotRememberLostTargets:
  for attackMove in [false, true]:
    let
      w = trafficFixture(0, "open").world
      unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
      enemy = w.addUnit(1, PeonUnit, tile2(34, 30))
    unit.holdPosition = false
    w.rebuildVision()
    if attackMove:
      doAssert w.applyAttackMove(0, unit.id, 30, 38)
    w.run(AcquireStagger)
    doAssert unit.targetId == enemy.id
    doAssert not unit.hasAttackLastSeen
    w.place(enemy, tile2(65, 45))
    w.tickWorld(nil)
    doAssert not unit.hasAttackLastSeen and not unit.pursuingLastSeen
    doAssert unit.targetId == NoEntity
    if attackMove:
      doAssert unit.attackMove and unit.goal == tile2(30, 38)

echo "LvD attack pursuit respects last sight, reacquisition and order queues"
