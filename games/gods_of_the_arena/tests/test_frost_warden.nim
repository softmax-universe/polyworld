## Normal 6.78c frost support: point nova, root/disarm, mana aura, channel.
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(tick:1,phase:Playing,stats:newCombatStats(3),rng:initRng(72),heroes: @[
    Hero(id:100,class:FrostWarden,team:RedTeam,level:25,hp:10000,maxHp:10000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:101,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(200))),
    Hero(id:105,class:Ranger,team:RedTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(5000)))])
  for i,h in result.heroes:result.stats.teams[i]=h.team.ord
  result.footmen= @[Footman(id:1000,team:BlueTeam,hp:10000,
    position:WorldPoint(z:referenceDistance(300)))]
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    result.teamExplored[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems:cell=255

proc advance(w:World,n:int32) =
  for i in 0 ..< n:
    inc w.tick
    w.updateWinterMechanics()
    w.advanceSpells()

proc release(w:World,ability:Ability,rank:int32,target=101'i32,point=WorldPoint()) =
  var spell=SpellCast(ability:ability,level:rank,heroId:100,targetId:target,
    released:true,position:point,impact:w.tick,ends:w.tick+12,effectStarted:w.tick)
  if ability==Shatterstorm:
    w.heroes[0].winter.channelEnds=w.tick+ticks(7)
    w.heroes[0].castPoseUntil=w.heroes[0].winter.channelEnds
    spell.ends=w.heroes[0].castPoseUntil+12
  w.casts.add spell
  w.advanceSpells()

let arena=generateMap(54)
echo "Checking source attributes, at least fourteen choices, ten seats and all rank gates"
doAssert HeroClassCount>=14 and MatchPlayerCount==10
doAssert FrostWarden.heroSpec.name=="Frost Warden"
doAssert FrostWarden.heroMaxHp(1)==454 and FrostWarden.heroMaxHp(25)==1214
doAssert FrostWarden.heroMaxMana(1)==273 and FrostWarden.heroMaxMana(25)==1170
doAssert FrostWarden.heroDamage(1)==41 and FrostWarden.heroDamage(25)==110
doAssert FrostWarden.heroArmorHundredths(1)==124
doAssert FrostWarden.heroMovePerTick(25)==referenceStep(280)
doAssert FrostWarden.heroAttackRange==referenceDistance(600)
doAssert FrostWarden.heroSpec.reference.projectileSpeed==900
for rank in 1'i32 .. 4:
  let q=GlacialBloom.abilitySpec(rank)
  let b=RimePrison.abilitySpec(rank)
  let e=Winterwell.abilitySpec(rank)
  doAssert q.damage==50+50*rank and q.manaCost==80+20*rank
  doAssert q.cooldownTicks==ticks(15) and q.range==referenceDistance(700)
  doAssert q.durationTicks==millisecondsToTicks(3000+500*rank)
  doAssert b.damage==70 and b.manaCost==[115'i32,125,140,150][rank-1]
  doAssert b.cooldownTicks==ticks(10) and b.range==referenceDistance(500)
  doAssert b.durationTicks==millisecondsToTicks(1000+500*rank)
  doAssert e.passive and e.bonusPercent==50+50*rank
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==2*rank-1
for rank in 1'i32 .. 3:
  let r=Shatterstorm.abilitySpec(rank)
  doAssert r.damage==[105'i32,170,250][rank-1]
  doAssert r.manaCost==200*rank and r.cooldownTicks==ticks(180-30*rank)
  doAssert r.durationTicks==ticks(7) and r.targetKind==SelfSpellTarget
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)
block:
  let g=newGame(arena,100000,MatchPlayerCount,false,ReplayData())
  let h=g.world.heroes[g.world.draftOrder[g.world.draftTurn]]
  doAssert g.world.applyDraft(h.id,FrostWarden.ord.int32)
  doAssert h.class==FrostWarden and h.maxHp==454 and g.world.heroes.len==10

echo "Checking ground nova range, full damage, shared frost slow, fog and immunity"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[1].position.z=referenceDistance(400)
  for cell in w.teamVisible[RedTeam.ord].mitems:cell=0
  let oldSpeed=w.heroes[1].heroMoveSpeed()
  let oldAttack=w.heroAttackTicks(w.heroes[1])
  w.release(GlacialBloom,rank)
  doAssert w.heroes[1].hp==10000-(50+50*rank)*75 div 100
  doAssert w.footmen[0].hp==10000-(50+50*rank)
  doAssert w.heroes[2].hp==10000
  doAssert w.heroes[1].heroMoveSpeed()==oldSpeed*70 div 100
  doAssert w.heroAttackTicks(w.heroes[1])>oldAttack
  let slowTicks=w.heroes[1].winter.novaTicks
  w.heroes[1].frost.slowTicks=slowTicks
  doAssert w.heroes[1].heroMoveSpeed()==oldSpeed*70 div 100 # Same native frost category.
  w.advance(slowTicks)
  doAssert w.heroes[1].winter.novaTicks==0
block:
  let w=fixture()
  w.heroes[1].grove.repelTicks=ticks(10)
  w.footmen[0].position.z=referenceDistance(400)+1
  w.release(GlacialBloom,4)
  doAssert w.heroes[1].hp==10000 and w.heroes[1].winter.novaTicks==0
  doAssert w.footmen[0].hp==10000

echo "Checking roots permit spells but stop movement/attacks, pulses, creeps and dispels"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.release(RimePrison,rank)
  let e=w.heroes[1]
  doAssert e.hp==9948 and e.damageRemainder==5000
  doAssert e.winter.bindTicks==RimePrison.abilitySpec(rank).durationTicks
  doAssert e.controls[RootControl].ends>w.tick and e.controls[SilenceControl].ends==0
  w.advance(RimePrison.abilitySpec(rank).durationTicks)
  let pulses=if rank<=2:2 else:3
  doAssert e.hp==10000-70*pulses*75 div 100
  doAssert e.winter.bindTicks==0 and w.winterBinds.len==0
block:
  let w=fixture()
  w.release(RimePrison,1,1000)
  doAssert w.footmen[0].winter.bindTicks==ticks(10)
  w.advance(ticks(10))
  doAssert w.footmen[0].hp==9300 and w.winterBinds.len==0
block:
  let w=fixture()
  w.release(RimePrison,4)
  inc w.heroes[1].venom.dispelSerial
  w.heroes[1].controls[RootControl]=ControlTimer()
  w.advance(ticks(1))
  doAssert w.heroes[1].hp==9948 and w.heroes[1].winter.bindTicks==0
block:
  let w=fixture()
  w.release(RimePrison,4)
  w.heroes[1].grove.repelTicks=ticks(10)
  w.advance(1)
  doAssert w.winterBinds.len==0 and w.heroes[1].controls[RootControl].ends==0

echo "Checking global strongest aura, no hostile aura, own extra pulses and death phase"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=rank
  w.heroes[0].mana=0
  w.advance(100) # Three seconds: twelve quarter-second callbacks.
  doAssert w.heroes[0].mana==3*(rank+1) div 2
  doAssert w.heroes[2].winter.auraRank==rank and w.heroes[1].winter.auraRank==0
  w.heroes[0].hp=0
  w.advance(ticks(2))
  doAssert w.heroes[2].winter.auraRank==0
  let saved=w.heroes[0].mana
  w.advance(ticks(1))
  doAssert w.heroes[0].mana==saved
block:
  let w=fixture()
  w.heroes[2].class=FrostWarden
  w.heroes[2].abilityLevels[PassiveAbility]=1
  w.advance(1)
  doAssert w.heroes[2].winter.auraRank==4
  w.heroes[0].hp=0
  w.advance(ticks(2)+1)
  doAssert w.heroes[2].winter.auraRank==1

echo "Checking nova and channel capture skill upgrades at release"
for rank in 2'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  h.level=7;h.abilityLevels=[rank-1,0,0,0]
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,101)
  w.advance(millisecondsToTicks(150))
  let pending=w.clone()
  doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  let spec=GlacialBloom.abilitySpec(rank)
  doAssert w.heroes[1].hp==10000-spec.damage*75 div 100
  doAssert w.footmen[0].hp==10000-spec.damage
  doAssert w.heroes[1].winter.novaTicks==spec.durationTicks
  doAssert w.footmen[0].winter.novaTicks==spec.durationTicks
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  doAssert Game(world:w).stateHash()==hash
for rank in 2'i32 .. 3:
  let w=fixture()
  let h=w.heroes[0]
  h.level=16;h.abilityLevels=[0'i32,0,0,rank-1]
  doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,h.id)
  w.advance(millisecondsToTicks(150))
  let pending=w.clone()
  doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  doAssert w.casts[0].level==rank and w.heroChannelTicks(h)==ticks(7)
  if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  let prediction=w.clone()
  let first=prediction.winterExplosionPoint(h.position,1)
  let second=prediction.winterExplosionPoint(h.position,2)
  w.heroes[1].position=first
  w.advance(4)
  let damage=Shatterstorm.abilitySpec(rank).damage
  doAssert w.heroes[1].hp==10000-damage*75 div 100
  w.heroes[1].position=second
  w.advance(3)
  doAssert w.heroes[1].hp==10000-2*damage*75 div 100
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
  w.heroes[1].position=first
  w.advance(4)
  w.heroes[1].position=second
  w.advance(3)
  doAssert Game(world:w).stateHash()==hash

echo "Checking uniform-radius rotating quadrants, deterministic explosions and channel cancellation"
block:
  let w=fixture()
  let other=fixture()
  for step in 1'i32 .. 70:
    let p=w.winterExplosionPoint(WorldPoint(),step)
    doAssert p==other.winterExplosionPoint(WorldPoint(),step)
    let d=int64(p.x)*p.x+int64(p.z)*p.z
    doAssert d>=int64(referenceDistance(139))*referenceDistance(139)
    doAssert d<=int64(referenceDistance(711))*referenceDistance(711)
    case step mod 4
    of 1:doAssert p.x<=0 and p.z>=0
    of 2:doAssert p.x<=0 and p.z<=0
    of 3:doAssert p.x>=0 and p.z<=0
    else:doAssert p.x>=0 and p.z>=0
for rank in 1'i32 .. 3:
  let w=fixture()
  let prediction=w.clone()
  let point=prediction.winterExplosionPoint(WorldPoint(),1)
  w.heroes[1].position=point
  w.footmen[0].position=WorldPoint(z:referenceDistance(5000))
  w.release(Shatterstorm,rank,100)
  doAssert w.heroChannelTicks(w.heroes[0])==ticks(7)
  w.advance(millisecondsToTicks(100))
  doAssert w.heroes[1].hp==10000-Shatterstorm.abilitySpec(rank).damage*75 div 100
  doAssert w.heroes[1].winter.fieldTicks>0
  doAssert w.casts[0].effectStep==1
  let snapshot=w.clone()
  let hash=Game(world:w).stateHash()
  w.advance(30)
  w.restore(snapshot)
  doAssert Game(world:w).stateHash()==hash
  w.heroes[0].castPoseUntil=0
  let hp=w.heroes[1].hp
  w.advance(ticks(1))
  doAssert w.heroes[1].hp==hp and w.heroChannelTicks(w.heroes[0])==0
  doAssert w.heroes[0].cooldowns[UltimateAbility]==0 # The fixture bypasses release costs.
for control in [StunControl,SilenceControl]:
  let w=fixture()
  w.release(Shatterstorm,3,100)
  w.heroes[0].controls[control].ends=w.tick+ticks(1)
  w.advance(1)
  doAssert w.casts[0].resolved and w.heroChannelTicks(w.heroes[0])==0
block:
  let w=fixture()
  w.heroes[1].grove.repelTicks=ticks(10)
  w.release(Shatterstorm,3,100)
  w.advance(ticks(7))
  doAssert w.heroes[1].hp==10000 and w.heroes[1].winter.fieldTicks==0
  doAssert w.casts[0].effectStep==70 and w.heroChannelTicks(w.heroes[0])==0

echo "Checking real release, mana/cooldown, API channel and stop order"
block:
  let g=newGame(arena,100000,10,false,ReplayData(),drafting=false)
  let w=g.world
  let h=w.heroes[0]
  h.class=FrostWarden;h.level=25;h.abilityLevels=[4'i32,4,4,3]
  h.refreshHeroStats();h.hp=h.maxHp;h.mana=1000;h.maxMana=1000;h.spellsReady=false
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255
  h.grove.repelTicks=ticks(10)
  doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,h.id)
  doAssert h.mana==1000
  w.tick+=Shatterstorm.abilitySpec(3).castTicks
  w.advanceSpells()
  doAssert h.mana==400 and h.cooldowns[UltimateAbility]==ticks(90)
  doAssert w.heroChannelTicks(h)==ticks(7) and h.charges[UltimateAbility]==0
  doAssert w.applyStop(h.id)
  w.advance(1)
  doAssert w.heroChannelTicks(h)==0 and w.casts[0].resolved

echo "Checking full simulation root/disarm still allows a targeted spell"
block:
  let g=newGame(arena,100000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.camps.setLen(0);w.footmen.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for h in w.heroes:
    h.hp=0;h.state=Dying;h.deathTicks= -100000
  for b in w.buildings.mitems:b.hp=0
  let h=w.heroes[0]
  let e=w.heroes[5]
  h.class=FrostWarden;h.level=25;h.abilityLevels=[4'i32,4,0,3]
  h.refreshHeroStats();h.hp=10000;h.maxHp=10000;h.mana=1000;h.maxMana=1000
  h.state=Marching;h.spellsReady=false
  e.class=Stormcaller;e.level=25;e.abilityLevels=[4'i32,0,0,0]
  e.refreshHeroStats();e.hp=10000;e.maxHp=10000;e.mana=1000;e.maxMana=1000
  e.state=Marching;e.spellsReady=false
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  var point=h.position;point.z+=referenceDistance(200);e.place(point)
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255
  doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,e.id)
  w.tick+=RimePrison.abilitySpec(4).castTicks
  w.advanceSpells()
  doAssert w.applyStop(h.id)
  doAssert w.applyAttackTarget(e.id,h.id)
  for i in 0 ..< 10:g.tickWorld(nil)
  doAssert h.hp==10000 and e.attacksLanded==0
  doAssert w.applyCastTarget(e.id,PrimaryAbility.ord.int32,h.id)
  for i in 0 ..< 40:g.tickWorld(nil)
  doAssert h.hp<10000 and e.attacksLanded==0

echo "Checking actual mana regeneration includes flat global aura and scripted own bonus"
proc manaGame(rank:int32):Game =
  result=newGame(arena,100000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.camps.setLen(0);w.footmen.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for h in w.heroes:
    h.hp=0;h.state=Dying;h.deathTicks= -100000
  for b in w.buildings.mitems:b.hp=0
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  for i in 0 .. 1:
    let h=w.heroes[i]
    h.class=if i==0:FrostWarden else:Ranger
    h.level=25;h.abilityLevels=[0'i32,0,if i==0:rank else:0'i32,0]
    h.refreshHeroStats();h.hp=h.maxHp;h.mana=0;h.maxMana=10000;h.state=Marching
    h.place(WorldPoint(x:mid.x*Unit+i.int32*WorldScale,y:mid.y*Unit,z:mid.z*Unit))
for rank in 1'i32 .. 4:
  let control=manaGame(0)
  let enhanced=manaGame(rank)
  for tick in 0 ..< 600:
    control.tickWorld(nil)
    enhanced.tickWorld(nil)
  let gain=9*(rank+1) # Eighteen seconds at 1/1.5/2/2.5 mana per second.
  doAssert enhanced.world.heroes[1].mana-control.world.heroes[1].mana==gain
  doAssert enhanced.world.heroes[0].mana-control.world.heroes[0].mana==gain*2

echo "Checking endcast slow refresh and random sampling without an explosion"
for interruption in 0 .. 5:
  let w=fixture()
  w.heroes[2].position=WorldPoint(z:referenceDistance(200)) # Nearby ally.
  w.footmen.add Footman(id:1001,team:BlueTeam,hp:10000,
    position:WorldPoint(z:referenceDistance(711)))
  w.footmen.add Footman(id:1002,team:BlueTeam,hp:0,
    position:WorldPoint(z:referenceDistance(200)))
  w.footmen.add Footman(id:1003,team:BlueTeam,hp:10000,
    grove:GroveStatus(repelTicks:ticks(10)),position:WorldPoint(z:referenceDistance(200)))
  w.release(Shatterstorm,3,100)
  let prediction=w.clone()
  let cleanupPoint=prediction.winterExplosionPoint(w.heroes[0].position,1)
  w.heroes[1].position=cleanupPoint # An erroneous cleanup explosion would hit.
  case interruption
  of 0:inc w.heroes[0].castSerial
  of 1:w.heroes[0].controls[StunControl].ends=w.tick+ticks(1)
  of 2:w.heroes[0].controls[SilenceControl].ends=w.tick+ticks(1)
  of 3:w.heroes[0].guardian.tauntTicks=1
  of 4:w.heroes[0].hp=0;w.heroes[0].state=Dying
  else:w.heroes[0].castPoseUntil=0
  let snapshot=w.clone()
  w.advance(1) # Cancel before the first 0.1s explosion callback.
  doAssert w.casts[0].resolved and w.casts[0].effectStep==0
  doAssert w.heroes[1].hp==10000 and w.footmen[0].hp==10000
  doAssert w.heroes[1].winter.fieldTicks==ticks(1)
  doAssert w.footmen[0].winter.fieldTicks==ticks(1)
  doAssert w.heroes[2].winter.fieldTicks==0
  for i in 1 ..< w.footmen.len:doAssert w.footmen[i].winter.fieldTicks==0
  doAssert w.rng==prediction.rng # Endcast still consumes angle and distance draws.
  let hash=Game(world:w).stateHash()
  w.restore(snapshot);w.advance(1)
  doAssert Game(world:w).stateHash()==hash
  w.advance(ticks(1))
  doAssert w.heroes[1].winter.fieldTicks==0 and w.footmen[0].winter.fieldTicks==0
  doAssert w.rng==prediction.rng # Resolved casts never repeat cleanup.
block:
  let w=fixture()
  w.release(Shatterstorm,3,100)
  let prediction=w.clone()
  for step in 1'i32 .. 71:
    discard prediction.winterExplosionPoint(w.heroes[0].position,step)
  w.advance(ticks(7))
  doAssert w.casts[0].resolved and w.casts[0].effectStep==70
  doAssert w.rng==prediction.rng # Seventy explosions plus one cleanup sample.
  doAssert w.heroes[1].winter.fieldTicks==ticks(1)
  let hp=w.heroes[1].hp
  w.advance(ticks(1))
  doAssert w.heroes[1].hp==hp and w.heroes[1].winter.fieldTicks==0
  doAssert w.rng==prediction.rng

echo "Checking Winterwell cannot bank fractional credit at full mana"
proc selfPulse(w:World) =
  w.advance((250-w.heroes[0].winter.selfMilliseconds+TickMilliseconds-1) div TickMilliseconds)

for rank in 1'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[PassiveAbility]=rank
  for pulse in 1 .. 7:
    w.selfPulse()
    doAssert h.mana==h.maxMana and h.winter.selfRemainder==0
  h.mana-=10
  let pending=w.clone()
  w.selfPulse()
  doAssert h.mana==h.maxMana-10
  doAssert h.winter.selfRemainder==(rank+1)*1250
  let hash=Game(world:w).stateHash()
  w.restore(pending);w.selfPulse()
  doAssert Game(world:w).stateHash()==hash
  # Crossing the cap discards sub-point overflow instead of saving it.
  w.heroes[0].mana=w.heroes[0].maxMana-1
  w.heroes[0].winter.selfRemainder=9000
  w.selfPulse()
  doAssert w.heroes[0].mana==w.heroes[0].maxMana
  doAssert w.heroes[0].winter.selfRemainder==0
  # An existing siphon-style excess pool is preserved, without extra credit.
  w.heroes[0].mana+=20
  w.heroes[0].winter.selfRemainder=7500
  w.selfPulse()
  doAssert w.heroes[0].mana==w.heroes[0].maxMana+20
  doAssert w.heroes[0].winter.selfRemainder==0

block:
  let w=fixture()
  let h=w.heroes[0]
  h.mana=h.maxMana-1;h.winter.selfRemainder=7500
  h.winter.selfMilliseconds=100
  h.inventory[0]=Tidewalkers;h.itemCounts[0]=1
  let pending=w.clone()
  doAssert w.applyUseItem(h.id,0)
  doAssert h.mana==h.maxMana and h.winter.selfRemainder==0
  doAssert h.winter.selfMilliseconds==100
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyUseItem(h.id,0)
  doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  let h=w.heroes[0]
  h.hp=0;h.state=Dying;h.gold=100000;h.deaths=1
  h.mana=10;h.winter.selfRemainder=7500;h.winter.selfMilliseconds=100
  w.advance(9)
  doAssert h.mana==10 and h.winter.selfRemainder==7500
  let phase=h.winter.selfMilliseconds
  let pending=w.clone()
  doAssert w.applyBuyback(h.id)
  doAssert h.mana==h.maxMana and h.winter.selfRemainder==0
  doAssert h.winter.selfMilliseconds==phase
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyBuyback(h.id)
  doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  let h=w.heroes[0]
  h.mana=TideCost;h.winter.selfRemainder=7500
  h.inventory[0]=Tidewalkers;h.itemCounts[0]=1
  doAssert w.applyUseItem(h.id,0)
  doAssert h.mana<h.maxMana and h.winter.selfRemainder==7500

for rank in 1'i32 .. 4:
  let g=manaGame(rank)
  let w=g.world
  w.preparationTicks=PreparationTicks
  let h=w.heroes[0]
  h.hp=0;h.state=Dying;h.deathTicks=100000
  h.winter.selfMilliseconds=100;h.winter.selfRemainder=7500
  let pending=w.clone()
  g.tickWorld(nil)
  doAssert w.heroes[0].hp>0 and w.heroes[0].state!=Dying
  doAssert w.heroes[0].mana==w.heroes[0].maxMana
  doAssert w.heroes[0].winter.selfRemainder==0
  doAssert w.heroes[0].winter.selfMilliseconds==100+TickMilliseconds
  let hash=g.stateHash()
  w.restore(pending);g.tickWorld(nil)
  doAssert g.stateHash()==hash

echo "Frost Warden tests passed"


echo "Checking Winterwell starts at the learning event, not the update phase"
for learnTick in [0'i32, 17, 200]:
  let w=fixture()
  let h=w.heroes[0]
  w.tick=learnTick
  h.abilityLevels=[0'i32,0,0,0]
  h.mana=0
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  doAssert h.winter.selfStarted and h.winter.selfLearnTick==learnTick
  doAssert h.winter.selfMilliseconds==0
  w.updateWinterMechanics() # Same simulation step as command application.
  doAssert h.winter.selfMilliseconds==0 and h.winter.selfRemainder==0
  let pending=w.clone()
  w.advance(8) # 240ms, still before the first 250ms callback.
  doAssert h.winter.selfMilliseconds==240 and h.winter.selfRemainder==0
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  doAssert h.winter.selfMilliseconds==240 # Upgrading must not restart TE2.
  w.advance(1)
  doAssert h.winter.selfMilliseconds==20 and h.winter.selfRemainder==3750
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  w.advance(8)
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  w.advance(1)
  doAssert Game(world:w).stateHash()==hash
  # A dead callback advances the timer without accumulating mana credit.
  let revived=w.heroes[0]
  revived.hp=0;revived.state=Dying
  w.advance(8)
  doAssert revived.winter.selfMilliseconds==10 and revived.winter.selfRemainder==3750
  revived.hp=100;revived.state=Marching
  w.advance(8)
  doAssert revived.winter.selfMilliseconds==0 and revived.winter.selfRemainder==7500
