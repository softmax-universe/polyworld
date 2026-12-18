import polyworld/[metrics, rngs]
import ../[combat, content, maps, replays, sim]

let navigation = newGame(generateMap(54), 1000000, 10, false, ReplayData(), drafting = false)

proc fixture(): World =
  result = World(tick: 10, rng: initRng(54), stats: newCombatStats(1),
    heroes: @[Hero(id: 100, team: BlueTeam, class: VanguardKnight, level: 1,
      hp: 10000, maxHp: 10000, combat: CombatProfile(enabled: true, defense: HeroDefense))],
    buildings: @[Building(id: FirstFountainId, team: RedTeam, fountain: true,
      hp: FountainHp, maxHp: FountainHp, kind: TowerBuilding)])
  for cells in result.teamVisible.mitems:
    cells = newSeq[uint8](mapTiles() * mapTiles())
    for cell in cells.mitems: cell = 255

proc fire(w: World) =
  w.updateTower(w.buildings[0])
  inc w.tick

proc strike(w: World, defense: Defense): int32 =
  w.heroes[0].combat.defense = defense
  w.buildings[0].attackTicks = FountainInterval - 1
  w.fire()
  doAssert w.towerShots.len > 0
  result = w.towerShots[^1].damage
  w.advanceTowerShots()

echo "Checking generated defenders, stable IDs, exposure and snapshots"
block:
  let w = navigation.world
  var count = 0
  for building in w.buildings:
    if building.fountain:
      inc count
      doAssert building.id == FirstFountainId + building.team.ord.int32
      doAssert building.position == w.heroSpawns[building.team.ord]
      doAssert building.hp == 50000 and building.maxHp == 50000
      doAssert building.buildingArmor == 0
      doAssert w.buildingExposed(building)
      doAssert building.footprint.len == 0
      var objectValue: WorldObject
      let observer = w.heroes[building.team.ord * 5].id
      doAssert w.worldObjectById(observer, building.id, objectValue)
      doAssert objectValue.kind == FountainObjectKind
  doAssert count == 2
  let saved = w.clone()
  let before = navigation.stateHash()
  w.buildings[^1].fountain = false
  doAssert navigation.stateHash() != before
  w.restore(saved)
  doAssert navigation.stateHash() == before

echo "Checking exact 150ms cadence, damage dice and actual chaos impacts"
for defense in [HeroDefense, LightArmor, MediumArmor, HeavyArmor, Fortified]:
  let w = fixture()
  let damage = w.strike(defense)
  doAssert damage in 190..199
  doAssert w.heroes[0].hp == 10000 - damage * AttackPercent[ChaosWeapon][defense] div 100
block:
  let w = fixture()
  for i in 1..<FountainInterval:
    w.fire()
    doAssert w.towerShots.len == 0
  w.fire()
  doAssert w.towerShots.len == 1
  for i in 1..<FountainInterval: w.fire()
  doAssert w.towerShots.len == 1
  w.fire()
  doAssert w.towerShots.len == 2
block:
  let w = fixture()
  var sawLow, sawHigh: bool
  for i in 1..100:
    w.buildings[0].attackTicks = FountainInterval - 1
    w.fire()
    let damage = w.towerShots[^1].damage
    doAssert damage in 190..199
    sawLow = sawLow or damage == 190
    sawHigh = sawHigh or damage == 199
  doAssert sawLow and sawHigh

echo "Checking range, true sight, concealment, allies and death"
block:
  let w = fixture()
  w.heroes[0].position.x = FountainRange
  w.buildings[0].attackTicks = FountainInterval - 1
  w.fire()
  doAssert w.towerShots.len == 1
  let start = w.towerShots[0].position
  w.advanceTowerShots()
  doAssert w.towerShots[0].position.x - start.x == referenceStep(1500)
block:
  let w = fixture()
  w.heroes[0].position.x = FountainRange + 1
  w.buildings[0].attackTicks = FountainInterval - 1
  w.fire()
  doAssert w.towerShots.len == 0
block:
  let w = fixture()
  doAssert w.applyEffect(100, InvisibilityEffect, ticks(5), positive = true)
  doAssert w.detects(RedTeam, WorldPoint(x: referenceDistance(900)))
  doAssert not w.detects(RedTeam, WorldPoint(x: referenceDistance(900) + 1))
  discard w.strike(HeroDefense)
  doAssert w.heroes[0].hp < 10000
  w.buildings[0].hp = 0
  doAssert not w.detects(RedTeam, WorldPoint())
  let count = w.towerShots.len
  w.fire()
  doAssert w.towerShots.len == count
block:
  let w = fixture()
  w.heroes[0].team = RedTeam
  w.buildings[0].attackTicks = FountainInterval - 1
  w.fire()
  doAssert w.towerShots.len == 0
  doAssert not w.canDeny(w.heroes[0], FirstFountainId)
  w.buildings[0].hp = 1
  doAssert w.canDeny(w.heroes[0], FirstFountainId)

echo "Fountain defender checks passed"

block destructibleDefender:
  let w = fixture()
  let hero = w.heroes[0]
  hero.attackObjectId = FirstFountainId
  w.buildings[0].hp = 1
  let gold = hero.gold
  doAssert w.applyTargetHit(hero.id, 1000)
  doAssert w.buildings[0].hp <= 0
  doAssert hero.gold == gold and hero.totalXp == 0
  doAssert not w.buildingExposed(w.buildings[0])

block neutralAcquisition:
  let w = fixture()
  w.heroes[0].hp = 0
  w.heroes[0].state = Dying
  w.camps = @[Camp(state: RestingCamp)]
  w.footmen = @[Footman(id: 1000, camp: 1, campTier: 1, hp: 1000)]
  w.buildings[0].attackTicks = FountainInterval - 1
  w.fire()
  doAssert w.buildings[0].targetId == 1000
  doAssert w.towerShots.len == 1
