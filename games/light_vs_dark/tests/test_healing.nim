## Caster mana regeneration without researched healing.
import ../[content, maps, sim]

proc fixture(): World =
  ## Keeps the original live-world coverage without bots or graphics.
  newWorld(generateMap(DefaultSeed), TickRate * 120)

proc spawn(w: World, kind: UnitKind, x, y: int32, owner = 0'i32): Unit =
  ## Places a held unit in the open center, away from starting settlements.
  let id = w.spawnUnit(owner, kind,
    tile2(w.map.side div 2 + x, w.map.side div 2 + y))
  result = w.units[w.unitIndex(id)]
  result.holdPosition = true

proc run(w: World, ticks: int32) =
  ## Advances ordinary simulation ticks without submitting commands.
  for _ in 0 ..< ticks:
    w.tickWorld(nil)

block bothCasterKindsRegenerateWithoutResearchedHealing:
  for owner in 0'i32 .. 1'i32:
    for kind in [ClericUnit, MageUnit]:
      let
        w = fixture()
        caster = w.spawn(kind, 0, 0, owner)
        patient = w.spawn(SoldierUnit, 1, 0, owner)
      patient.hp = 1
      caster.hp -= 10
      let damagedCasterHp = caster.hp
      doAssert caster.mana == CasterStartingMana
      let interval = if kind == MageUnit: WarlockManaRegenTicks else: CasterManaRegenTicks
      w.run(interval - 1)
      doAssert caster.mana == CasterStartingMana
      doAssert patient.hp == 1 and caster.hp == damagedCasterHp,
        "Automatic healing requires Flesh Bind research"
      w.run(1)
      doAssert caster.mana == CasterStartingMana + 1
      doAssert patient.hp == 1 and caster.hp == damagedCasterHp

block manaCapsAndDeadCastersDoNotRegenerate:
  for kind in [ClericUnit, MageUnit]:
    let
      w = fixture()
      caster = w.spawn(kind, 0, 0)
      worker = w.spawn(PeonUnit, 1, 0)
    caster.mana = CasterMaxMana - 1
    caster.manaRegenTicks = 0
    w.run(CasterManaRegenTicks * 2)
    doAssert caster.mana == CasterMaxMana
    doAssert caster.manaRegenTicks == 0
    doAssert worker.mana == 0
    caster.mana = 10
    w.damageEntity(caster.id, caster.hp)
    w.run(CasterManaRegenTicks)
    doAssert caster.state == UnitDying and caster.mana == 10

block manaStateIsHashedClonedAndRestored:
  let
    w = fixture()
    caster = w.spawn(ClericUnit, 0, 0)
    before = Game(world: w).stateHash()
  for field in 0 .. 1:
    let
      copy = w.clone()
      other = copy.units[copy.unitIndex(caster.id)]
    if field == 0:
      dec other.mana
    else:
      inc other.manaRegenTicks
    doAssert Game(world: copy).stateHash() != before
    doAssert Game(world: w).stateHash() == before
    copy.restore(w)
    doAssert Game(world: copy).stateHash() == before
  let copy = w.clone()
  for _ in 0 ..< TickRate * 3:
    w.tickWorld(nil)
    copy.tickWorld(nil)
    doAssert Game(world: w).stateHash() == Game(world: copy).stateHash()

echo "Caster mana, research-gated healing, cap, death and clone/hash passed"
