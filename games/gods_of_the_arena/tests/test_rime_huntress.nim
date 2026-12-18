## Source-derived ranged attack modifiers, silence, aura and proximity agility.
import polyworld/[metrics,pathing,rngs]
import ../[content,controls,maps,replays,sim]

proc fixture():World =
  result=World(stats:newCombatStats(4),rng:initRng(54),heroes: @[
    Hero(id:100,class:Ranger,team:RedTeam,level:25,hp:3000,maxHp:5000,
      mana:5000,maxMana:5000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:105,class:Berserker, veil:VeilStatus(loomArmor: -552),team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(x:referenceDistance(625))),
    Hero(id:101,class:FrostRegent,team:RedTeam,level:1,hp:5000,maxHp:5000,
      position:WorldPoint(x:referenceDistance(2000))),
    Hero(id:102,class:VanguardKnight,team:RedTeam,level:1,hp:5000,maxHp:5000,
      position:WorldPoint(x:referenceDistance(1000)))])
  for i,hero in result.heroes: result.stats.teams[i]=hero.team.ord
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems: cell=255

proc advance(w:World,count:int32) =
  for i in 0 ..< count:
    inc w.tick
    w.updateRangerMechanics()
    w.advanceSpells()
    w.advanceTowerShots()

proc gameFixture():Game =
  result=newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.camps.setLen(0)
  w.spawnTimerTicks=100000
  w.heroTurnTicks=100000
  for hero in w.heroes:
    hero.hp=0
    hero.state=Dying
    hero.deathTicks= -100000
  for building in w.buildings.mitems: building.hp=0
  let hero=w.heroes[0]
  hero.class=Ranger
  hero.level=1
  hero.abilityLevels=[4'i32,0,0,0]
  hero.refreshHeroStats()
  hero.hp=hero.maxHp
  hero.mana=5000
  hero.maxMana=5000
  hero.state=Marching
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  hero.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  let enemy=w.heroes[5]
  enemy.class=Berserker
  enemy.veil.loomArmor= -552
  enemy.hp=10000
  enemy.maxHp=10000
  enemy.state=Marching
  var point=hero.position
  point.z+=referenceDistance(256)
  enemy.place(point)
  w.applyControl(enemy.id,StunControl,ticks(100))
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems: cell=255

echo "Checking source stats, rank tables and eligibility gates"
doAssert Ranger.heroSpec.name=="Rime Huntress"
doAssert Ranger.heroMaxHp(1)==473 and Ranger.heroMaxHp(25)==1328
doAssert Ranger.heroMaxMana(1)==195 and Ranger.heroMaxMana(25)==624
doAssert Ranger.heroDamage(1)==49 and Ranger.heroDamage(25)==94
doAssert Ranger.heroArmorHundredths(1)==64
doAssert Ranger.heroMovePerTick(25)==referenceStep(300)
doAssert Ranger.heroAttackRange==referenceDistance(625)
doAssert Ranger.heroSpec.reference.nightSight==1700
for rank in 1'i32 .. 4:
  doAssert VerdantArrow.abilitySpec(rank).slowPercent==[11'i32,24,37,60][rank-1]
  doAssert VerdantArrow.abilitySpec(rank).manaCost==12
  doAssert VerdantArrow.abilitySpec(rank).damage==0
  doAssert RicochetDisc.abilitySpec(rank).controlTicks==ticks(rank+2)
  doAssert RicochetDisc.abilitySpec(rank).manaCost==90
  doAssert RicochetDisc.abilitySpec(rank).cooldownTicks==ticks(13)
  doAssert DragonSight.abilitySpec(rank).bonusPercent==12+4*rank
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==rank*2-1
for rank in 1'i32 .. 3:
  doAssert StormEagle.abilitySpec(rank).agilityBonus==20+20*rank
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)

echo "Checking 0.1s proximity updates, unseen enemies, flat aura rounding and recipients"
block:
  let w=fixture()
  let hero=w.heroes[0]
  w.footmen= @[
    Footman(id:1000,kind:RangedCreep,team:RedTeam,hp:60,position:WorldPoint(x:referenceDistance(900))),
    Footman(id:1001,kind:RangedCreep,team:RedTeam,hp:60,position:WorldPoint(x:referenceDistance(900)+1)),
    Footman(id:1002,kind:MeleeCreep,team:RedTeam,hp:60),
    Footman(id:1003,kind:RangedCreep,team:BlueTeam,hp:60)]
  w.advance(3)
  doAssert hero.ranger.bonusAgility==0
  w.advance(1)
  doAssert hero.ranger.bonusAgility==80
  doAssert hero.rangerAgility==15100
  doAssert hero.ranger.auraOutput==42
  doAssert hero.heroAttackDamage==216
  doAssert w.heroes[2].ranger.auraDamage==42 # Global, well beyond the creep radius.
  doAssert w.heroes[3].ranger.auraDamage==0
  doAssert w.footmen[0].ranger.auraDamage==42
  for i in 1 .. 3: doAssert w.footmen[i].ranger.auraDamage==0
  w.heroes[1].position.x=referenceDistance(400)
  for cell in w.teamVisible[RedTeam.ord].mitems: cell=0
  w.advance(3)
  doAssert hero.ranger.bonusAgility==0 # Hidden enemy still suppresses the passive.
  doAssert hero.ranger.auraOutput==20 # 71 * .28 -> 19.88 -> nearest two damage.
  w.heroes[1].position.x=referenceDistance(400)+1
  w.advance(3)
  doAssert hero.ranger.bonusAgility==80
  for cell in w.teamVisible[RedTeam.ord].mitems: cell=255
  hero.attackObjectId=105
  hero.swingTicks=9
  let mana=hero.mana
  doAssert w.applyCastTarget(100,PassiveAbility.ord,100)
  doAssert hero.ranger.creepsDisabled and hero.attackObjectId==105 and hero.swingTicks==9
  doAssert hero.mana==mana and w.casts.len==0
  doAssert w.footmen[0].ranger.auraDamage==0
  doAssert w.heroes[2].ranger.auraDamage==42
  doAssert w.applyCastTarget(100,PrimaryAbility.ord,100)
  doAssert hero.abilityToggled(PrimaryAbility)
  doAssert not w.applyCastTarget(100,UltimateAbility.ord,100)
  doAssert not activatePlayerAbility(w,100,UltimateAbility.ord)

block:
  let w=fixture()
  let hero=w.heroes[0]
  w.advance(4)
  let fast=w.heroAttackTicks(hero)
  hero.ranger.bonusAgility=0
  doAssert w.heroAttackTicks(hero)>fast
  hero.ranger.bonusAgility=80
  inc w.tick
  w.towerShots.add TowerShot(sourceId:105,targetId:100,damage:100,team:BlueTeam,
    position:hero.position,started:w.tick-1)
  w.advanceTowerShots()
  doAssert hero.hp==3000-47 # 18.14 armor with the agility bonus.
  let cadence=w.heroAttackTicks(hero)
  hero.ranger.slowRank=4
  hero.ranger.slowTicks=ticks(7)
  doAssert w.heroAttackTicks(hero)==cadence # Arrows reduce movement only.
  doAssert hero.heroMoveSpeed==referenceStep(300)*40 div 100
  hero.frost.slowTicks=ticks(4)
  hero.dusk.winterMarkRank=4
  hero.dusk.winterMarkTicks=ticks(4)
  doAssert hero.heroMoveSpeed==referenceStep(100)

echo "Checking silence into fog, exact area boundary, allied exclusion and cancellation"
block:
  let w=fixture()
  let hero=w.heroes[0]
  hero.abilityLevels=[0'i32,4,0,0]
  let center=WorldPoint(x:WorldScale div 2,z:WorldScale div 2)
  w.heroes[1].position=center
  w.heroes[2].position=center
  w.footmen= @[
    Footman(id:1000,team:BlueTeam,hp:60,position:WorldPoint(x:center.x+referenceDistance(300),z:center.z)),
    Footman(id:1001,team:BlueTeam,hp:60,position:WorldPoint(x:center.x+referenceDistance(300)+1,z:center.z)),
    Footman(id:1002,team:RedTeam,hp:60,position:center)]
  for cell in w.teamVisible[RedTeam.ord].mitems: cell=0
  doAssert w.applyCastPoint(100,SecondaryAbility.ord,mapCoordinate(center.x),mapCoordinate(center.z))
  doAssert w.applyStop(100)
  w.advance(millisecondsToTicks(400))
  doAssert hero.mana==5000 and hero.cooldowns[SecondaryAbility]==0
  doAssert w.applyCastPoint(100,SecondaryAbility.ord,mapCoordinate(center.x),mapCoordinate(center.z))
  w.advance(millisecondsToTicks(400))
  doAssert hero.mana==4910 and hero.cooldowns[SecondaryAbility]==ticks(13)
  doAssert w.heroes[1].controls[SilenceControl].ends==w.tick+ticks(6)
  doAssert w.footmen[0].controls[SilenceControl].ends==w.tick+ticks(6)
  doAssert w.footmen[1].controls[SilenceControl].ends==0
  doAssert w.footmen[2].controls[SilenceControl].ends==0
  doAssert w.heroes[2].controls[SilenceControl].ends==0
  doAssert w.heroes[1].hp==10000

echo "Checking travelling arrows retain their learned rank after release and caster death"
block:
  let w=fixture()
  let hero=w.heroes[0]
  hero.abilityLevels=[4'i32,0,0,0]
  w.towerShots.add TowerShot(sourceId:100,targetId:105,damage:100,rimeRank:4,
    team:RedTeam,position:hero.position,started:0)
  w.advance(1)
  doAssert w.heroes[1].hp==10000 and w.heroes[1].ranger.slowTicks==0
  hero.hp=0
  hero.state=Dying
  hero.abilityLevels[PrimaryAbility]=1
  w.advance(ticks(1))
  doAssert w.heroes[1].hp==9900
  doAssert w.heroes[1].ranger.slowRank==4
  doAssert w.heroes[1].ranger.slowTicks==millisecondsToTicks(1500)
  w.footmen.add Footman(id:1000,team:BlueTeam,hp:60,position:WorldPoint())
  w.towerShots.add TowerShot(sourceId:100,targetId:1000,damage:1,rimeRank:2,
    team:RedTeam,position:WorldPoint(),started:w.tick-1)
  w.advanceTowerShots()
  doAssert w.footmen[0].ranger.slowTicks==ticks(7)
  let copy=w.clone()
  let hash=Game(world:w).stateHash()
  inc copy.towerShots[0].rimeRank
  doAssert Game(world:copy).stateHash()!=hash
  doAssert Game(world:w).stateHash()==hash
  copy.towerShots[0].rimeRank=w.towerShots[0].rimeRank
  copy.heroes[0].ranger.arrowsAuto=not hero.ranger.arrowsAuto
  doAssert Game(world:copy).stateHash()!=hash

echo "Checking real attack timing, manual orb orders, dry autocast and no bonus spell damage"
for mode in 0 .. 2:
  let game=gameFixture()
  let w=game.world
  let hero=w.heroes[0]
  let enemy=w.heroes[5]
  if mode==0:
    hero.mana=12
    doAssert w.applyCastTarget(hero.id,PrimaryAbility.ord,hero.id)
    doAssert w.applyAttackTarget(hero.id,enemy.id)
  elif mode==1:
    doAssert w.applyCastTarget(hero.id,PrimaryAbility.ord,enemy.id)
    doAssert hero.mana==5000 and w.casts.len==0
  else:
    hero.mana=0
    doAssert not w.applyCastTarget(hero.id,PrimaryAbility.ord,enemy.id)
    doAssert w.applyCastTarget(hero.id,PrimaryAbility.ord,hero.id)
    doAssert w.applyAttackTarget(hero.id,enemy.id)
  var rime,plain,total,regenerated=0'i32
  for i in 0 ..< 180:
    if mode==1 and i<10:
      doAssert w.applyCastTarget(hero.id,PrimaryAbility.ord,enemy.id)
    game.tickWorld(nil)
    for shot in w.towerShots:
      if shot.sourceId==hero.id and shot.started==w.tick:
        if shot.rimeRank>0: inc rime
        else: inc plain
        doAssert shot.damage in 44'i32 .. 55'i32
        total+=shot.damage
    for event in w.events:
      if event.kind==Healing and event.target.id==enemy.id and event.cause==Regeneration:
        regenerated+=event.amount.int32
  doAssert plain>0
  doAssert rime==(if mode==2:0'i32 else:1'i32)
  doAssert enemy.hp==10000-total+regenerated
  doAssert enemy.ranger.slowTicks==0 # Ordinary follow-up shots never refresh the slow.
  doAssert w.casts.len==0

block:
  let game=gameFixture()
  let w=game.world
  let hero=w.heroes[0]
  doAssert w.applyCastTarget(hero.id,PrimaryAbility.ord,w.heroes[5].id)
  doAssert w.applyAttackMove(hero.id,mapCoordinate(hero.position.x),mapCoordinate(hero.position.z))
  doAssert hero.ranger.manualArrowTarget==0
  doAssert w.applyCastTarget(hero.id,PrimaryAbility.ord,w.heroes[5].id)
  doAssert w.applyStop(hero.id)
  doAssert hero.ranger.manualArrowTarget==0 and hero.mana==5000
  hero.ranger.arrowsAuto=true
  hero.ranger.creepsDisabled=true
  hero.ranger.slowTicks=ticks(7)
  hero.ranger.manualArrowTarget=w.heroes[5].id
  hero.hp=0
  hero.gold=1000
  game.tickWorld(nil)
  doAssert hero.state==Dying and hero.ranger.slowTicks==0
  doAssert hero.ranger.arrowsAuto and hero.ranger.creepsDisabled
  doAssert hero.ranger.manualArrowTarget==0
  doAssert w.applyBuyback(hero.id)
  doAssert hero.ranger.arrowsAuto and hero.ranger.creepsDisabled

echo "Checking spell-effect aura refresh without resetting the periodic phase"
for rank in 2'i32 .. 4:
  let w=fixture()
  let hero=w.heroes[0]
  hero.abilityLevels[PassiveAbility]=1
  w.footmen.add Footman(id:1000,kind:RangedCreep,team:RedTeam,hp:60)
  w.advance(4)
  doAssert hero.ranger.auraOutput==24
  let phase=hero.ranger.auraMilliseconds
  hero.abilityLevels[PassiveAbility]=rank
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,100)
  let expected=[30'i32,36,42][rank-2]
  doAssert hero.ranger.auraOutput==expected
  doAssert w.heroes[2].ranger.auraDamage==expected
  doAssert w.footmen[0].ranger.auraDamage==0
  doAssert hero.ranger.auraMilliseconds==phase
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,100)
  doAssert w.footmen[0].ranger.auraDamage==expected
  doAssert hero.ranger.auraMilliseconds==phase
block:
  let w=fixture()
  let hero=w.heroes[0]
  hero.abilityLevels[PassiveAbility]=1
  w.advance(4)
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(400)-1)
  hero.abilityLevels[PassiveAbility]=4
  doAssert hero.ranger.auraOutput==24
  let phase=hero.ranger.auraMilliseconds
  doAssert phase+TickMilliseconds<100
  let snapshot=w.clone()
  w.advance(1)
  doAssert hero.ranger.auraOutput==42 and w.heroes[2].ranger.auraDamage==42
  doAssert hero.ranger.auraMilliseconds==phase+TickMilliseconds
  let hash=Game(world:w).stateHash()
  w.restore(snapshot);w.advance(1)
  doAssert Game(world:w).stateHash()==hash
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=1
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,100)
  doAssert w.heroes[0].ranger.auraOutput==12 # Current agility, before first timer.
  w.advance(1)
  doAssert w.heroes[0].ranger.auraOutput==12 # Initialization cannot overwrite it.
block:
  let w=fixture()
  let hero=w.heroes[0]
  hero.abilityLevels[PassiveAbility]=1
  w.advance(4)
  hero.abilityLevels[PassiveAbility]=4
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,100)
  doAssert hero.ranger.auraOutput==24 # Autocast mode is not a spell effect.
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,105)
  doAssert w.applyStop(100)
  doAssert hero.ranger.auraOutput==24 # Cancelled windup does not release a spell.

echo "Checking proximity sampling and permanent agility survive death and buyback"
for rank in 1'i32 .. 3:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[UltimateAbility]=rank
  h.hp=0;h.state=Dying
  w.advance(4)
  let bonus=StormEagle.abilitySpec(rank).agilityBonus
  doAssert h.ranger.bonusAgility==bonus
  doAssert h.ranger.auraOutput==0 and w.heroes[2].ranger.auraDamage==0
  let snapshot=w.clone()
  w.heroes[1].position.x=referenceDistance(400)
  w.advance(3)
  doAssert h.ranger.bonusAgility==0
  w.heroes[1].position.x=referenceDistance(401)
  w.advance(3)
  doAssert h.ranger.bonusAgility==bonus and h.ranger.auraOutput==0
  let hash=Game(world:w).stateHash()
  w.restore(snapshot)
  w.heroes[1].position.x=referenceDistance(400)
  w.advance(3)
  w.heroes[1].position.x=referenceDistance(401)
  w.advance(3)
  doAssert Game(world:w).stateHash()==hash
for rank in 1'i32 .. 3:
  let g=gameFixture()
  let w=g.world
  let h=w.heroes[0]
  h.level=16;h.abilityLevels=[0'i32,0,4,rank]
  h.refreshHeroStats();h.hp=h.maxHp;h.gold=100000
  var far=h.position;far.z+=referenceDistance(2000)
  w.heroes[5].place(far)
  let ally=w.heroes[1]
  ally.class=FrostRegent;ally.hp=5000;ally.maxHp=5000;ally.state=Marching
  ally.abilityLevels=[0'i32,0,0,0]
  w.advance(4)
  let bonus=StormEagle.abilitySpec(rank).agilityBonus
  doAssert h.ranger.bonusAgility==bonus and ally.ranger.auraDamage>0
  h.hp= -1000
  g.tickWorld(nil)
  doAssert h.state==Dying and h.ranger.bonusAgility==bonus
  doAssert h.ranger.auraOutput==0 and ally.ranger.auraDamage==0
  let phase=h.ranger.markMilliseconds
  let pending=w.clone()
  doAssert w.applyBuyback(h.id)
  doAssert h.ranger.bonusAgility==bonus and h.ranger.markMilliseconds==phase
  doAssert h.heroAttackDamage==Ranger.heroDamage(h.level)+bonus
  doAssert h.ranger.auraOutput==0 # The separate aura timer has not fired yet.
  let hash=g.stateHash()
  w.restore(pending)
  doAssert w.applyBuyback(h.id)
  doAssert g.stateHash()==hash
  w.advance(2)
  doAssert w.heroes[0].ranger.auraOutput>0 and w.heroes[1].ranger.auraDamage>0

echo "Checking own item spell effects refresh Chorus without moving its timer phase"
for rank in 2'i32 .. 4:
  for actor in [0,1,2]:
    for item in [HealthPotion,VitalityElixir,ManaPotion,ManaElixir,PoisonPotion]:
      let w=fixture()
      let h=w.heroes[0]
      h.abilityLevels[PassiveAbility]=1
      w.footmen.add Footman(id:1000,kind:RangedCreep,team:RedTeam,hp:100)
      w.advance(4)
      doAssert h.ranger.auraOutput==24
      h.abilityLevels[PassiveAbility]=rank
      let caster=w.heroes[actor]
      caster.hp=100;caster.maxHp=5000;caster.mana=100;caster.maxMana=5000
      caster.position=WorldPoint();w.heroes[1].position=WorldPoint()
      caster.inventory[0]=item;caster.itemCounts[0]=1
      caster.attackObjectId=if actor==1:h.id else:w.heroes[1].id
      let phase=h.ranger.auraMilliseconds
      let snapshot=w.clone()
      doAssert w.applyUseItem(caster.id,0)
      let expected=if actor==0:[30'i32,36,42][rank-2] else:24'i32
      doAssert h.ranger.auraOutput==expected
      doAssert w.heroes[2].ranger.auraDamage==expected
      doAssert w.footmen[0].ranger.auraDamage==expected
      doAssert h.ranger.auraMilliseconds==phase
      doAssert caster.itemCounts[0]==0
      let hash=Game(world:w).stateHash()
      w.restore(snapshot)
      doAssert w.applyUseItem(w.heroes[actor].id,0)
      doAssert Game(world:w).stateHash()==hash

for failure in 0 .. 5:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[PassiveAbility]=1;w.advance(4)
  h.abilityLevels[PassiveAbility]=4
  h.inventory[0]=HealthPotion;h.itemCounts[0]=1
  var slot=0'i32
  case failure
  of 0:slot = -1
  of 1:h.inventory[0]=NoItem
  of 2:h.hp=h.maxHp
  of 3:h.inventory[0]=ManaPotion # Fixture mana is already full.
  of 4:h.inventory[0]=PoisonPotion;h.attackObjectId=0
  else:h.potionCooldownEnds[HealthRecovery]=w.tick+ticks(10)
  let phase=h.ranger.auraMilliseconds
  doAssert not w.applyUseItem(h.id,slot)
  doAssert h.ranger.auraOutput==24 and h.ranger.auraMilliseconds==phase

proc chorusPortal(w:World):tuple[x,z:int32] =
  for z in 0 ..< mapTiles():
    for x in 0 ..< mapTiles():
      if baseArea(x,z)!=RedSpawn:continue
      let point=WorldPoint(x:(x-mapTiles() div 2).int32*WorldScale+WorldScale div 2,
        z:(z-mapTiles() div 2).int32*WorldScale+WorldScale div 2)
      var destination:WorldPoint
      var anchor:int32
      if w.portalLanding(RedTeam,point,destination,anchor):return (x.int32,z.int32)
  doAssert false,"No valid home portal landing"

block:
  let g=gameFixture()
  let w=g.world
  let h=w.heroes[0]
  h.level=25;h.abilityLevels=[0'i32,0,1,3]
  w.advance(4)
  let old=h.ranger.auraOutput
  h.abilityLevels[PassiveAbility]=4
  h.inventory[0]=PortalScroll;h.itemCounts[0]=2
  let aim=w.chorusPortal()
  let phase=h.ranger.auraMilliseconds
  let snapshot=w.clone()
  doAssert not w.applyUseItemAt(h.id,0,-1,aim.z)
  doAssert h.ranger.auraOutput==old
  doAssert w.applyUseItemAt(h.id,0,aim.x,aim.z)
  doAssert h.ranger.auraOutput>old and h.ranger.auraMilliseconds==phase
  let refreshed=h.ranger.auraOutput
  h.abilityLevels[PassiveAbility]=1
  doAssert w.applyStop(h.id)
  doAssert h.ranger.auraOutput==refreshed # Cancel is not a second spell effect.
  let hash=g.stateHash()
  w.restore(snapshot)
  doAssert w.applyUseItemAt(w.heroes[0].id,0,aim.x,aim.z)
  w.heroes[0].abilityLevels[PassiveAbility]=1
  doAssert w.applyStop(h.id)
  doAssert g.stateHash()==hash

echo "Rime Huntress checks passed"


echo "Checking separate aura and proximity clocks start at skill learning"
for learnTick in [0'i32,17,200]:
  for slot in [PassiveAbility,UltimateAbility]:
    let w=fixture()
    let h=w.heroes[0]
    w.phase=Playing;w.tick=learnTick
    h.abilityLevels=[0'i32,0,0,0]
    doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.updateRangerMechanics() # The learning tick contributes no elapsed time.
    doAssert h.ranger.markMilliseconds==0 and h.ranger.auraMilliseconds==0
    let pending=w.clone()
    w.advance(3)
    if slot==PassiveAbility:
      doAssert h.ranger.auraMilliseconds==90 and h.ranger.auraOutput==2
    else:
      doAssert h.ranger.markMilliseconds==90 and h.ranger.bonusAgility==0
    doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.advance(1) # First 100ms callback at the 120ms step, using rank two.
    if slot==PassiveAbility:
      doAssert h.ranger.auraMilliseconds==20 and h.ranger.auraOutput==14
      doAssert w.heroes[2].ranger.auraDamage==14
    else:
      doAssert h.ranger.markMilliseconds==20 and h.ranger.bonusAgility==60
    let hash=Game(world:w).stateHash()
    w.restore(pending);w.advance(3)
    doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.advance(1)
    doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  let h=w.heroes[0]
  w.phase=Playing;w.tick=50
  h.abilityLevels=[0'i32,0,0,0]
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.updateRangerMechanics()
  w.advance(2)
  doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  w.advance(2)
  doAssert h.ranger.auraMilliseconds==20 and h.ranger.auraOutput==12
  doAssert h.ranger.markMilliseconds==60 and h.ranger.bonusAgility==0
  w.advance(2)
  doAssert h.ranger.markMilliseconds==20 and h.ranger.bonusAgility==40
  doAssert h.ranger.auraMilliseconds==80 # Neither clock restarts the other.
