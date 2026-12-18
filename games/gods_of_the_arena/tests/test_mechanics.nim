import ../[content, maps, replays, sim]

proc arena(): Game =
  result = newGame(generateMap(54), ticks(30), 10, false, ReplayData(), drafting = false)

block defenses:
  let w = arena().world
  doAssert w.structureDamage(220, w.heroes[0].id, 20, BasicAttack) == 50
  doAssert w.structureDamage(220, w.buildings[0].id, 20, BasicAttack) == 150
  doAssert AttackPercent[PierceWeapon][HeroDefense] == 50
