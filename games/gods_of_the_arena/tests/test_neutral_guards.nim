import polyworld/metrics
import ../[content, maps, replays, sim]

let navigation = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)

proc fixture(boss = false): World =
  result = World(tick: 1, stats: newCombatStats(1), heroes: @[
    Hero(id: 100, class: VanguardKnight, team: RedTeam, hp: 2000, maxHp: 2000,
      level: 6, mana: 1000, maxMana: 1000, abilityLevels: [1'i32, 1, 1, 1])],
    camps: @[Camp(boss: boss, state: ReturningCamp)],
    footmen: @[Footman(id: 1000, boss: boss, camp: 1, campTier: 1,
      hp: 1000, state: Marching)])
  for cells in result.teamVisible.mitems:
    cells = newSeq[uint8](mapTiles() * mapTiles())
    for cell in cells.mitems: cell = 255

proc strike(w: World) =
  w.towerShots.add TowerShot(sourceId: 100, targetId: 1000, team: RedTeam,
    damage: 10, position: w.footmen[0].position, started: w.tick - 1)
  w.advanceTowerShots()

echo "Checking authored radius, vulnerable returning targets and control eligibility"
doAssert NeutralLeash == referenceDistance(600)
doAssert Camp().guardRange == NeutralLeash
doAssert Camp(boss: true).guardRange == BossLeash
block:
  let w = fixture()
  var target: WorldObject
  doAssert w.returning(w.footmen[0]) and w.hostile(w.footmen[0], RedTeam)
  doAssert w.spellTarget(1000, target) and target.alive
  w.applyControl(1000, StunControl, ticks(2))
  doAssert w.footmen[0].controls[StunControl].ends > w.tick
  doAssert w.applyEffect(1000, DisarmEffect, ticks(2))
  w.strike()
  doAssert w.footmen[0].hp < 1000
  doAssert w.camps[0].state == FightingCamp and w.camps[0].targetId == 100

echo "Checking exact return-hit boundaries for both victim and aggressor"
for victimOutside in [false, true]:
  for attackerOutside in [false, true]:
    let w = fixture()
    w.footmen[0].position.x = NeutralLeash + int32(victimOutside)
    w.heroes[0].position.x = NeutralLeash + int32(attackerOutside)
    w.strike()
    doAssert w.footmen[0].hp < 1000
    doAssert w.camps[0].state ==
      (if victimOutside or attackerOutside: ReturningCamp else: FightingCamp)

echo "Checking a returning guard takes a real spell and can die on its way home"
block:
  let w = fixture()
  doAssert w.applyCastTarget(100, 0, 1000)
  for i in 1..40:
    inc w.tick
    w.advanceSpells()
  doAssert w.footmen[0].hp == 900
  w.camps[0].state = ReturningCamp
  w.footmen[0].hp = 1
  w.strike()
  doAssert w.footmen[0].hp <= 0

echo "Checking the separate boss return adapter stays protected"
block:
  let w = fixture(true)
  var target: WorldObject
  doAssert not w.hostile(w.footmen[0], RedTeam, true)
  doAssert w.spellTarget(1000, target) and not target.alive
  w.strike()
  doAssert w.footmen[0].hp == 1000
  w.applyControl(1000, StunControl, ticks(1))
  doAssert w.footmen[0].controls[StunControl].ends == 0

echo "Checking a real home arrival retains injury and fractional damage"
block:
  let g = newGame(generateMap(54), 1000000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.spawnTimerTicks = 1000000
  w.heroTurnTicks = 1000000
  for hero in w.heroes:
    hero.hp = 0
    hero.state = Dying
    hero.deathTicks = -1000000
  w.tick = ticks(30) - 1
  g.tickWorld(nil)
  var index = -1
  for i, unit in w.footmen:
    if unit.camp == 1: index = i
  doAssert index >= 0
  w.footmen[index].hp = 33
  w.footmen[index].damageRemainder = 5432
  w.camps[0].state = ReturningCamp
  let saved = w.clone()
  g.tickWorld(nil)
  doAssert w.camps[0].state == RestingCamp
  doAssert w.footmen[index].hp == 33 and w.footmen[index].damageRemainder == 5432
  when defined(replayEvents):
    for event in w.events:
      doAssert not (event.kind == Healing and event.cause == CampReset)
  let after = g.stateHash()
  w.restore(saved)
  g.tickWorld(nil)
  doAssert g.stateHash() == after

echo "Neutral guard checks passed"
