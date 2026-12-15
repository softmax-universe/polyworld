## Automatic Raise Dead shares visible-corpse and per-skeleton mana rules.
import trafficfixture

proc fixture(): World = trafficFixture(0, "open").world

proc spawn(w: World, kind: UnitKind, x, y: int32,
    owner = 0'i32): Unit =
  result = w.units[w.unitIndex(w.spawnUnit(owner, kind, tile2(x, y)))]
  result.holdPosition = true
  result.standGround = true
  result.holdFire = true

proc corpse(w: World, x, y: int32, owner = 1'i32,
    kind = SoldierUnit, mature = true): Unit =
  result = w.spawn(kind, x, y, owner)
  w.damageEntity(result.id, result.hp)
  if mature: result.deathTicks = CorpseTicks - CorpseDelayTicks

proc unlock(w: World, player = 0'i32) =
  w.players[player].researchLevels[RaiseDeadResearch] = 1

proc run(w: World, ticks = 1'i32) =
  for _ in 0 ..< ticks: w.tickWorld(nil)

proc skeletons(w: World, player = 0'i32): int =
  for unit in w.units:
    if unit.owner == player and unit.kind == SkeletonUnit and unit.hp > 0:
      inc result

proc raiseDead(w: World, caster: Unit): bool =
  w.applyCast(caster.owner, caster.id, RaiseDeadSpell.ord.int32)

block autoRaiseDefaultsOnAndWaitsForResearch:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    warlock = w.spawn(MageUnit, 30, 31)
    remains = w.corpse(31, 30)
  doAssert caster.autoRaise
  doAssert not warlock.autoRaise and not remains.autoRaise
  w.run()
  doAssert w.skeletons() == 0 and remains.deathTicks > 0
  doAssert caster.mana == CasterStartingMana
  w.unlock()
  w.run()
  doAssert w.skeletons() == 1 and remains.deathTicks == 0
  doAssert caster.mana == CasterStartingMana - 70

block manaIsChargedPerSuccessfulSkeleton:
  for automatic in [false, true]:
    for count in 1 .. 3:
      let
        w = fixture()
        caster = w.spawn(ClericUnit, 30, 30)
      w.unlock()
      caster.mana = 255
      for i in 0 ..< count:
        discard w.corpse(31 + i.int32, 30)
      w.rebuildVision()
      doAssert w.applyAutoRaise(0, caster.id, automatic)
      if automatic: w.run()
      else:
        doAssert w.raiseDead(caster)
        doAssert w.skeletons() == 0
        w.run(SpellWindupTicks)
      doAssert w.skeletons() == count
      doAssert caster.mana == 255 - 70 * count.int32
      let mana = caster.mana
      doAssert not w.raiseDead(caster)
      doAssert caster.mana == mana,
        "Consumed corpses must not be charged or raised a second time"

block manualRaiseWithAutoRaiseOnStillWaitsForRelease:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
  w.unlock()
  discard w.corpse(31, 30)
  w.rebuildVision()
  doAssert caster.autoRaise and w.raiseDead(caster)
  w.run(SpellWindupTicks - 1)
  doAssert w.skeletons() == 0 and caster.mana == CasterStartingMana
  w.run()
  doAssert w.skeletons() == 1 and caster.mana == CasterStartingMana - 70

block startingAndInsufficientManaLimitAutomaticSpawns:
  for mana in [69'i32, 70, 85, 139, 140, 209, 210, 255]:
    let
      w = fixture()
      caster = w.spawn(ClericUnit, 30, 30)
    w.unlock()
    caster.mana = mana
    for x in 31'i32 .. 33'i32: discard w.corpse(x, 30)
    w.run()
    doAssert w.skeletons() == (mana div 70).int
    doAssert caster.mana == mana mod 70

block toggleOffLeavesManualRaiseAvailableAndPersistsAcrossOrders:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
  w.unlock()
  discard w.corpse(31, 30)
  doAssert w.applyAutoRaise(0, caster.id, false)
  doAssert w.applyMove(0, caster.id, 35, 30)
  doAssert w.applyMove(0, caster.id, 35, 35, append = true)
  w.run()
  doAssert not caster.autoRaise and w.skeletons() == 0
  doAssert w.raiseDead(caster)
  w.run(SpellWindupTicks)
  doAssert w.skeletons() == 1 and not caster.autoRaise
  # Manual casting keeps its existing stop behavior; auto casting must not stop.
  doAssert w.applyMove(0, caster.id, 35, 30)
  doAssert w.applyMove(0, caster.id, 35, 35, append = true)
  let queue = caster.orderQueue
  discard w.corpse(30, 31)
  caster.mana = 70
  doAssert w.applyAutoRaise(0, caster.id, true)
  w.run()
  doAssert caster.autoRaise and w.skeletons() == 2
  doAssert caster.state == UnitMoving and caster.goal == tile2(35, 30)
  doAssert caster.orderQueue == queue,
    "Automatic raising must retain explicit travel and queued orders"

block invisibleCorpsesRequireCurrentVisionEvenWhenOwned:
  for owner in 0'i32 .. 1'i32:
    let
      w = fixture()
      caster = w.spawn(ClericUnit, 30, 30)
      remains = w.corpse(35, 30, owner)
    # Sight now covers the entire casting radius on open ground. A tree keeps
    # this corpse in range but genuinely occluded until a spotter passes it.
    let occluder = w.map.tileIndex(33, 30)
    w.blocker[occluder] = TreeBlocker
    w.terrainEdits.add TileEdit(tick: w.tick, index: occluder)
    w.unlock()
    caster.mana = 255
    w.rebuildVision()
    doAssert not w.visible(0, remains.tile)
    doAssert caster.inRaiseDeadRange(remains)
    doAssert not w.raiseDead(caster)
    w.run()
    doAssert w.skeletons() == 0 and caster.mana == 255
    discard w.spawn(ArcherUnit, 34, 31)
    w.rebuildVision()
    doAssert w.visible(0, remains.tile)
    w.run()
    doAssert w.skeletons() == 1 and caster.mana == 185

block immatureBlockedAndNonOrganicRemainsDoNotSpendMana:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    fresh = w.corpse(31, 30, mature = false)
    blocked = w.corpse(32, 30)
    machine = w.corpse(30, 31, kind = CatapultUnit)
    summoned = w.corpse(31, 31, kind = SkeletonUnit)
    living = w.spawn(SoldierUnit, 32, 31)
  w.unlock()
  caster.mana = 255
  w.blocker[w.map.tileIndex(blocked.tile)] = TreeBlocker
  w.rebuildVision()
  doAssert not w.raiseDead(caster)
  w.run()
  doAssert w.skeletons() == 0 and caster.mana == 255
  doAssert fresh.deathTicks > CorpseTicks - CorpseDelayTicks
  doAssert blocked.deathTicks > 0 and machine.deathTicks > 0
  doAssert living.hp > 0 and summoned.hp == 0
  w.blocker[w.map.tileIndex(blocked.tile)] = 0
  w.run()
  doAssert w.skeletons() == 1 and caster.mana == 185
  doAssert blocked.deathTicks == 0 and fresh.deathTicks > 0

block circularRangeIncludesEdgeAndNeverChasesOutside:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    straight = w.corpse(37, 30)
    diagonal = w.corpse(35, 35)
  discard w.spawn(ArcherUnit, 36, 32)
  w.unlock()
  caster.mana = 255
  w.rebuildVision()
  doAssert w.visible(0, straight.tile) and w.visible(0, diagonal.tile)
  doAssert not caster.inRaiseDeadRange(straight)
  doAssert not caster.inRaiseDeadRange(diagonal)
  let position = caster.body.pos
  w.run(TickRate)
  doAssert w.skeletons() == 0 and caster.body.pos == position
  doAssert caster.mana == 255
  let edge = w.corpse(36, 30)
  w.run()
  doAssert w.skeletons() == 1 and edge.deathTicks == 0
  doAssert straight.deathTicks > 0 and diagonal.deathTicks > 0

block deadOrContainedCastersCannotRaise:
  for state in [UnitDying, UnitInMine, UnitInHall]:
    let
      w = fixture()
      caster = w.spawn(ClericUnit, 30, 30)
    w.unlock()
    discard w.corpse(31, 30)
    caster.mana = 255
    if state == UnitDying:
      w.damageEntity(caster.id, caster.hp)
    else:
      caster.state = state
      caster.stateTicks = TickRate * 10
    w.rebuildVision()
    doAssert not w.raiseDead(caster)
    doAssert not w.applyAutoRaise(0, caster.id, false)
    w.run()
    doAssert w.skeletons() == 0 and caster.mana == 255

block unitCapChargesOnlyForAvailableSlots:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
  w.unlock()
  caster.mana = 255
  discard w.corpse(31, 30)
  discard w.corpse(32, 30)
  var removable: Unit
  for i in 0'i32 ..< UnitsPerPlayer - 1:
    removable = w.spawn(SoldierUnit, 10 + i mod 10, 45 + i div 10)
  doAssert w.unitCount(0) == UnitsPerPlayer
  w.rebuildVision()
  doAssert not w.raiseDead(caster)
  w.run()
  doAssert caster.mana == 255 and w.skeletons() == 0
  w.damageEntity(removable.id, removable.hp)
  w.run()
  doAssert w.skeletons() == 1 and caster.mana == 185
  doAssert w.unitCount(0) == UnitsPerPlayer

block twoCastersCannotRaiseTheSameCorpse:
  let
    w = fixture()
    first = w.spawn(ClericUnit, 30, 30)
    second = w.spawn(ClericUnit, 30, 31)
  w.unlock()
  first.mana = 255
  second.mana = 255
  discard w.corpse(31, 30)
  discard w.corpse(32, 30)
  discard w.corpse(31, 31)
  w.run()
  doAssert w.skeletons() == 3
  doAssert first.mana + second.mana == 510 - 210

block manualRaiseRechecksCorpsesOnRelease:
  let
    w = fixture()
    first = w.spawn(ClericUnit, 30, 30)
    second = w.spawn(ClericUnit, 30, 31)
  w.unlock()
  discard w.corpse(31, 30)
  w.rebuildVision()
  doAssert w.raiseDead(first)
  w.run()
  doAssert w.skeletons() == 1 and second.castSerial == 1
  w.run(SpellWindupTicks - 1)
  doAssert first.spellReleaseTick == 0 and first.castSerial == 0
  doAssert first.mana == CasterStartingMana and w.skeletons() == 1

block twoCastersShareTheFinalUnitSlot:
  let
    w = fixture()
    first = w.spawn(ClericUnit, 30, 30)
    second = w.spawn(ClericUnit, 30, 31)
  w.unlock()
  first.mana = 255
  second.mana = 255
  for i in 0'i32 ..< UnitsPerPlayer - 3:
    discard w.spawn(SoldierUnit, 10 + i mod 10, 45 + i div 10)
  discard w.corpse(31, 30)
  discard w.corpse(32, 30)
  discard w.corpse(31, 31)
  doAssert w.unitCount(0) == UnitsPerPlayer - 1
  w.run()
  doAssert w.skeletons() == 1 and w.unitCount(0) == UnitsPerPlayer
  doAssert first.mana + second.mana == 510 - 70,
    "A cached unit-cap slot must be shared by every Necrolyte of that player"

block autoHealingUsesManaBeforeAutoRaise:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    patient = w.spawn(SoldierUnit, 30, 31)
    remains = w.corpse(31, 30)
  w.unlock()
  w.players[0].researchLevels[FleshBindResearch] = 1
  # Either spell is affordable, but paying for both would require one more mana.
  caster.mana = RaiseDeadManaPerCorpse + fleshBindManaCost(FleshBindMaxHeal) - 1
  patient.hp = 1
  w.run()
  doAssert patient.hp == 1 + FleshBindMaxHeal
  doAssert caster.mana == RaiseDeadManaPerCorpse - 1
  doAssert w.skeletons() == 0 and remains.deathTicks > 0
  doAssert w.applyAutoHeal(0, caster.id, false)
  caster.mana = 70
  w.run()
  doAssert w.skeletons() == 1 and caster.mana == 0

block toggleValidationCloneRestoreAndDeterminism:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 30, 30)
    warlock = w.spawn(MageUnit, 30, 31)
  let before = Game(world: w).stateHash()
  doAssert not w.applyAutoRaise(1, caster.id, false)
  doAssert not w.applyAutoRaise(0, warlock.id, true)
  doAssert not w.applyAutoRaise(0, NoEntity, true)
  doAssert Game(world: w).stateHash() == before
  let copy = w.clone()
  doAssert copy.applyAutoRaise(0, caster.id, false)
  doAssert Game(world: copy).stateHash() != before
  doAssert Game(world: w).stateHash() == before
  copy.restore(w)
  doAssert Game(world: copy).stateHash() == before
  w.unlock()
  discard w.corpse(31, 30, mature = false)
  caster.mana = 255
  copy.restore(w)
  for _ in 0 ..< CorpseDelayTicks + TickRate:
    w.tickWorld(nil)
    copy.tickWorld(nil)
    doAssert Game(world: w).stateHash() == Game(world: copy).stateHash()
  doAssert w.skeletons() == 1

echo "Auto Raise mana, visibility, maturity, caps, toggles, orders and snapshots passed"
