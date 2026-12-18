## Active eaom/usep (melee) and eaoe/utod (ranged) siege properties.
import polyworld/[metrics, rngs]
import ../[content, maps, replays, sim]

proc fixture(ranged: bool, team = BlueTeam, seed = 61): World =
  result = World(tick: 1, rng: initRng(seed.int32), stats: newCombatStats(2),
    heroes: @[
      Hero(id: 100, class: Ranger, team: Team(1-team.ord), level: 1, hp: 1000, maxHp: 1000),
      Hero(id: 101, class: Ranger, team: Team(1-team.ord), level: 1, hp: 1000, maxHp: 1000)],
    buildings: @[Building(id: 10, kind: BarracksBuilding, rangedHall: ranged,
      team: team, hp: 1500, maxHp: 1500, backdoorOpen: true)])
  for i, h in result.heroes: result.stats.teams[i] = h.team.ord

proc strike(w: World, damage = 380'i32, source = 100'i32) =
  w.towerShots.add TowerShot(sourceId: source, targetId: 10, damage: damage,
    started: w.tick-1, position: w.buildings[0].position)
  w.advanceTowerShots()

echo "Checking generated barracks health, pairing and source armor on both teams"
block:
  let g = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)
  var melee, ranged: array[Team, int]
  for b in g.world.buildings:
    if b.kind != BarracksBuilding: continue
    doAssert b.hp == 1500 and b.maxHp == 1500
    if b.rangedHall:
      inc ranged[b.team]
      doAssert b.buildingArmor == 5
    else:
      inc melee[b.team]
      doAssert b.buildingArmor == 15
  for team in Team:
    doAssert melee[team] == 3 and ranged[team] == 3
for team in Team:
  for ranged in [false, true]:
    let w = fixture(ranged, team)
    w.strike()
    # Hero-vs-fortified 50%, then 15 or 5 armor. Existing whole-hit rounding.
    doAssert w.buildings[0].hp == 1500 - (if ranged: 100*190 div 130 else: 100)
    doAssert w.buildings[0].backdoorDamage == 1500-w.buildings[0].hp

echo "Checking 2.5 HP/s over exact battle-time windows and regeneration caps"
for ranged in [false, true]:
  let w = fixture(ranged)
  w.buildings[0].hp = 500
  for tick in 1..200:
    w.tick = tick.int32
    w.updateBarracksRegeneration()
  doAssert w.buildings[0].hp == 515 # Six exact seconds at 30ms per tick.
  w.buildings[0].hp = 1499
  for tick in 201..400:
    w.tick = tick.int32
    w.updateBarracksRegeneration()
  doAssert w.buildings[0].hp == 1500
  w.buildings[0].hp = 0
  for tick in 401..600:
    w.tick = tick.int32
    w.updateBarracksRegeneration()
  doAssert w.buildings[0].hp == 0
  when defined(replayEvents):
    var healed = 0'i64
    for e in w.events:
      if e.kind == Healing:
        doAssert e.cause == Regeneration and e.target.id == 10
        healed += e.amount
    doAssert healed == 16
block:
  let w = fixture(false)
  w.buildings[0].kind = TowerBuilding
  w.buildings[0].hp = 1000
  for tick in 1..200:
    w.tick = tick.int32
    w.updateBarracksRegeneration()
  doAssert w.buildings[0].hp == 1000
block:
  let w = fixture(false)
  w.buildings[0].hp = 1000
  w.draftTicks = ticks(90)
  w.preparationTicks = ticks(30)
  w.tick = w.draftTicks+w.preparationTicks
  w.updateBarracksRegeneration()
  doAssert w.buildings[0].hp == 1000
  w.tick += 13
  w.updateBarracksRegeneration()
  doAssert w.buildings[0].hp == 1000
  inc w.tick
  w.updateBarracksRegeneration()
  doAssert w.buildings[0].hp == 1001

echo "Checking authored bounty dice, unreliable income and no team bonus"
for team in Team:
  for ranged in [false, true]:
    for seed in 0..100:
      let w = fixture(ranged, team, seed)
      var expectedRng = w.rng
      let expected = 352 + expectedRng.below(10).int + expectedRng.below(10).int
      w.strike(1000000)
      doAssert w.buildings[0].hp <= 0
      doAssert w.heroes[0].gold == expected and expected in 352..370
      doAssert w.heroes[0].reliableGold == 0
      doAssert w.heroes[1].gold == 0
      doAssert w.stats.values[0][GoldMetric] == expected
      when defined(replayEvents):
        var grants = 0
        for e in w.events:
          if e.kind == GoldGained:
            inc grants
            doAssert e.cause == KillReward and e.amount == expected
            doAssert e.related >= 0 and w.events[e.related].kind == Death
        doAssert grants == 1
      w.strike(1000000)
      doAssert w.heroes[0].gold == expected
block:
  let w = fixture(false)
  w.footmen.add Footman(id: 1000, team: RedTeam, hp: 100)
  w.strike(1000000, 1000)
  doAssert w.buildings[0].hp <= 0
  for h in w.heroes: doAssert h.gold == 0

echo "Checking native regeneration is independent of backdoor and replay checkpoints"
block:
  let g = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.spawnTimerTicks = 100000
  w.heroTurnTicks = 100000
  w.camps.setLen(0)
  for h in w.heroes:
    h.hp = 0
    h.state = Dying
    h.deathTicks = -100000
  var victim = -1
  for i, b in w.buildings:
    if b.kind == BarracksBuilding:
      victim = i
      break
  doAssert victim >= 0
  w.buildings[victim].hp = 500
  w.buildings[victim].backdoorDamage = 1000 # Backdoor cannot restore this damage.
  w.tick = 13
  let snapshot = w.clone()
  g.tickWorld(nil)
  doAssert w.buildings[victim].hp == 501
  let hash = g.stateHash()
  w.restore(snapshot)
  g.tickWorld(nil)
  doAssert g.stateHash() == hash
