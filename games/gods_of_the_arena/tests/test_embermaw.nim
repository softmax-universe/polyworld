## Source-traced old health-scaling carry; no modern ultimate or leap mechanics.
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(tick:1,stats:newCombatStats(3),rng:initRng(61),heroes: @[
    Hero(id:100,class:Berserker,team:RedTeam,level:25,hp:1000,maxHp:2000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:101,class:Ranger,team:RedTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(100))),
    Hero(id:105,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(300)))])
  for i,hero in result.heroes:result.stats.teams[i]=hero.team.ord
  result.footmen= @[
    Footman(id:1000,team:BlueTeam,hp:10000,position:WorldPoint(z:referenceDistance(300))),
    Footman(id:1001,team:BlueTeam,hp:10000,position:WorldPoint(z:referenceDistance(386)))]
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
    w.updateEmberMechanics()
    w.advanceSpells()
    w.advanceTowerShots()

echo "Checking reference stats, rank tables, names and unlocks"
doAssert Berserker.heroSpec.name=="Embermaw"
doAssert Berserker.heroMaxHp(1)==587 and Berserker.heroMaxHp(25)==1898
doAssert Berserker.heroMaxMana(1)==208 and Berserker.heroMaxMana(25)==676
doAssert Berserker.heroDamage(1)==47 and Berserker.heroDamage(25)==97
doAssert Berserker.heroArmorHundredths(1)==552
doAssert Berserker.heroMovePerTick(25)==referenceStep(310)
doAssert Berserker.heroAttackRange==referenceDistance(128)
for rank in 1'i32 .. 4:
  let q=MoltenFist.abilitySpec(rank)
  let w=WingedBoot.abilitySpec(rank)
  let e=RageCrucible.abilitySpec(rank)
  doAssert q.damage==40+50*rank and q.slowPercent==15+10*rank
  doAssert q.range==referenceDistance(385) and q.manaCost==75
  doAssert q.cooldownTicks==ticks(6) and q.durationTicks==ticks(4)
  doAssert w.bonusPercent==400 and w.extraTargets==2+rank
  doAssert w.manaCost==35+10*rank and w.cooldownTicks==ticks(10)
  doAssert w.durationTicks==ticks(15) and w.castTicks==millisecondsToTicks(300)
  doAssert e.passive and e.damage==10+5*rank and e.durationTicks==ticks(15)
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==2*rank-1
for rank in 1'i32 .. 3:
  let r=VolcanicEruption.abilitySpec(rank)
  doAssert r.bonusPercent==4+rank and r.manaCost==0 and r.castTicks==0
  doAssert r.cooldownTicks==ticks(25) and r.durationTicks==ticks(15)
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)

echo "Checking four-rank radial damage, native hero resistance, slow and immunity"
for rank in 1'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[PrimaryAbility]=rank
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300)-1)
  doAssert w.footmen[0].hp==10000
  w.advance(1)
  let raw=40+50*rank
  doAssert w.footmen[0].hp==10000-raw
  doAssert w.heroes[2].hp==10000-raw*75 div 100
  doAssert w.heroes[1].hp==10000 and w.footmen[1].hp==10000
  doAssert w.heroes[2].ember.shockPercent==15+10*rank
  doAssert w.heroes[2].ember.shockTicks==ticks(4)
  doAssert w.heroes[2].controls==default(typeof(w.heroes[2].controls))
  w.advance(ticks(4))
  doAssert w.heroes[2].ember.shockTicks==0
block:
  let w=fixture()
  w.heroes[2].grove.repelTicks=ticks(10)
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300))
  doAssert w.heroes[2].hp==10000 and w.heroes[2].ember.shockTicks==0

echo "Checking separate scar targets, rank changes, fifteen-second refresh and clones"
block:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[PassiveAbility]=1
  doAssert w.scarDamage(100,1000)==15
  doAssert w.scarDamage(100,1000)==30
  doAssert w.scarDamage(100,1001)==15
  doAssert w.scarDamage(100,101)==0
  doAssert w.scarDamage(100,10)==0 # Building IDs cannot receive scars.
  h.abilityLevels[PassiveAbility]=4
  doAssert w.scarDamage(100,1000)==90
  let c=w.clone()
  doAssert w.scarDamage(100,1000)==120
  doAssert c.scars[0].stacks==3 and w.scars[0].stacks==4
  w.advance(ticks(14))
  doAssert w.scarDamage(100,1000)==150
  w.advance(ticks(2))
  doAssert w.scars.len==1
  w.advance(ticks(13))
  doAssert w.scars.len==0
  doAssert w.scarDamage(100,1000)==30
  w.footmen[0].hp=0
  w.advance(1)
  doAssert w.scars.len==0

echo "Checking quarter-second health polling, live rank, integer floor and expiry"
for rank in 1'i32 .. 3:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[UltimateAbility]=rank
  let before=h.heroAttackDamage
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,100)
  doAssert h.ember.furnaceTicks==ticks(15) and h.ember.furnaceDamage==0
  w.advance(8)
  doAssert h.ember.furnaceDamage==0
  w.advance(1)
  doAssert h.ember.furnaceDamage==10*(4+rank)
  doAssert h.heroAttackDamage==before+10*(4+rank)
  h.hp=499;h.damageRemainder=5000
  w.advance(8)
  doAssert h.ember.furnaceDamage==int32(49850*(4+rank) div 10000)
  h.hp=1500;h.damageRemainder=0
  w.advance(9)
  doAssert h.ember.furnaceDamage==15*(4+rank)
  h.abilityLevels[UltimateAbility]=3
  w.advance(9)
  doAssert h.ember.furnaceDamage==105
  w.advance(ticks(15))
  doAssert h.ember.furnaceTicks==0 and h.ember.furnaceDamage==0
  doAssert h.heroAttackDamage==before

echo "Checking speed cap, refresh, purge and natural expiry"
block:
  let w=fixture()
  let h=w.heroes[0]
  let normal=w.heroAttackTicks(h)
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300))
  doAssert h.ember.tempoTicks==ticks(15)
  doAssert w.heroAttackTicks(h)==millisecondsToTicks(340)
  doAssert w.heroAttackTicks(h)<normal
  w.advance(ticks(10))
  h.ember.tempoStarts=4
  h.cooldowns[SecondaryAbility]=0;h.recharges[SecondaryAbility]=0;h.charges[SecondaryAbility]=1
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300))
  doAssert h.ember.tempoStarts==0 and h.ember.tempoTicks==ticks(15)
  w.advance(ticks(15))
  doAssert h.ember.tempoTicks==0 and w.heroAttackTicks(h)==normal
block:
  let w=fixture()
  let h=w.heroes[0]
  h.ember.tempoTicks=ticks(15);h.ember.furnaceTicks=ticks(15);h.ember.furnaceDamage=70
  w.heroes[1].class=DruidWarden
  w.heroes[1].abilityLevels=[0'i32,4,0,0]
  w.heroes[1].mana=10000
  doAssert w.applyCastTarget(101,SecondaryAbility.ord.int32,100)
  w.advance(millisecondsToTicks(500))
  doAssert h.ember.tempoTicks==0 and h.ember.furnaceDamage==0

echo "Checking real landed/missed attacks, attack-start budget, death and replay hash"
proc battle():Game =
  result=newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
  for building in w.buildings.mitems:building.hp=0
  let h=w.heroes[0]
  h.class=Berserker;h.level=1;h.abilityLevels=[4'i32,4,4,3]
  h.refreshHeroStats();h.hp=h.maxHp;h.state=Marching
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  let e=w.heroes[5]
  e.class=DemonHunter;e.hp=10000;e.maxHp=10000;e.state=Marching
  e.abilityLevels=[0'i32,0,4,0];e.night.evadeFailures=100
  var point=h.position;point.z+=referenceDistance(100);e.place(point)
  w.applyControl(e.id,StunControl,ticks(100))
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255
block:
  let g=battle()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  h.ember.tempoTicks=ticks(15);h.ember.tempoLimit=6
  doAssert w.applyAttackTarget(h.id,e.id)
  for i in 0 ..< 20:
    g.tickWorld(nil)
    if e.night.evadeFailures==0:break
  doAssert e.hp==10000 and w.scars.len==0
  doAssert h.ember.tempoStarts==1
  e.abilityLevels[PassiveAbility]=0
  e.grove.repelTicks=ticks(100) # Physical scars still work through immunity.
  h.swingTicks= -1;h.damageLanded=false
  for i in 0 ..< 20:
    g.tickWorld(nil)
    if e.hp<10000:break
  doAssert w.scars.len==1 and w.scars[0].stacks==1
  doAssert e.hp in 9937 .. 9940 # (45..49 + 30) against 4.22 armor.
  let snapshot=w.clone()
  let old=g.stateHash()
  discard w.scarDamage(h.id,e.id)
  doAssert g.stateHash()!=old
  w.restore(snapshot)
  doAssert g.stateHash()==old and w.scars[0].stacks==1
  h.ember.furnaceTicks=ticks(15);h.ember.furnaceDamage=50
  let live=w.heroes[0]
  live.hp= -1000
  g.tickWorld(nil)
  doAssert live.ember.tempoTicks==0 and live.ember.furnaceDamage==0

for rank in 1'i32 .. 4:
  let g=battle()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  h.abilityLevels[SecondaryAbility]=rank
  h.ember.tempoLimit=2+rank
  h.ember.tempoTicks=ticks(15)
  h.abilityLevels[SecondaryAbility]=4 # The cast-time budget must stay unchanged.
  doAssert w.applyAttackTarget(h.id,e.id)
  for start in 1'i32 .. 2+rank:
    h.swingTicks= -1;h.damageLanded=false
    g.tickWorld(nil)
    doAssert h.ember.tempoStarts==start
    doAssert w.heroHitTicks(h)==millisecondsToTicks(60)
    doAssert (h.ember.tempoTicks>0)==(start<2+rank)

echo "Checking global spell-effect health refresh without timer or duration reset"
for rank in 1'i32 .. 3:
  for actor in 0 .. 2:
    let w=fixture()
    let h=w.heroes[0]
    h.abilityLevels[UltimateAbility]=rank
    doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,100)
    doAssert h.ember.furnaceDamage==0 # New effect keeps its first quarter-second tick.
    w.advance(9)
    doAssert h.ember.furnaceDamage==10*(4+rank)
    let caster=w.heroes[actor]
    caster.mana=10000;caster.maxMana=10000
    let slot=if actor==0:PrimaryAbility else:SecondaryAbility
    caster.abilityLevels[slot]=1
    let castTicks=heroAbility(caster.class,slot).abilitySpec(1).castTicks
    let target=if actor==1:105'i32 else:100'i32
    doAssert w.applyCastTarget(caster.id,slot.ord.int32,target), $actor & ": " & $caster.lastActionError
    w.advance(castTicks-1)
    h.hp=1500;h.damageRemainder=5000
    let phase=h.ember.furnaceMilliseconds
    doAssert phase+TickMilliseconds<250
    let snapshot=w.clone()
    w.advance(1)
    let expected=int32(14995000'i64*(4+rank) div 1000000)
    doAssert h.ember.furnaceDamage==expected # Own, allied and enemy spell releases.
    doAssert h.ember.furnaceMilliseconds==phase+TickMilliseconds
    doAssert h.ember.furnaceTicks==ticks(15)-9-castTicks
    let hash=Game(world:w).stateHash()
    w.restore(snapshot);w.advance(1)
    doAssert Game(world:w).stateHash()==hash
block:
  let w=fixture()
  let h=w.heroes[0]
  let other=w.heroes[2]
  other.abilityLevels=[1'i32,1,1,0]
  other.mana=10000;other.maxMana=10000
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,100)
  w.advance(9)
  h.hp=1500
  let phase=h.ember.furnaceMilliseconds
  doAssert w.applyCastTarget(other.id,PrimaryAbility.ord.int32,other.id)
  doAssert h.ember.furnaceDamage==70 # Changing autocast mode is not spell effect.
  doAssert w.applyCastTarget(other.id,SecondaryAbility.ord.int32,100)
  doAssert w.applyStop(other.id)
  doAssert h.ember.furnaceDamage==70 # Cancelled windup is not a spell effect.
  other.position.z=referenceDistance(5000) # No team or proximity restriction.
  doAssert w.applyCastTarget(other.id,PassiveAbility.ord.int32,other.id)
  doAssert h.ember.furnaceDamage==105 # Actual aura-toggle spell effect is global.
  doAssert h.ember.furnaceMilliseconds==phase

echo "Checking Tempo captures the trained attack-start budget at release"
for rank in 2'i32 .. 4:
  let g=battle()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  h.level=7;h.abilityLevels=[0'i32,rank-1,0,0]
  h.refreshHeroStats();h.hp=h.maxHp;h.mana=1000;h.maxMana=1000
  h.spellsReady=false # Reinitialize charges after selecting the test kit.
  doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,h.id)
  w.advance(millisecondsToTicks(150))
  doAssert h.ember.tempoTicks==0
  let pending=w.clone()
  doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  doAssert h.ember.tempoLimit==2+rank and h.ember.tempoStarts==0
  doAssert h.ember.tempoTicks==ticks(15)
  if rank<4:doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
  doAssert w.applyAttackTarget(h.id,e.id)
  for start in 1'i32 .. 2+rank:
    h.swingTicks= -1;h.damageLanded=false
    g.tickWorld(nil)
    doAssert h.ember.tempoStarts==start
    doAssert w.heroHitTicks(h)==millisecondsToTicks(60)
    doAssert (h.ember.tempoTicks>0)==(start<2+rank)
  let hash=g.stateHash()
  w.restore(pending)
  doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  if rank<4:doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
  doAssert w.applyAttackTarget(h.id,e.id)
  for start in 1'i32 .. 2+rank:
    w.heroes[0].swingTicks= -1;w.heroes[0].damageLanded=false
    g.tickWorld(nil)
  doAssert g.stateHash()==hash

echo "Checking successful consumable effects refresh every active furnace before item effects"
for rank in 1'i32 .. 3:
  for actor in 0 .. 2:
    for item in [HealthPotion,VitalityElixir,ManaElixir,ManaPotion,PoisonPotion]:
      let w=fixture()
      let h=w.heroes[0]
      h.abilityLevels[UltimateAbility]=rank
      doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,h.id)
      w.advance(9)
      let caster=w.heroes[actor]
      for unit in w.heroes:unit.position=WorldPoint()
      caster.mana=1000;caster.maxMana=10000
      caster.hp=1000;caster.maxHp=10000
      caster.inventory[0]=item;caster.itemCounts[0]=1
      caster.attackObjectId=if actor==2:h.id else:w.heroes[2].id
      h.hp=1500;h.damageRemainder=5000
      h.ember.furnaceMilliseconds=100
      let duration=h.ember.furnaceTicks
      let expected=int32(14995000'i64*(4+rank) div 1000000)
      let pending=w.clone()
      doAssert w.applyUseItem(caster.id,0)
      doAssert h.ember.furnaceDamage==expected
      doAssert h.ember.furnaceMilliseconds==100 and h.ember.furnaceTicks==duration
      doAssert caster.inventory[0]==NoItem and caster.itemCounts[0]==0
      if item==VitalityElixir and actor==0:
        doAssert h.hp==1590 # Refresh preceded this heal rather than sampling it.
      let hash=Game(world:w).stateHash()
      w.restore(pending)
      doAssert w.applyUseItem(w.heroes[actor].id,0)
      doAssert Game(world:w).stateHash()==hash

for failure in 0 .. 5:
  let w=fixture()
  let h=w.heroes[0]
  h.ember.furnaceTicks=ticks(15);h.ember.furnaceDamage=70;h.ember.furnaceMilliseconds=100
  h.hp=1500
  h.inventory[0]=HealthPotion;h.itemCounts[0]=1
  var slot=0'i32
  case failure
  of 0:slot = -1
  of 1:h.inventory[0]=NoItem
  of 2:h.hp=h.maxHp;h.inventory[0]=VitalityElixir
  of 3:h.mana=h.maxMana;h.inventory[0]=ManaElixir
  of 4:h.inventory[0]=PoisonPotion;h.attackObjectId=0
  else:h.potionCooldownEnds[HealthRecovery]=w.tick+ticks(10)
  doAssert not w.applyUseItem(h.id,slot)
  doAssert h.ember.furnaceDamage==70 and h.ember.furnaceMilliseconds==100
  doAssert h.ember.furnaceTicks==ticks(15)

echo "Checking protected Embermaw can release self-casts without piercing enemy immunity"
for slot in [PrimaryAbility,SecondaryAbility,UltimateAbility]:
  for rank in 1'i32 .. slot.abilityMaxLevel:
    let w=fixture()
    let h=w.heroes[0]
    h.abilityLevels[slot]=rank
    h.grove.repelTicks=ticks(5)
    w.heroes[2].grove.repelTicks=ticks(5)
    let ability=heroAbility(h.class,slot)
    let spec=ability.abilitySpec(rank)
    let before=w.clone()
    doAssert w.applyCastTarget(h.id,slot.ord.int32,h.id)
    if spec.castTicks>0:
      w.advance(spec.castTicks-1)
      doAssert h.mana==10000
      w.advance(1)
    doAssert h.mana==10000-spec.manaCost and h.grove.repelTicks>0
    doAssert h.cooldowns[slot]==spec.cooldownTicks
    case slot
    of PrimaryAbility:
      doAssert w.footmen[0].hp==10000-spec.damage
      doAssert w.heroes[2].hp==10000 and w.heroes[2].ember.shockTicks==0
      doAssert w.footmen[1].hp==10000
    of SecondaryAbility:
      doAssert h.ember.tempoTicks==spec.durationTicks and h.ember.tempoLimit==spec.extraTargets
    else:
      doAssert h.ember.furnaceTicks==spec.durationTicks
      w.advance(9)
      doAssert h.ember.furnaceDamage==10*(4+rank)
    let hash=Game(world:w).stateHash()
    w.restore(before)
    doAssert w.applyCastTarget(100,slot.ord.int32,100)
    w.advance(spec.castTicks+(if slot==UltimateAbility:9'i32 else:0'i32))
    doAssert Game(world:w).stateHash()==hash

for slot in [PrimaryAbility,SecondaryAbility]:
  for rank in 1'i32 .. 4:
    let w=fixture()
    let h=w.heroes[0]
    h.abilityLevels[slot]=rank
    let spec=heroAbility(h.class,slot).abilitySpec(rank)
    doAssert w.applyCastTarget(h.id,slot.ord.int32,h.id)
    w.advance(spec.castTicks div 2)
    h.grove.repelTicks=ticks(5)
    w.advance(spec.castTicks-spec.castTicks div 2)
    doAssert h.mana==10000-spec.manaCost and h.grove.repelTicks>0
    if slot==PrimaryAbility:
      doAssert w.footmen[0].hp==10000-spec.damage
    else:doAssert h.ember.tempoLimit==spec.extraTargets

block:
  let w=fixture()
  let h=w.heroes[0]
  h.grove.repelTicks=ticks(5)
  h.guardian.tauntTicks=ticks(2)
  doAssert not w.applyCastTarget(h.id,PrimaryAbility.ord.int32,h.id)
  doAssert h.mana==10000 # Immunity does not bypass ordinary action restrictions.

proc homePortal(w:World,team:Team):tuple[x,z:int32] =
  let area=if team==RedTeam:RedSpawn else:BlueSpawn
  for z in 0 ..< mapTiles():
    for x in 0 ..< mapTiles():
      if baseArea(x,z)!=area:continue
      let point=WorldPoint(x:(x-mapTiles() div 2).int32*WorldScale+WorldScale div 2,
        z:(z-mapTiles() div 2).int32*WorldScale+WorldScale div 2)
      var destination:WorldPoint
      var anchor:int32
      if w.portalLanding(team,point,destination,anchor):return (x.int32,z.int32)
  doAssert false,"No valid home portal landing"

echo "Checking portal channel starts refresh all active furnaces exactly once"
for rank in 1'i32 .. 3:
  for actor in [0,1,5]:
    let g=battle()
    let w=g.world
    let h=w.heroes[0]
    let caster=w.heroes[actor]
    caster.hp=caster.maxHp;caster.state=Marching
    caster.controls=default(typeof(caster.controls))
    if actor!=0:caster.place(caster.spawnPosition)
    caster.inventory[0]=PortalScroll;caster.itemCounts[0]=2
    h.abilityLevels[UltimateAbility]=rank
    h.hp=500;h.damageRemainder=5000
    h.ember.furnaceTicks=ticks(15);h.ember.furnaceMilliseconds=100;h.ember.furnaceDamage=17
    let aim=w.homePortal(caster.team)
    let pending=w.clone()
    let expected=int32(4995000'i64*(4+rank) div 1000000)
    doAssert w.applyUseItemAt(caster.id,0,aim.x,aim.z)
    doAssert h.ember.furnaceDamage==expected
    doAssert h.ember.furnaceMilliseconds==100 and h.ember.furnaceTicks==ticks(15)
    doAssert caster.itemCounts[0]==1 and caster.portalEnds==w.tick+PortalChannelTicks
    h.hp=300
    doAssert w.applyStop(caster.id)
    doAssert caster.portalEnds==0 and h.ember.furnaceDamage==expected
    let hash=g.stateHash()
    w.restore(pending)
    doAssert w.applyUseItemAt(w.heroes[actor].id,0,aim.x,aim.z)
    w.heroes[0].hp=300
    doAssert w.applyStop(w.heroes[actor].id)
    doAssert g.stateHash()==hash

block:
  let g=battle()
  let w=g.world
  let h=w.heroes[0]
  h.hp=500;h.ember.furnaceTicks=ticks(15);h.ember.furnaceMilliseconds=100
  h.inventory[0]=PortalScroll;h.itemCounts[0]=1
  let aim=w.homePortal(h.team)
  doAssert w.applyUseItemAt(h.id,0,aim.x,aim.z)
  let destination=h.portalDestination
  for i in 1 ..< PortalChannelTicks:g.tickWorld(nil)
  doAssert h.portalEnds>w.tick
  h.hp=300;h.ember.furnaceDamage=17;h.ember.furnaceMilliseconds=100
  let pending=w.clone()
  g.tickWorld(nil)
  doAssert h.portalEnds==0 and within(h.position,destination,10)
  doAssert h.ember.furnaceDamage==17 # Completion is not another spell-effect event.
  let hash=g.stateHash()
  w.restore(pending)
  g.tickWorld(nil)
  doAssert g.stateHash()==hash

for failure in 0 .. 5:
  let g=battle()
  let w=g.world
  let h=w.heroes[0]
  h.hp=500;h.ember.furnaceTicks=ticks(15);h.ember.furnaceMilliseconds=100;h.ember.furnaceDamage=17
  h.inventory[0]=PortalScroll;h.itemCounts[0]=2
  var aim=w.homePortal(h.team)
  var slot=0'i32
  case failure
  of 0:slot = -1
  of 1:h.inventory[0]=NoItem
  of 2:h.inventory[0]=HealthPotion
  of 3:h.portalCooldownEnds=w.tick+1
  of 4:aim.x = -1
  else:aim=w.homePortal(BlueTeam) # No allied tower anchors survive in battle().
  doAssert not w.applyUseItemAt(h.id,slot,aim.x,aim.z)
  doAssert h.ember.furnaceDamage==17 and h.ember.furnaceMilliseconds==100
  doAssert h.ember.furnaceTicks==ticks(15) and h.portalEnds==0 and h.itemCounts[0]==2

echo "Embermaw tests passed"
