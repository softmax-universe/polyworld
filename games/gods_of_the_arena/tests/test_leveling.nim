## Source-derived progression boundaries and the separation of the two ranks.
import ../[content, maps, replays, sim]

const ExpectedTotals = [0, 200, 500, 900, 1400, 2000, 2600, 3200,
  4400, 5400, 6000, 8200, 9000, 10400, 11900, 13500, 15200, 17000,
  18900, 20900, 23000, 25200, 27500, 29900, 32400]

echo "Checking map-authored cumulative thresholds and every XP interval"
for level in 1 .. 25:
  doAssert xpToReachLevel(level) == ExpectedTotals[level - 1]
  if level < 25:
    doAssert xpForNextLevel(level) == ExpectedTotals[level] - ExpectedTotals[level - 1]
  else: doAssert xpForNextLevel(level) == 0
doAssert xpForNextLevel(10) == 600
doAssert xpForNextLevel(11) == 2200
doAssert xpToReachLevel(8) == 3200 # Preserve this map, not a later patch's table.

echo "Checking all heroes share the cap, rank gates and constant base movement"
for class in HeroClass:
  doAssert class.heroLevelCap == 25
  for level in 1 .. 25:
    doAssert class.heroMovePerTick(level) == class.heroMovePerTick(1)
  for rank in 1'i32 .. 3:
    doAssert class.heroAbility(UltimateAbility).abilityRequiredLevel(rank) ==
      [6'i32, 11, 16][rank - 1]
for rank in 1'i32 .. 4:
  doAssert PrimaryAbility.abilityRequiredLevel(rank) == [1'i32, 3, 5, 7][rank - 1]

echo "Checking hero level cannot amplify damage, healing or mana restoration"
for ability in Ability:
  for rank in 0'i32 .. ability.abilitySpec.slot.abilityMaxLevel:
    let first = ability.abilitySpec(rank, 1)
    for level in [2, 6, 11, 16, 20, 25]:
      doAssert ability.abilitySpec(rank, level) == first
# Basic attacks still gain primary-attribute damage; learned spells stay fixed.
doAssert FrostRegent.heroDamage(2) - FrostRegent.heroDamage(1) == 3
doAssert FrostRegent.heroMaxHp(2) - FrostRegent.heroMaxHp(1) == 19
doAssert FrostRegent.heroMaxMana(2) - FrostRegent.heroMaxMana(1) == 39
doAssert IceSpear.abilitySpec(1, 25).damage == 125
doAssert IceSpear.abilitySpec(4, 1).damage == 350

proc fixture(): Game =
  result = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)
  result.world.spawnTimerTicks = 100000
  result.world.heroTurnTicks = 100000
  result.world.camps.setLen(0)
  for cells in result.world.teamVisible.mitems:
    for cell in cells.mitems: cell = 255

echo "Checking actual kill rewards cross each threshold and clamp at the cap"
for level in 1 .. 24:
  let game = fixture()
  let w = game.world
  let hero = w.heroes[0]
  let victim = w.heroes[5]
  hero.class = FrostRegent
  hero.level = level
  hero.refreshHeroStats()
  hero.xp = xpForNextLevel(level) - 1
  hero.totalXp = xpToReachLevel(level) + hero.xp
  hero.inventory[0] = PoisonPotion
  hero.itemCounts[0] = 1
  hero.attackObjectId = victim.id
  victim.place(hero.position)
  victim.hp = 1
  let points = hero.abilityPoints
  doAssert w.applyUseItem(hero.id, 0)
  doAssert hero.level == level + 1
  doAssert hero.abilityPoints == points + 1
  doAssert hero.maxHp == heroMaxHp(FrostRegent, hero.level)
  if hero.level == 25:
    doAssert hero.xp == 0 and hero.totalXp == 32400
  else:
    doAssert hero.xp == 149 # Existing kill bounty; rewards are a separate migration.
    doAssert hero.totalXp == xpToReachLevel(hero.level) + 149
  if level == 24:
    hero.inventory[0] = PoisonPotion
    hero.itemCounts[0] = 1
    hero.attackObjectId = victim.id
    victim.hp = 1
    victim.state = Marching
    let gold = hero.gold
    doAssert w.applyUseItem(hero.id, 0)
    doAssert hero.level == 25 and hero.xp == 0 and hero.totalXp == 32400
    doAssert hero.gold > gold # XP cap must not suppress a kill's gold.

echo "Checking one large award crosses multiple levels and grants each point"
block:
  let game = fixture()
  let w = game.world
  let hero = w.heroes[0]
  hero.class = FrostRegent
  hero.refreshHeroStats()
  for building in w.buildings.mitems: building.hp = 0
  w.syncBuildings()
  w.forts[BlueTeam.ord].hp = 1
  hero.place(w.forts[BlueTeam.ord].center)
  hero.inventory[0] = PoisonPotion
  hero.itemCounts[0] = 1
  hero.attackObjectId = w.forts[BlueTeam.ord].id
  doAssert w.applyUseItem(hero.id, 0)
  game.tickWorld(nil)
  doAssert w.gameOver
  doAssert hero.level == 4 and hero.abilityPoints == 4
  doAssert hero.totalXp == 1000 and hero.xp == 100

echo "Leveling checks passed"
