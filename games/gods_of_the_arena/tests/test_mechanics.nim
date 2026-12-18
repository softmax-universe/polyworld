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
  doAssert w.applyBuyItem(h.id, Inkwing.ord)
  doAssert w.applyBuyItem(h.id, VeilPearl.ord)
  doAssert h.gold == 0 and Inkwing notin h.inventory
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

block detection:
  let g = arena()
  let w = g.world
  let h = w.heroes[0]
  doAssert w.applyBuyItem(h.id, RevealWard.ord)
  doAssert w.applyUseItem(h.id, 0)
  doAssert w.detects(h.team, h.position)
  w.wards.add Ward(team: Team(1 - h.team.ord), position: h.position, expires: 100)
  g.tickWorld(nil)
  doAssert w.wards.len == 2 and w.wards[0].detecting
  doAssert w.wardAlive(w.wards[0]) # Detection/proximity alone does not destroy wards.

block revival:
  let g = arena()
  let w = g.world
  doAssert w.camps[^1].boss
  let h = w.heroes[0]
  w.relicDrop = h.position
  w.relicExpires = ticks(360)
  g.tickWorld(nil)
  doAssert h.relicUntil > 0
  h.hp = 0
  g.tickWorld(nil)
  doAssert h.reviving and not w.applyBuyback(h.id)
  for i in 1..ticks(5): g.tickWorld(nil)
  doAssert h.hp == h.maxHp and not h.reviving and h.deaths == 0

block guardian:
  let g = arena()
  let w = g.world
  g.tickWorld(nil)
  let h = w.heroes[0]
  var found = false
  for mob in w.footmen.mitems:
    if mob.boss:
      doAssert mob.hp == 7500
      found = true
      mob.hp = 1
      h.place(mob.position)
      h.attackObjectId = mob.id
  doAssert found
  w.rebuildVision()
  doAssert w.applyTargetHit(h.id, 35)
  doAssert w.relicExpires > 0 and w.heroes[1].reliableGold == 200

block stacking:
  let g = arena()
  let w = g.world
  w.camps.setLen(1)
  w.spawnTimerTicks = 100000
  w.tick = ticks(30) - 1
  g.tickWorld(nil)
  let n = w.camps[0].count
  doAssert w.footmen.len == n
  for mob in w.footmen.mitems:
    mob.position.x += 6 * WorldScale
  w.tick = ticks(60) - 1
  g.tickWorld(nil)
  doAssert w.footmen.len == n + w.camps[0].count
  doAssert w.camps[0].count == campMembers(w.camps[0].tier, w.camps[0].poolVariant).len
  w.footmen.setLen(0)
  w.wards.add Ward(position: w.camps[0].center, expires: ticks(180))
  w.tick = ticks(120) - 1
  g.tickWorld(nil)
  doAssert w.footmen.len == 0

block siege:
  let g = arena()
  let w = g.world
  w.camps.setLen(0)
  w.tick = ticks(1020)
  w.waveNumber = 6
  g.tickWorld(nil)
  var engines = 0
  for mob in w.footmen:
    if mob.siege: inc engines
    elif mob.kind == MeleeCreep: doAssert mob.unitMaxHp == 570
  doAssert engines == 6 and w.footmen.len == 36

block delivery:
  let g = arena()
  let w = g.world
  let h = w.heroes[0]
  h.place(WorldPoint())
  doAssert not h.canShop and w.applyBuyItem(h.id, TwinFangs.ord)
  doAssert TwinFangs notin h.inventory and not w.applyBuyItem(h.id, MistPhial.ord)
  w.couriers[h.team].position = h.position
  g.tickWorld(nil)
  doAssert TwinFangs in h.inventory and w.couriers[h.team].cargo == NoItem

block flask:
  let g = arena()
  let w = g.world
  let h = w.heroes[0]
  doAssert w.applyBuyItem(h.id, RiverFlask.ord)
  w.rune = DoublePower
  w.runePoint = h.position
  g.tickWorld(nil)
  doAssert h.river.stored == DoublePower
  let before = h.heroAttackDamage
  doAssert w.applyUseItem(h.id, 0)
  doAssert h.heroAttackDamage == before * 2 and h.river.charges == 3

block hiddenTarget:
  let w = arena().world
  # Isolate temporary detectors from the spawn fountain's permanent true sight.
  for building in w.buildings.mitems:
    if building.fountain: building.hp = 0
  let h = w.heroes[0]
  let enemy = w.heroes[5]
  enemy.place(h.position)
  enemy.river.buffTicks[Concealment] = ticks(45)
  w.rebuildVision()
  doAssert not w.revealed(h.team, enemy)
  h.class = VanguardKnight
  h.mana = 1000
  doAssert w.applyLevelAbility(h.id, 0)
  doAssert not w.applyCastTarget(h.id, 0, enemy.id)
  w.stormSights.add StormSight(team: h.team, position: enemy.position, ends: w.tick + 1)
  doAssert w.revealed(h.team, enemy)
  inc w.tick
  doAssert not w.revealed(h.team, enemy)
  w.wards.add Ward(position: enemy.position, team: h.team, detecting: true, expires: 100)
  doAssert w.revealed(h.team, enemy) and w.applyCastTarget(h.id, 0, enemy.id)

block attributes:
  let w = arena().world
  let h = w.heroes[0]
  let hp = h.maxHp
  let mana = h.maxMana
  let damage = h.heroAttackDamage
  doAssert w.applyReplayAction(ReplayAction(kind: ActionLevelAbility, slot: AttributeTrainingSlot, heroId: h.id))
  doAssert h.abilityPoints == 0 and h.maxHp == hp + 38 and h.maxMana == mana + 26
  doAssert h.heroAttackDamage == damage + 2
  h.level = 2
  doAssert not w.applyLevelAbility(h.id, AttributeTrainingSlot)
  h.level = 25
  for rank in 2..10: doAssert w.applyLevelAbility(h.id, AttributeTrainingSlot)
  doAssert not w.applyLevelAbility(h.id, AttributeTrainingSlot) and h.abilityPoints == 15
