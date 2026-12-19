## Only completed swings and released shots survive a change of orders.
import polyworld/rngs, trafficfixture

proc fighter(w: World, owner: int32, kind: UnitKind, x: int32): Unit =
  let id = w.spawnUnit(owner, kind, tile2(x, 40))
  result = w.units[w.unitIndex(id)]
  result.holdFire = true
  result.selfPreservation = false

proc opening(kind: UnitKind): tuple[w: World, attacker, target: Unit] =
  let
    w = trafficFixture(0, "open").world
    attacker = w.fighter(0, kind, 40)
    target = w.fighter(1, SoldierUnit, 41)
  w.rng = initRng(1)
  attacker.body.pos.x = 40.75'fx
  target.body.pos.x = 41.25'fx
  w.rebuildVision()
  doAssert w.applyAttack(0, attacker.id, target.id)
  (w, attacker, target)

for kind in UnitKind:
  if kind == CatapultUnit: continue # Siege also tests ground orders separately.
  let
    (w, attacker, target) = opening(kind)
    hp = target.hp
    mana = attacker.mana
  for tick in 1 .. kind.attackWindupTicks:
    w.tickWorld(nil)
    doAssert attacker.attackReleaseTick == 1 + kind.attackWindupTicks, $kind
    doAssert target.hp == hp and w.projectiles.len == 0
    doAssert attacker.mana == mana
    doAssert w.applyAttack(0, attacker.id, target.id)

  # Interrupt at the last possible tick on one branch of the same attack.
  let
    copy = w.clone()
    other = copy.units[copy.unitIndex(attacker.id)]
    victim = copy.units[copy.unitIndex(target.id)]
  doAssert Game(world: w).stateHash() == Game(world: copy).stateHash()
  inc other.attackReleaseTick
  doAssert Game(world: w).stateHash() != Game(world: copy).stateHash()
  dec other.attackReleaseTick
  doAssert copy.applyCancel(0, other.id)
  copy.tickWorld(nil)
  doAssert other.attackReleaseTick == 0 and other.cooldown == 0
  doAssert victim.hp == hp and copy.projectiles.len == 0 and other.mana == mana

  w.tickWorld(nil)
  doAssert attacker.attackReleaseTick == 0
  let recovery = attacker.cooldown
  doAssert recovery > 0
  doAssert w.applyMove(0, attacker.id, 36, 40)
  doAssert attacker.cooldown == recovery
  if kind.isCaster:
    doAssert attacker.mana == mana - CasterAttackManaCost
  if kind.isRanged:
    doAssert w.projectiles.len == 1
    let impact = w.projectiles[0].impactTick
    while w.tick < impact: w.tickWorld(nil)
  doAssert target.hp < hp, $kind

block retargetRestartsTheDraw:
  let
    (w, archer, first) = opening(ArcherUnit)
    second = w.fighter(1, SoldierUnit, 43)
  w.rebuildVision()
  for tick in 1 .. ArcherUnit.attackWindupTicks: w.tickWorld(nil)
  doAssert w.applyAttack(0, archer.id, second.id)
  for tick in 1 .. ArcherUnit.attackWindupTicks:
    w.tickWorld(nil)
    doAssert w.projectiles.len == 0
  w.tickWorld(nil)
  doAssert w.projectiles.len == 1 and w.projectiles[0].targetId == second.id
  doAssert first.hp == unitOf(1, SoldierUnit).hp

block loadedWorkerChangesJobs:
  let (w, worker, target) = opening(PeonUnit)
  worker.carryWood = WoodPerTrip
  for tick in 1 .. PeonUnit.attackWindupTicks: w.tickWorld(nil)
  let hp = target.hp
  doAssert w.applyHarvest(0, worker.id, FirstMineId, 0)
  doAssert worker.state == UnitToMine and worker.attackReleaseTick == 0
  doAssert worker.carryWood == WoodPerTrip
  w.tickWorld(nil)
  doAssert target.hp == hp

block targetEscapesBeforeContact:
  let (w, soldier, target) = opening(SoldierUnit)
  for tick in 1 .. SoldierUnit.attackWindupTicks: w.tickWorld(nil)
  let hp = target.hp
  w.place(target, tile2(43, 40))
  w.rebuildVision()
  w.tickWorld(nil)
  doAssert target.hp == hp and soldier.attackReleaseTick == 0
  doAssert soldier.cooldown == 0 and soldier.state == UnitChasing

block deathBeforeRelease:
  let (w, archer, target) = opening(ArcherUnit)
  for tick in 1 .. ArcherUnit.attackWindupTicks: w.tickWorld(nil)
  w.damageEntity(archer.id, archer.hp, target.owner, target.tile)
  w.tickWorld(nil)
  doAssert archer.state == UnitDying and archer.attackReleaseTick == 0
  doAssert w.projectiles.len == 0

block allAttackersAndCastersChaseMovingUnitsWithoutStutter:
  proc verifyPursuitNoStutter(attackerKind, targetKind: UnitKind,
      startGap: int32, targetCarrying = false, disableFireOnMove = false,
      ticks = 240, minAttacks = 2) =
    let
      w = trafficFixture(0, "open").world
      attacker = w.fighter(0, attackerKind, 20)
      target = w.fighter(1, targetKind, 20 + startGap)
    if attackerKind.isCaster:
      attacker.mana = CasterMaxMana
    if disableFireOnMove:
      attacker.fireOnMove = false
    if targetCarrying:
      target.carryGold = GoldPerTrip
    w.rng = initRng(1)
    w.rebuildVision()
    let startHp = target.hp
    doAssert w.applyMove(1, target.id, 55, 40)
    doAssert w.applyAttack(0, attacker.id, target.id)
    var
      windupsStarted = 0
      windupsCancelled = 0
      wasWindingUp = false
      prevReleaseTick = 0'i32
    for step in 1 .. ticks:
      w.tickWorld(nil)
      if target.hp <= 0 or target.state == UnitDying:
        break
      let nowWindingUp = attacker.attackReleaseTick != 0
      if nowWindingUp and not wasWindingUp:
        inc windupsStarted
        prevReleaseTick = attacker.attackReleaseTick
      elif wasWindingUp and not nowWindingUp:
        if w.tick < prevReleaseTick:
          inc windupsCancelled
      wasWindingUp = nowWindingUp
    doAssert windupsStarted >= minAttacks,
      $attackerKind & " vs " & $targetKind & ": expected >= " & $minAttacks &
        " attacks, got " & $windupsStarted
    doAssert windupsCancelled == 0,
      $attackerKind & " vs " & $targetKind & ": stuttered with " & $windupsCancelled & " cancelled windups"
    doAssert target.hp < startHp,
      $attackerKind & " vs " & $targetKind & ": moving target should take damage"

  # Every non-siege attacker and caster against a moving Catapult.
  for attackerKind in [PeonUnit, SoldierUnit, ArcherUnit, MageUnit,
      ClericUnit, SummonUnit, SkeletonUnit, SpiderUnit]:
    let gap = if unitOf(0, attackerKind).rangeTiles <= 1: 3'i32 else: 5'i32
    verifyPursuitNoStutter(attackerKind, CatapultUnit, startGap = gap)
  verifyPursuitNoStutter(KnightUnit, CatapultUnit, startGap = 3,
    disableFireOnMove = true)

  # Faster melee/mounted units chasing moving infantry/workers repeatedly.
  verifyPursuitNoStutter(SpiderUnit, SoldierUnit, startGap = 2,
    ticks = 180, minAttacks = 2)
  verifyPursuitNoStutter(SpiderUnit, PeonUnit, startGap = 2,
    targetCarrying = true, ticks = 180, minAttacks = 2)

  # Equal-speed attackers and casters engaging moving units without stutter.
  verifyPursuitNoStutter(ArcherUnit, PeonUnit, startGap = 3,
    targetCarrying = true, ticks = 120, minAttacks = 1)
  verifyPursuitNoStutter(ArcherUnit, SoldierUnit, startGap = 3,
    ticks = 120, minAttacks = 1)
  verifyPursuitNoStutter(ArcherUnit, ArcherUnit, startGap = 3,
    ticks = 120, minAttacks = 1)
  for attackerKind in [MageUnit, ClericUnit, SummonUnit]:
    verifyPursuitNoStutter(attackerKind, PeonUnit, startGap = 1,
      targetCarrying = true, ticks = 120, minAttacks = 1)
    verifyPursuitNoStutter(attackerKind, SoldierUnit, startGap = 1,
      ticks = 120, minAttacks = 1)
  block soldierHitsMovingLoadedWorkerAtContact:
    let
      w = trafficFixture(0, "open").world
      soldier = w.fighter(0, SoldierUnit, 20)
      peon = w.fighter(1, PeonUnit, 21)
    soldier.body.pos.x = 20.50'fx
    peon.body.pos.x = 21.00'fx
    peon.carryGold = GoldPerTrip
    w.rng = initRng(1)
    w.rebuildVision()
    let startHp = peon.hp
    doAssert w.applyMove(1, peon.id, 55, 40)
    doAssert w.applyAttack(0, soldier.id, peon.id)
    var
      windupsStarted = 0
      windupsCancelled = 0
      wasWindingUp = false
      prevReleaseTick = 0'i32
    for step in 1 .. 60:
      w.tickWorld(nil)
      let nowWindingUp = soldier.attackReleaseTick != 0
      if nowWindingUp and not wasWindingUp:
        inc windupsStarted
        prevReleaseTick = soldier.attackReleaseTick
      elif wasWindingUp and not nowWindingUp:
        if w.tick < prevReleaseTick:
          inc windupsCancelled
      wasWindingUp = nowWindingUp
    doAssert windupsStarted >= 1 and windupsCancelled == 0
    doAssert peon.hp < startHp
