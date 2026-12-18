## Normal 6.78c control caster; active E, sampled wave, landing damage, hex.
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(tick:1,phase:Playing,stats:newCombatStats(3),rng:initRng(81),heroes: @[
    Hero(id:100,class:Hexcaster,team:RedTeam,level:25,hp:10000,maxHp:10000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:101,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
      mana:1000,maxMana:1000,position:WorldPoint(z:referenceDistance(200))),
    Hero(id:105,class:Ranger,team:RedTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(400)))])
  for i,h in result.heroes:result.stats.teams[i]=h.team.ord
  result.footmen= @[Footman(id:1000,team:BlueTeam,hp:10000,
    position:WorldPoint(z:referenceDistance(850)))]
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    result.teamExplored[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems:cell=255

proc advance(w:World,n:int32) =
  for i in 0 ..< n:
    inc w.tick
    w.updateHexMechanics()
    w.advanceSpells()

proc release(w:World,ability:Ability,rank:int32,target=101'i32) =
  var spell=SpellCast(ability:ability,level:rank,heroId:100,targetId:target,
    released:true,position:w.heroes[1].position,impact:w.tick,ends:w.tick+12,
    effectStarted:w.tick,direction:heading(0,WorldScale))
  if ability==AetherLeech:
    w.heroes[0].hexState.drainEnds=w.tick+ticks(4)
    w.heroes[0].castPoseUntil=w.heroes[0].hexState.drainEnds
    spell.ends=w.heroes[0].castPoseUntil+12
  elif ability==SoulRupture:
    spell.impact=w.tick+millisecondsToTicks(250)
    spell.ends=spell.impact+12
  w.casts.add spell
  w.advanceSpells()

let arena=generateMap(54)
echo "Checking fifteen choices, ten seats, source stats and all rank gates"
doAssert HeroClassCount==15 and MatchPlayerCount==10
doAssert Hexcaster.heroSpec.name=="Hexcaster"
doAssert Hexcaster.heroMaxHp(1)==454 and Hexcaster.heroMaxHp(25)==1214
doAssert Hexcaster.heroMaxMana(1)==286 and Hexcaster.heroMaxMana(25)==1222
doAssert Hexcaster.heroDamage(1)==45 and Hexcaster.heroDamage(25)==117
doAssert Hexcaster.heroArmorHundredths(1)==110
doAssert Hexcaster.heroMovePerTick(25)==referenceStep(290)
doAssert Hexcaster.heroAttackRange==referenceDistance(600)
doAssert Hexcaster.heroSpec.reference.projectileSpeed==900
for rank in 1'i32 .. 4:
  let q=Riftspikes.abilitySpec(rank)
  let w=CritterCurse.abilitySpec(rank)
  let e=AetherLeech.abilitySpec(rank)
  doAssert q.damage==[60'i32,130,200,260][rank-1]
  doAssert q.manaCost==[100'i32,120,145,170][rank-1]
  doAssert q.controlTicks==millisecondsToTicks(500*rank)
  doAssert q.durationTicks==millisecondsToTicks(520) and q.range==referenceDistance(500)
  doAssert w.manaCost==100+25*rank and w.cooldownTicks==ticks(15)
  doAssert w.durationTicks==millisecondsToTicks(1000+750*rank)
  doAssert not e.passive and e.slot==PassiveAbility and e.manaCost==10
  doAssert e.bonusPercent==[20'i32,40,60,120][rank-1]
  doAssert e.cooldownTicks==ticks(25-5*rank) and e.range==referenceDistance(850)
  doAssert e.durationTicks==ticks(4)
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==2*rank-1
for rank in 1'i32 .. 3:
  let r=SoulRupture.abilitySpec(rank)
  doAssert r.damage==475+125*rank and r.manaCost==[200'i32,420,650][rank-1]
  doAssert r.cooldownTicks==ticks(220-60*rank) and r.range==referenceDistance(900)
  doAssert r.effectDelayTicks==millisecondsToTicks(250)
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)
  doAssert r==SoulRupture.abilitySpec(rank,25)
block:
  let g=newGame(arena,100000,10,false,ReplayData())
  let h=g.world.heroes[g.world.draftOrder[g.world.draftTurn]]
  doAssert g.world.applyDraft(h.id,Hexcaster.ord.int32)
  doAssert h.class==Hexcaster and h.maxHp==454 and g.world.heroes.len==10

echo "Checking seven sampled circles, edge reach, delayed landing damage and one hit per wave"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.release(Riftspikes,rank)
  w.advance(2)
  doAssert w.heroes[1].hexState.airTicks==0
  w.advance(1)
  doAssert w.heroes[1].hexState.airTicks==w.spikeImpacts[0].lands-w.tick
  doAssert w.heroes[1].hp==10000 and w.spikeImpacts.len==1
  let land=w.spikeImpacts[0].lands
  w.advance(land-w.tick-1)
  doAssert w.heroes[1].hp==10000
  w.advance(1)
  doAssert w.heroes[1].hp==10000-Riftspikes.abilitySpec(rank).damage*75 div 100
  doAssert w.heroes[1].hexState.airTicks==0
  doAssert w.heroes[1].controls[StunControl].ends-w.tick==Riftspikes.abilitySpec(rank).controlTicks
  w.advance(ticks(1))
  doAssert w.footmen[0].hp==10000-Riftspikes.abilitySpec(rank).damage
  doAssert w.heroes[2].hp==10000 and w.spikeImpacts.len==0
block:
  let w=fixture()
  w.heroes[1].grove.repelTicks=ticks(5)
  w.footmen[0].position.z+=1
  w.release(Riftspikes,4)
  w.advance(ticks(2))
  doAssert w.heroes[1].hp==10000 and w.footmen[0].hp==10000
block:
  let w=fixture()
  w.release(Riftspikes,4)
  w.advance(3)
  w.heroes[0].hp=0 # Released impacts survive caster death.
  w.heroes[1].controls[StunControl]=ControlTimer() # Ordinary dispel cannot unpause flight.
  w.advance(1)
  doAssert w.heroes[1].hexState.airTicks>0
  doAssert not w.applyCastTarget(101,0,100)
  doAssert w.heroes[1].lastActionError==ActionStunned
  w.advance(ticks(1))
  doAssert w.heroes[1].hp==9805

block:
  let w=fixture()
  w.release(Riftspikes,4)
  w.advance(3)
  let landing=w.spikeImpacts[0].lands
  w.heroes[1].grove.repelTicks=ticks(5)
  w.advance(landing-w.tick)
  doAssert w.heroes[1].hp==10000 and w.heroes[1].hexState.airTicks==0
  doAssert w.heroes[1].controls[StunControl].ends<=w.tick

echo "Checking Riftspikes captures trained rank at release for every later victim"
for learnedRank in 2'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  h.level=7
  h.abilityLevels=[learnedRank-1,0,0,0]
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,101)
  w.advance(millisecondsToTicks(150))
  let pending=w.clone()
  doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  doAssert w.casts[0].level==learnedRank and w.casts[0].released
  if learnedRank<4:doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
  w.advance(15) # Near hero and far creep lifted by different wave samples.
  var heroLanding,creepLanding:int32
  for impact in w.spikeImpacts:
    doAssert impact.rank==learnedRank
    if impact.target==101:heroLanding=impact.lands
    if impact.target==1000:creepLanding=impact.lands
  doAssert heroLanding>w.tick and creepLanding>heroLanding
  doAssert w.heroes[1].hp==10000 and w.footmen[0].hp==10000
  w.advance(heroLanding-w.tick-1)
  doAssert w.heroes[1].hp==10000
  w.advance(1)
  let spec=Riftspikes.abilitySpec(learnedRank)
  doAssert w.heroes[1].hp==10000-spec.damage*75 div 100
  doAssert w.heroes[1].controls[StunControl].ends-w.tick==spec.controlTicks
  w.advance(creepLanding-w.tick-1)
  doAssert w.footmen[0].hp==10000
  w.advance(1)
  doAssert w.footmen[0].hp==10000-spec.damage
  doAssert w.footmen[0].controls[StunControl].ends-w.tick==spec.controlTicks
  let finalTick=w.tick
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
  w.advance(millisecondsToTicks(150))
  if learnedRank<4:doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
  w.advance(finalTick-w.tick)
  doAssert Game(world:w).stateHash()==hash

echo "Checking landing callbacks survive victim death until their deadline"
for rank in 1'i32 .. 4:
  for creep in [false,true]:
    let w=fixture()
    w.release(Riftspikes,rank)
    w.advance(if creep:15 else:3)
    let target=if creep:1000'i32 else:101'i32
    var landing=0'i32
    for impact in w.spikeImpacts:
      if impact.target==target:landing=impact.lands
    doAssert landing>w.tick+1
    if creep:
      w.footmen[0].hp=0
      w.footmen[0].state=Dying
    else:
      w.heroes[1].hp=0
      w.heroes[1].state=Dying
    w.advance(1)
    var retained=false
    for impact in w.spikeImpacts:
      if impact.target==target:retained=true
    doAssert retained
    if creep:
      doAssert w.footmen[0].hexState.airTicks==0
      w.footmen[0].hp=10000
      w.footmen[0].state=Marching
    else:
      doAssert w.heroes[1].hexState.airTicks==0
      w.heroes[1].hp=10000
      w.heroes[1].state=Marching
    let snapshot=w.clone()
    w.advance(landing-w.tick-1)
    if creep:doAssert w.footmen[0].hp==10000
    else:doAssert w.heroes[1].hp==10000
    w.advance(1)
    let damage=Riftspikes.abilitySpec(rank).damage
    if creep:
      doAssert w.footmen[0].hp==10000-damage
      doAssert w.footmen[0].hexState.airTicks==0
      doAssert w.footmen[0].controls[StunControl].ends-w.tick==Riftspikes.abilitySpec(rank).controlTicks
    else:
      doAssert w.heroes[1].hp==10000-damage*75 div 100
      doAssert w.heroes[1].hexState.airTicks==0
      doAssert w.heroes[1].controls[StunControl].ends-w.tick==Riftspikes.abilitySpec(rank).controlTicks
    let hash=Game(world:w).stateHash()
    w.restore(snapshot)
    w.advance(landing-w.tick)
    doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  w.release(Riftspikes,4)
  w.advance(3)
  let landing=w.spikeImpacts[0].lands
  w.heroes[1].hp=0
  w.heroes[1].state=Dying
  w.heroes[1].controls[StunControl]=ControlTimer()
  w.advance(landing-w.tick)
  doAssert w.heroes[1].hp==0 and w.heroes[1].hexState.airTicks==0
  doAssert w.heroes[1].controls[StunControl].ends==0
  for impact in w.spikeImpacts:doAssert impact.target!=101
  w.heroes[1].hp=10000
  w.heroes[1].state=Marching
  w.advance(ticks(1))
  doAssert w.heroes[1].hp==10000 # No callback left to damage a later revival.
block:
  let w=fixture()
  w.release(Riftspikes,4)
  w.advance(3)
  w.heroes.delete(1) # An actually removed unit has no remaining recipient.
  w.updateHexMechanics()
  for impact in w.spikeImpacts:doAssert impact.target!=101

echo "Checking critter duration, items/spells/attacks, movement, evasion and retained aura"
for rank in 1'i32 .. 4:
  let w=fixture()
  let e=w.heroes[1]
  let hp=e.hp
  w.applyCritterCurse(e.id,100,rank)
  doAssert e.hexState.ticks==CritterCurse.abilitySpec(rank).durationTicks
  doAssert e.heroMoveSpeed()==referenceStep(100) and e.hp==hp
  doAssert not w.applyAttackTarget(e.id,100) and e.lastActionError==ActionSilenced
  doAssert not w.applyCastTarget(e.id,0,100) and e.lastActionError==ActionSilenced
  doAssert not w.applyUseItem(e.id,0) and e.lastActionError==ActionSilenced
  w.advance(e.hexState.ticks)
  doAssert e.hexState.ticks==0 and e.controls[SilenceControl].ends==0
block:
  let w=fixture()
  let e=w.heroes[1]
  e.class=DemonHunter;e.abilityLevels[PassiveAbility]=4;e.night.evadeFailures=100
  w.applyCritterCurse(e.id,100,4)
  doAssert not w.rollNightEvade(e) and e.night.evadeFailures==100
  e.grove.repelTicks=ticks(4)
  w.advance(1)
  doAssert e.hexState.ticks==0
block:
  let w=fixture()
  let e=w.heroes[1]
  e.class=FrostWarden;e.abilityLevels[PassiveAbility]=2
  w.applyCritterCurse(e.id,100,4)
  w.updateWinterMechanics()
  doAssert e.winter.auraRank==2
block:
  let w=fixture()
  let e=w.heroes[1]
  e.class=VenomArcher;e.abilityLevels[PassiveAbility]=4
  w.applyCritterCurse(e.id,100,4)
  w.release(SoulRupture,1)
  w.advance(millisecondsToTicks(250))
  doAssert e.hp==9663 and e.damageRemainder==5000 # Native resistance remains active.

echo "Checking quarter-second transfers, sixteen pulses, tether, cancellation and immunity"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[0].mana=0
  w.release(AetherLeech,rank)
  w.advance(millisecondsToTicks(250)-1)
  doAssert w.heroes[0].mana==0
  w.advance(1)
  doAssert w.heroes[0].mana==AetherLeech.abilitySpec(rank).bonusPercent div 4
  w.advance(ticks(4))
  let amount=AetherLeech.abilitySpec(rank).bonusPercent*4
  doAssert w.heroes[0].mana==amount and w.heroes[1].mana==1000-amount
  doAssert w.heroChannelTicks(w.heroes[0])==0
for cancelled in 0 .. 3:
  let w=fixture()
  w.heroes[0].mana=0
  w.release(AetherLeech,4)
  case cancelled
  of 0:w.heroes[1].position.z=referenceDistance(1200)+1
  of 1:w.heroes[1].grove.repelTicks=ticks(5)
  of 2:w.heroes[0].controls[SilenceControl].ends=w.tick+ticks(5)
  else:w.heroes[0].castPoseUntil=0
  w.advance(ticks(1))
  doAssert w.heroes[0].mana==0 and w.heroChannelTicks(w.heroes[0])==0
block:
  let w=fixture()
  w.heroes[0].maxMana=100;w.heroes[0].mana=195
  w.release(AetherLeech,4)
  w.advance(ticks(4))
  doAssert w.heroes[0].mana==200 and w.heroes[1].mana==995
  doAssert w.heroes[0].hexState.excessMana
  w.advance(ticks(3)-1) # Exactly three seconds after the channel's quantized end.
  doAssert w.heroes[0].mana==191
block:
  let w=fixture()
  w.heroes[0].mana=0;w.heroes[1].mana=12
  w.release(AetherLeech,4)
  w.advance(ticks(4))
  doAssert w.heroes[0].mana==12 and w.heroes[1].mana==0

echo "Checking ultimate delay, no kill stacks, immunity and deterministic state"
for rank in 1'i32 .. 3:
  let w=fixture()
  w.release(SoulRupture,rank)
  w.advance(millisecondsToTicks(250)-1)
  doAssert w.heroes[1].hp==10000
  w.advance(1)
  doAssert w.heroes[1].hp==10000-SoulRupture.abilitySpec(rank).damage*75 div 100
  let snapshot=w.clone()
  let hash=Game(world:w).stateHash()
  w.heroes[0].hexState.excessMana=true
  doAssert Game(world:w).stateHash()!=hash
  w.restore(snapshot)
  doAssert Game(world:w).stateHash()==hash
block:
  let w=fixture()
  w.heroes[1].grove.repelTicks=ticks(4)
  w.release(SoulRupture,3)
  w.advance(ticks(1))
  doAssert w.heroes[1].hp==10000

echo "Checking real cast costs, walking while transformed, and channel release/stop"
block:
  let g=newGame(arena,100000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.camps.setLen(0);w.footmen.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for h in w.heroes:
    h.hp=0;h.state=Dying;h.deathTicks= -100000
  for b in w.buildings.mitems:b.hp=0
  let h=w.heroes[0]
  let e=w.heroes[5]
  h.class=Hexcaster;h.level=25;h.abilityLevels=[4'i32,4,4,3]
  h.refreshHeroStats();h.hp=10000;h.maxHp=10000;h.mana=1000;h.maxMana=1000
  h.state=Marching;h.spellsReady=false
  e.class=Ranger;e.level=25;e.abilityLevels=[0'i32,0,0,0]
  e.refreshHeroStats();e.hp=10000;e.maxHp=10000;e.mana=1000;e.maxMana=1000
  e.state=Marching
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  var point=h.position;point.z+=referenceDistance(200);e.place(point)
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255
  var aimed:SpellCast
  doAssert w.aimAbility(h,PrimaryAbility,h.id,h.position,aimed)==NoActionError # Ally point orders are valid.
  doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,e.id)
  doAssert h.mana==1000
  w.tick+=CritterCurse.abilitySpec(4).castTicks
  w.advanceSpells()
  doAssert h.mana==800 and h.cooldowns[SecondaryAbility]==ticks(15)
  doAssert e.hexState.ticks==CritterCurse.abilitySpec(4).durationTicks
  let before=e.position
  doAssert w.applyWalkTo(e.id,mapCoordinate(h.position.x),mapCoordinate(h.position.z))
  for tick in 0 ..< 20:g.tickWorld(nil)
  doAssert e.position!=before and e.attacksLanded==0
  doAssert w.applyCastTarget(h.id,PassiveAbility.ord.int32,e.id)
  let mana=h.mana
  w.tick+=AetherLeech.abilitySpec(4).castTicks
  w.advanceSpells()
  doAssert h.mana==mana-10 and h.cooldowns[PassiveAbility]==ticks(5)
  doAssert w.heroChannelTicks(h)==ticks(4)
  doAssert w.applyStop(h.id)
  w.advance(1)
  doAssert w.heroChannelTicks(h)==0
  h.maxMana=Hexcaster.heroMaxMana(25)
  h.mana=h.maxMana+50;h.hexState.excessMana=true
  h.refreshHeroStats()
  doAssert h.mana==h.maxMana+50
  for tick in 0 ..< 30:g.tickWorld(nil)
  doAssert h.mana>h.maxMana and h.mana<h.maxMana+50 # Ordinary regen does not clamp excess.

echo "Checking transformed heroes cannot receive nearby combat XP, while gold still pays"
block:
  let w=fixture()
  w.heroes[1].level=1
  w.footmen[0].team=RedTeam;w.footmen[0].hp=1
  w.footmen[0].position=w.heroes[1].position
  w.applyCritterCurse(101,100,4)
  w.casts.add SpellCast(ability:SoulRupture,level:1,heroId:101,targetId:1000,
    released:true,impact:w.tick,ends:w.tick+12)
  let gold=w.heroes[1].gold
  w.advanceSpells()
  doAssert w.footmen[0].hp<=0 and w.heroes[1].totalXp==0
  doAssert w.heroes[1].gold-gold in 38..48 # Current melee-creep bounty roll.

echo "Checking unit orders track until release, then launch a fixed wave"
block:
  let w=fixture()
  let h=w.heroes[0]
  let target=w.heroes[1]
  let mana=h.mana
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,target.id)
  target.position=WorldPoint(x:referenceDistance(200))
  w.tick+=Riftspikes.abilitySpec(4).castTicks
  w.advanceSpells()
  doAssert w.casts[0].released
  doAssert w.casts[0].direction.x==WorldScale and w.casts[0].direction.z==0
  doAssert w.casts[0].position==target.position
  doAssert h.mana==mana-170 and h.cooldowns[PrimaryAbility]==ticks(12)
  target.position=WorldPoint(z:referenceDistance(500))
  w.advance(3)
  doAssert w.casts[0].direction.x==WorldScale and w.casts[0].direction.z==0
  doAssert w.spikeImpacts.len==0 # The target evades the already released eastward wave.
block:
  let w=fixture()
  let h=w.heroes[0]
  let ally=w.heroes[2]
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,ally.id)
  ally.position=WorldPoint(x:referenceDistance(200))
  w.heroes[1].position=ally.position
  let snapshot=w.clone()
  let hash=Game(world:w).stateHash()
  w.casts[0].targetId=0
  doAssert Game(world:w).stateHash()!=hash
  w.restore(snapshot)
  w.tick+=Riftspikes.abilitySpec(4).castTicks
  w.advanceSpells()
  w.advance(3)
  doAssert w.spikeImpacts.len==1 and w.spikeImpacts[0].target==101
  doAssert ally.hp==10000 and ally.hexState.airTicks==0
  let expected=Game(world:w).stateHash()
  w.restore(snapshot)
  w.tick+=Riftspikes.abilitySpec(4).castTicks
  w.advanceSpells()
  w.advance(3)
  doAssert Game(world:w).stateHash()==expected

echo "Checking point orders stay fixed and use the caster's release position"
block:
  let w=fixture()
  let h=w.heroes[0]
  doAssert w.applyCastPoint(h.id,PrimaryAbility.ord.int32,
    mapCoordinate(referenceDistance(300)),mapCoordinate(0))
  let point=w.casts[0].position
  doAssert w.casts[0].targetId==0
  h.place(WorldPoint(x:point.x,z:point.z-referenceDistance(300)))
  w.heroes[1].position=WorldPoint(z:referenceDistance(-300))
  w.tick+=Riftspikes.abilitySpec(4).castTicks
  w.advanceSpells()
  doAssert w.casts[0].position==point and w.casts[0].origin==h.position
  doAssert w.casts[0].direction.x==0 and w.casts[0].direction.z==WorldScale
block:
  let w=fixture()
  let h=w.heroes[0]
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,h.id)
  w.tick+=Riftspikes.abilitySpec(4).castTicks
  w.advanceSpells()
  doAssert w.casts[0].direction.x==WorldScale and w.casts[0].direction.z==0

echo "Checking invalid unit-target windups cancel without spending resources"
for lost in 0 .. 1:
  let w=fixture()
  let h=w.heroes[0]
  let target=w.heroes[1]
  let mana=h.mana
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,target.id)
  if lost==0:target.hp=0
  else:
    for cell in w.teamVisible[RedTeam.ord].mitems:cell=0
  w.tick+=Riftspikes.abilitySpec(4).castTicks
  w.advanceSpells()
  doAssert w.casts.len==0
  doAssert h.mana==mana and h.cooldowns[PrimaryAbility]==0
  doAssert h.charges[PrimaryAbility]==1 and h.castPoseUntil==0
  doAssert w.spikeImpacts.len==0

echo "Checking scripted Riftspikes visual lift without moving simulation bodies"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.release(Riftspikes,rank)
  w.advance(3)
  let impact=w.spikeImpacts[0]
  let origin=w.heroes[1].position
  doAssert w.riftspikeLift(101)==referenceDistance(231)
  let pending=w.clone()
  # IY1's authored 20ms curve sampled on the existing 30ms display clock.
  let heights=[254'i32,294,311,339,350,366,371,375,374,366,359,339,326,294,275,231]
  for height in heights:
    w.advance(1)
    doAssert w.riftspikeLift(101)==referenceDistance(height)
    doAssert w.heroes[1].position==origin and w.heroes[1].hp==10000
    doAssert w.riftspikeLift(100)==0 and w.riftspikeLift(-1)==0
  w.advance(1)
  doAssert w.tick==impact.lands and w.riftspikeLift(101)==0
  doAssert w.heroes[1].position==origin
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  w.advance(impact.lands-w.tick)
  doAssert Game(world:w).stateHash()==hash and w.riftspikeLift(101)==0

block:
  let w=fixture()
  w.footmen[0].position=w.heroes[1].position
  w.release(Riftspikes,1)
  w.advance(3+9)
  doAssert w.riftspikeLift(1000)==referenceDistance(374)
  doAssert w.riftspikeLift(101)==referenceDistance(374)
  let pending=w.clone()
  w.heroes[1].hp=0;w.heroes[1].state=Dying
  doAssert w.riftspikeLift(101)==0
  w.advance(1)
  w.heroes[1].hp=10000;w.heroes[1].state=Marching
  doAssert w.riftspikeLift(101)==referenceDistance(366) # Same original phase.
  w.restore(pending)
  doAssert w.riftspikeLift(101)==referenceDistance(374)
  # Overlap uses the latest flight's pose; damage clocks stay independent.
  w.spikeImpacts.add SpikeImpact(source:100,target:101,rank:1,liftStarted:w.tick,
    lands:w.tick+millisecondsToTicks(520))
  doAssert w.riftspikeLift(101)==0
  w.advance(1)
  doAssert w.riftspikeLift(101)==referenceDistance(231)

echo "Checking lift landing clocks retain the authored 62.5ms contact phase"
for rank in 1'i32 .. 4:
  for sample in 1'i32 .. 7:
    let w=fixture()
    w.heroes[1].position=WorldPoint(z:referenceDistance(sample*100+149))
    # Keep other actors out of the sampled circles.
    w.footmen.setLen(0)
    let released=w.tick
    w.release(Riftspikes,rank)
    w.advance((sample*125+59) div 60)
    doAssert w.spikeImpacts.len==1
    let impact=w.spikeImpacts[0]
    let expected=released+(sample*125+1040+59) div 60
    doAssert impact.lands==expected
    doAssert impact.liftStarted==released+sample*125 div 60
    doAssert impact.liftSubtick==sample*125 mod 60
    let pending=w.clone()
    let before=Game(world:w).stateHash()
    inc w.spikeImpacts[0].liftSubtick
    doAssert Game(world:w).stateHash()!=before
    w.restore(pending)
    doAssert Game(world:w).stateHash()==before
    w.advance(expected-w.tick-1)
    doAssert w.heroes[1].hp==10000
    w.advance(1)
    doAssert w.heroes[1].hp==10000-Riftspikes.abilitySpec(rank).damage*75 div 100
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    w.advance(expected-w.tick)
    doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  w.footmen.setLen(0)
  w.release(Riftspikes,4)
  w.tick+=ticks(2) # Every scheduled contact and landing is already due.
  let pending=w.clone()
  w.advanceSpells()
  doAssert w.heroes[1].hp==10000-Riftspikes.abilitySpec(4).damage*75 div 100
  doAssert w.spikeImpacts.len==0 and w.heroes[1].hexState.airTicks==0
  let hash=Game(world:w).stateHash()
  w.restore(pending);w.advanceSpells()
  doAssert Game(world:w).stateHash()==hash
  let hp=w.heroes[1].hp
  w.advanceSpells()
  doAssert w.heroes[1].hp==hp # No repeated landing on another same-step update.

echo "Hexcaster tests passed"
