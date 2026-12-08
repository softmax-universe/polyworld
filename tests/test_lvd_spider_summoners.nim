## Contracts used by the separate mage summoning balance studies.
import ../games/light_vs_dark/tests/trafficfixture

for owner in 0'i32 .. 1'i32:
  for startingMana in [CasterStartingMana, CasterMaxMana]:
    let w = trafficFixture(0, "open").world
    let id = w.spawnUnit(owner, MageUnit, tile2(28, 40))
    let caster = w.units[w.unitIndex(id)]
    caster.mana = startingMana
    caster.holdFire = true
    doAssert w.applyMove(owner, id, 30, 40)
    doAssert not w.applyCast(owner, id, SpidersSpell.ord.int32)
    doAssert caster.mana == startingMana and caster.hasGoal
    w.players[owner].researchLevels[SpidersResearch] = 1
    w.players[owner].foodUsed = w.players[owner].foodCap
    let gold = w.players[owner].gold
    let wood = w.players[owner].wood
    let food = w.players[owner].foodUsed
    doAssert w.applyCast(owner, id, SpidersSpell.ord.int32)
    let expected = min(4, (startingMana div spellMana(SpidersSpell)).int)
    doAssert w.units.len == 1 + expected
    doAssert caster.mana == startingMana - expected.int32 * spellMana(SpidersSpell)
    doAssert caster.holdFire and not caster.hasGoal,
      "Casting clears movement orders; the summoner controller must restore them"
    doAssert w.players[owner].gold == gold and w.players[owner].wood == wood
    doAssert w.players[owner].foodUsed == food
    for i in 1 ..< w.units.len:
      let spider = w.units[i]
      doAssert spider.kind == SpiderUnit and spider.owner == owner
      doAssert spider.hp == unitOf(owner, SpiderUnit).hp and spider.mana == CasterMaxMana
      doAssert w.applyAttackMove(owner, spider.id, if owner == 0: 58 else: 22, 40)
    let ticksToNext = (spellMana(SpidersSpell) - caster.mana) * CasterManaRegenTicks
    for tick in 0 ..< ticksToNext: w.tickWorld(nil)
    doAssert caster.mana == spellMana(SpidersSpell)
    doAssert w.applyCast(owner, id, SpidersSpell.ord.int32)
    doAssert w.units.len == 2 + expected and caster.mana == 0

for owner in 0'i32 .. 1'i32:
  let w = trafficFixture(0, "open").world
  let id = w.spawnUnit(owner, MageUnit, tile2(28, 40))
  let mage = w.units[w.unitIndex(id)]
  mage.holdFire = true
  mage.mana = 254
  w.players[owner].researchLevels[DaemonResearch] = 1
  doAssert not w.applyCast(owner, id, DaemonSpell.ord.int32)
  mage.mana = CasterMaxMana
  let gold = w.players[owner].gold
  doAssert w.applyCast(owner, id, DaemonSpell.ord.int32)
  doAssert w.units.len == 2 and w.units[^1].kind == SummonUnit
  doAssert mage.mana == 0 and mage.holdFire
  doAssert w.players[owner].gold == gold
  doAssert researchStats(DaemonResearch, 1).gold + unitOf(owner, MageUnit).gold == 3900
  doAssert w.applyMove(owner, id, if owner == 0: 12 else: 67, 40)

for kind in [SpiderUnit, SummonUnit]:
  let w = trafficFixture(0, "open").world
  let id = w.spawnUnit(0, kind, tile2(28, 40))
  let spider = w.units[w.unitIndex(id)]
  let hp = spider.hp
  spider.mana = 1
  spider.manaRegenTicks = SummonDecayTicks - 1
  w.tickWorld(nil)
  doAssert spider.mana == 0 and spider.hp == hp
  spider.manaRegenTicks = SummonDecayTicks - 1
  w.tickWorld(nil)
  doAssert spider.hp == hp - SummonDecayDamage

echo "Summoner studies use researched summons, full-mana daemons, withdrawal orders and real decay"
