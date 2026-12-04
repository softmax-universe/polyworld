## Persistent stances constrain combat without blocking explicit movement.
import trafficfixture

proc addUnit(w: World, owner: int32, kind: UnitKind, at: Tile2,
    quiet = false): Unit =
  ## Registers a subject, optionally suppressing unrelated idle acquisition.
  let id = w.spawnUnit(owner, kind, at)
  result = w.units[w.unitIndex(id)]
  result.holdPosition = quiet
  result.standGround = quiet
  result.holdFire = quiet

proc run(w: World, ticks: int32) =
  ## Advances real movement, vision and combat without bot orders.
  for tick in 0 ..< ticks:
    w.tickWorld(nil)

block everyUnitKindAcceptsPersistentIndependentStances:
  for kind in UnitKind:
    let
      w = trafficFixture(0, "open").world
      unit = w.addUnit(0, kind, tile2(30, 30))
    doAssert w.applyHoldPosition(0, unit.id, true)
    doAssert w.applyHoldFire(0, unit.id, true)
    doAssert unit.standGround and unit.holdFire
    let baseline = Game(world: w).stateHash()
    doAssert not w.applyHoldPosition(1, unit.id, false)
    doAssert not w.applyHoldFire(1, unit.id, false)
    doAssert Game(world: w).stateHash() == baseline
    doAssert w.applyMove(0, unit.id, 32, 30)
    w.run(TickRate * 10)
    doAssert unit.tile == tile2(32, 30) and unit.state == UnitIdle
    doAssert unit.standGround and unit.holdFire
    doAssert w.applyCancel(0, unit.id)
    doAssert unit.standGround and unit.holdFire
    doAssert w.applyHoldPosition(0, unit.id, false)
    doAssert not unit.standGround and unit.holdFire
    doAssert w.applyHoldFire(0, unit.id, false)
    doAssert not unit.standGround and not unit.holdFire

block holdingArchersIgnoreOutOfRangeCandidatesAndFireWithoutMoving:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, ArcherUnit, tile2(30, 30))
    decoy = w.addUnit(1, PeonUnit, tile2(34, 34), true)
    enemy = w.addUnit(1, PeonUnit, tile2(34, 30), true)
    start = unit.body.pos
  enemy.hp = 1000
  w.rebuildVision()
  doAssert w.unitVisible(0, decoy)
  doAssert not unit.targetInAttackRange(decoy, 4)
  doAssert unit.targetInAttackRange(enemy, 4)
  doAssert w.applyHoldPosition(0, unit.id, true)
  w.run(TickRate * 4)
  doAssert unit.body.pos == start and not unit.hasGoal
  doAssert unit.targetId == enemy.id
  doAssert enemy.hp < 1000
  doAssert decoy.hp == unitOf(1, PeonUnit).hp

block directAttackWaitsForRangeAndResumesWhenReleased:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(34, 30), true)
    start = unit.body.pos
  w.rebuildVision()
  doAssert w.applyHoldPosition(0, unit.id, true)
  doAssert w.applyAttack(0, unit.id, enemy.id)
  w.run(TickRate)
  doAssert unit.body.pos == start and not unit.hasGoal
  doAssert unit.targetId == enemy.id and unit.standGround
  doAssert w.applyHoldPosition(0, unit.id, false)
  w.run(TickRate)
  doAssert unit.body.pos.x > start.x
  doAssert unit.targetId == enemy.id

block holdingAnActiveAutomaticChaseOrReturnStopsCombatMovement:
  for returning in [false, true]:
    let
      w = trafficFixture(0, "open").world
      unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
      enemy = w.addUnit(1, PeonUnit, tile2(34, 30), true)
      origin = unit.body.pos
    w.rebuildVision()
    w.run(TickRate)
    doAssert unit.autoAttacking and unit.body.pos != origin
    if returning:
      w.place(enemy, tile2(65, 45))
      w.rebuildVision()
      w.tickWorld(nil)
      doAssert unit.autoAttacking and unit.state == UnitMoving
    let start = unit.body.pos
    doAssert w.applyHoldPosition(0, unit.id, true)
    doAssert not unit.hasGoal
    w.run(TickRate)
    doAssert unit.body.pos == start

block losingRangeOrSightCannotPullAHoldingUnitAway:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, ArcherUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(33, 30), true)
    start = unit.body.pos
  enemy.hp = 1000
  w.rebuildVision()
  doAssert w.applyHoldPosition(0, unit.id, true)
  doAssert w.applyAttack(0, unit.id, enemy.id)
  w.run(TickRate * 2)
  doAssert enemy.hp < 1000 and unit.body.pos == start
  w.place(enemy, tile2(36, 30))
  w.run(TickRate)
  doAssert unit.body.pos == start and not unit.hasGoal
  w.place(enemy, tile2(65, 45))
  w.run(TickRate)
  doAssert unit.body.pos == start and not unit.hasGoal
  doAssert unit.standGround

block enablingHoldCancelsAnExistingLostTargetSearch:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, SoldierUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(34, 30), true)
  w.rebuildVision()
  doAssert w.applyAttack(0, unit.id, enemy.id)
  w.place(enemy, tile2(65, 45))
  w.run(TickRate)
  doAssert unit.pursuingLastSeen and unit.hasGoal
  let start = unit.body.pos
  doAssert w.applyHoldPosition(0, unit.id, true)
  w.run(TickRate)
  doAssert unit.body.pos == start and not unit.hasGoal

block holdingRangedUnitsDoNotRetreatFromMelee:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, ArcherUnit, tile2(30, 30))
    enemy = w.addUnit(1, SoldierUnit, tile2(31, 30), true)
    start = unit.body.pos
  unit.hp = 1000
  enemy.hp = 1000
  w.rebuildVision()
  doAssert w.applyHoldPosition(0, unit.id, true)
  doAssert w.applyAttack(0, unit.id, enemy.id)
  doAssert w.applyAttack(1, enemy.id, unit.id)
  w.run(TickRate * 5)
  doAssert unit.hp < 1000 and enemy.hp < 1000
  doAssert unit.body.pos == start and not unit.hasGoal

block holdingWorkersDefendOnlyWithinMeleeRange:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, PeonUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(31, 30), true)
    start = unit.body.pos
  enemy.hp = 1000
  w.rebuildVision()
  doAssert w.applyHoldPosition(0, unit.id, true)
  w.run(TickRate * 5)
  doAssert enemy.hp < 1000
  doAssert unit.body.pos == start
  w.place(enemy, tile2(32, 30))
  w.run(TickRate)
  doAssert unit.body.pos == start and not unit.hasGoal

block holdPositionStopsAnActiveWorkerFleeAndPreventsAnother:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, PeonUnit, tile2(30, 30))
    enemy = w.addUnit(1, SoldierUnit, tile2(29, 30), true)
    origin = unit.body.pos
  w.damageEntity(unit.id, 1, enemy.owner, enemy.tile)
  doAssert unit.state == UnitMoving and unit.hasGoal
  w.run(TickRate div 2)
  doAssert unit.body.pos != origin
  let start = unit.body.pos
  doAssert w.applyHoldPosition(0, unit.id, true)
  doAssert not unit.hasGoal
  w.damageEntity(unit.id, 1, enemy.owner, enemy.tile)
  w.run(TickRate)
  doAssert unit.body.pos == start and not unit.hasGoal
  doAssert w.applyMove(0, unit.id, 34, 30)
  w.run(TickRate * 6)
  doAssert unit.tile == tile2(34, 30) and unit.standGround

block holdFireSuppressesAutomaticAttacksButAllowsExplicitTargets:
  for kind in [SoldierUnit, ArcherUnit, MageUnit, ClericUnit]:
    let
      w = trafficFixture(0, "open").world
      unit = w.addUnit(0, kind, tile2(30, 30))
      enemy = w.addUnit(1, PeonUnit, tile2(31, 30), true)
      start = unit.body.pos
    enemy.hp = 1000
    w.rebuildVision()
    doAssert w.applyHoldPosition(0, unit.id, true)
    doAssert w.applyHoldFire(0, unit.id, true)
    w.run(TickRate * 3)
    doAssert enemy.hp == 1000
    doAssert unit.targetId == NoEntity and unit.body.pos == start
    doAssert w.applyAttack(0, unit.id, enemy.id)
    w.run(TickRate * 4)
    doAssert enemy.hp < 1000
    doAssert unit.standGround and unit.holdFire
    doAssert unit.body.pos == start

block holdFireAttackMoveStillTraversesItsOrderedRoute:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, ArcherUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(33, 32), true)
  w.rebuildVision()
  doAssert w.applyHoldFire(0, unit.id, true)
  doAssert w.applyHoldPosition(0, unit.id, true)
  doAssert w.applyAttackMove(0, unit.id, 36, 30)
  w.run(TickRate * 10)
  doAssert unit.tile == tile2(36, 30) and unit.state == UnitIdle
  doAssert unit.standGround and unit.holdFire
  doAssert enemy.hp == unitOf(1, PeonUnit).hp

block disablingHoldFireRestoresAutomaticFire:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, ArcherUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(33, 30), true)
    start = unit.body.pos
  enemy.hp = 1000
  w.rebuildVision()
  doAssert w.applyHoldPosition(0, unit.id, true)
  doAssert w.applyHoldFire(0, unit.id, true)
  w.run(TickRate)
  doAssert enemy.hp == 1000
  doAssert w.applyHoldFire(0, unit.id, false)
  w.run(TickRate * 4)
  doAssert enemy.hp < 1000
  doAssert unit.standGround and unit.body.pos == start

block enablingHoldFireStopsAnActiveAutomaticAttack:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, ArcherUnit, tile2(30, 30))
    enemy = w.addUnit(1, PeonUnit, tile2(33, 30), true)
  enemy.hp = 1000
  w.rebuildVision()
  for tick in 0 ..< TickRate * 3:
    w.tickWorld(nil)
    if w.projectiles.len > 0:
      break
  doAssert unit.autoAttacking and w.projectiles.len > 0
  doAssert w.applyHoldFire(0, unit.id, true)
  w.run(TickRate * 2)
  let hp = enemy.hp
  w.run(TickRate * 4)
  doAssert enemy.hp == hp and unit.holdFire
  doAssert unit.targetId == NoEntity

block workerStancesPermitBuildingAndMining:
  for mining in [false, true]:
    let
      w = trafficFixture(0, "open").world
      unit = w.addUnit(0, PeonUnit,
        (if mining: tile2(55, 40) else: tile2(20, 20)))
    w.players[0].gold = 10000
    w.players[0].wood = 10000
    doAssert w.applyHoldPosition(0, unit.id, true)
    doAssert w.applyHoldFire(0, unit.id, true)
    if mining:
      doAssert w.applyHarvest(0, unit.id, FirstMineId, 0)
      w.run(TickRate * 5)
      doAssert unit.carryGold == GoldPerTrip
      doAssert unit.state in {UnitToDropGold, UnitInMine}
    else:
      doAssert w.applyBuild(0, unit.id, FarmBuilding.ord.int32, 22, 20)
      w.run(BuildingTable[FarmBuilding].buildTicks + TickRate * 5)
      doAssert w.buildings[^1].state == BuildingComplete
    doAssert unit.standGround and unit.holdFire

block holdingAlliesOnlyProvideSupportWithinTheirWeaponRange:
  for inRange in [false, true]:
    let
      w = trafficFixture(0, "open").world
      soldier = w.addUnit(0, SoldierUnit, tile2(30, 30))
      ally = w.addUnit(0, SoldierUnit, tile2(29, 33))
      opponent = w.addUnit(1, PeonUnit, tile2(31, 30), true)
      target = w.addUnit(1, PeonUnit,
        (if inRange: tile2(30, 33) else: tile2(33, 33)), true)
      start = ally.body.pos
    soldier.hp = 1
    opponent.hp = 1000
    target.hp = 1000
    w.rebuildVision()
    doAssert w.unitVisible(0, target)
    doAssert ally.targetInAttackRange(target, 1) == inRange
    doAssert w.applyHoldPosition(0, ally.id, true)
    doAssert w.applyAttack(0, ally.id, target.id)
    doAssert w.applyAttackMove(0, soldier.id, 40, 30)
    w.run(AcquireStagger)
    doAssert ally.standGround and ally.body.pos == start
    doAssert ally.targetId == target.id
    doAssert soldier.attackMoveFallingBack == inRange
    if not inRange:
      doAssert soldier.state == UnitAttacking
      doAssert soldier.targetId == opponent.id

block stanceStateSurvivesClonesAndAffectsHashes:
  let
    w = trafficFixture(0, "open").world
    unit = w.addUnit(0, ArcherUnit, tile2(30, 30))
  doAssert w.applyHoldPosition(0, unit.id, true)
  doAssert w.applyHoldFire(0, unit.id, true)
  let baseline = Game(world: w).stateHash()
  unit.standGround = false
  doAssert Game(world: w).stateHash() != baseline
  unit.standGround = true
  let replica = w.clone()
  for tick in 0 ..< TickRate:
    w.tickWorld(nil)
    replica.tickWorld(nil)
    doAssert Game(world: w).stateHash() == Game(world: replica).stateHash()
  doAssert replica.applyHoldPosition(0, unit.id, false)
  doAssert unit.standGround
  doAssert not replica.units[replica.unitIndex(unit.id)].standGround

echo "Unit stances preserve commands and constrain automatic combat movement"
