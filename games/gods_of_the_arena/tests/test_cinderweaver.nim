## Traced normal 6.78c fire caster: piercing wave, delayed stun and stacked haste.
import std/algorithm
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(stats:newCombatStats(5),rng:initRng(57),heroes: @[
    Hero(id:100,class:Arcanist,team:RedTeam,level:25,hp:10000,maxHp:10000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:105,class:Berserker, veil:VeilStatus(loomArmor: -552),team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(400))),
    Hero(id:106,class:Berserker, veil:VeilStatus(loomArmor: -552),team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(750))),
    Hero(id:107,class:Berserker, veil:VeilStatus(loomArmor: -552),team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(x:referenceDistance(400))),
    Hero(id:101,class:Berserker, veil:VeilStatus(loomArmor: -552),team:RedTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(400)))])
  for i,hero in result.heroes: result.stats.teams[i]=hero.team.ord
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems:cell=255

proc advance(w:World,count:int32) =
  for i in 0 ..< count:
    inc w.tick
    w.advanceSpells()
    w.advanceTowerShots()

echo "Checking source stats, dice, rank tables and skill gates"
doAssert Arcanist.heroSpec.name=="Cinderweaver"
doAssert Arcanist.heroMaxHp(1)==492 and Arcanist.heroMaxHp(25)==1176
doAssert Arcanist.heroMaxMana(1)==351 and Arcanist.heroMaxMana(25)==1339
doAssert Arcanist.heroDamage(1)==49 and Arcanist.heroArmorHundredths(1)==124
doAssert Arcanist.heroMovePerTick(25)==referenceStep(295)
doAssert Arcanist.heroAttackRange==referenceDistance(635)
doAssert Arcanist.heroSpec.reference.projectileSpeed==900
for rank in 1'i32 .. 4:
  let q=FrostLance.abilitySpec(rank)
  doAssert q.maxTotalDamage==99999
  let w=MeteorStrike.abilitySpec(rank)
  doAssert q.damage==[100'i32,170,230,280][rank-1]
  doAssert q.manaCost==[90'i32,105,125,140][rank-1]
  doAssert q.cooldownTicks==millisecondsToTicks(8500)
  doAssert q.projectileSpeed==referenceStep(1200)
  doAssert w.damage==[90'i32,150,210,280][rank-1]
  doAssert w.manaCost==[90'i32,100,110,125][rank-1]
  doAssert w.cooldownTicks==ticks(7)
  doAssert w.effectDelayTicks==millisecondsToTicks(500)
  doAssert w.controlTicks==millisecondsToTicks(1600)
  doAssert ManaCrystal.abilitySpec(rank).bonusPercent==25+15*rank
  doAssert ManaCrystal.abilitySpec(rank).movePercent==3+rank
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==rank*2-1
for rank in 1'i32 .. 3:
  let r=ArcaneMeteor.abilitySpec(rank)
  doAssert r.damage==[450'i32,675,950][rank-1]
  doAssert r.manaCost==[280'i32,420,680][rank-1]
  doAssert r.cooldownTicks==ticks(80-10*rank)
  doAssert r.castTicks==millisecondsToTicks(450)
  doAssert r.range==referenceDistance(600)
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)

echo "Checking the due-release boundary stays busy until the spell phase"
block:
  let w=fixture()
  let h=w.heroes[0]
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,w.heroes[1].id)
  w.tick+=millisecondsToTicks(450)
  doAssert w.heroCastTicks(h)==1
  doAssert h.cinder.stacks==0
  w.advanceSpells()
  doAssert w.heroCastTicks(h)==0 and h.cinder.stacks==1

echo "Checking a full-distance piercing wave, one hit per victim and clone isolation"
block:
  let w=fixture()
  let h=w.heroes[0]
  # A nearby point determines direction, not the wave's final travel distance.
  w.heroes[1].position.z=referenceDistance(100)
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,w.heroes[1].id)
  doAssert w.casts[0].targetId==0
  doAssert w.casts[0].position.z==referenceDistance(1075)
  w.advance(millisecondsToTicks(450)-1)
  doAssert h.mana==10000 and h.cinder.stacks==0
  w.advance(1)
  doAssert h.mana==9860 and h.cinder.stacks==1
  doAssert w.heroes[1].hp==9790
  doAssert w.heroes[2].hp==10000
  w.heroes[1].position.z=referenceDistance(600)
  let snapshot=w.clone()
  w.casts[0].hitIds.add 9999
  doAssert 9999 notin snapshot.casts[0].hitIds
  h.hp=0;h.state=Dying
  w.advance(ticks(2))
  snapshot.advance(ticks(2))
  doAssert w.heroes[1].hp==9790 and w.heroes[2].hp==9790
  doAssert w.heroes[3].hp==10000 and w.heroes[4].hp==10000
  doAssert snapshot.heroes[2].hp==w.heroes[2].hp

echo "Checking wave taper excludes wide late targets and moving victims cannot be hit twice"
block:
  let w=fixture()
  let h=w.heroes[0]
  w.heroes[1].position=WorldPoint(z:referenceDistance(800),x:referenceDistance(250))
  w.heroes[2].position=WorldPoint(z:referenceDistance(800),x:referenceDistance(140))
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,w.heroes[4].id)==false
  # An allied unit cannot be selected, but explicit ground aim is allowed.
  w.heroes[4].team=BlueTeam
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,w.heroes[4].id)
  w.advance(ticks(2))
  doAssert w.heroes[1].hp==10000
  doAssert w.heroes[2].hp==9790

echo "Checking delayed area occupants, release-triggered haste and caster death"
block:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[1]
  doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,enemy.id)
  w.advance(millisecondsToTicks(450))
  doAssert h.mana==9875 and h.cinder.stacks==1
  doAssert enemy.hp==10000
  let marked=enemy.position
  enemy.position.x+=referenceDistance(500)
  w.heroes[2].position=marked
  h.hp=0;h.state=Dying
  w.advance(millisecondsToTicks(500)-1)
  doAssert w.heroes[2].hp==10000
  w.advance(1)
  doAssert enemy.hp==10000 and w.heroes[2].hp==9790
  doAssert w.heroes[2].controls[StunControl].ends==w.tick+millisecondsToTicks(1600)
  doAssert w.heroes[4].hp==10000
  w.advance(ticks(2))
  doAssert w.heroes[2].hp==9790

echo "Checking interruption spends no mana and does not trigger the passive"
block:
  let w=fixture()
  let h=w.heroes[0]
  doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,w.heroes[1].id)
  w.advance(5)
  inc h.castSerial
  w.advance(ticks(2))
  doAssert h.mana==10000 and h.cinder.stacks==0
  doAssert h.cooldowns[SecondaryAbility]==0
  doAssert w.heroes[1].hp==10000

echo "Checking three-stack refresh, rank-specific helper transitions and no spell amplification"
block:
  let w=fixture()
  let h=w.heroes[0]
  let damage=h.heroAttackDamage
  let speed=w.heroAttackTicks(h)
  let move=h.heroMoveSpeed
  for rank in 1'i32 .. 4:
    h.abilityLevels[PassiveAbility]=rank
    for stack in 1'i32 .. 4:
      h.kindle()
      doAssert h.cinder.stacks==min(3'i32,stack)
      doAssert h.cinder.ticks==ticks(7)
      doAssert h.heroAttackDamage==damage
    doAssert w.heroAttackTicks(h)<speed and h.heroMoveSpeed>move
  h.cinder.ticks=1
  h.kindle()
  doAssert h.cinder.stacks==3 and h.cinder.ticks==ticks(7)
  h.cinder.ticks=0
  doAssert w.heroAttackTicks(h)==speed and h.heroMoveSpeed==move
  h.kindle()
  doAssert h.cinder.stacks==1
  doAssert not w.applyCastTarget(h.id,PassiveAbility.ord.int32,h.id)
  let before=h.cinder
  doAssert not w.applyCastTarget(h.id,UltimateAbility.ord.int32,h.id)
  doAssert h.cinder==before

echo "Checking single-target magical burst, no bounce and passive only on release"
block:
  let w=fixture()
  let h=w.heroes[0]
  w.heroes[2].position=w.heroes[1].position
  doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,w.heroes[1].id)
  w.advance(millisecondsToTicks(450)-1)
  doAssert w.heroes[1].hp==10000 and h.cinder.stacks==0
  w.advance(1)
  doAssert h.mana==9320 and h.cinder.stacks==1
  doAssert w.heroes[1].hp==10000
  w.advance(millisecondsToTicks(250))
  doAssert w.heroes[1].hp==9288 and w.heroes[2].hp==10000
  doAssert w.heroes[1].controls[StunControl].ends==0
  w.advance(ticks(2))
  doAssert w.heroes[1].hp==9288 and h.cinder.stacks==1

echo "Checking real ticks retain buffs, expiry, wave victims and replay hashes"
block:
  let game=newGame(generateMap(57),100000,10,false,ReplayData(),drafting=false)
  let w=game.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
  for building in w.buildings.mitems:building.hp=0
  let h=w.heroes[0]
  h.class=Arcanist;h.level=25;h.abilityLevels=[4'i32,4,4,3]
  h.refreshHeroStats();h.hp=h.maxHp;h.mana=10000;h.maxMana=10000;h.state=Marching
  h.spellsReady=false
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  let enemy=w.heroes[5]
  enemy.class=Berserker;enemy.veil.loomArmor= -552;enemy.hp=10000;enemy.maxHp=10000;enemy.state=Marching
  var point=h.position;point.z+=referenceDistance(400);enemy.place(point)
  w.applyControl(enemy.id,StunControl,ticks(100))
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,enemy.id)
  for i in 0 ..< millisecondsToTicks(600):
    h.hasMoveTarget=true
    h.attackObjectId=0
    game.tickWorld(nil)
  doAssert enemy.hp==9790 and h.cinder.stacks==1 and h.cinder.ticks>0
  let snapshot=w.clone()
  let hash=game.stateHash()
  doAssert w.casts.len==1 and enemy.id in w.casts[0].hitIds
  w.casts[0].hitIds.add 9999
  doAssert game.stateHash()!=hash
  w.restore(snapshot)
  doAssert game.stateHash()==hash
  inc w.heroes[0].cinder.stacks
  doAssert game.stateHash()!=hash
  w.restore(snapshot)
  doAssert game.stateHash()==hash
  for i in 0 ..< ticks(8):game.tickWorld(nil)
  doAssert w.heroes[0].cinder.ticks==0

proc crowdedWave(count:int,rank:int32):World =
  result=fixture()
  result.heroes.setLen(1)
  result.stats=newCombatStats(1)
  result.stats.teams[0]=RedTeam.ord
  for i in 0 ..< count:
    result.footmen.add Footman(id:1000+i.int32,team:BlueTeam,hp:10000,
      position:WorldPoint(z:referenceDistance(400)))
  result.casts.add SpellCast(ability:FrostLance,level:rank,heroId:100,
    released:true,started: -FrostLance.abilitySpec(rank).castTicks,
    origin:WorldPoint(),position:WorldPoint(z:referenceDistance(1075)),
    direction:heading(0,WorldScale),ends:ticks(2))

proc rawLoss(unit:Footman):int64 =
  (10000'i64-unit.hp)*10000+unit.damageRemainder

echo "Checking authored wave ceiling and fractional sharing at every rank"
for rank in 1'i32 .. 4:
  let damage=FrostLance.abilitySpec(rank).damage
  let count=99999 div damage+10
  let w=crowdedWave(count.int,rank)
  w.advanceSpells()
  var total=0'i64
  var low=int64.high
  var high=0'i64
  for unit in w.footmen:
    let loss=unit.rawLoss()
    total+=loss
    low=min(low,loss);high=max(high,loss)
  doAssert total==99999'i64*10000
  doAssert high-low<=1 # At most one ten-thousandth from deterministic allocation.
  w.advance(ticks(1))
  var later=0'i64
  for unit in w.footmen:later+=unit.rawLoss()
  doAssert later==total # Staying in the wave cannot spend damage again.
block:
  let w=crowdedWave(350,4)
  for i in 0 ..< 10:
    w.footmen.add Footman(id:2000+i.int32,team:BlueTeam,hp:10000,
      position:WorldPoint(z:referenceDistance(900)))
    w.footmen.add Footman(id:3000+i.int32,team:BlueTeam,hp:10000,
      position:WorldPoint(z:referenceDistance(1150)))
  w.advanceSpells()
  var first=0'i64
  for i in 0 ..< 350:first+=w.footmen[i].rawLoss()
  doAssert first==98000'i64*10000
  w.heroes[0].hp=0 # A released wave retains its remaining budget after caster death.
  let snapshot=w.clone()
  let savedHash=Game(world:w).stateHash()
  inc w.casts[0].waveDamageSpent
  doAssert Game(world:w).stateHash()!=savedHash
  w.restore(snapshot)
  w.advance(ticks(1))
  var total=0'i64
  for unit in w.footmen:
    total+=unit.rawLoss()
    if unit.id>=3000:doAssert unit.hp==10000
    elif unit.id>=2000:doAssert unit.rawLoss()==1999'i64*1000
  doAssert total==99999'i64*10000
  let expected=Game(world:w).stateHash()
  w.restore(snapshot)
  w.advance(ticks(1))
  doAssert Game(world:w).stateHash()==expected

echo "Checking eligibility, resistance and stable fractional remainder allocation"
block:
  let w=crowdedWave(1,4)
  for i in 0 ..< 400:
    w.footmen.add Footman(id:2000+i.int32,team:RedTeam,hp:10000,
      position:WorldPoint(z:referenceDistance(400)))
  w.footmen.add Footman(id:3000,team:BlueTeam,hp:0,
    position:WorldPoint(z:referenceDistance(400)))
  w.heroes.add Hero(id:105,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
    position:WorldPoint(z:referenceDistance(400)),grove:GroveStatus(repelTicks:ticks(5)))
  w.stats=newCombatStats(2);w.stats.teams[0]=0;w.stats.teams[1]=1
  w.advanceSpells()
  doAssert w.footmen[0].hp==9720 and w.heroes[1].hp==10000
  for i in 1 .. 400:doAssert w.footmen[i].hp==10000
  doAssert w.casts[0].waveDamageSpent==280'i64*10000
block:
  let w=crowdedWave(400,4)
  w.heroes.add Hero(id:105,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
    position:WorldPoint(z:referenceDistance(400)))
  w.stats=newCombatStats(2);w.stats.teams[0]=0;w.stats.teams[1]=1
  w.advanceSpells()
  doAssert w.casts[0].waveDamageSpent==99999'i64*10000
  let share=99999'i64*10000 div 401
  let extras=99999'i64*10000 mod 401
  let heroRaw=share+(if extras>0:1'i64 else:0'i64) # Lowest ID receives the first remainder.
  let actual=(10000'i64-w.heroes[1].hp)*10000+w.heroes[1].damageRemainder
  doAssert actual==heroRaw*75 div 100
  doAssert w.footmen[0].rawLoss()==share+(if extras>1:1'i64 else:0'i64)
block:
  let forward=crowdedWave(401,4)
  let reverse=crowdedWave(401,4)
  reverse.footmen.reverse()
  forward.advanceSpells();reverse.advanceSpells()
  for unit in forward.footmen:
    let other=reverse.footmanById(unit.id)
    doAssert unit.hp==other.hp and unit.damageRemainder==other.damageRemainder
block:
  let w=crowdedWave(401,4)
  w.advanceSpells()
  let original=w.casts[0]
  var second=SpellCast(ability:FrostLance,level:4,heroId:100,released:true,
    started:w.tick-FrostLance.abilitySpec(4).castTicks,origin:WorldPoint(),
    position:WorldPoint(z:referenceDistance(1075)),direction:heading(0,WorldScale),ends:w.tick+ticks(2))
  w.casts.add second
  w.advanceSpells()
  doAssert w.casts[0].waveDamageSpent==original.waveDamageSpent
  doAssert w.casts[1].waveDamageSpent==99999'i64*10000
  var total=0'i64
  for unit in w.footmen:total+=unit.rawLoss()
  doAssert total==2*99999'i64*10000 # A new cast owns a fresh independent budget.

echo "Checking Emberwake re-aims at its fixed selected point after displacement"
for rank in 1'i32 .. 4:
  for aimX in [0'i32,400]:
    let w=fixture()
    let h=w.heroes[0]
    h.abilityLevels[PrimaryAbility]=rank
    let aim=WorldPoint(x:referenceDistance(aimX))
    h.position.x=referenceDistance(aimX-400)
    w.heroes[3].position=aim
    doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,107)
    doAssert w.casts[0].targetId==0
    w.advance(millisecondsToTicks(225))
    h.position=WorldPoint(x:aim.x,z:referenceDistance(-400))
    w.heroes[1].position=WorldPoint(x:aim.x,z:referenceDistance(100))
    w.heroes[2].position=WorldPoint(x:referenceDistance(aimX+500),z:h.position.z)
    w.heroes[3].position.x=referenceDistance(5000) # The selected unit isn't tracked.
    let pending=w.clone()
    doAssert pending.casts[0].castAim==aim
    let changed=pending.clone()
    inc changed.casts[0].castAim.x
    doAssert Game(world:changed).stateHash()!=Game(world:pending).stateHash()
    let remaining=FrostLance.abilitySpec(rank).castTicks-millisecondsToTicks(225)
    w.advance(remaining-1)
    doAssert not w.casts[0].released and h.mana==10000 and h.cinder.stacks==0
    w.advance(1)
    doAssert w.casts[0].origin==h.position
    doAssert w.casts[0].direction.x==0 and w.casts[0].direction.z>0
    doAssert w.casts[0].position==WorldPoint(x:aim.x,z:h.position.z+referenceDistance(1075))
    doAssert h.mana==10000-FrostLance.abilitySpec(rank).manaCost and h.cinder.stacks==1
    h.hp=0;h.state=Dying
    w.advance(ticks(1))
    doAssert (10000'i64-w.heroes[1].hp)*10000+w.heroes[1].damageRemainder==int64(FrostLance.abilitySpec(rank).damage)*7500
    doAssert w.heroes[2].hp==10000 and w.heroes[3].hp==10000
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    w.advance(remaining)
    w.heroes[0].hp=0;w.heroes[0].state=Dying
    w.advance(ticks(1))
    doAssert Game(world:w).stateHash()==hash


echo "Cinderweaver checks passed"
