## Map LQI/LRI team grants and UnitBalance tower bounty dice.
import polyworld/[metrics, rngs]
import ../[content, maps, replays, sim]

proc fixture(tier: TowerTier, guards = false, defender = BlueTeam, seed = 61): World =
  result = World(tick: 1, rng: initRng(seed.int32), stats: newCombatStats(10),
    buildings: @[Building(id: 10, team: defender, tier: tier, guardsGod: guards,
      hp: 1, maxHp: 1600)],
    footmen: @[Footman(id: 1000, team: Team(1-defender.ord), hp: 500)])
  for i in 0..9:
    result.heroes.add Hero(id: int32(100+i), class: Ranger, level: 1,
      team: Team(i div 5), hp: 1000, maxHp: 1000, gold: 500)
    result.stats.teams[i] = i div 5

proc strike(w: World, source: int32) =
  w.towerShots.add TowerShot(sourceId: source, targetId: 10,
    damage: 1000000, started: w.tick-1, position: w.buildings[0].position)
  w.advanceTowerShots()
  doAssert w.buildings[0].hp <= 0

proc rolled(w: World): int =
  var rng = w.rng
  100 + rng.below(51).int + rng.below(51).int

echo "Checking all four tower tiers, both teams and independent bounty dice"
for defender in Team:
  for tier in TowerTier:
    for guards in [false, true]:
      let w = fixture(tier, guards, defender)
      let attacker = 1-defender.ord
      let killer = attacker*5
      let expected = if guards: 405 else: [264,312,358][tier.ord]
      let bonus = w.rolled()
      w.strike(w.heroes[killer].id)
      for i, hero in w.heroes:
        let gain = if hero.team != defender: expected + (if i == killer: bonus else: 0) else: 0
        doAssert hero.gold == 500 + gain
        doAssert hero.reliableGold == (if hero.team != defender: expected else: 0)
        doAssert w.stats.values[i][GoldMetric] == gain
        doAssert hero.totalXp == (if i == killer: 200 else: 0)
      doAssert not w.firstBloodClaimed
      when defined(replayEvents):
        var teamEvents, bonusEvents = 0
        for event in w.events:
          if event.kind == GoldGained:
            doAssert event.related >= 0 and w.events[event.related].kind == Death
            doAssert w.events[event.related].target.id == 10
            if event.cause == TeamObjective:
              inc teamEvents
              doAssert event.amount == expected
            else:
              inc bonusEvents
              doAssert event.cause == KillReward and event.amount == bonus
        doAssert teamEvents == 5 and bonusEvents == 1

for seed in 0..200:
  let w = fixture(OuterTower, seed = seed)
  let expected = w.rolled()
  w.strike(100)
  doAssert w.heroes[0].gold == 500 + 264 + expected
  doAssert expected in 100..200

echo "Checking legal denies reduce the enemy payout and pay the denier nothing"
for tier in TowerTier:
  for guards in [false, true]:
    let w = fixture(tier, guards)
    let expected = if guards: 160 else: [100,120,140][tier.ord]
    doAssert w.canDeny(w.heroes[5], 10)
    w.strike(105)
    doAssert w.denyEffects.len == 1
    for i, hero in w.heroes:
      doAssert hero.gold == 500 + (if hero.team == RedTeam: expected else: 0)
      doAssert hero.totalXp == 0
      doAssert hero.reliableGold == (if hero.team == RedTeam: expected else: 0)
    when defined(replayEvents):
      for event in w.events:
        if event.kind == GoldGained: doAssert event.cause == TeamObjective

echo "Checking creep finishes pay the whole team, including dead and remote heroes"
block:
  let w = fixture(InnerTower)
  w.heroes[0].hp = 0
  w.heroes[0].state = Dying
  for h in w.heroes: h.position.x = referenceDistance(5000)
  w.strike(1000)
  for h in w.heroes:
    doAssert h.gold == 500 + (if h.team == RedTeam: 312 else: 0)
    doAssert h.totalXp == 0

block:
  let w = fixture(GateTower)
  w.buildings.add Building(id: 20, team: RedTeam, hp: 1000, maxHp: 1000)
  w.strike(20)
  for h in w.heroes:
    doAssert h.gold == 500 + (if h.team == RedTeam: 358 else: 0)

# A neutral kill is not a deny; mirror-navigation orientation is not ownership.
block:
  let w = fixture(OuterTower)
  w.footmen[0].camp = 1
  w.footmen[0].team = BlueTeam
  w.strike(1000)
  for h in w.heroes:
    doAssert h.gold == 500 + (if h.team == RedTeam: 264 else: 0)

block:
  let w = fixture(OuterTower)
  w.buildings[0].kind = BarracksBuilding
  doAssert w.buildings[0].towerTeamGold() == 0
  w.strike(100)
  doAssert w.heroes[0].gold in 852..870 # Barracks have their own native bounty dice.
  doAssert w.heroes[0].reliableGold == 0
  for i in 1..9: doAssert w.heroes[i].gold == 500

echo "Checking multiple impacts cannot duplicate objective rewards"
block:
  let w = fixture(OuterTower)
  let bonus = w.rolled()
  for source in [100'i32, 101]:
    w.towerShots.add TowerShot(sourceId: source, targetId: 10, damage: 1000000,
      started: 0, position: w.buildings[0].position)
  w.advanceTowerShots()
  doAssert w.heroes[0].gold == 500 + 264 + bonus
  doAssert w.heroes[1].gold == 500 + 264
  w.strike(100)
  doAssert w.heroes[0].gold == 500 + 264 + bonus

echo "Checking deferred combat rewards and deterministic checkpoint replay"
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
  for b in w.buildings.mitems: b.attackTicks = 100000
  var victim = -1
  for i, b in w.buildings:
    if b.kind == TowerBuilding and b.tier == OuterTower and b.team == BlueTeam:
      victim = i
      break
  doAssert victim >= 0
  let tower = w.buildings[victim]
  w.buildings[victim].hp = 1
  w.towerShots.add TowerShot(sourceId: 100, targetId: tower.id,
    damage: 1000000, started: 0, position: tower.position)
  let saved = w.clone()
  let before = w.heroes[1].gold
  g.tickWorld(nil)
  doAssert w.buildings[victim].hp <= 0
  doAssert w.heroes[1].gold == before + 264
  doAssert w.heroes[0].gold - saved.heroes[0].gold in 364..464
  let hash = g.stateHash()
  w.restore(saved)
  g.tickWorld(nil)
  doAssert g.stateHash() == hash
