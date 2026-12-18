import
  polyworld/[metrics, pathing],
  ../[content, sim]

when not defined(replayEvents):
  static:
    doAssert not compiles(World().events)

proc itemWorld(): World =
  ## Creates visible targets without running navigation or bot decisions.
  result = World(
    stats: newCombatStats(3),
    heroes: @[
      Hero(id: 100, team: RedTeam, class: Ranger, level: 1, gold: 500),
      Hero(id: 105, team: BlueTeam, class: VanguardKnight, level: 1),
      Hero(id: 101, team: RedTeam, class: DeathKnight, level: 1)
    ],
    footmen: @[
      Footman(id: 1000, team: BlueTeam, hp: 60)
    ],
    buildings: @[
      Building(id: 10, team: BlueTeam, tier: OuterTower, hp: 600),
      Building(id: 11, team: BlueTeam, tier: InnerTower, hp: 800)
    ],
    forts: [
      Fort(id: 1, team: RedTeam, hp: FortHp),
      Fort(id: 2, team: BlueTeam, hp: FortHp)
    ]
  )
  for i, hero in result.heroes:
    hero.refreshHeroStats()
    result.stats.teams[i] = hero.team.ord
  for team in Team:
    result.teamVisible[team.ord] = newSeq[uint8](GridTiles * GridTiles)
    for cell in result.teamVisible[team.ord].mitems:
      cell = 255

echo "Testing targeted hit range boundaries for every hero class"
for class in HeroClass:
  let
    world = itemWorld()
    hero = world.heroes[0]
    target = world.heroes[1]
    range = heroAttackRange(class)
  hero.class = class
  hero.attackObjectId = target.id
  target.position.x = range + 1
  let hp = target.hp
  doAssert not world.applyTargetHit(hero.id, 35)
  doAssert target.hp == hp
  target.position.x = range
  doAssert world.applyTargetHit(hero.id, 35)
  doAssert target.hp == hp - 35'i32

echo "Testing targeted hit rejects hidden, dead and friendly targets"
block:
  let
    world = itemWorld()
    hero = world.heroes[0]
    target = world.heroes[1]
  hero.attackObjectId = target.id
  for cell in world.teamVisible[RedTeam.ord].mitems:
    cell = 0
  doAssert not world.applyTargetHit(hero.id, 35)
  for cell in world.teamVisible[RedTeam.ord].mitems:
    cell = 255
  target.hp = 0
  doAssert not world.applyTargetHit(hero.id, 35)
  target.hp = 100
  target.state = Dying
  doAssert not world.applyTargetHit(hero.id, 35)
  hero.attackObjectId = world.heroes[2].id
  doAssert not world.applyTargetHit(hero.id, 35)
  hero.attackObjectId = 999_999
  doAssert not world.applyTargetHit(hero.id, 35)

echo "Testing targeted hit respects tower order and God protection"
block:
  let
    world = itemWorld()
    hero = world.heroes[0]
  for lane in 1 .. 2:
    world.buildings.add Building(
      id: int32(20 + lane),
      team: BlueTeam,
      lane: lane,
      tier: OuterTower,
      hp: 600
    )
  for i in 0 ..< 2:
    world.buildings.add Building(
      id: int32(28 + i),
      team: BlueTeam,
      lane: -1,
      tier: GateTower,
      guardsGod: true,
      hp: 1950
    )
  hero.attackObjectId = 11
  doAssert not world.applyTargetHit(hero.id, 35)
  hero.attackObjectId = 2
  doAssert not world.applyTargetHit(hero.id, 35)
  world.buildings[0].hp = 0
  hero.attackObjectId = 11
  doAssert world.applyTargetHit(hero.id, 35)
  doAssert world.buildings[1].hp == 800 - world.structureDamage(35, hero.id, 20, ItemEffect) * 3 div 4
  world.buildings[1].hp = 0
  hero.attackObjectId = 2
  doAssert not world.applyTargetHit(hero.id, 35)
  world.buildings[4].hp = 0
  doAssert not world.applyTargetHit(hero.id, 35)
  world.buildings[5].hp = 0
  world.forts[1].center.x = heroAttackRange(hero.class) + 1
  doAssert not world.applyTargetHit(hero.id, 35)
  world.forts[1].center.x -= 1
  doAssert world.applyTargetHit(hero.id, 35)
  doAssert world.forts[1].hp == FortHp - world.structureDamage(35, hero.id, 15, ItemEffect) * 3 div 4

echo "Testing targeted hit pays a creep bounty only once"
block:
  let
    world = itemWorld()
    hero = world.heroes[0]
    gold = hero.gold
  hero.attackObjectId = 1000
  world.footmen[0].hp = 1
  doAssert world.applyTargetHit(hero.id, 35)
  let paid = hero.gold
  doAssert paid - gold in 38..48
  doAssert not world.applyTargetHit(hero.id, 35)
  doAssert hero.gold == paid

echo "Testing zero-HP heroes cannot resurrect with consumables or equipment"
for hp in [0'i32, -10'i32]:
  let
    world = itemWorld()
    hero = world.heroes[0]
    gold = hero.gold
  hero.hp = hp
  hero.inventory[0] = DewBalm
  hero.itemCounts[0] = 3
  doAssert not world.applyUseItem(hero.id, 0.int32)
  doAssert not world.applyBuyItem(hero.id, int32(BriarCrown.ord))
  doAssert hero.hp == hp and hero.itemCounts[0] == 3
  doAssert hero.gold == gold and hero.inventory[1] == NoItem

echo "Testing reference melee attack cadences"
block:
  let
    world = itemWorld()
    hero = world.heroes[1]
  doAssert world.heroAttackTicks(hero) == millisecondsToTicks(1405)
  doAssert world.heroAttackTicks(world.heroes[2]) == millisecondsToTicks(1453)
  doAssert world.heroHitTicks(world.heroes[2]) == millisecondsToTicks(479)

echo "test_abilities: all checks passed"
