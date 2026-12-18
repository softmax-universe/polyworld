import
  polyworld/[fxshapes, pathing],
  ../[content, controls, maps, replays, sim]

proc spellGame(class: HeroClass): Game =
  ## Creates a quiet arena where only explicit test casts can deal damage.
  result = newGame(
    generateMap(2026),
    240,
    10,
    false,
    ReplayData(),
    drafting = false
  )
  result.world.spawnTimerTicks = 100_000
  result.world.heroTurnTicks = 100_000
  for hero in result.world.heroes:
    hero.state = Dying
    hero.deathTicks = -100_000
    hero.hp = 0
  for tower in result.world.buildings.mitems:
    tower.hp = 0
  let hero = result.world.heroes[0]
  hero.class = class
  hero.abilityLevels = [1'i32, 1, 1, 1]
  hero.spellsReady = false
  hero.refreshHeroStats()
  hero.state = Marching
  hero.hp = hero.maxHp
  hero.mana = 10_000
  hero.maxMana = 10_000
  hero.place(result.world.forts[0].center)

proc step(game: Game, ticks = 1) =
  ## Advances real ticks while suppressing unrelated idle basic attacks.
  for i in 0 ..< ticks:
    for hero in game.world.heroes:
      hero.hasMoveTarget = true
      hero.attackObjectId = 0
    game.tickWorld(nil)

proc target(game: Game, index: int, offset: int32, ally = false): Hero =
  ## Places a stationary target in sight of the caster.
  result = game.world.heroes[index]
  result.class = Berserker
  result.state = Marching
  result.hp = 10_000
  result.maxHp = 20_000
  result.team =
    if ally:
      game.world.heroes[0].team
    else:
      Team(1 - game.world.heroes[0].team.ord)
  var point = game.world.heroes[0].position
  point.z += offset
  result.place(point)

proc ground(game: Game, slot: HeroAbilitySlot, tiles = 0'i32): bool =
  ## Aims a spell at the caster's tile or farther along positive Z.
  let hero = game.world.heroes[0]
  game.world.applyCastPoint(
    hero.id, int32(slot),
    mapCoordinate(hero.position.x),
    mapCoordinate(hero.position.z) + tiles
  )

# Successful activation includes arming an aimed ability. The assertions below
# still require that arming spends nothing and never casts before confirmation.
echo "Testing self-cast confirmation and passive hotkeys"
block:
  let game=spellGame(Berserker)
  let hero=game.world.heroes[0]
  game.step()
  doAssert not game.world.applyCastTarget(hero.id,PassiveAbility.ord.int32,hero.id)
  doAssert activatePlayerAbility(game.world,hero.id,PrimaryAbility.ord.int32)
  flushPlayerCommands(game)
  doAssert game.world.casts.len==1
  game.step(int(MoltenFist.abilitySpec.castTicks))
  doAssert hero.charges[PrimaryAbility]==0
  doAssert hero.cooldowns[PrimaryAbility]>0

echo "Testing existing combat targets never consume aimed hotkeys"
for class in [VanguardKnight, Crossbowman, DruidWarden]:
  let
    game = spellGame(class)
    hero = game.world.heroes[0]
    enemy = game.target(5, 60_000)
  game.step()
  hero.attackObjectId = enemy.id
  for slot in HeroAbilitySlot:
    if heroAbility(class, slot).abilitySpec.casting == SelfCast or
        heroAbility(class, slot).abilitySpec.passive:
      continue
    doAssert activatePlayerAbility(
      game.world, hero.id, int32(slot)
    )
    doAssert armedAbility == slot.ord
    flushPlayerCommands(game)
    doAssert game.world.casts.len == 0
  doAssert hero.attackObjectId == enemy.id

echo "Testing selected allies receive confirmed healing"
block:
  let
    game = spellGame(DruidWarden)
    hero = game.world.heroes[0]
    ally = game.target(1, 60_000, true)
    enemy = game.target(5, 90_000)
  game.step()
  hero.attackObjectId = enemy.id
  doAssert activatePlayerAbility(
    game.world, hero.id, int32(PrimaryAbility)
  )
  queueCastTarget(hero.id, PrimaryAbility.ord.int32, ally.id)
  flushPlayerCommands(game)
  doAssert game.world.casts.len == 1
  doAssert game.world.casts[0].position == ally.position

echo "Testing previews match casts without spending resources"
for class in HeroClass:
  let
    game = spellGame(class)
    hero = game.world.heroes[0]
  game.step()
  hero.hp -= 100
  hero.mana -= 100
  for slot in HeroAbilitySlot:
    let tuning = heroAbility(class,slot).abilitySpec
    if tuning.toggle or tuning.autocast or tuning.passive: continue
    let
      x = mapCoordinate(hero.position.x)
      y = mapCoordinate(hero.position.z) + 1
      mana = hero.mana
      charges = hero.charges
      casts = game.world.casts.len
    var
      point = WorldPoint(
        x: (x - mapTiles().int32 div 2) * WorldScale + WorldScale div 2,
        z: (y - mapTiles().int32 div 2) * WorldScale + WorldScale div 2
      )
      preview: SpellCast
    point.y = fixedSurfaceHeightNear(point, hero.position.y, hero.team)
    let error = game.world.aimAbility(hero, slot, 0, point, preview)
    doAssert hero.mana == mana and hero.charges == charges
    doAssert game.world.casts.len == casts
    if error == NoActionError:
      doAssert game.world.applyCastPoint(hero.id, slot.ord.int32, x, y)
      let actual = game.world.casts[^1]
      doAssert actual.position == preview.position
      doAssert actual.origin == preview.origin
      doAssert actual.direction == preview.direction
      doAssert actual.impact == preview.impact
      doAssert actual.targetId == preview.targetId
      doAssert actual.heroLevel == preview.heroLevel
      doAssert actual.heroLevel == hero.level


echo "Testing missing or dead targets leave ranged abilities armed"
block:
  let
    game = spellGame(DemonHunter)
    hero = game.world.heroes[0]
    enemy = game.target(5, 60_000)
  game.step()
  let mana = hero.mana
  doAssert activatePlayerAbility(
    game.world, hero.id, int32(PrimaryAbility)
  )
  doAssert armedAbility == int32(PrimaryAbility)
  enemy.state = Dying
  hero.attackObjectId = enemy.id
  doAssert activatePlayerAbility(
    game.world, hero.id, int32(SecondaryAbility)
  )
  doAssert armedAbility == int32(SecondaryAbility)
  flushPlayerCommands(game)
  doAssert game.world.casts.len == 0
  doAssert hero.mana == mana
  doAssert hero.charges[PrimaryAbility] == 1
  armedAbility = -1

echo "Testing the six gameplay footprints independently of visual effects"
for shape in FootprintShape:
  let area = FxArea(
    shape: shape, radius: 100, innerRadius: 25, width: 60,
    length: 100, height: 100, angle: 90
  )
  doAssert area.contains(0, 50, 0), $shape
  doAssert not area.contains(500, 500, 0), $shape
  doAssert not area.contains(0, 50, 60), $shape
  if shape in {
    RingFootprint, SectorFootprint
  }:
    doAssert not area.contains(0, 0, 0), $shape
  if shape == SectorFootprint:
    doAssert not area.contains(0, -50, 0), $shape

block:
  let area = FxArea(shape: SectorFootprint, radius: 100, height: 100, angle: 90)
  doAssert area.contains(50, 50, 0)
  doAssert not area.contains(51, 49, 0)

echo "Testing one charge and source cooldown recharge"
block:
  let game=spellGame(Berserker)
  let hero=game.world.heroes[0]
  doAssert game.ground(PrimaryAbility)
  game.step(int(MoltenFist.abilitySpec.castTicks))
  doAssert hero.charges[PrimaryAbility]==0
  doAssert hero.cooldowns[PrimaryAbility]==ticks(6)
  doAssert not game.ground(PrimaryAbility)
  game.step(int(ticks(6)))
  doAssert hero.charges[PrimaryAbility]==1
  doAssert game.ground(PrimaryAbility)

echo "Testing a delayed circle hits occupants at impact, not at cast time"
block:
  let
    game = spellGame(Arcanist)
    hero = game.world.heroes[0]
    first = game.target(5, 90_000)
    second = game.target(6, 120_000)
    escaped = game.target(7, 150_000)
    spec = MeteorStrike.abilitySpec
  game.step()
  doAssert game.world.applyCastTarget(hero.id, int32(SecondaryAbility), first.id)
  doAssert game.world.casts.len == 1 and not game.world.casts[0].resolved
  doAssert first.hp == 10_000 and second.hp == 10_000
  var away = escaped.position
  away.x += 300_000
  escaped.place(away)
  game.step(int(spec.castTicks + spec.effectDelayTicks) - 1)
  doAssert first.hp == 10_000
  game.step()
  doAssert first.hp == 10_000 - spec.damage * 75 div 100
  doAssert second.hp == 10_000 - spec.damage * 75 div 100
  doAssert escaped.hp == 10_000
  let afterImpact=first.hp
  game.step(12)
  doAssert game.world.casts.len == 0
  doAssert first.hp in afterImpact .. afterImpact+1 # Natural reference regeneration.

echo "Testing targeted projectiles only hit their selected object"
block:
  let
    game = spellGame(DemonHunter)
    hero = game.world.heroes[0]
    first = game.target(5, 90_000)
    second = game.target(6, 120_000)
  game.step()
  doAssert game.world.applyCastTarget(hero.id, int32(PrimaryAbility), first.id)
  doAssert first.hp == 10_000
  game.step(30)
  doAssert first.hp == 10_000 - VoidBlade.abilitySpec.damage div 2
  doAssert second.hp == 10_000

echo "Testing self-centered shock damages nearby enemies"
block:
  let game=spellGame(Berserker)
  let enemy=game.target(5,referenceDistance(300))
  let far=game.target(6,referenceDistance(400))
  doAssert game.ground(PrimaryAbility)
  game.step(int(MoltenFist.abilitySpec.castTicks))
  doAssert enemy.hp<10000 and enemy.ember.shockTicks>0
  doAssert far.hp==10000 and far.ember.shockTicks==0

echo "Testing Frost Regent ultimate starts a travelling chain"
block:
  let
    game = spellGame(FrostRegent)
    hero = game.world.heroes[0]
    other = game.target(5, 150_000)
    spec = BoundVoid.abilitySpec
  game.step()
  doAssert game.world.applyCastTarget(hero.id, int32(UltimateAbility), other.id)
  doAssert game.world.casts[0].position == hero.position
  doAssert game.world.casts[0].bouncesLeft == 10
  for i in 0 ..< ticks(2):
    game.step()
    if other.hp<10000:break
  doAssert other.hp == 10_000 - spec.damage * 75 div 100

echo "Testing ground areas respect protected towers"
block:
  let
    game = spellGame(Arcanist)
    hero = game.world.heroes[0]
  var inner = -1
  for i, tower in game.world.buildings.mpairs:
    if tower.team == BlueTeam and tower.lane == 0:
      tower.hp = tower.maxHp
      tower.attackTicks = 10000
      if tower.tier == InnerTower:
        inner = i
  doAssert inner >= 0
  hero.place(game.world.buildings[inner].position)
  game.step()
  let hp = game.world.buildings[inner].hp
  doAssert game.ground(SecondaryAbility)
  game.step(int(MeteorStrike.abilitySpec.castTicks))
  doAssert game.world.buildings[inner].hp == hp


echo "Testing explicit target commands release delayed map casts"
block:
  let
    game = spellGame(Arcanist)
    hero = game.world.heroes[0]
    other = game.target(5, 90_000)
  hero.attackObjectId = other.id
  doAssert game.world.applyCastTarget(
    hero.id, SecondaryAbility.ord.int32, other.id
  )
  game.tickWorld(nil)
  var pending = false
  for spell in game.world.casts:
    if spell.ability.abilitySpec.casting == AreaCast:
      doAssert spell.targetId == 0
      doAssert spell.impact > game.world.tick and not spell.resolved
      pending = true
  doAssert pending

echo "Testing explicit healing stops walking without needing a combat target"
for (class, slot) in [
  (DruidWarden, PrimaryAbility)
]:
  for healAlly in [false, true]:
    let
      game = spellGame(class)
      hero = game.world.heroes[0]
      patient = if healAlly: game.target(1, 60_000, true) else: hero
      ability = heroAbility(class, slot)
      spec = ability.abilitySpec
    game.step()
    patient.hp = patient.maxHp - 100
    for other in HeroAbilitySlot:
      hero.cooldowns[other] = 100_000
    hero.cooldowns[slot] = 0
    doAssert game.world.applyWalkTo(
      hero.id, mapCoordinate(hero.position.x) + 3,
      mapCoordinate(hero.position.z)
    )
    let
      hp = patient.hp
      mana = hero.mana
    doAssert game.world.applyCastTarget(hero.id, slot.ord.int32, patient.id)
    game.tickWorld(nil)
    doAssert not hero.hasMoveTarget and hero.attackObjectId == 0
    doAssert game.world.casts.len == 1, $ability
    doAssert game.world.casts[0].ability == ability
    doAssert hero.charges[slot] == spec.charges
    doAssert hero.mana == mana
    doAssert patient.hp == hp
    for tick in 0 ..< int(spec.castTicks):
      game.tickWorld(nil)
    doAssert patient.hp == min(patient.maxHp, hp + spec.heal), $ability
    doAssert hero.charges[slot] == spec.charges - 1
    doAssert hero.mana <= mana - spec.manaCost + 1

echo "Testing heroes never use abilities or items without an explicit command"
for class in HeroClass:
  for walking in [false, true]:
    let
      game = spellGame(class)
      hero = game.world.heroes[0]
      enemy = game.target(5, 60_000)
    discard game.target(1, 80_000, true)
    game.step()
    hero.hp = hero.maxHp div 2
    hero.mana = hero.maxMana div 2
    hero.inventory = [HealthPotion, VitalityElixir, ManaPotion,
      ManaElixir, PoisonPotion, PortalScroll]
    hero.itemCounts = [3'i32, 3, 3, 3, 3, 3]
    if walking:
      doAssert game.world.applyWalkTo(
        hero.id, mapCoordinate(hero.position.x) + 3,
        mapCoordinate(hero.position.z)
      )
    else:
      doAssert game.world.applyAttackTarget(hero.id, enemy.id)
    let
      charges = hero.charges
      items = hero.itemCounts
      mana = hero.mana
    for tick in 0 ..< ticks(1):
      game.tickWorld(nil)
      doAssert game.world.casts.len == 0, $class
      doAssert hero.charges == charges, $class
      doAssert hero.cooldowns == default(array[HeroAbilitySlot, int32])
      doAssert hero.itemCounts == items, $class
      doAssert hero.recoveryItems == [NoItem, NoItem]
      doAssert hero.portalEnds == 0
      doAssert hero.mana >= mana, $class

echo "Testing zero-mana melee and rejected casts preserve resources"
block:
  let
    game = spellGame(Berserker)
    hero = game.world.heroes[0]
  hero.mana = 0
  doAssert game.ground(UltimateAbility)
  doAssert hero.mana == 0
  let charges = hero.charges
  doAssert not game.ground(PrimaryAbility)
  doAssert not game.world.applyCastTarget(hero.id, -1, hero.id)
  doAssert hero.mana == 0 and hero.charges == charges

echo "Testing every current ability consumes its declared resources"
for class in HeroClass:
  for slot in HeroAbilitySlot:
    let
      game = spellGame(class)
      hero = game.world.heroes[0]
      spec = heroAbility(class, slot).abilitySpec
      other = game.target(5, 60_000, spec.kind != Strike)
    if spec.passive or spec.toggle or spec.autocast: continue
    hero.hp = max(1'i32, hero.hp - 50)
    hero.mana = 1000
    game.step()
    let mana = hero.mana
    var targetId = if spec.casting == SelfCast or spec.targetKind in {AlliedUnitSpellTarget,AlliedHeroSpellTarget}: hero.id else: other.id
    if spec.targetKind == AlliedCreepSpellTarget:
      targetId = 9000
      game.world.footmen.add Footman(id: targetId, hp: 60, team: hero.team,
        position: hero.position)
    doAssert game.world.applyCastTarget(hero.id, int32(slot), targetId),
      $class & " " & $slot & " " & $hero.lastActionError
    if spec.targetKind != LegacySpellTarget and spec.castTicks > 0:
      doAssert hero.charges[slot] == spec.charges
      doAssert hero.cooldowns[slot] == 0 and hero.recharges[slot] == 0
      doAssert hero.mana == mana
    else:
      doAssert hero.charges[slot] == spec.charges - 1
      doAssert hero.cooldowns[slot] == spec.cooldownTicks
      doAssert hero.recharges[slot] == spec.rechargeTicks
      if spec.kind != Restore or spec.targetKind != LegacySpellTarget:
        doAssert hero.mana == mana - spec.manaCost
      else:
        doAssert hero.mana == min(hero.maxMana, mana + spec.restore)
    doAssert game.world.casts.len == 1

echo "Testing pending spells and charges survive cloning and affect hashes"
block:
  let
    game = spellGame(Arcanist)
    hero = game.world.heroes[0]
    other = game.target(5, 60_000)
  game.step()
  doAssert game.world.applyCastTarget(hero.id, int32(SecondaryAbility), other.id)
  let
    original = game.stateHash()
    snapshot = game.world.clone()
  game.step(10)
  doAssert game.stateHash() != original
  game.world.restore(snapshot)
  doAssert game.stateHash() == original
  inc hero.charges[PrimaryAbility]
  doAssert snapshot.heroes[0].charges != hero.charges

echo "GOTA spell tests passed"
