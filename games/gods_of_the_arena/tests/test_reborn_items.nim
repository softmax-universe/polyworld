## Shop transactions, derived attributes and active equipment on the normal map.
import ../[content, maps, replays, sim]

proc fixture(): Game =
  result = newGame(generateMap(54), 100_000, 10, false, ReplayData(), drafting = false)
  let hero = result.world.heroes[0]
  hero.class = VanguardKnight
  hero.level = 1
  hero.gold = 30_000
  hero.refreshHeroStats()
  hero.hp = hero.maxHp
  hero.mana = hero.maxMana

proc buy(world: World, item: Item) =
  let hero = world.heroes[0]
  doAssert world.applyBuyItem(hero.id, item.ord.int32), $item & " " & $hero.lastActionError

block:
  let prices = [100,350,875,53,550,1400,500,450,1100,1000,450,450,450,
    450,875,950,1750,2400,2100,1400,135,50,1200,1450,3300,150,200,600,1000]
  doAssert ShopItems.len == prices.len
  for i, item in ShopItems:
    doAssert item.itemSpec.cost == prices[i]
    doAssert item.itemSpec.kind == (if item in {DewBalm, MistPhial, HearthMap, WatchWard, RevealWard}:
      Consumable else: Equipment)
  for recipe in Recipes:
    var total = 0
    for part in recipe.parts: total += part.itemSpec.cost
    doAssert total == recipe.product.itemSpec.cost

for recipe in Recipes:
  for last in recipe.parts:
    if last == NoItem: continue
    let
      game = fixture()
      world = game.world
      hero = world.heroes[0]
    for part in recipe.parts:
      if part != NoItem and part != last: world.buy(part)
    doAssert hero.purchasePrice(recipe.product) == last.itemSpec.cost
    world.buy(last)
    doAssert hero.gold == 30_000 - recipe.product.itemSpec.cost
    doAssert recipe.product in hero.inventory
    for slot, item in hero.inventory:
      if item == NoItem: doAssert hero.itemCounts[slot] == 0
      else: doAssert item == recipe.product and hero.itemCounts[slot] == 1
    if recipe.product == PrismStriders:
      let expected = case recipe.parts[1]
        of Inkwing: IntellectAttribute
        of Leafstep: AgilityAttribute
        else: StrengthAttribute
      doAssert hero.prismAttribute == expected

block fullInventory:
  let
    game = fixture()
    world = game.world
    hero = world.heroes[0]
  for item in [GaleSpurs, SparkGrip, SunSprig, SunSprig, SunSprig, SunSprig]:
    world.buy(item)
  doAssert hero.maxHp == 587 + 4 * 19 and hero.maxMana == 182 + 4 * 13
  let before = hero.inventory
  hero.gold = 449
  doAssert not world.applyBuyItem(hero.id, PrismStriders.ord)
  doAssert hero.inventory == before and hero.gold == 449
  hero.gold = 450
  world.buy(PrismStriders)
  doAssert hero.gold == 0 and hero.inventory[0] == PrismStriders
  doAssert hero.inventory[1] == NoItem and hero.prismAttribute == StrengthAttribute
  doAssert world.applySellItem(hero.id, 0)
  doAssert hero.gold == 700 and hero.maxHp == 587 + 4 * 19

block physicalDamage:
  var previous = 101'i32
  for item in [NoItem, Leafstep, Copperweave, GlacierShell]:
    let
      game = fixture()
      world = game.world
      hero = world.heroes[0]
    if item != NoItem: world.buy(item)
    let before = hero.hp
    var position = hero.position
    position.y += WorldScale
    world.towerShots.add TowerShot(sourceId: world.heroes[5].id,
      targetId: hero.id, team: BlueTeam, damage: 100, position: position)
    inc world.tick
    world.advanceTowerShots()
    let taken = before - hero.hp
    doAssert taken > 0 and taken < previous
    previous = taken

for class in HeroClass:
  let
    game = fixture()
    world = game.world
    hero = world.heroes[0]
  hero.class = class
  hero.refreshHeroStats()
  let base = hero.heroAttackDamage
  world.buy(Leafstep)
  let expected = if class.heroSpec.reference.primary == AgilityAttribute: 6 else: 0
  doAssert hero.heroAttackDamage == base + expected
  world.buy(TwinFangs)
  doAssert hero.heroAttackDamage == base + expected + 9

block courierUpgrade:
  # Buy the final part away from base with six occupied slots. The courier
  # carries the selected attribute, even if the buyer moves gear in transit.
  let
    game = fixture()
    world = game.world
    hero = world.heroes[0]
  for item in [Leafstep, SparkGrip, SunSprig, SunSprig, SunSprig, SunSprig]:
    world.buy(item)
  hero.place(WorldPoint())
  doAssert not hero.canShop
  let before = hero.gold
  world.buy(GaleSpurs)
  doAssert hero.gold == before - GaleSpurs.itemSpec.cost
  doAssert PrismStriders notin hero.inventory and Leafstep notin hero.inventory
  doAssert world.couriers[hero.team].cargo == PrismStriders
  doAssert world.applySwapItems(hero.id, 4, 0)
  world.couriers[hero.team].position = hero.position
  let saved = world.clone()
  game.tickWorld(nil)
  doAssert PrismStriders in hero.inventory and hero.prismAttribute == AgilityAttribute
  let hash = game.stateHash()
  world.restore(saved)
  game.tickWorld(nil)
  doAssert game.stateHash() == hash

block courierEquipment:
  let
    game = fixture()
    world = game.world
    hero = world.heroes[0]
  world.buy(TwinFangs)
  let before = hero.heroAttackDamage
  hero.place(WorldPoint())
  world.buy(TwinFangs)
  world.couriers[hero.team].position = hero.position
  game.tickWorld(nil)
  doAssert hero.inventory[0] == TwinFangs and hero.inventory[1] == TwinFangs
  doAssert hero.itemCounts[0] == 1 and hero.itemCounts[1] == 1
  doAssert hero.heroAttackDamage == before + 9

block switching:
  let
    game = fixture()
    world = game.world
    hero = world.heroes[0]
    base = hero.heroAttackDamage
    cadence = world.heroAttackTicks(hero)
    impact = world.heroHitTicks(hero)
  world.buy(PrismStriders)
  doAssert not world.applyBuyItem(hero.id, PrismStriders.ord)
  doAssert hero.heroAttackDamage == base + 8 and hero.maxHp == 587 + 152
  doAssert world.heroAttackTicks(hero) < cadence and world.heroHitTicks(hero) < impact
  doAssert hero.heroMoveSpeed == referenceStep(295) + referenceStep(55)
  let saved = world.clone()
  let before = game.stateHash()
  hero.mana = 91
  hero.hp = 300
  doAssert world.applyUseItem(hero.id, 0)
  doAssert hero.prismAttribute == IntellectAttribute
  doAssert hero.heroAttackDamage == base and hero.maxHp == 587
  doAssert hero.maxMana == 286 and hero.mana == 143
  doAssert world.applySwapItems(hero.id, 0, 4)
  let interval = world.heroAttackTicks(hero)
  doAssert world.applyUseItem(hero.id, 4)
  doAssert hero.prismAttribute == AgilityAttribute
  doAssert hero.mana == 91 and world.heroAttackTicks(hero) < interval
  doAssert world.applyUseItem(hero.id, 4)
  doAssert hero.prismAttribute == StrengthAttribute and hero.hp <= 300
  doAssert hero.itemCounts[4] == 1
  world.restore(saved)
  doAssert game.stateHash() == before

block manaPulse:
  let
    game = fixture()
    world = game.world
    hero = world.heroes[0]
  world.buy(Tidewalkers)
  world.buy(PrismStriders)
  doAssert hero.maxMana == 432
  doAssert hero.heroMoveSpeed == referenceStep(295) + referenceStep(60)
  for ally in world.heroes:
    ally.mana = 0
    ally.position = hero.position
  world.heroes[1].position.x += TideRadius
  world.heroes[2].position.x += TideRadius + 1
  world.heroes[3].hp = 0
  world.heroes[4].mana = world.heroes[4].maxMana - 1
  hero.mana = 24
  doAssert not world.applyUseItem(hero.id, 0)
  doAssert hero.lastActionError == ActionInsufficientMana
  doAssert hero.itemCooldown(0, world.tick) == 0 and hero.mana == 24
  hero.mana = 25
  doAssert world.applyUseItem(hero.id, 0)
  doAssert hero.mana == 135 and world.heroes[1].mana == 135
  doAssert world.heroes[2].mana == 0 and world.heroes[3].mana == 0
  doAssert world.heroes[4].mana == world.heroes[4].maxMana
  doAssert world.heroes[5].mana == 0
  doAssert world.applySwapItems(hero.id, 0, 5)
  doAssert hero.itemCooldown(5, world.tick) == ticks(55)
  doAssert not world.applyUseItem(hero.id, 5)
  doAssert hero.lastActionError == ActionCooldown
  world.tick += ticks(55)
  doAssert world.applyUseItem(hero.id, 5)
  doAssert hero.mana == 245 and hero.itemCounts[5] == 1

echo "PASS Reborn prices, combinations, stacking, switching and mana pulse"
