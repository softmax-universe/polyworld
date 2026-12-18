## Normal 6.78c global lightning caster, with authored helper data and rank gates.
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(tick:1,stats:newCombatStats(3),rng:initRng(62),heroes: @[
    Hero(id:100,class:Stormcaller,team:RedTeam,level:25,hp:10000,maxHp:10000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:101,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(200))),
    Hero(id:105,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(1500)))])
  for i,h in result.heroes:result.stats.teams[i]=h.team.ord
  result.footmen= @[Footman(id:1000,team:BlueTeam,hp:10000,
    position:WorldPoint(z:referenceDistance(500)))]
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    result.teamExplored[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems:cell=255

proc advance(w:World,n:int32) =
  for i in 0 ..< n:
    inc w.tick
    w.advanceSpells()

proc release(w:World,ability:Ability,rank:int32,target=101'i32) =
  var spell=SpellCast(ability:ability,level:rank,heroId:100,targetId:target,
    released:true,position:w.heroes[1].position)
  w.releaseStormSpell(spell)
  w.casts.add spell

let arena=generateMap(54)
echo "Checking source stats, at least thirteen choices, ten seats and every rank gate"
doAssert HeroClassCount>=13 and MatchPlayerCount==10
doAssert Stormcaller.heroSpec.name=="Stormcaller"
doAssert Stormcaller.heroMaxHp(1)==511 and Stormcaller.heroMaxHp(25)==1556
doAssert Stormcaller.heroMaxMana(1)==260 and Stormcaller.heroMaxMana(25)==1092
doAssert Stormcaller.heroDamage(1)==45 and Stormcaller.heroDamage(25)==109
doAssert Stormcaller.heroArmorHundredths(1)==154
doAssert Stormcaller.heroMovePerTick(25)==referenceStep(295)
doAssert Stormcaller.heroAttackRange==referenceDistance(350)
doAssert Stormcaller.heroSpec.reference.projectileSpeed==1100
for rank in 1'i32 .. 4:
  let q=CircuitSurge.abilitySpec(rank)
  let w=SkyfireBolt.abilitySpec(rank)
  let e=Stormfield.abilitySpec(rank)
  doAssert q.damage==[85'i32,100,115,145][rank-1]
  doAssert q.extraTargets+1==[5'i32,7,9,15][rank-1]
  doAssert q.manaCost==60+5*rank and q.cooldownTicks==millisecondsToTicks(1750)
  doAssert w.damage==[100'i32,175,275,350][rank-1]
  doAssert w.manaCost==55+20*rank and w.cooldownTicks==ticks(6)
  doAssert w.projectileSpeed==referenceStep(9999)
  doAssert q.range==referenceDistance(700) and w.range==q.range
  doAssert e.passive and e.bonusPercent==3+2*rank and e.range==referenceDistance(1025)
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==2*rank-1
for rank in 1'i32 .. 3:
  let r=TempestReckoning.abilitySpec(rank)
  doAssert r.damage==100+125*rank and r.manaCost==[225'i32,325,450][rank-1]
  doAssert r.cooldownTicks==ticks(90) and r.targetKind==SelfSpellTarget
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)
  doAssert r==TempestReckoning.abilitySpec(rank,25)
block:
  let g=newGame(arena,100000,MatchPlayerCount,false,ReplayData())
  let picker=g.world.heroes[g.world.draftOrder[g.world.draftTurn]]
  doAssert g.world.heroAvailable(Stormcaller.ord.int32,picker.id)
  doAssert g.world.applyDraft(picker.id,Stormcaller.ord.int32)
  doAssert picker.class==Stormcaller and picker.maxHp==511 and g.world.heroes.len==10

echo "Checking current-life passive: rank, fractional life, range, fog and immunity"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=rank
  w.heroes[1].hp=1000;w.heroes[1].damageRemainder=5000
  w.heroes[1].position.z=referenceDistance(1025)
  for cell in w.teamVisible[RedTeam.ord].mitems:cell=0
  w.release(SkyfireBolt,1)
  let scaled=9995000'i64*(3+2*rank) div 100 * 75 div 100
  doAssert int64(w.heroes[1].hp)*10000-w.heroes[1].damageRemainder==9995000-scaled
  doAssert w.heroes[2].hp==10000 and w.heroes[0].hp==10000
  doAssert w.footmen[0].hp==10000-100*(3+2*rank)
block:
  let w=fixture()
  w.heroes[1].grove.repelTicks=ticks(5)
  w.release(CircuitSurge,1)
  doAssert w.heroes[1].hp==10000
  doAssert w.heroes[2].hp==10000
block:
  let w=fixture()
  w.heroes[1].position.z=referenceDistance(1025)+1
  w.release(CircuitSurge,1)
  doAssert w.heroes[1].hp==10000

echo "Checking chain delays, full damage, bounded count, no revisits and nearest targets"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.heroes[2].position.z=referenceDistance(10000)
  w.footmen.setLen(0)
  for i in 0 ..< 20:
    w.footmen.add Footman(id:1000+i.int32,team:BlueTeam,hp:10000,
      position:WorldPoint(z:referenceDistance(201+100*i.int32)))
  w.release(CircuitSurge,rank)
  let start=w.tick
  w.advance(millisecondsToTicks(250)-1)
  doAssert w.heroes[1].hp==10000
  w.advance(1)
  doAssert w.heroes[1].hp==10000-(CircuitSurge.abilitySpec(rank).damage*75 div 100)
  doAssert w.footmen[0].hp==10000
  w.advance(millisecondsToTicks(250*16))
  var hit=1
  for c in w.footmen:
    if c.hp<10000:
      inc hit
      doAssert c.hp==10000-CircuitSurge.abilitySpec(rank).damage
  doAssert hit==CircuitSurge.abilitySpec(rank).extraTargets+1
  doAssert w.heroes[2].hp==10000
  discard start
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.release(CircuitSurge,1)
  w.advance(millisecondsToTicks(250))
  for cell in w.teamVisible[RedTeam.ord].mitems:cell=0
  w.advance(millisecondsToTicks(250))
  doAssert w.footmen[0].hp==10000 # Bounce targets require visibility.

echo "Checking bolt stun precedes delayed damage, and immunity excludes both"
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.release(SkyfireBolt,4)
  w.advance(1)
  doAssert w.heroes[1].controls[StunControl].ends>w.tick
  doAssert w.heroes[1].hp==10000
  let stunEnd=w.heroes[1].controls[StunControl].ends
  w.advance(millisecondsToTicks(250))
  doAssert w.heroes[1].hp==9738 and w.heroes[1].damageRemainder==5000
  doAssert w.heroes[1].controls[StunControl].ends==stunEnd # No second stun on damage.

block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.release(SkyfireBolt,4)
  w.heroes[1].grove.repelTicks=ticks(5) # Immunity acquired after release.
  w.advance(millisecondsToTicks(300))
  doAssert w.heroes[1].hp==10000 and w.heroes[1].controls[StunControl].ends==0

echo "Checking global hero cohort, no creep hit, fog, immunity and caster death"
for rank in 1'i32 .. 3:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.heroes[2].position.z=referenceDistance(5000)
  w.heroes[1].grove.repelTicks=ticks(5)
  for cell in w.teamVisible[RedTeam.ord].mitems:cell=0
  w.release(TempestReckoning,rank,100)
  doAssert w.stormSights.len==2
  w.heroes[0].hp=0
  w.advance(millisecondsToTicks(250))
  doAssert w.heroes[1].hp==10000
  doAssert w.heroes[2].hp==10000-(100+125*rank)*75 div 100
  doAssert w.footmen[0].hp==10000
  doAssert w.stormTrueSight(RedTeam,w.heroes[2].position)
  doAssert not w.stormTrueSight(BlueTeam,w.heroes[2].position)
  let c=w.clone()
  let old=Game(world:w).stateHash()
  inc w.stormSights[0].ends
  doAssert Game(world:w).stateHash()!=old
  w.restore(c)
  doAssert Game(world:w).stateHash()==old

block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.heroes[1].hp=0;w.heroes[1].state=Dying
  w.release(TempestReckoning,1,100)
  doAssert w.stormSights.len==2 # Source M53 does not filter dead hero handles.
  w.advance(millisecondsToTicks(250))
  doAssert w.heroes[1].hp==0

echo "Checking flying reveal, fixed center, three-second expiry and explored memory"
block:
  let g=newGame(arena,100000,MatchPlayerCount,false,ReplayData())
  let w=g.world
  for h in w.heroes:h.hp=0
  for b in w.buildings.mitems:b.hp=0
  for f in w.forts.mitems:f.hp=0
  w.footmen.setLen(0)
  let point=WorldPoint(x:referenceDistance(3000),z:referenceDistance(-1000))
  w.stormSights.add StormSight(team:RedTeam,position:point,ends:w.tick+ticks(3))
  w.rebuildVision()
  doAssert w.visible(RedTeam,point) and not w.visible(BlueTeam,point)
  doAssert w.stormTrueSight(RedTeam,WorldPoint(x:point.x+referenceDistance(900),z:point.z))
  doAssert not w.stormTrueSight(RedTeam,WorldPoint(x:point.x+referenceDistance(900)+1,z:point.z))
  let cell=(point.z div WorldScale+GridTiles div 2)*GridTiles+point.x div WorldScale+GridTiles div 2
  doAssert w.teamExplored[0][cell]>0
  w.tick+=ticks(3)
  w.rebuildVision()
  doAssert not w.visible(RedTeam,point)
  doAssert w.teamExplored[0][cell]>0 and not w.stormTrueSight(RedTeam,point)

echo "Checking real windups, costs, cooldowns, cancellation and immune self-casting"
block:
  let g=newGame(arena,100000,MatchPlayerCount,false,ReplayData(),drafting=false)
  let w=g.world
  let h=w.heroes[0]
  let enemy=w.heroes[5]
  h.class=Stormcaller;h.level=25;h.abilityLevels=[4'i32,4,4,3]
  h.refreshHeroStats();h.hp=h.maxHp;h.mana=1000;h.maxMana=1000;h.spellsReady=false
  h.state=Marching
  var point=h.position;point.z+=referenceDistance(200)
  enemy.place(point);enemy.hp=10000;enemy.maxHp=10000;enemy.state=Marching
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,enemy.id)
  doAssert h.mana==1000 and enemy.hp==10000
  doAssert w.applyStop(h.id)
  w.tick+=CircuitSurge.abilitySpec(4).castTicks
  w.advanceSpells()
  doAssert h.mana==1000 and enemy.hp==10000 and w.stormSights.len==0
  h.grove.repelTicks=ticks(5)
  doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,h.id)
  doAssert h.mana==1000
  w.tick+=TempestReckoning.abilitySpec(3).castTicks
  w.advanceSpells()
  doAssert h.mana==550 and h.cooldowns[UltimateAbility]==ticks(90)
  doAssert h.charges[UltimateAbility]==0 and w.stormSights.len>0
  doAssert enemy.hp==9175 # 11% current life, then 25% hero resistance.
  let snapshot=w.clone()
  let old=g.stateHash()
  w.advance(millisecondsToTicks(250))
  doAssert enemy.hp==8819 and enemy.damageRemainder==2500
  w.restore(snapshot)
  doAssert g.stateHash()==old

echo "Checking the stun missile follows moving targets instead of a launch-distance deadline"
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  let e=w.heroes[1]
  e.position.z=referenceDistance(600)
  let step=referenceStep(9999)
  let originalArrival=(referenceDistance(600)+step-1) div step
  w.release(SkyfireBolt,4)
  e.position.z=referenceDistance(1200)
  w.advance(originalArrival)
  doAssert e.controls[StunControl].ends==0 and not w.casts[0].carrierHit
  doAssert e.hp==10000
  let arrival=(referenceDistance(1200)+step-1) div step
  w.advance(arrival-originalArrival)
  doAssert e.controls[StunControl].ends==w.tick+millisecondsToTicks(10)
  doAssert e.hp==10000 and w.casts[0].carrierHit
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.heroes[1].position.z=referenceDistance(700)
  w.release(SkyfireBolt,4)
  w.heroes[1].position.z=referenceDistance(100)
  w.advance(1)
  doAssert w.heroes[1].controls[StunControl].ends>w.tick
  doAssert w.stormSights[0].position.z==referenceDistance(700) # Reveal center does not chase.
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.heroes[0].position=WorldPoint(x:referenceDistance(500),z:referenceDistance(500))
  w.heroes[1].position=WorldPoint(x:referenceDistance(500),z:referenceDistance(1100))
  w.release(SkyfireBolt,4)
  w.advance(1)
  doAssert w.heroes[1].controls[StunControl].ends==0
  # Change direction after launch; the invisible carrier must turn as well.
  w.heroes[1].position=WorldPoint(x:referenceDistance(1700),z:referenceDistance(500))
  w.advance(1)
  doAssert w.casts[0].origin.x>referenceDistance(500)
  doAssert w.casts[0].origin.z<referenceDistance(500)+referenceStep(9999)
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.footmen[0].position.z=referenceDistance(600)
  w.release(SkyfireBolt,4,1000)
  w.footmen[0].position.z=referenceDistance(100)
  w.advance(1)
  doAssert w.footmen[0].controls[StunControl].ends>w.tick
  w.advance(millisecondsToTicks(250))
  doAssert w.footmen[0].hp==9650

echo "Checking delayed damage and the homing stun finish independently after long teleports"
for immune in [false,true]:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.release(SkyfireBolt,4)
  w.heroes[1].position.z=referenceDistance(4000)
  w.advance(millisecondsToTicks(250))
  doAssert w.heroes[1].hp==9738 and w.heroes[1].damageRemainder==5000
  doAssert not w.casts[0].resolved and not w.casts[0].carrierHit
  doAssert w.heroes[1].controls[StunControl].ends==0
  w.heroes[0].hp=0
  if immune:w.heroes[1].grove.repelTicks=ticks(5)
  let step=referenceStep(9999)
  let arrival=(referenceDistance(4000)+step-1) div step
  w.advance(arrival-millisecondsToTicks(250))
  doAssert w.casts[0].resolved and w.casts[0].carrierHit
  doAssert (w.heroes[1].controls[StunControl].ends>w.tick)==not immune
  doAssert w.heroes[1].hp==9738 and w.heroes[1].damageRemainder==5000 # No repeated nuke.
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.heroes[1].hp=100
  w.release(SkyfireBolt,4)
  w.heroes[1].position.z=referenceDistance(4000)
  w.advance(millisecondsToTicks(250)+1)
  doAssert w.heroes[1].hp<=0 and w.casts[0].resolved
  doAssert w.heroes[1].controls[StunControl].ends==0
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.release(SkyfireBolt,4)
  w.heroes[1].position.z=referenceDistance(4000)
  w.advance(4)
  let snapshot=w.clone()
  let hash=Game(world:w).stateHash()
  inc w.casts[0].origin.x
  doAssert Game(world:w).stateHash()!=hash
  w.restore(snapshot)
  w.advance(10)
  let expected=Game(world:w).stateHash()
  w.restore(snapshot)
  w.advance(10)
  doAssert Game(world:w).stateHash()==expected

echo "Checking all due chain hops, independent casts and snapshot reproduction"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.heroes[2].position.z=referenceDistance(10000)
  w.footmen.setLen(0)
  for i in 0 ..< 20:
    w.footmen.add Footman(id:1000+i.int32,team:BlueTeam,hp:10000,
      position:WorldPoint(z:referenceDistance(201+100*i.int32)))
  w.release(CircuitSurge,rank)
  w.heroes[0].hp=0;w.heroes[0].state=Dying
  let snapshot=w.clone()
  let start=w.tick
  w.tick=start+millisecondsToTicks(4000)
  w.advanceSpells()
  let spec=CircuitSurge.abilitySpec(rank)
  var hits=1
  doAssert w.heroes[1].hp==10000-spec.damage*75 div 100
  for creep in w.footmen:
    if creep.hp<10000:
      inc hits
      doAssert creep.hp==10000-spec.damage
  doAssert hits==spec.extraTargets+1
  doAssert w.casts.len==1 and w.casts[0].resolved
  doAssert w.casts[0].hitIds.len==hits
  let hash=Game(world:w).stateHash()
  w.advanceSpells()
  doAssert Game(world:w).stateHash()==hash
  w.restore(snapshot)
  w.tick=start+millisecondsToTicks(4000);w.advanceSpells()
  doAssert Game(world:w).stateHash()==hash
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.heroes[2].position.z=referenceDistance(10000)
  w.release(CircuitSurge,1)
  w.release(CircuitSurge,1)
  w.tick+=millisecondsToTicks(1000)
  w.advanceSpells()
  doAssert w.heroes[1].hp==10000-2*85*75 div 100
  doAssert w.footmen[0].hp==10000-2*85
  doAssert w.casts.len==2 and w.casts[0].resolved and w.casts[1].resolved
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=0
  w.release(CircuitSurge,1)
  for cell in w.teamVisible[RedTeam.ord].mitems:cell=0
  w.tick+=millisecondsToTicks(2000)
  w.advanceSpells()
  doAssert w.heroes[1].hp<10000 # Already-selected initial victim.
  doAssert w.footmen[0].hp==10000 # Further hops still require visibility.

echo "Checking lightning helpers capture rank and chain limit at release"
for slot in [PrimaryAbility,SecondaryAbility,UltimateAbility]:
  let lastRank=if slot==UltimateAbility:3'i32 else:4'i32
  for rank in 2'i32 .. lastRank:
    let w=fixture()
    let h=w.heroes[0]
    h.level=16;h.abilityLevels=[0'i32,0,0,0]
    h.abilityLevels[slot]=rank-1
    if slot==PrimaryAbility:
      for i in 1 .. 17:
        w.footmen.add Footman(id:1000+i.int32,team:BlueTeam,hp:10000,
          position:WorldPoint(z:referenceDistance(300)))
    let ability=heroAbility(h.class,slot)
    let spec=ability.abilitySpec(rank)
    let windup=spec.castTicks
    doAssert w.applyCastTarget(h.id,slot.ord.int32,if slot==UltimateAbility:h.id else:101'i32)
    w.advance(windup div 2)
    let pending=w.clone()
    doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.advance(windup-windup div 2)
    doAssert w.casts[0].released and w.casts[0].level==rank
    doAssert w.heroes[1].hp==10000 and w.heroes[2].hp==10000
    if rank<lastRank:doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    let travel=millisecondsToTicks(250*(if slot==PrimaryAbility:spec.extraTargets+1 else:1))
    w.advance(travel)
    doAssert w.heroes[1].hp==10000-spec.damage*75 div 100
    if slot==PrimaryAbility:
      var hit=1
      for unit in w.footmen:
        if unit.hp<10000:
          inc hit
          doAssert unit.hp==10000-spec.damage
      doAssert hit==spec.extraTargets+1
      doAssert w.heroes[2].hp==10000 # Outside the chain neighborhood.
    elif slot==SecondaryAbility:
      doAssert w.heroes[2].hp==10000
      doAssert w.footmen[0].hp==10000
    else:
      doAssert w.heroes[2].hp==10000-spec.damage*75 div 100
      doAssert w.footmen[0].hp==10000 # Global helper targets heroes only.
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.advance(windup-windup div 2)
    if rank<lastRank:doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.advance(travel)
    doAssert Game(world:w).stateHash()==hash

echo "Stormcaller tests passed"
