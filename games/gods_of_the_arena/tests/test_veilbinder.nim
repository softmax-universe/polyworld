## Normal 6.78c support scripts: staged physical poison, rescue, chain heal, armor.
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(stats:newCombatStats(5),rng:initRng(61),heroes: @[
    Hero(id:100,class:Warlock,team:RedTeam,level:25,hp:1000,maxHp:10000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:101,class:Berserker, veil:VeilStatus(loomArmor: -552),team:RedTeam,level:1,hp:100,maxHp:1000,
      position:WorldPoint(z:referenceDistance(100))),
    Hero(id:102,class:Ranger,team:RedTeam,level:1,hp:100,maxHp:1000,
      position:WorldPoint(z:referenceDistance(100))),
    Hero(id:105,class:Berserker, veil:VeilStatus(loomArmor: -552),team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(100))),
    Hero(id:106,class:Berserker, veil:VeilStatus(loomArmor: -552),team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(1000)))])
  for i,hero in result.heroes:result.stats.teams[i]=hero.team.ord
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems:cell=255

proc advance(w:World,count:int32) =
  for i in 0 ..< count:
    inc w.tick
    for hero in w.heroes:
      var recipient=hero
      w.tickGroveStatus(recipient)
    for creep in w.footmen.mitems:w.tickGroveStatus(creep)
    w.advanceSpells()
    w.advanceTowerShots()

proc physical(w:World,target,damage:int32) =
  var point=w.heroes[1].position
  for hero in w.heroes:
    if hero.id==target:point=hero.position
  point.y+=WorldScale
  w.towerShots.add TowerShot(sourceId:105,targetId:target,team:BlueTeam,
    damage:damage,position:point,started:w.tick-1)
  w.advanceTowerShots()

echo "Checking authoritative stats, rank tables and unlock levels"
doAssert Warlock.heroSpec.name=="Veilbinder"
doAssert Warlock.heroMaxHp(1)==454 and Warlock.heroMaxHp(25)==1290
doAssert Warlock.heroMaxMana(1)==351 and Warlock.heroMaxMana(25)==1404
doAssert Warlock.heroDamage(1)==50 and Warlock.heroDamage(25)==131
doAssert Warlock.heroArmorHundredths(1)==194
doAssert Warlock.heroMovePerTick(25)==referenceStep(305)
doAssert Warlock.heroAttackRange==referenceDistance(500)
doAssert Warlock.heroSpec.reference.projectileSpeed==1200
for rank in 1'i32 .. 4:
  let q=MothHex.abilitySpec(rank)
  let w=DreadTotem.abilitySpec(rank)
  let e=AetherSiphon.abilitySpec(rank)
  doAssert q.damage==8*rank and q.manaCost==85+15*rank
  doAssert q.cooldownTicks==ticks([15'i32,13,11,7][rank-1])
  doAssert q.range==referenceDistance(600)
  doAssert w.manaCost==150-10*rank and w.cooldownTicks==ticks(75-15*rank)
  doAssert w.range==referenceDistance(400+150*rank) and w.durationTicks==ticks(5)
  doAssert e.heal==60+20*rank and e.damage==e.heal
  doAssert e.extraTargets==2+rank and not e.passive
  doAssert e.cooldownTicks==ticks(14-2*rank) and e.manaCost==70+10*rank
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==rank*2-1
for rank in 1'i32 .. 3:
  let r=VoidPortal.abilitySpec(rank)
  doAssert r.durationTicks==ticks(6+6*rank) and r.cooldownTicks==ticks(40)
  doAssert r.manaCost==100 and r.range==referenceDistance(2000)
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)

echo "Checking staged slows/stun and eight physical poison pulses at each rank"
for rank in 1'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[3]
  enemy.position.z=referenceDistance(400)
  h.abilityLevels[PrimaryAbility]=rank
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,enemy.id)
  w.advance(millisecondsToTicks(300))
  doAssert enemy.veil.slowPercent==33 and enemy.veil.slowTicks>0
  doAssert enemy.hp==10000
  w.advance(millisecondsToTicks(1000))
  if rank==1:doAssert enemy.hp==9992
  else:
    doAssert enemy.hp==10000
    doAssert enemy.veil.slowPercent==66 and enemy.veil.slowTicks>0
  if rank>=3:
    w.advance(millisecondsToTicks(1000))
    doAssert enemy.hp==10000
    doAssert enemy.controls[StunControl].ends>w.tick
  h.hp=0;h.state=Dying
  w.advance(ticks(12))
  doAssert enemy.hp==10000-8*8*rank
  doAssert w.casts.len==0

block:
  let w=fixture()
  let enemy=w.heroes[3]
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,enemy.id)
  w.advance(millisecondsToTicks(300))
  enemy.grove.repelTicks=ticks(20)
  enemy.veil.slowTicks=0
  w.advance(ticks(11))
  doAssert enemy.hp==9744 # Existing physical timer continues through immunity.
  doAssert enemy.veil.slowTicks==0

block:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[PrimaryAbility]=1
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300)+millisecondsToTicks(1000))
  h.abilityLevels[PrimaryAbility]=4
  w.advance(ticks(11))
  doAssert w.heroes[3].hp==10000-8-8*32 # Source polls current rank each callback.

block:
  let w=fixture()
  let enemy=w.heroes[3]
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,enemy.id)
  w.advance(millisecondsToTicks(300))
  enemy.hp=0;enemy.state=Dying
  w.advance(ticks(3))
  enemy.hp=1000;enemy.state=Marching
  w.advance(ticks(8))
  doAssert enemy.hp==776 # Script timer remains on the same revived unit handle.

echo "Checking five-second damage floor, healing, immunity and hero-only targets"
block:
  let w=fixture()
  let ally=w.heroes[1]
  ally.hp=10
  ally.grove.repelTicks=ticks(10)
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,101)
  w.advance(millisecondsToTicks(300))
  doAssert ally.veil.graveTicks==ticks(5)
  w.physical(101,9999)
  w.physical(101,9999)
  doAssert ally.hp==1
  ally.damageRemainder=2000
  w.physical(101,1)
  doAssert ally.hp==1 and ally.damageRemainder==0
  ally.grove.repelTicks=0
  w.casts.add SpellCast(ability:ArcaneMeteor,heroId:105,targetId:101,level:3,
    released:true,impact:w.tick,ends:w.tick+12)
  w.advanceSpells()
  doAssert ally.hp==1
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,101)
  w.advance(millisecondsToTicks(300))
  doAssert ally.hp==141
  w.physical(101,9999)
  doAssert ally.hp==1
  w.advance(ticks(5))
  doAssert ally.veil.graveTicks==0
  w.physical(101,100)
  doAssert ally.hp<=0
  let c=fixture()
  c.footmen= @[Footman(id:1000,team:RedTeam,hp:20)]
  doAssert not c.applyCastTarget(100,SecondaryAbility.ord.int32,1000)
  doAssert not c.applyCastTarget(100,SecondaryAbility.ord.int32,105)

echo "Checking healing chain, mandatory caster heal, overlapping physical bursts and creep cap"
block:
  let w=fixture()
  w.footmen= @[Footman(id:1000,team:RedTeam,hp:20,
    position:WorldPoint(z:referenceDistance(100)))]
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,101)
  w.advance(millisecondsToTicks(300))
  doAssert w.heroes[0].hp==1140
  doAssert w.heroes[1].hp==240 and w.heroes[2].hp==240
  doAssert w.footmen[0].hp==160
  doAssert w.heroes[3].hp==10000-4*140
  doAssert w.heroes[4].hp==10000
  doAssert w.heroes[0].mana==9890

block:
  let w=fixture()
  # An immune secondary recipient is still healed by the script, and the
  # physical burst can damage immune enemies. Initial targeting remains native.
  w.heroes[2].grove.repelTicks=ticks(10)
  w.heroes[3].grove.repelTicks=ticks(10)
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,101)
  w.advance(millisecondsToTicks(300))
  doAssert w.heroes[2].hp==240 and w.heroes[3].hp==9580

block:
  let w=fixture()
  w.heroes[1].position.z=referenceDistance(400)
  w.heroes[2].position.z=referenceDistance(900)
  w.heroes[3].position.z=referenceDistance(3000)
  # Bounce reaches a second visible hero exactly 500 from the first, even
  # though that second hero is beyond 500 from the caster.
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,101)
  w.advance(millisecondsToTicks(300))
  doAssert w.heroes[2].hp==240

block:
  let w=fixture()
  w.heroes[0].hp=w.heroes[0].maxHp
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,101)
  w.advance(millisecondsToTicks(300))
  doAssert w.heroes[0].hp==w.heroes[0].maxHp
  doAssert w.heroes[3].hp==9580 # Full-health caster still emits its own burst.

echo "Checking fixed armor cohort, immediate first point, ramp, expiry and negative armor"
for rank in 1'i32 .. 3:
  let w=fixture()
  w.heroes[0].abilityLevels[UltimateAbility]=rank
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  doAssert w.heroes[1].veil.loomArmor==100
  doAssert w.heroes[3].veil.loomArmor == -100
  doAssert w.heroes[4].veil.loomArmor == -552
  let before=w.heroes[1].hp
  w.physical(101,100)
  doAssert w.heroes[1].hp==before-71
  # A self-owned test projectile can still exercise the shared physical path.
  let enemyBefore=w.heroes[3].hp
  w.physical(105,100)
  doAssert w.heroes[3].hp==enemyBefore-78
  w.heroes[3].position.z=referenceDistance(3000)
  w.heroes[4].position.z=referenceDistance(100)
  w.advance(millisecondsToTicks(1000))
  doAssert w.heroes[3].veil.loomArmor == -200
  doAssert w.heroes[4].veil.loomArmor == -552
  w.heroes[0].hp=0;w.heroes[0].state=Dying
  w.advance(ticks(6+6*rank))
  doAssert w.heroes[1].veil.loomArmor==0 and w.heroes[3].veil.loomArmor==0

doAssert negativeArmorScale(-100) in 1059999000'i64 .. 1060001000'i64
doAssert negativeArmorScale(-1000) in 1461383000'i64 .. 1461387000'i64

echo "Checking real combat publication, clone hashes and timed area vision"
block:
  let game=newGame(generateMap(61),100000,10,false,ReplayData(),drafting=false)
  let w=game.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
  for building in w.buildings.mitems:building.hp=0
  let h=w.heroes[0]
  h.class=Warlock;h.level=25;h.abilityLevels=[4'i32,4,4,3]
  h.refreshHeroStats();h.hp=1000;h.mana=10000;h.maxMana=10000
  h.state=Marching;h.spellsReady=false
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  let ally=w.heroes[1]
  ally.class=Berserker;ally.hp=10;ally.maxHp=1000;ally.state=Marching
  var point=h.position;point.z+=referenceDistance(100);ally.place(point)
  let enemy=w.heroes[5]
  enemy.class=Berserker;enemy.veil.loomArmor= -552;enemy.hp=10000;enemy.maxHp=10000;enemy.state=Marching
  enemy.place(point)
  w.applyControl(enemy.id,StunControl,ticks(100))
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255
  doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,ally.id)
  for i in 0 ..< ticks(1):game.tickWorld(nil)
  w.physical(ally.id,9999)
  game.tickWorld(nil)
  doAssert ally.hp==1 and ally.veil.graveTicks>0
  doAssert w.applyCastTarget(h.id,PassiveAbility.ord.int32,ally.id)
  for i in 0 ..< ticks(1):game.tickWorld(nil)
  doAssert ally.hp>1 and enemy.hp<10000
  let snapshot=w.clone()
  let hash=game.stateHash()
  inc h.veil.graveTicks
  doAssert game.stateHash()!=hash
  w.restore(snapshot)
  doAssert game.stateHash()==hash
  for hero in w.heroes:hero.hp=0;hero.state=Dying
  for fort in w.forts.mitems:fort.hp=0
  w.casts.setLen(0)
  w.rebuildVision()
  doAssert not w.visible(RedTeam,point)
  w.casts.add SpellCast(ability:VoidPortal,heroId:h.id,level:3,released:true,
    position:point,effectStarted:w.tick,ends:w.tick+1000)
  w.rebuildVision()
  doAssert w.visible(RedTeam,point)
  w.tick+=ticks(5)
  w.rebuildVision()
  doAssert not w.visible(RedTeam,point)

echo "Checking fractional current-life priority and full creep healing"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=rank
  w.heroes[1].position=WorldPoint(z:referenceDistance(5000))
  w.heroes[2].position=WorldPoint(z:referenceDistance(5000))
  let count=int(AetherSiphon.abilitySpec(rank).extraTargets)+1
  for i in 0 ..< count:
    w.footmen.add Footman(id:1000+i.int32,team:RedTeam,hp:FootmanHp-10,
      damageRemainder:(i.int32+1)*1000,position:WorldPoint(z:referenceDistance(100)))
  let snapshot=w.clone()
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300))
  doAssert w.footmen[0].hp==FootmanHp-10 and w.footmen[0].damageRemainder==1000
  for i in 1 ..< count:
    doAssert w.footmen[i].hp==w.footmen[i].unitMaxHp
    doAssert w.footmen[i].damageRemainder==0
  let hash=Game(world:w).stateHash()
  w.restore(snapshot)
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300))
  doAssert Game(world:w).stateHash()==hash
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=1
  w.heroes[1].hp=w.heroes[1].maxHp
  w.heroes[1].damageRemainder=1 # 999.9999: injured despite displaying 1000.
  w.heroes[2].position=WorldPoint(z:referenceDistance(5000))
  for i in 0 .. 3:
    w.footmen.add Footman(id:50+i.int32,team:RedTeam,hp:30,
      position:WorldPoint(z:referenceDistance(100)))
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300))
  doAssert w.heroes[1].damageRemainder==0 # Injured hero takes priority over creeps.
  doAssert w.footmen[0].hp==110 and w.footmen[1].hp==110
  doAssert w.footmen[2].hp==30 and w.footmen[3].hp==30
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=1
  w.heroes[1].position=WorldPoint(z:referenceDistance(5000))
  w.heroes[2].position=WorldPoint(z:referenceDistance(5000))
  for i in 0 .. 3:
    w.footmen.add Footman(id:1000+i.int32,team:RedTeam,hp:50,
      damageRemainder:5000,position:WorldPoint(z:referenceDistance(100)))
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300))
  for i in 0 .. 2:doAssert w.footmen[i].hp==130 and w.footmen[i].damageRemainder==5000
  doAssert w.footmen[3].hp==50 # Exact real-life ties retain stable ID ordering.

block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=1
  w.heroes[1].damageRemainder=1000
  w.heroes[2].damageRemainder=5000
  for sample in [(103'i32,7000'i32),(104'i32,9000'i32)]:
    w.heroes.add Hero(id:sample[0],class:Ranger,team:RedTeam,level:1,
      hp:100,maxHp:1000,damageRemainder:sample[1],
      position:WorldPoint(z:referenceDistance(100)))
  w.stats=newCombatStats(w.heroes.len)
  for i,hero in w.heroes:w.stats.teams[i]=hero.team.ord
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300))
  doAssert w.heroes[1].hp==100 and w.heroes[1].damageRemainder==1000
  for i in [2,5,6]:doAssert w.heroes[i].hp==180
  doAssert w.heroes[2].damageRemainder==5000
  doAssert w.heroes[5].damageRemainder==7000 and w.heroes[6].damageRemainder==9000

echo "Checking independent late poison carrier and completed timer at every rank"
for rank in 1'i32 .. 4:
  let w=fixture()
  let enemy=w.heroes[3]
  w.heroes[0].abilityLevels[PrimaryAbility]=rank
  w.heroes[0].position=WorldPoint(x:referenceDistance(-7500),z:referenceDistance(-7500))
  enemy.position=WorldPoint(x:referenceDistance(-7400),z:referenceDistance(-7500))
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,enemy.id)
  w.advance(millisecondsToTicks(300))
  doAssert w.casts.len==1 and not w.casts[0].carrierHit
  enemy.position=WorldPoint(x:referenceDistance(7500),z:referenceDistance(7500))
  let delay=if rank==1:0 elif rank==2:1 else:2
  w.advance(ticks(8+delay))
  doAssert w.casts.len==1 and not w.casts[0].resolved
  doAssert not w.casts[0].carrierHit
  doAssert enemy.hp==10000-8*8*rank
  doAssert w.casts[0].periodicDone
  let completedHash=Game(world:w).stateHash()
  w.casts[0].periodicDone=false
  doAssert Game(world:w).stateHash()!=completedHash
  w.casts[0].periodicDone=true
  let snapshot=w.clone()
  w.heroes[0].abilityLevels[PrimaryAbility]=4
  w.advance(ticks(1))
  doAssert enemy.hp==10000-8*8*rank
  var arrivalSteps=0'i32
  while not w.casts[0].carrierHit and arrivalSteps<ticks(20):
    w.advance(1)
    inc arrivalSteps
  doAssert w.casts[0].carrierHit and w.casts[0].resolved
  doAssert enemy.controls[StunControl].ends>w.tick
  doAssert enemy.hp==10000-8*8*rank
  let hash=Game(world:w).stateHash()
  w.restore(snapshot)
  w.heroes[0].abilityLevels[PrimaryAbility]=4
  w.advance(ticks(1)+arrivalSteps)
  doAssert Game(world:w).stateHash()==hash

echo "Checking wave patient count and armor duration capture release rank"
for rank in 2'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  h.level=7;h.abilityLevels=[0'i32,0,rank-1,0]
  for i in 0 .. 5:
    w.footmen.add Footman(id:1000+i.int32,team:RedTeam,hp:10,
      position:WorldPoint(z:referenceDistance(100)))
  doAssert w.applyCastTarget(h.id,PassiveAbility.ord.int32,101)
  w.advance(millisecondsToTicks(150))
  let pending=w.clone()
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(millisecondsToTicks(150)-1)
  doAssert h.hp==1000 and w.heroes[3].hp==10000
  w.advance(1)
  let heal=60+20*rank
  let others=2+rank
  doAssert h.hp==1000+heal
  doAssert w.heroes[1].hp==100+heal and w.heroes[2].hp==100+heal
  var healed=0
  for creep in w.footmen:
    if creep.hp>10:
      inc healed
      doAssert creep.hp==10+heal
  doAssert healed==others-2
  doAssert w.heroes[3].hp==10000-heal*(others+1)
  doAssert w.heroes[4].hp==10000
  if rank<4:doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(1)
  doAssert w.heroes[3].hp==10000-heal*(others+1)
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  if rank<4:doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(1)
  doAssert Game(world:w).stateHash()==hash
for rank in 2'i32 .. 3:
  let w=fixture()
  let h=w.heroes[0]
  h.level=16;h.abilityLevels=[0'i32,0,0,rank-1]
  doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,105)
  w.advance(millisecondsToTicks(150))
  let pending=w.clone()
  doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  doAssert w.casts[0].level==rank
  if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  w.heroes[3].position.z=referenceDistance(3000)
  w.heroes[4].position.z=referenceDistance(100)
  let duration=ticks(6+6*rank)
  w.advance(duration-1)
  doAssert w.heroes[1].veil.loomArmor>0 and w.heroes[3].veil.loomArmor<0
  doAssert w.heroes[4].veil.loomArmor== -552 # Later entrants stay outside the cohort.
  w.advance(1)
  doAssert w.heroes[1].veil.loomArmor==0 and w.heroes[3].veil.loomArmor==0
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  w.heroes[3].position.z=referenceDistance(3000)
  w.heroes[4].position.z=referenceDistance(100)
  w.advance(duration)
  doAssert Game(world:w).stateHash()==hash

echo "Checking Venom Thread launches from the displaced release position"
for rank in 1'i32 .. 4:
  for offset in [-100'i32,200]:
    let w=fixture()
    let h=w.heroes[0]
    let enemy=w.heroes[3]
    h.abilityLevels[PrimaryAbility]=rank
    enemy.position=WorldPoint(x:referenceDistance(400))
    doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,enemy.id)
    w.advance(millisecondsToTicks(150))
    h.position=WorldPoint(x:referenceDistance(offset))
    let snapshot=w.clone()
    let mana=h.mana
    w.advance(millisecondsToTicks(300)-millisecondsToTicks(150)-1)
    doAssert not w.casts[0].released and h.mana==mana
    w.advance(1)
    let released=w.tick
    doAssert w.casts[0].released and w.casts[0].origin==h.position
    doAssert w.casts[0].position.x==h.position.x+referenceStep(1300)
    doAssert enemy.veil.slowPercent==33 and enemy.hp==10000
    doAssert h.mana==mana-MothHex.abilitySpec(rank).manaCost
    let distance=referenceDistance(400-offset)
    let travel=(distance+referenceStep(1300)-1) div referenceStep(1300)
    w.advance(travel-2)
    doAssert not w.casts[0].carrierHit
    w.advance(1)
    doAssert w.casts[0].carrierHit and not w.casts[0].periodicDone
    doAssert enemy.controls[StunControl].ends>w.tick
    doAssert enemy.hp==10000 # No poison pulse before the release-based second.
    let hash=Game(world:w).stateHash()
    w.restore(snapshot)
    w.advance(millisecondsToTicks(300)-millisecondsToTicks(150)+travel-1)
    doAssert Game(world:w).stateHash()==hash
    let restoredEnemy=w.heroes[3]
    w.advance(released+millisecondsToTicks(1000)-w.tick)
    doAssert restoredEnemy.hp==(if rank==1:9992'i32 else:10000'i32)

proc releaseLoom(w:World,caster,rank:int32,point=WorldPoint()) =
  w.casts.add SpellCast(ability:VoidPortal,heroId:caster,level:rank,released:true,
    position:point,effectStarted:w.tick,ends:w.tick+ticks(30))
  w.advanceSpells()

echo "Checking opposing Loom helpers combine and cleanup removes both signs"
for rank in 1'i32 .. 3:
  let w=fixture()
  w.releaseLoom(100,rank)
  doAssert w.heroes[1].veil.loomArmor==100 and w.heroes[3].veil.loomArmor== -100
  w.releaseLoom(105,rank)
  doAssert w.heroes[1].veil.loomArmor==0 and w.heroes[3].veil.loomArmor==0
  let pending=w.clone()
  let changed=w.clone()
  changed.heroes[1].veil.loomPositive+=100
  changed.heroes[1].veil.loomNegative-=100
  doAssert changed.heroes[1].veil.loomArmor==0
  doAssert Game(world:changed).stateHash()!=Game(world:pending).stateHash()
  w.advance(millisecondsToTicks(2000))
  doAssert w.heroes[1].veil.loomArmor==0 and w.heroes[3].veil.loomArmor==0
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  w.advance(millisecondsToTicks(2000))
  doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  w.releaseLoom(100,3)
  w.advance(millisecondsToTicks(2000))
  doAssert w.heroes[1].veil.loomArmor==300
  w.releaseLoom(105,1)
  doAssert w.heroes[1].veil.loomArmor==200 and w.heroes[3].veil.loomArmor== -200
  w.advance(millisecondsToTicks(12000))
  doAssert w.heroes[1].veil.loomArmor==0 and w.heroes[3].veil.loomArmor==0
  w.advance(ticks(1))
  doAssert w.heroes[1].veil.loomArmor==0 and w.heroes[3].veil.loomArmor==0
  # NH4 only changes an existing helper's level; it cannot re-add one removed
  # by the other cast's NF4 cleanup.

echo "Checking corpse grace cleanup, revived helpers and delayed removal of fresh helpers"
for rank in 1'i32 .. 3:
  let w=fixture()
  w.releaseLoom(100,rank)
  w.advance(millisecondsToTicks(2000))
  w.heroes[1].hp=0;w.heroes[1].state=Dying
  w.advance(ticks(6+6*rank)-millisecondsToTicks(2000))
  doAssert w.heroes[1].veil.loomPositive==300
  doAssert w.loomRemovals.len==1
  let deadline=w.loomRemovals[0].ends
  doAssert deadline==w.tick+millisecondsToTicks(5100)
  let corpse=w.clone()
  let corpseHash=Game(world:w).stateHash()
  inc w.loomRemovals[0].ends
  doAssert Game(world:w).stateHash()!=corpseHash
  w.restore(corpse)
  w.heroes[1].hp=100;w.heroes[1].state=Marching
  w.advance(millisecondsToTicks(1000))
  doAssert w.heroes[1].veil.loomArmor==300
  w.releaseLoom(105,3)
  doAssert w.heroes[1].veil.loomArmor==200
  w.advance(deadline-w.tick-1)
  doAssert w.heroes[1].veil.loomPositive==300 and w.heroes[1].veil.loomNegative<0
  w.advance(1)
  doAssert w.loomRemovals.len==0 and w.heroes[1].veil.loomArmor==0
  w.advance(ticks(1))
  doAssert w.heroes[1].veil.loomArmor==0
  let hash=Game(world:w).stateHash()
  w.restore(corpse)
  w.heroes[1].hp=100;w.heroes[1].state=Marching
  w.advance(millisecondsToTicks(1000))
  w.releaseLoom(105,3)
  w.advance(deadline-w.tick+ticks(1))
  doAssert Game(world:w).stateHash()==hash

block:
  let g=newGame(generateMap(61),100000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.spawnTimerTicks=100000;w.heroTurnTicks=100000;w.preparationTicks=PreparationTicks
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
  for building in w.buildings.mitems:building.hp=0
  let caster=w.heroes[0]
  let target=w.heroes[1]
  caster.class=Warlock;caster.hp=caster.maxHp;caster.state=Marching
  target.hp=100;target.state=Marching;target.gold=100000
  target.place(caster.position)
  w.releaseLoom(caster.id,3,caster.position)
  doAssert target.veil.loomArmor==100
  target.veil.graveTicks=ticks(5)
  w.casts.add SpellCast(ability:SeveringVerdict,heroId:w.heroes[5].id,
    targetId:target.id,level:1,released:true,ends:w.tick+ticks(1))
  w.advanceSpells()
  doAssert target.hp<=0 and target.veil.graveTicks==0
  doAssert target.veil.loomArmor==100 # AIde helpers are not execution-stripped buffs.
  g.tickWorld(nil)
  doAssert target.state==Dying and target.veil.loomPositive==100
  let corpse=w.clone()
  doAssert w.applyBuyback(target.id)
  doAssert w.heroes[1].veil.loomArmor==100
  let hash=g.stateHash()
  w.restore(corpse)
  doAssert w.applyBuyback(w.heroes[1].id)
  doAssert g.stateHash()==hash

echo "Veilbinder checks passed"
