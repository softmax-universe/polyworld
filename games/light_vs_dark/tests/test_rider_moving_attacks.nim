## Mounted melee keeps its movement, cooldown, visibility and command rules.
import polyworld/rngs, trafficfixture, ../[attackorders, shortcuts, replays]

proc addUnit(w: World, owner: int32, kind: UnitKind, at: Tile2): Unit =
  let id = w.spawnUnit(owner, kind, at)
  result = w.units[w.unitIndex(id)]
  if owner == 1:
    result.standGround = true
    result.holdFire = true
    result.holdPosition = true
    result.hp = 10000

block passingStrikesPreserveSpeedFacingRouteAndQueue:
  for owner in [0'i32, 1'i32]:
    let
      w = trafficFixture(0, "open").world
      rider = w.addUnit(owner, KnightUnit, tile2(25, 30))
      enemy = w.addUnit(1 - owner, ArcherUnit, tile2(31, 31))
    enemy.holdFire = true
    enemy.standGround = true
    enemy.holdPosition = true
    enemy.hp = 10000
    rider.holdFire = false
    rider.standGround = false
    w.rng = initRng(1) # The first swing connects if the rider finishes it in range.
    doAssert rider.fireOnMove
    w.rebuildVision()
    doAssert w.applyMove(owner, rider.id, 39, 30)
    doAssert w.applyMove(owner, rider.id, 43, 30, append = true)
    let ordinary = w.clone()
    doAssert ordinary.applyFireOnMove(owner, rider.id, false)
    let control = ordinary.units[ordinary.unitIndex(rider.id)]
    var swings = 0
    var lastSwing = -1000'i32
    for tick in 0 ..< 15 * TickRate:
      let before = rider.body.pos
      w.tickWorld(nil)
      ordinary.tickWorld(nil)
      doAssert rider.body.pos == control.body.pos
      doAssert rider.body.facing == control.body.facing
      if rider.mountedAttackTick == w.tick:
        inc swings
        doAssert rider.body.pos.x > before.x
        doAssert rider.state == UnitMoving and rider.targetId == NoEntity
        doAssert rider.goal == tile2(39, 30) and rider.orderQueue.len == 1
        doAssert rider.mountedAttackTarget == enemy.id
        doAssert w.tick - lastSwing >= unitOf(owner, KnightUnit).cooldownTicks
        lastSwing = w.tick
      if swings == 1:
        if w.tick < lastSwing + attackWindupTicks(KnightUnit):
          doAssert enemy.hp == 10000
        else:
          doAssert enemy.hp < 10000
      if rider.state == UnitIdle and rider.orderQueue.len == 0: break
    doAssert swings >= 2
    doAssert enemy.hp < 10000
    doAssert rider.tile == tile2(43, 30) and not rider.orderFailed

block holdFireAndToggleSuppressPassingAttacks:
  for held in [false, true]:
    let
      w = trafficFixture(0, "open").world
      rider = w.addUnit(0, KnightUnit, tile2(30, 30))
      enemy = w.addUnit(1, ArcherUnit, tile2(30, 31))
      start = rider.body.pos
    if held:
      doAssert w.applyHoldFire(0, rider.id, true)
    else:
      doAssert w.applyFireOnMove(0, rider.id, false)
    w.rebuildVision()
    doAssert w.applyMove(0, rider.id, 40, 30)
    for tick in 0 ..< TickRate:
      w.tickWorld(nil)
      doAssert rider.mountedAttackTick == -1
    doAssert rider.body.pos.x > start.x and enemy.hp == 10000

block passingAttacksRespectRangeAndDiplomacy:
  let
    w = trafficFixture(0, "open").world
    rider = w.addUnit(0, KnightUnit, tile2(30, 30))
    friendly = w.addUnit(0, ArcherUnit, tile2(30, 31))
    enemy = w.addUnit(1, ArcherUnit, tile2(35, 35))
    friendlyHp = friendly.hp
  friendly.holdPosition = true
  w.rebuildVision()
  doAssert w.applyMove(0, rider.id, 40, 30)
  for tick in 0 ..< TickRate:
    w.tickWorld(nil)
    doAssert rider.mountedAttackTick == -1
  doAssert friendly.hp == friendlyHp and enemy.hp == 10000

block chasingStrikesKeepMomentumAndNormalCooldown:
  for attackMove in [false, true]:
    let
      w = trafficFixture(0, "open").world
      rider = w.addUnit(0, KnightUnit, tile2(25, 30))
      enemy = w.addUnit(1, ArcherUnit, tile2(30, 30))
    enemy.standGround = false
    w.rebuildVision()
    doAssert w.applyMove(1, enemy.id, 55, 30)
    if attackMove:
      doAssert w.applyAttackMove(0, rider.id, 55, 30)
    else:
      doAssert w.applyAttack(0, rider.id, enemy.id)
    var completed = 0
    var lastCompletedStart = -1000'i32
    for tick in 0 ..< 18 * TickRate:
      let before = rider.body.pos
      w.tickWorld(nil)
      if rider.mountedAttackTick == w.tick:
        doAssert rider.body.pos.x > before.x
        doAssert w.tick - lastCompletedStart >= unitOf(0, KnightUnit).cooldownTicks
      # A fleeing target may escape reach during a swing. Only completed
      # attacks start recovery, measured from when that swing began.
      if rider.mountedAttackTick >= 0 and
          w.tick == rider.mountedAttackTick + attackWindupTicks(KnightUnit):
        doAssert rider.attackReleaseTick == 0
        inc completed
        lastCompletedStart = rider.mountedAttackTick
    doAssert completed >= 2 and enemy.hp < 10000

block holdPositionAttacksWithoutChasing:
  let
    w = trafficFixture(0, "open").world
    rider = w.addUnit(0, KnightUnit, tile2(30, 30))
    enemy = w.addUnit(1, ArcherUnit, tile2(31, 30))
    start = rider.body.pos
  doAssert w.applyHoldPosition(0, rider.id, true)
  for tick in 0 ..< 2 * TickRate: w.tickWorld(nil)
  doAssert rider.body.pos == start and enemy.hp < 10000

block pursuitStopsAtTheLastVisiblePosition:
  let
    w = trafficFixture(0, "open").world
    rider = w.addUnit(0, KnightUnit, tile2(30, 30))
    enemy = w.addUnit(1, ArcherUnit, tile2(34, 30))
    lastSeen = enemy.body.pos
  w.rebuildVision()
  doAssert w.applyAttack(0, rider.id, enemy.id)
  w.place(enemy, tile2(65, 45))
  w.rebuildVision()
  for tick in 0 ..< 12 * TickRate: w.tickWorld(nil)
  doAssert rider.mountedAttackTick == -1 and enemy.hp == 10000
  doAssert rider.state == UnitIdle
  doAssert length(rider.body.pos - lastSeen) < 0.1'fx

block movingAttackStateClonesAndReplayToggles:
  let
    w = trafficFixture(0, "open").world
    rider = w.addUnit(0, KnightUnit, tile2(30, 30))
  discard w.addUnit(1, ArcherUnit, tile2(30, 31))
  w.rebuildVision()
  doAssert w.applyMove(0, rider.id, 40, 30)
  w.tickWorld(nil)
  doAssert rider.mountedAttackTick == w.tick
  let snapshot = w.clone()
  for tick in 0 ..< 2 * TickRate:
    w.tickWorld(nil)
    snapshot.tickWorld(nil)
    doAssert Game(world: w).stateHash() == Game(world: snapshot).stateHash()
  let before = Game(world: w).stateHash()
  inc snapshot.units[snapshot.unitIndex(rider.id)].mountedAttackTarget
  doAssert Game(world: snapshot).stateHash() != before
  doAssert w.applyReplayAction(ReplayAction(kind: ActionFireOnMove,
    playerId: 0, entityId: rider.id, first: 0))
  doAssert not rider.fireOnMove
  doAssert w.selectedUnitStance(0, [rider.id], FireOnMoveStance) == StanceOff
  doAssert FireOnMoveShortcut in w.contextualActions(0, [rider.id])
  doAssert w.applyReplayAction(ReplayAction(kind: ActionFireOnMove,
    playerId: 0, entityId: rider.id, first: 1))
  doAssert rider.fireOnMove

echo "Moving rider attacks, pursuit, cooldowns, stances and replay state passed"
