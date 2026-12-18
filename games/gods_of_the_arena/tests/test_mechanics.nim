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
