## Backdoor damage, permanent push damage and timed restoration through live hits.
import polyworld/[metrics, pathing]
import ../[content, maps, replays, sim]

proc fixture(): World =
  result = World(stats: newCombatStats(1), heroes: @[
    Hero(id: 100, team: RedTeam, class: Ranger, level: 1)],
    buildings: @[Building(id: 10, team: BlueTeam, tier: InnerTower,
      hp: 2000, maxHp: 2000)],
    forts: [Fort(id: 1, team: RedTeam, hp: FortHp),
      Fort(id: 2, team: BlueTeam, hp: FortHp)])
  result.heroes[0].refreshHeroStats()
  result.heroes[0].attackObjectId = 10
  for team in Team:
    result.teamVisible[team.ord] = newSeq[uint8](GridTiles * GridTiles)
    for cell in result.teamVisible[team.ord].mitems: cell = 255

proc hit(w: World, amount = 220'i32) =
  doAssert w.applyTargetHit(100, amount)

proc advance(w: World, seconds: int) =
  # First simulation tick at or after an exact millisecond boundary.
  w.tick = int32((seconds * 1000 + TickMilliseconds - 1) div TickMilliseconds)
  w.updateBackdoor()

echo "Checking protected damage and strict one-second healing pulses"
block:
  let w = fixture()
  w.hit()
  w.hit()
  doAssert w.buildings[0].hp == 1850
  doAssert w.buildings[0].backdoorDamage == 0
  w.tick = ticks(1) - 1
  w.updateBackdoor()
  doAssert w.buildings[0].hp == 1850
  w.advance(1)
  doAssert w.buildings[0].hp == 1940
  w.advance(2)
  doAssert w.buildings[0].hp == 1940 # Never clamp the last 60 HP.
  when defined(replayEvents):
    var sawHeal = false
    for event in w.events:
      if event.kind == Healing and event.target.id == 10:
        doAssert event.amount == 90 and event.cause == Regeneration
        sawHeal = true
    doAssert sawHeal

echo "Checking five-second samples and permanent damage from a wave"
block:
  let w = fixture()
  w.footmen.add Footman(id: 1000, team: RedTeam, hp: 100)
  w.advance(4)
  doAssert not w.buildings[0].backdoorOpen
  w.advance(5)
  doAssert w.buildings[0].backdoorOpen
  w.hit()
  doAssert w.buildings[0].hp == 1900
  doAssert w.buildings[0].backdoorDamage == 100
  w.footmen.setLen(0)
  w.advance(6)
  doAssert w.buildings[0].backdoorOpen
  w.advance(10)
  doAssert not w.buildings[0].backdoorOpen
  w.hit()
  w.hit()
  w.advance(11)
  doAssert w.buildings[0].hp == 1840
  w.advance(12)
  doAssert w.buildings[0].hp == 1840 # Floor remembers the earlier 100 damage.

echo "Checking qualifying units, shared base regions and outer tower exemption"
for excluded in 0..3:
  let w = fixture()
  var creep = Footman(id: 1000, team: RedTeam, hp: 100)
  case excluded
  of 0: creep.camp = 1
  of 1: creep.echoEnds = ticks(75)
  of 2: creep.hp = 0
  else: creep.team = BlueTeam
  w.footmen.add creep
  w.advance(5)
  doAssert not w.buildings[0].backdoorOpen
block:
  let w = fixture()
  w.buildings[0].tier = GateTower
  w.buildings[0].position.x = WorldScale * 30
  w.footmen.add Footman(id: 1000, team: RedTeam, hp: 100)
  w.advance(5)
  doAssert w.buildings[0].backdoorOpen # Creep at the ancient opens the base.
block:
  let w = fixture()
  w.buildings[0].tier = OuterTower
  w.hit()
  doAssert w.buildings[0].hp == 1900
  w.advance(1)
  doAssert w.buildings[0].hp == 1900

echo "Checking ancient restoration, glyph and destruction"
block:
  let w = fixture()
  w.heroes[0].attackObjectId = 2
  w.hit(190) # 100 after the ancient's armor, 75 after protection.
  w.hit(190)
  doAssert w.forts[1].hp == FortHp - 150
  w.advance(1)
  doAssert w.forts[1].hp == FortHp - 60
block:
  let w = fixture()
  w.fortifiedUntil[BlueTeam] = ticks(5)
  w.buildings[0].backdoorOpen = true
  w.hit()
  doAssert w.buildings[0].hp == 2000 and w.buildings[0].backdoorDamage == 0
  w.fortifiedUntil[BlueTeam] = 0
  w.buildings[0].hp = 0
  w.forts[1].hp = 0
  w.advance(1)
  doAssert w.buildings[0].hp == 0 and w.forts[1].hp == 0

echo "Checking snapshots and hashes retain protection history"
block:
  let g = newGame(generateMap(54), ticks(30), 10, false, ReplayData(), drafting = false)
  let original = g.stateHash()
  g.world.buildings[0].backdoorDamage = 123
  doAssert original != g.stateHash()
  let snapshot = g.world.clone()
  let remembered = g.stateHash()
  g.world.buildings[0].backdoorDamage = 456
  g.world.forts[1].backdoorOpen = true
  doAssert remembered != g.stateHash()
  g.world.restore(snapshot)
  doAssert remembered == g.stateHash()

echo "Checking actual creep and illusion attacks against the ancient"
for illusion in [false, true]:
  let g = newGame(generateMap(54), 100_000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.spawnTimerTicks = 100_000
  w.heroTurnTicks = 100_000
  w.camps.setLen(0)
  for hero in w.heroes:
    hero.hp = 0
    hero.state = Dying
    hero.deathTicks = -100_000
  for building in w.buildings.mitems: building.hp = 0
  w.syncBuildings()
  let fort = w.forts[BlueTeam.ord]
  var creep = Footman(id: 50000, team: RedTeam, hp: 100_000, lane: 1,
    state: Fighting, swingClip: attackClips[0],
    swingTicks: footmanHitTicks(attackClips[0]) - 1,
    targetId: fort.id, attackingFort: true)
  if illusion:
    creep.echoEnds = ticks(75)
    creep.echoHp = 100_000
    creep.echoDamage = 800
  creep.place(fort.center)
  creep.waypointIndex = creep.creepWaypoints().len
  w.footmen.add creep
  let base = w.structureDamage(creep.unitDamage, creep.id, 15, BasicAttack)
  let expected = if illusion: base div 4 else: base * 3 div 4
  for i in 0..<ticks(1)-1:
    g.tickWorld(nil)
    if w.forts[BlueTeam.ord].hp < FortHp: break
  doAssert w.forts[BlueTeam.ord].hp == FortHp - expected
  doAssert w.forts[BlueTeam.ord].backdoorDamage == 0

echo "Checking live simulation schedules restoration using battle time"
block:
  let g = newGame(generateMap(54), 100_000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.spawnTimerTicks = 100_000
  w.heroTurnTicks = 100_000
  w.camps.setLen(0)
  w.draftTicks = ticks(90)
  w.preparationTicks = ticks(30)
  w.forts[1].hp = FortHp - 300
  w.tick = w.draftTicks + w.preparationTicks + ticks(1) - 1
  g.tickWorld(nil)
  doAssert w.forts[1].hp == FortHp - 300 + 90 + 3
  w.forts[1].hp = FortHp - 300
  w.forts[1].backdoorDamage = 300
  w.tick = w.draftTicks + w.preparationTicks + ticks(2) - 1
  g.tickWorld(nil)
  doAssert w.forts[1].hp == FortHp - 300 + 3
