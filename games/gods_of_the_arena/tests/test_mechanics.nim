import ../[content, maps, replays, sim]

proc arena(): Game =
  result = newGame(generateMap(54), ticks(30), 10, false, ReplayData(), drafting = false)

block defenses:
  let w = arena().world
  doAssert w.structureDamage(220, w.heroes[0].id, 20, BasicAttack) == 50
  doAssert w.structureDamage(220, w.buildings[0].id, 20, BasicAttack) == 150
  doAssert AttackPercent[PierceWeapon][HeroDefense] == 50

block economy:
  let g = arena()
  let h = g.world.heroes[0]
  doAssert h.gold == 603
  for i in 1..80: g.tickWorld(nil)
  doAssert h.gold == 606
  h.reliableGold = 600
  h.hp = 0
  g.tickWorld(nil)
  doAssert h.gold == 600

block recipe:
  let w = arena().world
  let h = w.heroes[0]
  h.gold = 1000
  doAssert w.applyBuyItem(h.id, SapphireRing.ord)
  doAssert w.applyBuyItem(h.id, AbyssalPearl.ord)
  doAssert h.gold == 0 and SapphireRing notin h.inventory
  doAssert w.applyUseItem(h.id, 0) and w.spellImmune(h.id)
  doAssert not w.applyUseItem(h.id, 0)

block buyback:
  let w = arena().world
  let h = w.heroes[0]
  h.state = Dying
  h.level = 6
  w.tick = ticks(600)
  doAssert w.buybackPrice(h.id) == 350
  h.level = 20
  w.tick = ticks(2400)
  doAssert w.buybackPrice(h.id) == 1350
