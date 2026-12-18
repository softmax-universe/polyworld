## Regression tests for the independently implemented 6.78c melee reference kit.
import polyworld/[metrics, rngs, pathing]
import ../[content, maps, replays, sim, controls]

proc fixture(): World =
  result = World(stats: newCombatStats(4), rng: initRng(54), heroes: @[
    Hero(id: 100, class: VanguardKnight, team: RedTeam, level: 25,
      hp: 5000, maxHp: 5000, mana: 5000, maxMana: 5000,
      abilityLevels: [4'i32, 4, 4, 3]),
    Hero(id: 105, class: FrostRegent, team: BlueTeam, level: 1,
      hp: 10000, maxHp: 10000, position: WorldPoint(x: referenceDistance(128))),
    Hero(id: 101, class: Berserker, veil:VeilStatus(loomArmor: -552), team: RedTeam, level: 1,
      hp: 5000, maxHp: 5000, position: WorldPoint(x: referenceDistance(925))),
    Hero(id: 106, class: FrostRegent, team: BlueTeam, level: 1,
      hp: 10000, maxHp: 10000, position: WorldPoint(x: referenceDistance(400)))
  ])
  for i, hero in result.heroes: result.stats.teams[i] = hero.team.ord
  for team in Team:
    result.teamVisible[team.ord] = newSeq[uint8](GridTiles * GridTiles)
    for cell in result.teamVisible[team.ord].mitems: cell = 255

proc advance(world: World, duration: int32) =
  for i in 0 ..< duration:
    inc world.tick
    world.advanceSpells()

proc invoke(world: World, slot: HeroAbilitySlot, target = 100'i32): bool =
  world.applyCastTarget(100, slot.ord.int32, target)

echo "Checking reference attributes, derived stats, attack cadence and unlocks"
doAssert VanguardKnight.heroSpec.name == "Stormbound Knight"
doAssert VanguardKnight.heroMaxHp(1) == 587
doAssert VanguardKnight.heroMaxHp(25) == 1803
doAssert VanguardKnight.heroMaxMana(1) == 182
doAssert VanguardKnight.heroMaxMana(25) == 585
doAssert VanguardKnight.heroDamage(1) == 55
doAssert VanguardKnight.heroArmorHundredths(1) == 194
doAssert VanguardKnight.heroMovePerTick(25) == referenceStep(295)
doAssert VanguardKnight.heroAttackRange == referenceDistance(128)
doAssert VanguardKnight.heroSpec.reference.turnRateHundredths == 60
for slot in PrimaryAbility .. PassiveAbility:
  for rank in 1'i32 .. 4:
    doAssert slot.abilityRequiredLevel(rank) == rank * 2 - 1
for rank in 1'i32 .. 3:
  doAssert UltimateAbility.abilityRequiredLevel(rank) == 6 + 5 * (rank - 1)
for rank in 1'i32 .. 4:
  doAssert FirebrandSword.abilitySpec(rank).damage == [100'i32, 175, 250, 325][rank-1]
  doAssert LionGuard.abilitySpec(rank).bonusPercent == [20'i32,35,50,65][rank-1]
  doAssert InfernoAegis.abilitySpec(rank).armorBonus == rank * 4
  doAssert InfernoAegis.abilitySpec(rank).cooldownTicks == ticks(42 - 6 * rank)
  doAssert FirebrandSword.abilitySpec(rank, 1) == FirebrandSword.abilitySpec(rank,25)
block:
  let w = fixture()
  w.heroes[0].level = 1
  doAssert w.heroHitTicks(w.heroes[0]) == millisecondsToTicks(331)
  doAssert w.heroAttackTicks(w.heroes[0]) == millisecondsToTicks(1405)
  doAssert not w.invoke(SecondaryAbility)
  doAssert not activatePlayerAbility(w, 100, SecondaryAbility.ord)
  doAssert not w.applyCastPoint(100, PrimaryAbility.ord, 64, 64)

echo "Checking windup cancellation, homing, equal splash, stun, and excluded allies/buildings"
block:
  let w = fixture()
  let hero = w.heroes[0]
  w.footmen.add Footman(id: 1000, hp: 1000, team: BlueTeam,
    position: w.heroes[1].position)
  w.buildings.add Building(id: 10, hp: 10000, team: BlueTeam,
    position: w.heroes[1].position)
  doAssert w.invoke(PrimaryAbility,105)
  doAssert w.applyStop(100)
  w.advance(millisecondsToTicks(300))
  doAssert hero.mana == 5000 and w.heroes[1].hp == 10000
  doAssert w.invoke(PrimaryAbility,105)
  w.advance(millisecondsToTicks(300))
  doAssert hero.mana == 4860 and hero.cooldowns[PrimaryAbility] == ticks(15)
  doAssert w.heroes[1].hp == 10000 # Projectile still travelling.
  w.heroes[1].position.x = referenceDistance(450)
  w.footmen[0].position = w.heroes[1].position
  w.advance(ticks(1))
  doAssert w.heroes[1].hp == 10000 - 243
  doAssert w.heroes[1].damageRemainder == 7500
  doAssert w.heroes[3].hp == 10000 - 243
  doAssert w.footmen[0].hp == 675
  doAssert w.buildings[0].hp == 10000 and w.heroes[2].hp == 5000
  doAssert w.heroes[1].controls[StunControl].ends > w.tick
  doAssert hero.cooldowns[PrimaryAbility] == ticks(15) # Bare fixture does not tick cooldowns.

echo "Checking passive cleave footprint, armor bypass, primary exclusion and rank zero"
block:
  let w = fixture()
  let hero = w.heroes[0]
  w.heroes[3].knight = KnightStatus(rallyRank: 4, rallyTicks: ticks(7))
  w.heroes[2].team = BlueTeam
  w.heroes[2].position.x = -referenceDistance(100)
  w.footmen.add Footman(id: 1000, team: BlueTeam, hp: 1000,
    position: WorldPoint(x: referenceDistance(550)))
  w.buildings.add Building(id: 10, team: BlueTeam, hp: 1000,
    position: WorldPoint(x: referenceDistance(300)))
  w.applyKnightCleave(hero, 100, 105, w.heroes[1].position)
  doAssert w.heroes[1].hp == 10000
  doAssert w.heroes[3].hp == 9935 # Armor and magic resistance do not reduce cleave.
  doAssert w.heroes[2].hp == 5000 # Behind the attacker.
  doAssert w.footmen[0].hp == 935 and w.buildings[0].hp == 1000
  hero.abilityLevels[SecondaryAbility] = 0
  w.applyKnightCleave(hero, 100, 105, w.heroes[1].position)
  doAssert w.heroes[3].hp == 9935

echo "Checking rally range, seven-second buff, ally creeps, speed and physical protection"
block:
  let w = fixture()
  let hero = w.heroes[0]
  w.footmen.add Footman(id: 1000, team: RedTeam, hp: 1000,
    position: WorldPoint(x: referenceDistance(925) + 1))
  doAssert w.invoke(PassiveAbility,105) # Self spell ignores selected enemy.
  w.advance(millisecondsToTicks(300))
  doAssert hero.mana == 4975
  doAssert hero.knight.rallyRank == 4 and hero.knight.rallyTicks == ticks(7)
  doAssert w.heroes[2].knight.rallyRank == 4
  doAssert w.heroes[1].knight.rallyTicks == 0 and w.footmen[0].knight.rallyTicks == 0
  doAssert hero.heroMoveSpeed == referenceStep(295) * 112 div 100
  hero.frost.slowTicks = ticks(4)
  doAssert hero.heroMoveSpeed == referenceStep(295) * 82 div 100
  w.towerShots.add TowerShot(sourceId:105,targetId:101,team:BlueTeam,damage:100,
    position:w.heroes[2].position)
  w.advanceTowerShots()
  doAssert w.heroes[2].hp == 5000 - 51

echo "Checking ultimate activation delay, base-only damage, expiry, clone and replay hash"
block:
  let w = fixture()
  let hero = w.heroes[0]
  hero.inventory[0] = SteelHelmet
  let base = hero.heroAttackDamage
  hero.inventory[1] = CrimsonDagger
  let itemDamage = CrimsonDagger.itemSpec.damage
  doAssert w.invoke(UltimateAbility)
  w.advance(millisecondsToTicks(300))
  doAssert hero.knight.mightRank == 3 and hero.mana == 4800
  doAssert hero.heroAttackDamage == base + itemDamage
  hero.knight.mightDelayTicks = 0
  doAssert hero.heroAttackDamage == base * 3 + itemDamage
  let clone = w.clone()
  let originalHash = Game(world:w).stateHash()
  doAssert Game(world:clone).stateHash() == originalHash
  inc clone.heroes[0].knight.mightTicks
  doAssert Game(world:clone).stateHash() != originalHash
  doAssert clone.heroes[0].knight.mightTicks != hero.knight.mightTicks
  hero.knight.mightTicks = 0
  doAssert hero.heroAttackDamage == base + itemDamage

block:
  let game = newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w = game.world
  w.camps.setLen(0)
  w.spawnTimerTicks = 100000
  w.heroTurnTicks = 100000
  let hero = w.heroes[0]
  hero.class = VanguardKnight
  hero.knight = KnightStatus(rallyRank:4,rallyTicks:2,mightRank:3,mightTicks:3,mightDelayTicks:1)
  hero.hasMoveTarget = true
  game.tickWorld(nil)
  doAssert hero.knight.rallyTicks == 1 and hero.knight.mightDelayTicks == 0
  game.tickWorld(nil)
  doAssert hero.knight.rallyTicks == 0 and hero.knight.mightTicks == 1
  game.tickWorld(nil)
  doAssert hero.knight.mightTicks == 0

echo "Checking real melee attacks trigger cleave without an extra active command"
block:
  let game = newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w = game.world
  w.camps.setLen(0)
  w.spawnTimerTicks = 100000
  w.heroTurnTicks = 100000
  for hero in w.heroes:
    hero.hp = 0
    hero.state = Dying
    hero.deathTicks = -100000
  let hero = w.heroes[0]
  hero.class = VanguardKnight
  hero.level = 7
  hero.hp = 5000
  hero.maxHp = 5000
  hero.state = Marching
  hero.abilityLevels = [0'i32,4,0,0]
  hero.place(w.forts[0].center)
  let primary = w.heroes[5]
  let secondary = w.heroes[6]
  for enemy in [primary,secondary]:
    enemy.class = Berserker
    enemy.veil.loomArmor= -552
    enemy.hp = 10000
    enemy.maxHp = 10000
    enemy.state = Marching
  var point = hero.position
  point.z += referenceDistance(100)
  primary.place(point)
  point.z += referenceDistance(200)
  secondary.place(point)
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems: cell = 255
  doAssert w.applyAttackTarget(hero.id,primary.id)
  for enemy in [primary,secondary]:
    w.applyControl(enemy.id,StunControl,ticks(10))
  for i in 0 ..< 40:
    game.tickWorld(nil)
    if primary.hp < 10000: break
  let primaryDamage = 10000 - primary.hp
  doAssert primaryDamage in 70'i32 .. 72'i32
  doAssert secondary.hp == 10000 - primaryDamage * 65 div 100
  doAssert w.casts.len == 0

echo "Checking authored 35ms projectile callbacks and post-move arrival"
for rank in 1'i32 .. 4:
  let w=fixture()
  let hero=w.heroes[0]
  hero.abilityLevels[PrimaryAbility]=rank
  w.heroes[1].position=WorldPoint(x:referenceDistance(100))
  w.heroes[3].position=WorldPoint(x:referenceDistance(350))
  doAssert w.invoke(PrimaryAbility,105)
  w.advance(millisecondsToTicks(300))
  let launch=w.tick
  doAssert w.casts[0].released and w.casts[0].effectStep==0
  w.advance(1) # 30ms: no authored 35ms callback yet.
  doAssert w.casts[0].position==hero.position and w.casts[0].effectStep==0
  w.advance(1) # 60ms: first callback moved 35 reference units.
  doAssert w.casts[0].effectStep==1 and not w.casts[0].resolved
  doAssert w.casts[0].position.x==referenceDistance(35)
  doAssert w.heroes[1].hp==10000
  let snapshot=w.clone()
  w.advance(1) # 90ms: second callback, distance 30 after moving to 70.
  doAssert w.casts[0].resolved and w.casts[0].effectStep==2
  doAssert w.casts[0].impact==launch+3
  let damage=FirebrandSword.abilitySpec(rank).damage*75 div 100
  doAssert w.heroes[1].hp==10000-damage and w.heroes[3].hp==10000-damage
  doAssert w.heroes[1].controls[StunControl].ends>w.tick
  let hash=Game(world:w).stateHash()
  w.restore(snapshot);w.advance(1)
  doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  w.heroes[1].position=WorldPoint(x:referenceDistance(600))
  doAssert w.invoke(PrimaryAbility,105)
  w.advance(millisecondsToTicks(300))
  w.advance(19) # 570ms contains sixteen 35ms callbacks, not nine 60ms ones.
  doAssert not w.casts[0].resolved and w.casts[0].effectStep==16
  doAssert w.heroes[1].hp==10000
  w.advance(1)
  doAssert w.casts[0].resolved and w.casts[0].effectStep==17
block:
  let w=fixture()
  w.heroes[1].position=WorldPoint(x:referenceDistance(100))
  doAssert w.invoke(PrimaryAbility,105)
  w.advance(millisecondsToTicks(300))
  w.advance(2)
  w.heroes[1].position=WorldPoint(x:referenceDistance(200))
  w.advance(1)
  doAssert not w.casts[0].resolved and w.casts[0].effectStep==2
  w.advance(3)
  doAssert w.casts[0].resolved and w.casts[0].effectStep==5

echo "Checking released hammer follows dead hero and creep handles"
for creepTarget in [false,true]:
  let w=fixture()
  w.heroes[1].position=WorldPoint(x:referenceDistance(100))
  w.heroes[3].position=WorldPoint(x:referenceDistance(200))
  w.footmen.add Footman(id:1000,team:BlueTeam,hp:1000,
    position:WorldPoint(x:referenceDistance(100)))
  let id=if creepTarget:1000'i32 else:105'i32
  doAssert w.invoke(PrimaryAbility,id)
  w.advance(millisecondsToTicks(300))
  if creepTarget:w.footmen[0].hp=0;w.footmen[0].state=Dying
  else:w.heroes[1].hp=0;w.heroes[1].state=Dying
  w.heroes[0].hp=0 # Release also survives the caster's death.
  w.advance(3)
  doAssert w.casts[0].resolved and w.casts[0].effectStep==2
  doAssert w.heroes[3].hp==10000-325*75 div 100
  doAssert w.heroes[3].controls[StunControl].ends>w.tick
  if creepTarget:doAssert w.footmen[0].hp==0
  else:doAssert w.heroes[1].hp==0

echo "Checking hammer captures release position and trained rank once"
for rank in 2'i32 .. 4:
  for displacement in [300'i32,-200'i32]:
    let w=fixture()
    let h=w.heroes[0]
    h.level=7;h.abilityLevels=[rank-1,0,0,0]
    w.heroes[1].position=WorldPoint(x:referenceDistance(400))
    w.heroes[3].position=WorldPoint(x:referenceDistance(500))
    doAssert w.invoke(PrimaryAbility,105)
    w.advance(millisecondsToTicks(150))
    h.position.x=referenceDistance(displacement)
    let releasePoint=h.position
    let pending=w.clone()
    doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(millisecondsToTicks(150))
    doAssert w.casts[0].released and w.casts[0].level==rank
    doAssert w.casts[0].origin==releasePoint and w.casts[0].position==releasePoint
    doAssert w.casts[0].effectStep==0 and w.heroes[1].hp==10000
    if rank<4:doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    h.position.x=referenceDistance(-1000) # Flight is independent of later caster movement.
    let travel=if displacement==300:3'i32 else:20'i32
    w.advance(travel-1)
    doAssert w.heroes[1].hp==10000 and w.heroes[3].hp==10000
    w.advance(1)
    let spec=FirebrandSword.abilitySpec(rank)
    for victim in [1,3]:
      doAssert w.heroes[victim].hp==10000-spec.damage*75 div 100
      doAssert w.heroes[victim].controls[StunControl].ends-w.tick==spec.controlTicks
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(millisecondsToTicks(150))
    if rank<4:doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.heroes[0].position.x=referenceDistance(-1000)
    w.advance(travel)
    doAssert Game(world:w).stateHash()==hash

echo "Checking rally captures release rank and Might captures delayed activation rank"
for rank in 2'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  h.level=7;h.abilityLevels=[0'i32,0,rank-1,0]
  w.footmen.add Footman(id:1000,team:RedTeam,hp:1000,
    position:WorldPoint(x:referenceDistance(925)))
  w.footmen.add Footman(id:1001,team:RedTeam,hp:1000,
    position:WorldPoint(x:referenceDistance(925)+1))
  doAssert w.invoke(PassiveAbility)
  w.advance(millisecondsToTicks(150))
  let pending=w.clone()
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  doAssert h.knight.rallyRank==rank and h.knight.rallyTicks==ticks(7)
  doAssert w.heroes[2].knight.rallyRank==rank
  doAssert w.footmen[0].knight.rallyRank==rank
  doAssert w.footmen[1].knight.rallyTicks==0
  doAssert w.heroes[1].knight.rallyTicks==0
  if rank<4:doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  doAssert w.heroes[2].knight.rallyRank==rank
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  if rank<4:doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  doAssert Game(world:w).stateHash()==hash
for rank in 2'i32 .. 3:
  let g=newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for unit in w.heroes:
    unit.hp=0;unit.state=Dying;unit.deathTicks= -100000
  for building in w.buildings.mitems:building.hp=0
  let h=w.heroes[0]
  h.class=VanguardKnight;h.level=16;h.abilityLevels=[0'i32,0,0,rank-1]
  h.refreshHeroStats();h.hp=h.maxHp;h.state=Marching
  h.mana=1000;h.maxMana=1000;h.spellsReady=false
  let base=h.heroAttackDamage
  doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,h.id)
  w.advance(millisecondsToTicks(300))
  doAssert h.knight.mightDelayTicks==millisecondsToTicks(310)
  doAssert h.heroAttackDamage==base
  let pending=w.clone()
  for i in 0 ..< millisecondsToTicks(310)-1:g.tickWorld(nil)
  doAssert h.knight.mightDelayTicks==1 and h.heroAttackDamage==base
  doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  g.tickWorld(nil)
  doAssert h.knight.mightDelayTicks==0 and h.knight.mightRank==rank
  let enhanced=base+base*(50+50*rank) div 100
  doAssert h.heroAttackDamage==enhanced
  if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  g.tickWorld(nil)
  doAssert h.knight.mightRank==rank and h.heroAttackDamage==enhanced
  doAssert h.knight.mightTicks==ticks(25)-millisecondsToTicks(310)-1
  let hash=g.stateHash()
  w.restore(pending)
  for i in 0 ..< millisecondsToTicks(310)-1:g.tickWorld(nil)
  doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  g.tickWorld(nil)
  if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  g.tickWorld(nil)
  doAssert g.stateHash()==hash

echo "Stormbound Knight checks passed"
