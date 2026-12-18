## Normal T31/NW1/NX1/NY1/SN1/TR1 team-unit kill economy.
import polyworld/metrics
import ../[content, maps, replays, sim]

proc fixture(level = 1): World =
  result = World(tick: 1, stats: newCombatStats(6), footmen: @[
    Footman(id: 1000, team: RedTeam, hp: 500)], buildings: @[
    Building(id: 10, team: RedTeam, hp: 1000, maxHp: 1000)])
  for i in 0..4:
    result.heroes.add Hero(id: int32(100+i), team: RedTeam, class: Ranger,
      level: 1, hp: 1000, maxHp: 1000,
      position: WorldPoint(x: referenceDistance(1226)))
  result.heroes.add Hero(id: 105, team: BlueTeam, class: DruidWarden,
    level: level, hp: 100000, maxHp: 100000)
  for i, h in result.heroes: result.stats.teams[i] = h.team.ord

proc strike(w: World, source: int32, lethal = false, target = 105'i32) =
  if lethal: w.heroes[w.heroIndex(target)].hp = 1
  w.towerShots.add TowerShot(sourceId: source, targetId: target, team: RedTeam,
    damage: (if lethal: 1000000 else: 20),
    position: w.heroes[w.heroIndex(target)].position, started: w.tick-1)
  w.advanceTowerShots()

proc finish(w: World, source = 1000'i32) =
  w.strike(source, true)
  doAssert w.heroes[5].hp <= 0

echo "Checking one recent attacker receives credit, shutdown and first blood"
for source in [1000'i32, 10]:
  let w = fixture(10)
  w.heroes[5].killStreak = 5
  w.strike(100)
  w.finish(source)
  doAssert w.heroes[0].gold == 200 + 90 + 225 + 200
  doAssert w.heroes[0].reliableGold == w.heroes[0].gold
  doAssert w.heroes[0].killStreak == 1 and w.heroes[5].killStreak == 0
  doAssert w.stats.values[0][KillsMetric] == 1
  doAssert w.stats.values[0][AssistsMetric] == 0
  doAssert w.teamHeroKills[RedTeam.ord] == 1 and w.firstBloodClaimed
  for i in 1..4: doAssert w.heroes[i].gold == 0
  doAssert w.heroes[0].totalXp == 0 # Remote recent credit does not bypass XP range.

echo "Checking split pools truncate separately and credit no individual killer"
for count in 2..5:
  let w = fixture()
  for i in 0..<count: w.strike(int32(100+i))
  w.finish()
  for i in 0..4:
    let expected = if i < count: 209 div count + 200 div count else: 0
    doAssert w.heroes[i].gold == expected
    doAssert w.heroes[i].reliableGold == expected
    doAssert w.heroes[i].killStreak == 0 and w.stats.values[i][KillsMetric] == 0
  doAssert w.firstBloodClaimed

echo "Checking no-participant kills share with the whole team and preserve first blood"
block:
  let w = fixture()
  w.heroes[0].hp = 0
  w.finish()
  for i in 0..4: doAssert w.heroes[i].gold == 41
  doAssert not w.firstBloodClaimed
  w.heroes[5].state = Marching
  w.heroes[0].hp = 1000
  w.strike(100, true)
  doAssert w.heroes[0].gold == 41 + 409 and w.firstBloodClaimed

echo "Checking strict 15-second boundary and dead/remote qualifying attackers"
for elapsed in [ticks(15)-1, ticks(15)]:
  let w = fixture()
  w.strike(100)
  w.tick += elapsed
  w.heroes[0].hp = 0
  w.finish()
  if elapsed == ticks(15)-1:
    doAssert w.heroes[0].gold == 409 and w.firstBloodClaimed
  else:
    for i in 0..4: doAssert w.heroes[i].gold == 41
    doAssert not w.firstBloodClaimed

echo "Checking proximity gold remains independent of reassigned credit"
block:
  let w = fixture()
  w.strike(100)
  w.heroes[0].position = w.heroes[5].position
  w.finish()
  doAssert w.heroes[0].gold == 409 + 137
  var combined = 0
  for effect in w.rewardEffects:
    if effect.heroId == 100: combined += effect.gold
  doAssert combined == 546 # Floating rewards coalesce by hero/victim.
  when defined(replayEvents):
    var nearby, bounty = 0
    for event in w.events:
      if event.kind == GoldGained and event.target.id == 100:
        if event.cause == NearbyKill: nearby += event.amount.int
        if event.cause == KillReward: bounty += event.amount.int
    doAssert nearby == 137 and bounty == 409

echo "Checking the 201-event search bound includes non-player damage"
for intervening in [199, 200]:
  let w = fixture()
  w.strike(100)
  for i in 0..<intervening: w.strike(1000)
  w.finish()
  if intervening == 199:
    doAssert w.heroes[0].gold == 409
  else:
    for i in 0..4: doAssert w.heroes[i].gold == 41

echo "Checking assist-record consumption on repeated deaths"
block:
  let w = fixture()
  w.strike(100)
  w.strike(101)
  w.finish()
  doAssert w.heroes[0].gold == 204 and w.heroes[1].gold == 204
  w.heroes[5].state = Marching
  w.finish()
  for i in 0..4:
    doAssert w.heroes[i].gold == (if i < 2: 204 + 41 else: 41)

echo "Checking neutral and illusion finishers do not get creep-team attribution"
for neutral in [false, true]:
  let w = fixture()
  if neutral: w.footmen[0].camp = 1
  else: w.footmen[0].echoEnds = ticks(75)
  w.strike(100)
  w.finish()
  doAssert not w.firstBloodClaimed
  for i in 0..4: doAssert w.heroes[i].gold == 0

echo "Checking history participates in snapshots, hashes and deterministic replay"
block:
  let w = fixture()
  let g = Game(world: w)
  w.strike(100)
  let saved = w.clone()
  let remembered = g.stateHash()
  w.strike(101)
  doAssert remembered != g.stateHash()
  w.restore(saved)
  doAssert remembered == g.stateHash()
  w.finish()
  let after = g.stateHash()
  w.restore(saved)
  w.finish()
  doAssert after == g.stateHash() and w.heroes[0].gold == 409


echo "Checking collected same-tick contributions survive lethal-hit ordering"
block:
  let g = newGame(generateMap(54), 100_000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.spawnTimerTicks = 100_000
  w.heroTurnTicks = 100_000
  w.camps.setLen(0)
  for h in w.heroes:
    h.hp = 0
    h.state = Dying
    h.deathTicks = -100_000
  let attacker = w.heroes[0]
  let victim = w.heroes[5]
  attacker.hp = attacker.maxHp
  attacker.state = Marching
  victim.hp = 10000
  victim.state = Marching
  for building in w.buildings.mitems: building.attackTicks = 100_000
  w.footmen.add Footman(id: 50000, team: RedTeam, hp: 1000,
    position: attacker.position)
  let before = attacker.gold
  for source in [attacker.id, 50000'i32]:
    w.towerShots.add TowerShot(sourceId: source, targetId: victim.id,
      team: RedTeam, started: 0, position: victim.position,
      damage: (if source == attacker.id: 20 else: 1000000))
  g.tickWorld(nil)
  doAssert victim.hp <= 0 and w.firstBloodClaimed
  doAssert attacker.gold == before + 409
  doAssert attacker.killStreak == 1 and w.stats.values[0][KillsMetric] == 1
