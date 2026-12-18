## Mana-priced healing, automatic target selection and persistent caster state.
import trafficfixture

proc fixture(): World =
  ## Three seats keep a capable opponent alive while the first two are allies.
  newWorld(openTrafficMap(3), TickRate * 120,
    DiplomacySettings(teams: @[0'i32, 0'i32, 1'i32]))

proc spawn(w: World, kind: UnitKind, x, y: int32,
    owner = 0'i32): Unit =
  let id = w.spawnUnit(owner, kind, tile2(x, y))
  result = w.units[w.unitIndex(id)]
  result.holdPosition = true
  result.standGround = true
  result.holdFire = true

proc unlock(w: World, player = 0'i32) =
  w.players[player].researchLevels[FleshBindResearch] = 1

proc run(w: World, ticks: int32) =
  for _ in 0 ..< ticks: w.tickWorld(nil)

proc heal(w: World, caster, target: Unit): bool =
  w.applyCast(caster.owner, caster.id, FleshBindSpell.ord.int32, target.id)

block manualHealingPaysOnlyForRestoredHealth:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    patient = w.spawn(SoldierUnit, 31, 30)
  w.unlock()
  w.rebuildVision()
  doAssert w.applyAutoHeal(0, caster.id, false)
  patient.hp = 1
  caster.mana = 255
  doAssert w.applyMove(0, caster.id, 35, 30)
  doAssert w.applyMove(0, caster.id, 35, 35, append = true)
  let queued = caster.orderQueue
  doAssert w.heal(caster, patient)
  doAssert caster.state == UnitMoving and caster.goal == tile2(35, 30)
  doAssert caster.orderQueue == queued
  doAssert patient.hp == 26 and caster.mana == 247
  doAssert caster.healingDoneHp == 25
  doAssert caster.healCooldown == FleshBindCooldownTicks
  let after = Game(world: w).stateHash()
  doAssert not w.heal(caster, patient)
  doAssert Game(world: w).stateHash() == after,
    "Repeated manual clicks must respect the healing cooldown"
  w.run(FleshBindCooldownTicks - 1)
  doAssert not w.heal(caster, patient)
  w.run(1)
  doAssert caster.healCooldown == 0 and not w.heal(caster, patient)
  w.run(FleshBindTargetCooldownTicks - FleshBindCooldownTicks)
  patient.hp = unitOf(0, patient.kind).hp - 2
  caster.mana = 255
  doAssert w.heal(caster, patient)
  doAssert patient.hp == unitOf(0, patient.kind).hp
  doAssert caster.mana == 254, "Two restored HP must cost one mana"

block insufficientManaCanFundAPartialHeal:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    patient = w.spawn(SoldierUnit, 31, 30)
  w.unlock()
  w.rebuildVision()
  patient.hp = 1
  caster.mana = 5
  doAssert w.heal(caster, patient)
  doAssert patient.hp == 17 and caster.mana == 0
  caster.healCooldown = 0
  patient.healTargetReadyTick = 0
  let before = Game(world: w).stateHash()
  doAssert not w.heal(caster, patient)
  doAssert Game(world: w).stateHash() == before

block fractionalHealingRoundsTheWholeCastUp:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    patient = w.spawn(SoldierUnit, 31, 30)
  w.unlock()
  w.rebuildVision()
  doAssert w.applyAutoHeal(0, caster.id, false)
  doAssert spellMana(FleshBindSpell) == 1
  for (missing, cost) in [(1'i32, 1'i32), (2'i32, 1'i32), (3'i32, 1'i32),
      (4'i32, 2'i32), (24'i32, 8'i32), (25'i32, 8'i32)]:
    patient.hp = 60 - missing
    caster.mana = 255
    let restoredBefore = caster.healingDoneHp
    doAssert w.heal(caster, patient)
    doAssert patient.hp == 60 and caster.mana == 255 - cost
    doAssert caster.healingDoneHp - restoredBefore == missing
    w.run(FleshBindTargetCooldownTicks)
  patient.hp = 56
  caster.mana = 1
  doAssert w.heal(caster, patient)
  doAssert patient.hp == 59 and caster.mana == 0

block invalidHealingNeverSpendsManaOrChangesOrders:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    patient = w.spawn(SoldierUnit, 31, 30)
    enemy = w.spawn(SoldierUnit, 32, 30, 2)
    far = w.spawn(SoldierUnit, 39, 30)
    dead = w.spawn(SoldierUnit, 33, 30)
    hidden = w.spawn(PeonUnit, 34, 30)
    warlock = w.spawn(MageUnit, 30, 31)
  for unit in [patient, enemy, far, hidden]: unit.hp = 1
  w.damageEntity(dead.id, dead.hp)
  hidden.state = UnitInMine
  w.rebuildVision()
  doAssert w.applyMove(0, caster.id, 35, 35)
  doAssert w.applyMove(0, caster.id, 35, 40, append = true)
  let locked = Game(world: w).stateHash()
  doAssert not w.heal(caster, patient)
  doAssert Game(world: w).stateHash() == locked
  w.unlock()
  let before = Game(world: w).stateHash()
  for unit in [enemy, far, dead, hidden]:
    doAssert not w.heal(caster, unit)
  doAssert not w.heal(warlock, patient)
  doAssert not w.applyCast(1, caster.id, FleshBindSpell.ord.int32, patient.id)
  doAssert not w.applyCast(0, caster.id, FleshBindSpell.ord.int32,
    w.buildings[0].id)
  doAssert not w.applyCast(0, caster.id, FleshBindSpell.ord.int32,
    patient.id, 1)
  doAssert Game(world: w).stateHash() == before
  patient.hp = unitOf(0, patient.kind).hp
  let full = Game(world: w).stateHash()
  doAssert not w.heal(caster, patient)
  doAssert Game(world: w).stateHash() == full

block alliesSelfAndSummonsCanBeHealedButNeutralsCannot:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    ally = w.spawn(SoldierUnit, 31, 30, 1)
    skeleton = w.spawn(SkeletonUnit, 32, 30)
    catapult = w.spawn(CatapultUnit, 33, 30)
  w.unlock()
  w.rebuildVision()
  caster.mana = 255
  for unit in [caster, ally, skeleton, catapult]:
    unit.hp = unitOf(unit.owner, unit.kind).hp - 1
    caster.healCooldown = 0
    let mana = caster.mana
    let magic = skeleton.mana
    doAssert w.heal(caster, unit)
    doAssert unit.hp == unitOf(unit.owner, unit.kind).hp
    doAssert caster.mana == mana - 1
    doAssert skeleton.mana == magic, "Healing never renews summoned lifetime"
  w.diplomacy = initDiplomacy(3,
    DiplomacySettings(enabled: true, neutralStart: true))
  ally.hp -= 1
  ally.healTargetReadyTick = 0
  caster.healCooldown = 0
  let before = Game(world: w).stateHash()
  doAssert not w.heal(caster, ally)
  doAssert Game(world: w).stateHash() == before

block autoHealingDefaultsOnButRequiresResearch:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    patient = w.spawn(SoldierUnit, 31, 30)
    warlock = w.spawn(MageUnit, 30, 31)
  doAssert caster.autoHeal
  doAssert not patient.autoHeal and not warlock.autoHeal
  patient.hp = 1
  w.run(TickRate)
  doAssert patient.hp == 1
  w.unlock()
  caster.mana = 255
  w.run(1)
  doAssert patient.hp == 26 and caster.mana == 247
  doAssert w.applyAutoHeal(0, caster.id, false)
  w.run(FleshBindCooldownTicks * 2)
  doAssert patient.hp == 26 and not caster.autoHeal
  doAssert w.heal(caster, patient), "Turning off auto healing leaves manual casts usable"
  let healed = patient.hp
  doAssert w.applyAutoHeal(0, caster.id, true)
  w.run(FleshBindTargetCooldownTicks - 1)
  doAssert patient.hp == healed, "Manual and automatic casts share the target cooldown"
  w.run(1)
  doAssert patient.hp > healed

block alliedCastersShareHalfSecondFromManualImpact:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    ally = w.spawn(ClericUnit, 32, 30, 1)
    patient = w.spawn(SoldierUnit, 31, 30)
  w.unlock()
  w.unlock(1)
  w.rebuildVision()
  patient.hp = 1
  doAssert w.applyAutoHeal(0, caster.id, false)
  let initialMana = ally.mana
  # Commands precede the automatic healing pass in the same tick.
  w.tickWorld(proc(world: World) =
    doAssert world.heal(caster, patient)
    doAssert not world.canCast(1, ally.id, FleshBindSpell.ord.int32, patient.id, 0)
    doAssert not world.heal(ally, patient)
    doAssert ally.mana == initialMana and ally.healCooldown == 0
  )
  doAssert patient.hp == 26 and ally.castSerial == 0
  w.run(TickRate div 2 - 1)
  doAssert patient.hp == 26 and ally.castSerial == 0
  w.run(1)
  doAssert patient.hp == 51 and ally.castSerial == 1

block autoHealersSpreadOutEvenWhenTheFirstPatientIsStillTheWeakest:
  let
    w = fixture()
    first = w.spawn(ClericUnit, 30, 30)
    second = w.spawn(ClericUnit, 32, 30)
    weakest = w.spawn(SoldierUnit, 31, 30)
    other = w.spawn(SoldierUnit, 31, 31)
  w.unlock()
  weakest.hp = 1
  other.hp = 30
  w.run(1)
  doAssert weakest.hp == 26 and other.hp == 55
  doAssert first.castSerial == 1 and second.castSerial == 1

block autoHealingChoosesLowestHealthFractionAndStableTies:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    older = w.spawn(SoldierUnit, 31, 30)
    newer = w.spawn(SoldierUnit, 32, 30)
    knight = w.spawn(KnightUnit, 33, 30, 1)
  w.unlock()
  caster.mana = 255
  older.hp = 20
  newer.hp = 20
  knight.hp = 25
  w.run(1)
  doAssert knight.hp == 50 and older.hp == 20 and newer.hp == 20,
    "25/90 HP is more urgent than 20/60 HP"
  w.run(FleshBindCooldownTicks)
  doAssert (older.hp, newer.hp) in [(45'i32, 20'i32), (20'i32, 45'i32)],
    "Equal urgency must heal exactly one of the two patients"

block autoHealingRespectsRangeAndKeepsMoveOrders:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    far = w.spawn(SoldierUnit, 39, 30)
  w.unlock()
  far.hp = 1
  let position = caster.body.pos
  w.run(TickRate * 2)
  doAssert far.hp == 1 and caster.body.pos == position,
    "Automatic healing must never chase a patient beyond its range"
  let patient = w.spawn(SoldierUnit, 30, 31)
  patient.hp = 1
  doAssert w.applyMove(0, caster.id, 35, 30)
  doAssert w.applyMove(0, caster.id, 35, 35, append = true)
  let
    goal = caster.goal
    queued = caster.orderQueue
  w.run(1)
  doAssert patient.hp > 1
  doAssert caster.state == UnitMoving and caster.hasGoal and caster.goal == goal
  doAssert caster.orderQueue == queued,
    "A nearby heal must retain explicit travel and queued orders"
  doAssert caster.body.pos != position

block healingEffectDoesNotProtectFromDamage:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    patient = w.spawn(SoldierUnit, 31, 30)
  w.unlock()
  w.rebuildVision()
  patient.hp = 1
  doAssert w.heal(caster, patient)
  doAssert patient.healEffectTicks > 0
  let health = patient.hp
  w.damageEntity(patient.id, 5, 2)
  doAssert patient.hp == health - 5,
    "Flesh Bind must not preserve the replaced spell's invulnerability"

block toggleValidationAndStateSnapshots:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    patient = w.spawn(SoldierUnit, 31, 30)
  let before = Game(world: w).stateHash()
  doAssert not w.applyAutoHeal(1, caster.id, false)
  doAssert not w.applyAutoHeal(0, patient.id, true)
  doAssert not w.applyAutoHeal(0, NoEntity, true)
  doAssert Game(world: w).stateHash() == before
  for field in 0 .. 4:
    let
      copy = w.clone()
      other = copy.units[copy.unitIndex(caster.id)]
    case field
    of 0: other.autoHeal = false
    of 1: other.healCooldown = 1
    of 2: other.healEffectTicks = 1
    of 3: other.healTargetReadyTick = 1
    else: other.healingDoneHp = 1
    doAssert Game(world: copy).stateHash() != before
    doAssert Game(world: w).stateHash() == before
    copy.restore(w)
    doAssert Game(world: copy).stateHash() == before
  w.unlock()
  patient.hp = 1
  let copy = w.clone()
  for _ in 0 ..< TickRate * 3:
    w.tickWorld(nil)
    copy.tickWorld(nil)
    doAssert Game(world: w).stateHash() == Game(world: copy).stateHash()

echo "Flesh Bind manual/automatic healing, mana, teams, orders and snapshots passed"
