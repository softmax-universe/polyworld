## Functional regression checks for the first map-derived Reborn hero.
import polyworld/[metrics, rngs, pathing]
import ../[content, maps, replays, sim]

proc fixture(): World =
  result = World(stats: newCombatStats(3), rng: initRng(54), heroes: @[
    Hero(id: 100, class: FrostRegent, team: RedTeam, level: 25,
      hp: 5000, maxHp: 5000, mana: 5000, maxMana: 5000,
      abilityLevels: [4'i32, 4, 4, 3]),
    Hero(id: 105, class: Berserker, veil:VeilStatus(loomArmor: -552), team: BlueTeam, level: 1,
      hp: 10000, maxHp: 10000, position: WorldPoint(x: 120000)),
    Hero(id: 101, class: Berserker, veil:VeilStatus(loomArmor: -552), team: RedTeam, level: 1,
      hp: 5000, maxHp: 5000, position: WorldPoint(x: 60000))
  ])
  for i, hero in result.heroes: result.stats.teams[i] = hero.team.ord
  for team in Team:
    result.teamVisible[team.ord] = newSeq[uint8](GridTiles * GridTiles)
    for cell in result.teamVisible[team.ord].mitems: cell = 255

proc advance(world: World, duration: int32) =
  for i in 0 ..< duration:
    inc world.tick
    world.advanceSpells()
    world.advanceTowerShots()

proc invoke(world: World, slot: HeroAbilitySlot, target: int32): bool =
  world.applyCastTarget(100, slot.ord.int32, target)

echo "Checking map-derived stats and exact rank tables"
doAssert FrostRegent.heroSpec.name == "Frost Regent"
doAssert FrostRegent.heroMaxHp(1) == 492
doAssert FrostRegent.heroMaxHp(2) == 511
doAssert FrostRegent.heroMaxHp(25) == 1195
doAssert FrostRegent.heroMaxMana(1) == 234
doAssert FrostRegent.heroMaxMana(25) == 1248
doAssert FrostRegent.heroMovePerTick(1) == FrostRegent.heroMovePerTick(25)
doAssert FrostRegent.heroLevelCap == 25
doAssert Warlock.heroLevelCap == 25
block:
  let w = fixture()
  doAssert w.heroSightRange(w.heroes[0]) == referenceDistance(1800)
  w.tick = ticks(360)
  doAssert w.heroSightRange(w.heroes[0]) == referenceDistance(800)
  w.tick = ticks(720)
  doAssert w.heroSightRange(w.heroes[0]) == referenceDistance(1800)
for rank in 1'i32 .. 4:
  let nova = IceSpear.abilitySpec(rank, 25)
  doAssert nova.damage == [125'i32, 200, 275, 350][rank - 1]
  doAssert nova.damage == IceSpear.abilitySpec(rank, 1).damage
  doAssert nova.manaCost == [125'i32, 150, 170, 190][rank - 1]
  doAssert nova.charges == 1
  doAssert BoneMarionette.abilitySpec(rank).cooldownTicks == ticks(40 - 5 * rank)
doAssert BoundVoid.abilitySpec(3).damage == 460
doAssert BoundVoid.abilityRequiredLevel(1) == 6
doAssert BoundVoid.abilityRequiredLevel(2) == 11
doAssert BoundVoid.abilityRequiredLevel(3) == 16

echo "Checking interrupted and replaced cast windups spend nothing"
block:
  let w = fixture()
  doAssert w.invoke(PrimaryAbility, 105)
  doAssert w.heroes[0].mana == 5000
  doAssert w.applyStop(100)
  w.advance(millisecondsToTicks(400))
  doAssert w.heroes[0].mana == 5000 and w.heroes[1].hp == 10000
  doAssert w.heroes[0].cooldowns[PrimaryAbility] == 0
  doAssert w.invoke(PrimaryAbility, 105)
  doAssert w.invoke(SecondaryAbility, 100) # Replaces an order on the same tick.
  w.advance(millisecondsToTicks(400))
  doAssert w.heroes[0].mana == 4950
  doAssert w.heroes[1].hp == 10000
  doAssert w.heroes[0].frost.armorRank == 4

echo "Checking primary plus splash damage, slow, and no building damage"
block:
  let w = fixture()
  w.footmen.add Footman(id: 1000, hp: 5000, team: BlueTeam,
    position: WorldPoint(x: 180000))
  w.buildings.add Building(id: 10, hp: 10000, team: BlueTeam,
    position: WorldPoint(x: 120000))
  doAssert w.invoke(PrimaryAbility, 105)
  doAssert w.heroes[0].mana == 5000
  doAssert w.heroes[1].hp == 10000
  w.advance(millisecondsToTicks(400))
  doAssert w.heroes[0].mana == 4810
  doAssert w.heroes[1].hp == 9738
  doAssert w.footmen[0].hp == 4850
  doAssert w.buildings[0].hp == 10000
  doAssert w.heroes[1].frost.slowTicks == ticks(4)
  doAssert not w.invoke(PrimaryAbility, 105)

echo "Checking armor targets and a full-health allied creep sacrifice"
block:
  let w = fixture()
  w.heroes[0].mana = 2000
  doAssert not w.invoke(SecondaryAbility, 105)
  doAssert w.invoke(SecondaryAbility, 101)
  w.advance(millisecondsToTicks(400))
  doAssert w.heroes[2].frost.armorRank == 4
  doAssert w.heroes[2].frost.armorTicks == ticks(40)
  w.towerShots.add TowerShot(sourceId: 105, targetId: 101,
    team: BlueTeam, damage: 100, started: 0, position: w.heroes[2].position)
  w.advanceTowerShots()
  doAssert w.heroes[2].hp == 5000 - 64
  doAssert w.heroes[1].frost.slowTicks == ticks(2)
  w.footmen.add Footman(id: 1000, hp: 550, team: RedTeam,
    position: WorldPoint(x: 60000))
  let gold = w.heroes[0].gold
  let xp = w.heroes[0].totalXp
  let mana = w.heroes[0].mana
  doAssert not w.invoke(PassiveAbility, 100)
  doAssert w.invoke(PassiveAbility, 1000)
  w.advance(millisecondsToTicks(400))
  doAssert w.footmen[0].hp == 0 and w.footmen[0].state == Dying
  doAssert w.heroes[0].mana == mana - 25 + 330
  doAssert w.heroes[0].gold == gold and w.heroes[0].totalXp == xp

echo "Checking travelling chain, alternating targets, 11 hits, and clone state"
block:
  let w = fixture()
  w.heroes[2].team = BlueTeam
  w.heroes[2].position.x = 180000
  doAssert w.invoke(UltimateAbility, 105)
  let clone = w.clone()
  let hash = Game(world: w).stateHash()
  inc clone.casts[0].bouncesLeft
  doAssert Game(world: clone).stateHash() != hash
  dec clone.casts[0].bouncesLeft
  clone.heroes[0].frost.armorTicks = 100
  doAssert Game(world: clone).stateHash() != hash
  clone.heroes[0].frost.armorTicks = 0
  doAssert Game(world: clone).stateHash() == hash
  doAssert w.casts[0].bouncesLeft == 10
  w.advance(1)
  doAssert w.heroes[1].hp == 10000
  w.advance(ticks(20) - 1)
  clone.advance(ticks(20))
  # Only two eligible enemies: the chain must alternate and stop at 11 hits.
  doAssert w.heroes[1].hp == 10000 - 6 * 345
  doAssert w.heroes[2].hp == 5000 - 5 * 345
  doAssert clone.heroes[1].hp == w.heroes[1].hp
  doAssert clone.heroes[2].hp == w.heroes[2].hp
  doAssert clone.rng == w.rng
  doAssert w.casts.len == 0

echo "Checking reference magic mitigation preserves fractional damage"
block:
  let w = fixture()
  w.heroes[1].class = FrostRegent
  doAssert w.invoke(PrimaryAbility, 105)
  w.advance(millisecondsToTicks(400))
  doAssert w.heroes[1].hp == 10000 - 262
  doAssert w.heroes[1].damageRemainder == 5000
  w.heroes[0].cooldowns[PrimaryAbility] = 0
  w.heroes[0].charges[PrimaryAbility] = 1
  doAssert w.invoke(PrimaryAbility, 105)
  w.advance(millisecondsToTicks(400))
  doAssert w.heroes[1].hp == 10000 - 525
  doAssert w.heroes[1].damageRemainder == 0

echo "Checking normal attack projectile travel and original target identity"
block:
  let w = fixture()
  w.towerShots.add TowerShot(sourceId: 100, targetId: 105, team: RedTeam,
    damage: 50, position: WorldPoint(), started: 0)
  w.advance(1)
  doAssert w.heroes[1].hp == 10000
  w.advance(ticks(1))
  doAssert w.heroes[1].hp == 9950
  doAssert w.heroes[2].hp == 5000

echo "Checking cooldowns continue through death and survive buyback"
block:
  let game = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)
  let w = game.world
  w.camps.setLen(0)
  w.spawnTimerTicks = 100000
  w.heroTurnTicks = 100000
  let hero = w.heroes[0]
  hero.class = FrostRegent
  hero.hp = 0
  hero.state = Dying
  hero.deaths = 1
  hero.deathTicks = 0
  hero.gold = 1000
  hero.spellsReady = true
  hero.abilityLevels[UltimateAbility] = 1
  hero.charges[UltimateAbility] = 0
  hero.cooldowns[UltimateAbility] = ticks(100)
  hero.recharges[UltimateAbility] = ticks(100)
  for i in 0 ..< 10: game.tickWorld(nil)
  doAssert hero.cooldowns[UltimateAbility] == ticks(100) - 10
  doAssert w.applyBuyback(hero.id)
  doAssert hero.cooldowns[UltimateAbility] == ticks(100) - 10
  doAssert hero.charges[UltimateAbility] == 0

echo "Checking 20ms chain callbacks, pre-move arrival and ten skipped callbacks"
for rank in 1'i32 .. 3:
  let w=fixture()
  w.heroes[0].abilityLevels[UltimateAbility]=rank
  w.heroes[1].position=WorldPoint(x:referenceDistance(20))
  w.heroes[2].team=BlueTeam
  w.heroes[2].position=WorldPoint(x:referenceDistance(100))
  doAssert w.invoke(UltimateAbility,105)
  w.advance(millisecondsToTicks(400))
  doAssert w.heroes[1].hp==10000 # No timer callback on the release step.
  doAssert w.casts[0].effectStep==0
  w.advance(1) # First 20ms callback, observed at 30ms, hits within 20 units.
  let raw=BoundVoid.abilitySpec(rank).damage*7500'i64
  doAssert (10000'i64-w.heroes[1].hp)*10000+w.heroes[1].damageRemainder==raw
  doAssert w.casts[0].targetId==101 and w.casts[0].position==WorldPoint()
  let snapshot=w.clone()
  w.advance(6) # 210ms: callback ten has run, and movement is still paused.
  doAssert w.casts[0].effectStep==10 and w.casts[0].position==WorldPoint()
  w.advance(1) # 240ms: callback eleven skips, callback twelve moves 13.5 units.
  doAssert w.casts[0].effectStep==12
  doAssert w.casts[0].position.x==referenceDistance(27) div 2
  doAssert w.heroes[2].hp==5000
  let hash=Game(world:w).stateHash()
  w.restore(snapshot);w.advance(7)
  doAssert Game(world:w).stateHash()==hash
block:
  let w=fixture()
  w.heroes[1].position=WorldPoint(x:referenceDistance(100))
  doAssert w.invoke(UltimateAbility,105)
  w.advance(millisecondsToTicks(400))
  w.advance(2) # 60ms: three authored callbacks have moved 40.5 units.
  doAssert w.casts[0].effectStep==3 and not w.casts[0].resolved
  doAssert w.casts[0].position.x==3*(referenceDistance(27) div 2)
  w.advance(2)
  doAssert w.heroes[1].hp==10000 and w.casts[0].effectStep==6
  w.advance(1) # Arrival is checked before moving on callback seven at 140ms.
  doAssert w.casts[0].resolved and w.casts[0].effectStep==7
  doAssert w.heroes[1].hp==10000-345

block:
  let w=fixture()
  w.heroes[1].position=WorldPoint(x:referenceDistance(20))
  w.heroes[2].team=BlueTeam
  w.heroes[2].position=WorldPoint(x:referenceDistance(620))
  doAssert w.invoke(UltimateAbility,105)
  w.advance(millisecondsToTicks(400)+1)
  doAssert w.casts[0].targetId==101 # Search is centered on target, not nearby orb.
  doAssert w.casts[0].bouncePauseSteps==10
  let hash=Game(world:w).stateHash()
  dec w.casts[0].bouncePauseSteps
  doAssert Game(world:w).stateHash()!=hash

echo "Checking sacrifice script's greater-than-one caster-life guard"
for sample in [(1'i32,0'i32,false),(2'i32,9999'i32,true)]:
  let w=fixture()
  w.heroes[0].hp=sample[0];w.heroes[0].damageRemainder=sample[1]
  w.heroes[0].mana=1000
  w.footmen.add Footman(id:1000,team:RedTeam,hp:550,
    position:WorldPoint(x:referenceDistance(100)))
  doAssert w.invoke(PassiveAbility,1000)
  w.advance(millisecondsToTicks(400))
  doAssert (w.footmen[0].hp==0)==sample[2]
  doAssert w.heroes[0].mana==1000-25+(if sample[2]:330 else:0)

echo "Checking sacrifice conversion uses real current creep life"
for rank in 1'i32 .. 4:
  for fraction in [0'i32,1'i32,9999'i32]:
    let w=fixture()
    w.heroes[0].mana=1000
    w.heroes[0].abilityLevels[PassiveAbility]=rank
    w.footmen.add Footman(id:1000,team:RedTeam,hp:100,damageRemainder:fraction,
      position:WorldPoint(x:referenceDistance(100)))
    doAssert w.invoke(PassiveAbility,1000)
    w.advance(millisecondsToTicks(400))
    let expected=15*rank-(if fraction>0:1'i32 else:0'i32)
    doAssert w.heroes[0].mana==1000-25+expected
    doAssert w.footmen[0].hp==0 and w.footmen[0].state==Dying
for rank in 2'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  h.level=7;h.abilityLevels=[0'i32,0,rank-1,0];h.mana=1000
  w.footmen.add Footman(id:1000,team:RedTeam,hp:550,
    position:WorldPoint(x:referenceDistance(100)))
  let windup=BoneMarionette.abilitySpec(rank).castTicks
  doAssert w.invoke(PassiveAbility,1000)
  w.advance(windup div 2)
  w.footmen[0].hp=100;w.footmen[0].damageRemainder=1
  let pending=w.clone()
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(windup-windup div 2-1)
  doAssert h.mana==1000 and w.footmen[0].hp==100
  w.advance(1)
  doAssert h.mana==1000-25+15*rank-1
  doAssert w.footmen[0].hp==0
  if rank<4:doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(1)
  doAssert h.mana==1000-25+15*rank-1
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(windup-windup div 2)
  if rank<4:doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(1)
  doAssert Game(world:w).stateHash()==hash

echo "Checking Endless Winter captures release position and trained rank"
for rank in 2'i32 .. 3:
  for displacement in [300'i32,-200'i32]:
    let w=fixture()
    let h=w.heroes[0]
    h.level=16;h.abilityLevels=[0'i32,0,0,rank-1]
    w.heroes[1].position=WorldPoint(x:referenceDistance(400))
    w.heroes[2].team=BlueTeam
    w.stats.teams[2]=BlueTeam.ord
    w.heroes[2].hp=10000;w.heroes[2].maxHp=10000
    w.heroes[2].position=WorldPoint(x:referenceDistance(500))
    let windup=BoundVoid.abilitySpec(rank).castTicks
    doAssert w.invoke(UltimateAbility,105)
    w.advance(windup div 2)
    h.position.x=referenceDistance(displacement)
    let releasePoint=h.position
    let pending=w.clone()
    doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
    w.advance(windup-windup div 2)
    doAssert w.casts[0].released and w.casts[0].level==rank
    doAssert w.casts[0].origin==releasePoint and w.casts[0].position==releasePoint
    doAssert w.casts[0].effectStep==0 and w.heroes[1].hp==10000
    if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
    h.position.x=referenceDistance(-1000)
    let travel=if displacement==300:5'i32 else:30'i32
    w.advance(travel-1)
    doAssert w.heroes[1].hp==10000
    w.advance(1)
    let damage=BoundVoid.abilitySpec(rank).damage*75 div 100
    doAssert w.heroes[1].hp==10000-damage
    doAssert w.heroes[2].hp==10000
    var bounceSteps=0'i32
    while w.heroes[2].hp==10000 and bounceSteps<ticks(2):
      w.advance(1)
      inc bounceSteps
    doAssert w.heroes[2].hp==10000-damage
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
    w.advance(windup-windup div 2)
    if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
    w.heroes[0].position.x=referenceDistance(-1000)
    w.advance(travel+bounceSteps)
    doAssert Game(world:w).stateHash()==hash

echo "Frost Regent checks passed"
