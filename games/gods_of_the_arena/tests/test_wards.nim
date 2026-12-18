import polyworld/metrics
import ../[combat, content, maps, replays, sim]

let navigation = newGame(generateMap(54), 1000000, 10, false, ReplayData(), drafting = false)

proc fixture(item = WatchWard): World =
  result = World(tick: 1, nextFootmanId: 1000, stats: newCombatStats(2), heroes: @[
    Hero(id: 100, class: VanguardKnight, team: RedTeam, hp: 2000, maxHp: 2000,
      mana: 1000, maxMana: 1000, level: 6, abilityLevels: [1'i32, 1, 1, 1]),
    Hero(id: 105, class: VanguardKnight, team: BlueTeam, hp: 2000, maxHp: 2000,
      mana: 1000, maxMana: 1000, level: 6, abilityLevels: [1'i32, 1, 1, 1])])
  for cells in result.teamVisible.mitems:
    cells = newSeq[uint8](mapTiles() * mapTiles())
    for cell in cells.mitems: cell = 255
  result.heroes[0].inventory[0] = item
  result.heroes[0].itemCounts[0] = 1
  doAssert result.applyUseItem(100, 0)

proc actorIndex(w: World, id: int32): int =
  for i, unit in w.footmen:
    if unit.id == id: return i
  -1

proc strike(w: World, damage = 100'i32) =
  let ward = w.footmen[0]
  w.towerShots.add TowerShot(sourceId: 105, targetId: ward.id, team: BlueTeam,
    damage: damage, position: ward.position, started: w.tick - 1)
  w.advanceTowerShots()

echo "Checking source-backed ward actors, durations, classification and stationary behavior"
for item in [WatchWard, RevealWard]:
  let w = fixture(item)
  let ward = w.wards[0]
  doAssert ward.id == 1000 and w.nextFootmanId == 1001
  doAssert w.footmen[0].ward and w.footmen[0].hp == 200
  doAssert w.footmen[0].unitMaxHp == 200 and w.footmen[0].unitDamage == 0
  doAssert w.footmen[0].unitMovePerTick == 0
  doAssert w.footmen[0].defenseClass == MediumArmor
  doAssert ward.expires == w.tick + ticks(if item == WatchWard: 360 else: 180)
  doAssert w.wardAlive(ward)
  var value: WorldObject
  doAssert w.worldObjectById(100, ward.id, value) and value.kind == WardObjectKind
  doAssert not w.worldObjectById(105, ward.id, value)
  doAssert not w.applyTargetHit(105, 100)
  doAssert not w.applyCastTarget(105, 0, ward.id)
  w.applyControl(ward.id, StunControl, ticks(5)) # No native ward controls.
  doAssert w.footmen[0].controls[StunControl].ends == 0
  doAssert not w.applyEffect(ward.id, DisarmEffect, ticks(5), bypassImmunity = true)
  doAssert not w.applyForcedMovement(ward.id, WorldPoint(x: WorldScale), ticks(1), bypassImmunity = true)

echo "Checking detection enables deliberate attacks, medium armor and kill rewards"
block:
  let w = fixture()
  let ward = w.wards[0]
  w.heroes[1].attackObjectId = ward.id
  doAssert not w.applyTargetHit(105, 10)
  w.wards.add Ward(team: BlueTeam, detecting: true, expires: ticks(100))
  doAssert w.applyTargetHit(105, 10)
  doAssert w.footmen[0].hp == 190
  w.strike()
  doAssert w.footmen[0].hp == 90
  doAssert w.wardAlive(ward)
  let gold = w.heroes[1].gold
  w.strike()
  doAssert w.footmen[0].hp <= 0 and not w.wardAlive(ward)
  doAssert w.heroes[1].gold == gold and w.heroes[1].totalXp == 0
for weapon in [PierceWeapon, MagicWeapon]:
  let w = fixture()
  w.footmen.add Footman(id: 1001, team: BlueTeam, hp: 1000,
    combat: CombatProfile(enabled: true, weapon: weapon))
  w.towerShots.add TowerShot(sourceId: 1001, targetId: w.wards[0].id, team: BlueTeam,
    damage: 100, position: w.footmen[0].position, started: w.tick - 1)
  w.advanceTowerShots()
  doAssert w.footmen[0].hp == 125 # Pierce/magic attack vs medium = 75%.

echo "Checking exact detection boundary and death removes detection immediately"
block:
  let w = fixture(RevealWard)
  doAssert w.detects(RedTeam, WorldPoint(x: referenceDistance(800)))
  doAssert not w.detects(RedTeam, WorldPoint(x: referenceDistance(800) + 1))
  w.strike(200)
  doAssert not w.detects(RedTeam, WorldPoint())

echo "Checking real expiry removes actors without movement or free proximity dewarding"
block:
  let g = newGame(generateMap(54), 1000000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.camps.setLen(0)
  w.spawnTimerTicks = 1000000
  w.heroTurnTicks = 1000000
  for building in w.buildings.mitems: building.hp = 0
  for hero in w.heroes:
    hero.hp = 0
    hero.state = Dying
    hero.deathTicks = -1000000
  let hero = w.heroes[0]
  hero.hp = hero.maxHp
  hero.state = Marching
  hero.inventory[0] = WatchWard
  hero.itemCounts[0] = 1
  doAssert w.applyUseItem(hero.id, 0)
  let ward = w.wards[0]
  let point = w.footmen[0].position
  w.wards.add Ward(team: BlueTeam, detecting: true, position: point, expires: ticks(1000))
  let enemy = w.heroes[5]
  enemy.hp = enemy.maxHp
  enemy.state = Marching
  enemy.place(point)
  enemy.controls[StunControl].ends = ticks(1000)
  for i in 1..10: g.tickWorld(nil)
  let index = w.actorIndex(ward.id)
  doAssert index >= 0 and w.footmen[index].hp == 200
  doAssert w.footmen[index].position == point, $w.footmen[index].position & " vs " & $point
  w.footmen[index].hp = 177
  for i in 1..100: g.tickWorld(nil)
  doAssert w.footmen[index].hp == 177 # No lane regeneration or upgrades.
  let saved = w.clone()
  w.tick = ward.expires - 1
  g.tickWorld(nil)
  doAssert w.actorIndex(ward.id) < 0 and not w.wardAlive(ward)
  let hash = g.stateHash()
  w.restore(saved)
  w.tick = ward.expires - 1
  g.tickWorld(nil)
  doAssert g.stateHash() == hash
  # Exercise the actual melee attack planner and impact pipeline, not only fixed hits.
  w.restore(saved)
  let attacker = w.heroes[5]
  w.heroes[0].hp = 0
  w.heroes[0].state = Dying
  attacker.hp = 5000
  attacker.maxHp = 5000
  attacker.state = Marching
  attacker.controls[StunControl].ends = 0
  attacker.place(point)
  w.rebuildVision()
  doAssert w.applyAttackTarget(attacker.id, ward.id), $attacker.lastActionError
  for i in 1..ticks(10):
    if not w.wardAlive(ward): break
    g.tickWorld(nil)
  doAssert not w.wardAlive(ward)

echo "Ward combat checks passed"

block noBackdoorPresence:
  let w = fixture()
  w.buildings = @[Building(id: 10, team: BlueTeam, tier: InnerTower,
    kind: TowerBuilding, hp: 1000, maxHp: 1000)]
  w.tick = millisecondsToTicks(5000)
  w.updateBackdoor()
  doAssert not w.buildings[0].backdoorOpen

block noNeutralAggro:
  let g = newGame(generateMap(54), 1000000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.spawnTimerTicks = 1000000
  w.heroTurnTicks = 1000000
  for hero in w.heroes:
    hero.hp = 0
    hero.state = Dying
    hero.deathTicks = -1000000
  for building in w.buildings.mitems: building.hp = 0
  w.tick = ticks(30) - 1
  g.tickWorld(nil)
  let hero = w.heroes[0]
  hero.hp = hero.maxHp
  hero.state = Marching
  hero.place(w.camps[0].center)
  hero.inventory[0] = WatchWard
  hero.itemCounts[0] = 1
  doAssert w.applyUseItem(hero.id, 0)
  hero.hp = 0
  hero.state = Dying
  for i in 1..10: g.tickWorld(nil)
  doAssert w.camps[0].state == RestingCamp
  doAssert w.wardAlive(w.wards[0])
