## Source-traced 6.78c assassin: homing pure damage, blink, evasion, attack crit.
import polyworld/[bodies,metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(tick:1,stats:newCombatStats(3),rng:initRng(61),heroes: @[
    Hero(id:100,class:DemonHunter,team:RedTeam,level:1,hp:530,maxHp:530,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:101,class:Berserker, veil:VeilStatus(loomArmor: -552),team:RedTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(100))),
    Hero(id:105,class:Berserker, veil:VeilStatus(loomArmor: -552),team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(400)))])
  for i,hero in result.heroes:result.stats.teams[i]=hero.team.ord
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems:cell=255

proc advance(w:World,count:int32) =
  for i in 0 ..< count:
    inc w.tick
    for hero in w.heroes:
      var unit=hero
      w.tickGroveStatus(unit)
    for creep in w.footmen.mitems:w.tickGroveStatus(creep)
    w.updateNightMechanics()
    w.advanceSpells()
    w.advanceTowerShots()

proc physical(w:World,source,target:int32,damage=100'i32,rime=0'i32,stun=0'i32) =
  var point=w.heroes[w.heroIndex(target)].position
  point.y+=WorldScale
  w.towerShots.add TowerShot(sourceId:source,targetId:target,team:RedTeam,
    damage:damage,rimeRank:rime,vitalStun:stun,position:point,started:w.tick-1)
  w.advanceTowerShots()

echo "Checking reference attributes, ability ranks and level gates"
doAssert DemonHunter.heroSpec.name=="Nightveil"
doAssert DemonHunter.heroMaxHp(1)==530 and DemonHunter.heroMaxHp(25)==1366
doAssert DemonHunter.heroMaxMana(1)==169 and DemonHunter.heroMaxMana(25)==481
doAssert DemonHunter.heroDamage(1)==47 and DemonHunter.heroDamage(25)==122
doAssert DemonHunter.heroArmorHundredths(1)==422
doAssert DemonHunter.heroMovePerTick(25)==referenceStep(310)
doAssert DemonHunter.heroAttackRange==referenceDistance(128)
doAssert DemonHunter.heroSpec.reference.turnRateHundredths==40
for rank in 1'i32 .. 4:
  let q=VoidBlade.abilitySpec(rank)
  let w=GaleSlash.abilitySpec(rank)
  let e=ShadowCloak.abilitySpec(rank)
  doAssert q.damage==50*rank and q.manaCost==35-5*rank
  doAssert q.damageKind==PureDamage and q.cooldownTicks==ticks(8)
  doAssert q.durationTicks==ticks(rank) and q.slowPercent==50
  doAssert q.range==referenceDistance(1200) and q.projectileSpeed==referenceStep(1200)
  doAssert w.range==referenceDistance(1000) and w.cooldownTicks==ticks(17-3*rank)
  doAssert w.manaCost==50 and w.durationTicks==ticks(3) and w.bonusPercent==100
  doAssert e.passive and e.bonusPercent==[20'i32,25,30,40][rank-1]
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==2*rank-1
for rank in 1'i32 .. 3:
  let r=ShadowComet.abilitySpec(rank)
  doAssert r.passive and r.bonusPercent==150+100*rank and r.procPercent==15
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)

echo "Checking pure dagger damage, half hero damage, slow, timer and rank snapshot"
for rank in 1'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[2]
  h.abilityLevels[PrimaryAbility]=rank
  h.night.critFailures=100 # Dagger must not consume an attack critical roll.
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  doAssert enemy.hp==10000 # First scripted movement is on the next 30ms callback.
  h.abilityLevels[PrimaryAbility]=4
  h.hp=0;h.state=Dying
  enemy.position.z+=referenceDistance(100)
  w.advance(ticks(1))
  doAssert enemy.hp==10000-25*rank
  doAssert h.night.critFailures==100
  doAssert enemy.night.slowTicks>0
  doAssert enemy.heroMoveSpeed==Berserker.heroMovePerTick(1) div 2
  w.advance(ticks(rank))
  doAssert enemy.night.slowTicks==0

block:
  let w=fixture()
  w.footmen= @[Footman(id:1000,team:BlueTeam,hp:1000,
    position:WorldPoint(z:referenceDistance(300)))]
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,1000)
  w.advance(ticks(1))
  doAssert w.footmen[0].hp==800 and w.footmen[0].night.slowTicks>0

block:
  let w=fixture()
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  w.heroes[2].grove.repelTicks=ticks(10)
  w.advance(ticks(1))
  doAssert w.heroes[2].hp==10000 and w.heroes[2].night.slowTicks==0

block:
  let w=fixture()
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,105)
  w.heroes[2].hp=0;w.heroes[2].state=Dying
  w.advance(ticks(1))
  doAssert w.heroes[0].mana==10000 # Invalid before release: no cost.

echo "Checking skill upgrades during windup are captured once at shard launch"
for learnedRank in 2'i32 .. 4:
  for creep in [false,true]:
    let w=fixture()
    let h=w.heroes[0]
    h.level=7
    h.abilityLevels=[learnedRank-1,0,0,0]
    let target=if creep:1000'i32 else:105'i32
    if creep:
      w.footmen= @[Footman(id:target,team:BlueTeam,hp:10000,
        position:WorldPoint(z:referenceDistance(400)))]
    doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,target)
    w.advance(millisecondsToTicks(150))
    let pending=w.clone()
    doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    doAssert h.abilityLevels[PrimaryAbility]==learnedRank
    w.advance(millisecondsToTicks(150))
    doAssert w.casts[0].level==learnedRank
    if learnedRank<4:
      doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    # Later training cannot upgrade an already flying shard.
    w.advance(10)
    if creep:doAssert w.footmen[0].hp==10000
    else:doAssert w.heroes[2].hp==10000
    w.advance(1)
    if creep:
      doAssert w.footmen[0].hp==10000-50*learnedRank
      doAssert w.footmen[0].night.slowTicks==ticks(learnedRank)
    else:
      doAssert w.heroes[2].hp==10000-25*learnedRank
      doAssert w.heroes[2].night.slowTicks==ticks(learnedRank)
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(millisecondsToTicks(150))
    if learnedRank<4:doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(11)
    doAssert Game(world:w).stateHash()==hash

echo "Checking displaced windup launches the shard from the release position"
for rank in 1'i32 .. 4:
  for displacement in [300'i32,-400'i32]:
    let w=fixture()
    let h=w.heroes[0]
    let enemy=w.heroes[2]
    h.abilityLevels[PrimaryAbility]=rank
    doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,enemy.id)
    w.advance(millisecondsToTicks(150))
    # External displacement preserves the spell order and its cast serial.
    h.position.z=referenceDistance(displacement)
    let releasePoint=h.position
    let pending=w.clone()
    w.advance(millisecondsToTicks(150))
    doAssert w.casts.len==1 and w.casts[0].released
    doAssert w.casts[0].origin==releasePoint and w.casts[0].position==releasePoint
    doAssert enemy.hp==10000
    # Subsequent caster movement cannot drag the already launched projectile.
    h.position.z=referenceDistance(-1000)
    let travel=if displacement==300:2'i32 else:22'i32
    w.advance(travel-1)
    doAssert enemy.hp==10000
    w.advance(1)
    doAssert enemy.hp==10000-25*rank and enemy.night.slowTicks==ticks(rank)
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    w.advance(millisecondsToTicks(150))
    w.heroes[0].position.z=referenceDistance(-1000)
    w.advance(travel)
    doAssert Game(world:w).stateHash()==hash

# Build navigation before exercising place/body binding and real attack planning.
let arena=generateMap(54)
echo "Checking allied/enemy blink, exact destination, haste and expiry"
for target in [101'i32,105'i32]:
  let w=fixture()
  let h=w.heroes[0]
  let normal=w.heroAttackTicks(h)
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,target)
  w.advance(millisecondsToTicks(300))
  doAssert h.position==w.heroes[w.heroIndex(target)].position
  doAssert h.body.pos.x==worldToTiles(h.position.x,WorldScale)
  doAssert h.body.pos.y==worldToTiles(h.position.z,WorldScale)
  doAssert not h.hasMoveTarget and h.movePath.len==0
  if target==105:
    doAssert h.attackObjectId==105 and h.night.blinkTicks==ticks(3)
    doAssert w.heroAttackTicks(h)<normal
    w.heroes[2].hp=0
    w.advance(1)
    doAssert h.night.blinkTicks==0
  else:
    doAssert h.attackObjectId==0 and h.night.blinkTicks==0
    doAssert w.heroAttackTicks(h)==normal

block:
  let w=fixture()
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300)+ticks(3))
  doAssert w.heroes[0].night.blinkTicks==0

echo "Checking native-style progressive chance, cloned counters and nominal rates"
for rank in 1'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[PassiveAbility]=rank
  var procs=0
  for i in 0 ..< 100000:
    if w.rollNightEvade(h):inc procs
  let expected=[20000,25000,30000,40000][rank-1]
  doAssert abs(procs-expected)<600
block:
  let w=fixture()
  var procs=0
  for i in 0 ..< 100000:
    if w.rollNightCrit(w.heroes[0]):inc procs
  doAssert procs in 14500 .. 15500
  let c=w.clone()
  for i in 0 ..< 500:
    doAssert w.rollNightCrit(w.heroes[0])==c.rollNightCrit(c.heroes[0])
    doAssert w.rollNightEvade(w.heroes[0])==c.rollNightEvade(c.heroes[0])

echo "Checking evasion blocks weapon on-hit effects, not spells or never-miss bolts"
block:
  let w=fixture()
  let h=w.heroes[0]
  h.night.evadeFailures=100
  w.physical(105,100,rime=4)
  doAssert h.hp==530 and h.ranger.slowTicks==0
  doAssert h.night.evadeFailures==0
  h.night.evadeFailures=100
  w.physical(105,100,stun=millisecondsToTicks(250))
  doAssert h.hp<530 and h.controls[StunControl].ends>w.tick
  doAssert h.night.evadeFailures==100 # Source A03S NeverMiss=1.
  let before=h.hp
  w.casts.add SpellCast(ability:VoidBlade,level:4,heroId:105,targetId:100,
    released:true,position:h.position,effectStarted:w.tick-1,ends:w.tick+10)
  w.advanceSpells()
  doAssert h.hp==before-100 and h.night.evadeFailures==100

echo "Checking Blur range, 100ms sampling, 1.6s transitions and targetability"
block:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[2]
  enemy.position.z=referenceDistance(1626)
  doAssert not h.hiddenOnMinimap
  w.advance(3)
  doAssert not h.hiddenOnMinimap
  w.advance(1)
  doAssert h.hiddenOnMinimap
  enemy.position.z=referenceDistance(1625)
  w.advance(49)
  doAssert h.hiddenOnMinimap
  w.advance(5)
  doAssert not h.hiddenOnMinimap
  enemy.position.z=referenceDistance(1626)
  w.advance(49)
  doAssert not h.hiddenOnMinimap
  w.advance(5)
  doAssert h.hiddenOnMinimap
  # The learned timer keeps counting during death, then evaluates after revival.
  h.hp=0;h.state=Dying
  enemy.position.z=referenceDistance(100)
  w.advance(ticks(2))
  doAssert h.hiddenOnMinimap
  h.hp=530;h.state=Marching
  w.advance(4)
  doAssert not h.hiddenOnMinimap
  # Concealment only controls enemy minimap presentation, not attack targeting.
  doAssert w.applyAttackTarget(105,100)

echo "Checking real tick critical fractions, haste attack starts, retarget and replay hash"
proc gameFixture():Game =
  result=newGame(arena,100000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
  for building in w.buildings.mitems:building.hp=0
  let h=w.heroes[0]
  h.class=DemonHunter;h.level=1;h.abilityLevels=[4'i32,4,0,1]
  h.refreshHeroStats();h.hp=h.maxHp;h.state=Marching
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  let e=w.heroes[5]
  e.class=Berserker;e.veil.loomArmor= -552;e.hp=10000;e.maxHp=10000;e.state=Marching
  var point=h.position;point.z+=referenceDistance(100);e.place(point)
  w.applyControl(e.id,StunControl,ticks(100))
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255

block:
  let g=gameFixture()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  h.night.critFailures=100
  doAssert w.applyAttackTarget(h.id,e.id)
  for i in 0 ..< 20:
    g.tickWorld(nil)
    if e.hp<10000:break
  doAssert e.hp in [9880'i32,9883,9885] # (46..48)*2.5.
  doAssert e.damageRemainder==(if e.hp==9883:5000'i32 else:0'i32)
  doAssert h.night.critFailures==0
  let old=g.stateHash()
  let c=w.clone()
  inc h.night.evadeFailures
  doAssert g.stateHash()!=old
  w.restore(c)
  doAssert g.stateHash()==old

block:
  let g=gameFixture()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  h.night.blinkTicks=ticks(20);h.night.blinkTarget=e.id
  doAssert w.applyAttackTarget(h.id,e.id)
  for start in 1'i32 .. 4:
    h.swingTicks= -1;h.damageLanded=false
    g.tickWorld(nil)
    doAssert h.night.attackStarts==start
    doAssert (h.night.blinkTicks>0)==(start<4)
  # A different, living target ends the buff at its first attack start.
  let other=w.heroes[6]
  other.class=Berserker;other.hp=10000;other.maxHp=10000;other.state=Marching
  other.place(e.position)
  w.applyControl(other.id,StunControl,ticks(100))
  h.night.blinkTicks=ticks(3);h.night.blinkTarget=e.id
  h.swingTicks= -1
  doAssert w.applyAttackTarget(h.id,other.id)
  g.tickWorld(nil)
  doAssert h.night.blinkTicks==0

echo "Checking a queued evaded primary attack does not trigger cleave"
block:
  let g=gameFixture()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  let splash=w.heroes[6]
  h.class=VanguardKnight;h.abilityLevels=[0'i32,4,0,0]
  h.refreshHeroStats();h.hp=h.maxHp
  e.class=DemonHunter;e.abilityLevels=[0'i32,0,4,0]
  e.night.evadeFailures=100
  splash.class=Berserker;splash.veil.loomArmor= -552;splash.hp=10000;splash.maxHp=10000;splash.state=Marching
  var point=e.position;point.z+=referenceDistance(80);splash.place(point)
  w.applyControl(splash.id,StunControl,ticks(100))
  doAssert w.applyAttackTarget(h.id,e.id)
  for i in 0 ..< 30:
    g.tickWorld(nil)
    if e.night.evadeFailures==0:break
  doAssert e.night.evadeFailures==0
  doAssert e.hp==10000 and splash.hp==10000
  # A subsequent guaranteed landed attack still produces the original cleave.
  e.abilityLevels[PassiveAbility]=0
  h.swingTicks= -1;h.damageLanded=false
  for i in 0 ..< 30:
    g.tickWorld(nil)
    if e.hp<10000:break
  doAssert e.hp<10000 and splash.hp<10000

echo "Checking target death ends blink haste before polling or immediate revival"
for rank in 1'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[2]
  h.abilityLevels[SecondaryAbility]=rank
  doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,enemy.id)
  w.advance(millisecondsToTicks(300))
  doAssert h.night.blinkTicks>0
  let unrelated=w.heroes[1]
  unrelated.class=DemonHunter
  unrelated.night.blinkTicks=ticks(3);unrelated.night.blinkTarget=h.id
  let pending=w.clone()
  # An already-arrived weapon kills without advancing the polling clock.
  w.physical(10,enemy.id,20000)
  doAssert enemy.hp<=0 and h.night.blinkTicks==0
  doAssert unrelated.night.blinkTicks==ticks(3)
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  w.physical(10,enemy.id,20000)
  doAssert Game(world:w).stateHash()==hash

block:
  let g=gameFixture()
  let w=g.world
  let h=w.heroes[0]
  let enemy=w.heroes[5]
  h.night.blinkTicks=ticks(3);h.night.blinkTarget=enemy.id
  enemy.hp=1;enemy.gold=100000
  # Collected damage resolves after updateNightMechanics in the real tick.
  w.towerShots.add TowerShot(sourceId:10,targetId:enemy.id,team:RedTeam,
    damage:100,position:WorldPoint(x:enemy.position.x,y:enemy.position.y+WorldScale,
      z:enemy.position.z),started:w.tick-1)
  let pending=w.clone()
  g.tickWorld(nil)
  doAssert enemy.state==Dying and h.night.blinkTicks==0
  doAssert w.applyBuyback(enemy.id)
  doAssert h.night.blinkTicks==0
  let hash=g.stateHash()
  w.restore(pending)
  g.tickWorld(nil)
  doAssert w.applyBuyback(enemy.id)
  doAssert g.stateHash()==hash

for sacrifice in [false,true]:
  let w=fixture()
  let h=w.heroes[0]
  let regent=w.heroes[2]
  regent.class=FrostRegent;regent.abilityLevels=[0'i32,0,4,0]
  regent.mana=10000;regent.maxMana=20000
  w.footmen= @[Footman(id:1000,team:BlueTeam,hp:100,
    position:WorldPoint(z:referenceDistance(200)))]
  h.night.blinkTicks=ticks(3);h.night.blinkTarget=1000
  let pending=w.clone()
  proc finish(w:World) =
    if sacrifice:
      doAssert w.applyCastTarget(105,PassiveAbility.ord.int32,1000)
      w.advance(millisecondsToTicks(400)-1)
      doAssert w.heroes[0].night.blinkTicks>0
      w.advance(1) # Soul Tithe kills directly rather than applying damage.
    else:
      w.towerShots.add TowerShot(sourceId:10,targetId:1000,team:RedTeam,
        damage:200,position:WorldPoint(z:referenceDistance(200),y:WorldScale),started:w.tick-1)
      w.advanceTowerShots()
    doAssert w.footmen[0].hp<=0 and w.heroes[0].night.blinkTicks==0
  finish(w)
  let hash=Game(world:w).stateHash()
  w.restore(pending);finish(w)
  doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  let h=w.heroes[0]
  h.night.blinkTicks=ticks(3);h.night.blinkTarget=105
  h.abilityLevels[PassiveAbility]=0 # Isolate death notification from evasion.
  w.physical(10,h.id,20000)
  doAssert h.hp<=0 and h.night.blinkTicks==0

for protection in 0 .. 2:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[2]
  let other=w.heroes[1]
  other.class=DemonHunter
  for caster in [h,other]:
    caster.night.blinkTicks=ticks(3);caster.night.blinkTarget=enemy.id
  enemy.hp=10
  case protection
  of 0:enemy.veil.graveTicks=ticks(5)
  of 1:enemy.dusk.reclaimTicks=ticks(5)
  else:enemy.dusk.shellCaster=enemy.id;enemy.dusk.shellRemaining=10000000
  w.physical(10,enemy.id,100)
  doAssert enemy.hp>0
  doAssert h.night.blinkTicks>0 and other.night.blinkTicks>0
  enemy.veil.graveTicks=0;enemy.dusk=DuskStatus()
  w.physical(10,enemy.id,20000)
  doAssert enemy.hp<=0
  doAssert h.night.blinkTicks==0 and other.night.blinkTicks==0

echo "Nightveil tests passed"


echo "Checking Mist Shroud's skill-event clock and sixteenth-sample boundary"
for learnTick in [0'i32,17,200]:
  for nearby in [false,true]:
    let w=fixture()
    let h=w.heroes[0]
    w.phase=Playing;w.tick=learnTick
    h.level=25;h.abilityLevels=[0'i32,0,0,0]
    w.heroes[2].position.z=referenceDistance(if nearby:400 else:2000)
    doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
    w.updateNightMechanics()
    doAssert h.night.blurMilliseconds==0 and h.night.blurSteps==0
    doAssert not h.night.blurReady and not h.hiddenOnMinimap
    let pending=w.clone()
    w.advance(3) # 90ms: no first sample yet.
    doAssert not h.night.blurReady
    w.advance(1) # 120ms: first sample.
    doAssert h.night.blurReady and h.hiddenOnMinimap
    doAssert h.night.blurMilliseconds==20
    w.advance(48) # 1560ms: fifteen samples, not sixteen.
    doAssert h.hiddenOnMinimap
    doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
    w.advance(1) # 1590ms: must still not expose a nearby hero.
    doAssert h.hiddenOnMinimap
    w.advance(1) # 1620ms: sixteenth callback, reading the neighborhood now.
    doAssert h.hiddenOnMinimap==not nearby
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    w.advance(52)
    doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
    w.advance(2)
    doAssert Game(world:w).stateHash()==hash
