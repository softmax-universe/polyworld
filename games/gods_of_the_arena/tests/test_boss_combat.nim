import polyworld/metrics
import ../[combat, content, maps, replays, sim]

proc life(unit: Footman): int64 = int64(unit.hp) * 10000 - unit.damageRemainder

# Navigation and vision buffers for real spell targeting.
let navigation = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)

proc fixture(boss: bool): World =
  # Isolate resistance arithmetic while Rune Carapace is recharging.
  result = World(tick: 1, stats: newCombatStats(1), heroes: @[
    Hero(id: 100, class: VanguardKnight, team: RedTeam, level: 6,
      hp: 2000, maxHp: 2000, mana: 2000, maxMana: 2000,
      abilityLevels: [1'i32, 1, 1, 1])],
    camps: @[Camp(boss: boss, state: FightingCamp, targetId: 100)],
    footmen: @[Footman(id: 1000, boss: boss, bossBlockUntil: 100000, camp: 1,
      hp: 7500, state: Marching)])
  for cells in result.teamVisible.mitems:
    cells = newSeq[uint8](mapTiles() * mapTiles())
    for cell in cells.mitems: cell = 255

proc spellHit(w: World, class: HeroClass) =
  w.heroes[0].class = class
  doAssert w.applyCastTarget(100, 0, 1000), $w.heroes[0].lastActionError
  for i in 1..100:
    inc w.tick
    w.advanceSpells()
    if w.footmen[0].life < 75000000: break

echo "Checking actual magic, pure and physical damage against boss and ordinary camps"
for boss in [false, true]:
  block:
    let w = fixture(boss)
    w.spellHit(VanguardKnight) # Thunderbrand, 100 magical damage at rank one.
    doAssert w.footmen[0].life == 75000000 - (if boss: 250000 else: 1000000)
  block:
    let w = fixture(boss)
    w.spellHit(DemonHunter) # Numbing Shard, 50 pure damage against non-heroes.
    doAssert w.footmen[0].life == 75000000 - 500000
  block:
    let w = fixture(boss)
    w.towerShots.add TowerShot(sourceId: 100, targetId: 1000, team: RedTeam,
      damage: 100, started: w.tick - 1)
    w.advanceTowerShots()
    let expected = mitigateArmor(1000000, if boss: 350 else: 0)
    doAssert 75000000 - w.footmen[0].life == expected

# Persistent effects must keep fractional mitigation, rather than round each pulse.
echo "Checking small poison pulses, ethereal multiplication and spell immunity"
block:
  let w = fixture(true)
  w.applyVenomPoison(BarbedScales, 100, 1000, 1)
  w.tick += millisecondsToTicks(1000)
  w.updateVenomMechanics()
  doAssert w.footmen[0].life == 75000000 - 25000
  doAssert w.footmen[0].damageRemainder == 5000
  w.tick += millisecondsToTicks(1000)
  w.updateVenomMechanics()
  doAssert w.footmen[0].life == 75000000 - 50000
  doAssert w.footmen[0].damageRemainder == 0
block:
  let w = fixture(true)
  doAssert w.applyEffect(1000, EtherealEffect, ticks(5))
  w.spellHit(VanguardKnight)
  doAssert w.footmen[0].life == 75000000 - 350000
block:
  let w = fixture(true)
  doAssert w.applyEffect(1000, SpellImmunityEffect, ticks(5))
  doAssert not w.applyCastTarget(100, 0, 1000)

echo "Checking authored ground movement, reach and attack timing"
block:
  var boss = Footman(boss: true, camp: 1)
  doAssert boss.unitMovePerTick == referenceStep(270)
  doAssert boss.footmanAttackRange == referenceDistance(200)
  doAssert boss.footmanAttackTicks == millisecondsToTicks(1000)
  doAssert boss.footmanHitTicks == millisecondsToTicks(300)
  boss.venom.attackSlow = 50
  doAssert boss.footmanAttackTicks == millisecondsToTicks(2000)
  doAssert boss.footmanHitTicks == millisecondsToTicks(600)
  boss.venom.attackSlow = 0
  boss.dusk.winterBoonRank = 3
  boss.dusk.winterBoonTicks = 1
  doAssert boss.footmanHitTicks == 8 # ceil(300 / 1.30 / 30)
  boss.hexState.ticks = 1
  doAssert boss.unitMovePerTick == referenceStep(100)
  let ordinary = Footman(camp: 1)
  doAssert ordinary.unitMovePerTick == FootmanMovePerTick
  doAssert ordinary.footmanAttackRange == FootmanMeleeRange

# Exercise the neutral AI at a distance beyond the old generic creep reach.
echo "Checking boss AI lands its first hit at 300ms without closing to 100 units"
block:
  let g = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.spawnTimerTicks = 100000
  w.heroTurnTicks = 100000
  for hero in w.heroes:
    hero.hp = 0
    hero.state = Dying
    hero.deathTicks = -100000
  for building in w.buildings.mitems: building.hp = 0
  g.tickWorld(nil)
  var slot = -1
  for i, unit in w.footmen:
    if unit.boss: slot = i
  doAssert slot >= 0
  let hero = w.heroes[0]
  hero.hp = 10000
  hero.maxHp = 10000
  hero.state = Marching
  hero.hasMoveTarget = true
  hero.controls[StunControl].ends = 100000
  hero.combat = CombatProfile(enabled: true, defense: HeroDefense)
  var point = w.footmen[slot].position
  point.x += referenceDistance(150)
  hero.place(point)
  let camp = w.footmen[slot].camp.int - 1
  w.camps[camp].state = FightingCamp
  w.camps[camp].targetId = hero.id
  w.footmen[slot].swingTicks = -1
  for i in 1..9:
    g.tickWorld(nil)
    doAssert hero.hp == 10000
  g.tickWorld(nil)
  doAssert hero.hp == 9935

echo "Boss combat checks passed"
