## Normal 6.78c ranged poison carry; old attack-band bonus, not a ground zone.
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(tick:1,stats:newCombatStats(3),rng:initRng(61),heroes: @[
    Hero(id:100,class:VenomArcher,team:RedTeam,level:25,hp:10000,maxHp:10000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:101,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(100))),
    Hero(id:105,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(500)))])
  for i,h in result.heroes:result.stats.teams[i]=h.team.ord
  result.footmen= @[Footman(id:1000,team:BlueTeam,hp:FootmanHp,
    position:WorldPoint(z:referenceDistance(300)))]
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems:cell=255

proc advance(w:World,count:int32) =
  for i in 0 ..< count:
    inc w.tick
    for h in w.heroes:
      var unit=h
      w.tickGroveStatus(unit)
    for c in w.footmen.mitems:w.tickGroveStatus(c)
    w.updateVenomMechanics()
    w.advanceSpells()
    w.advanceTowerShots()

proc magic(w:World,source,target:int32,ability=ArcaneMeteor) =
  w.casts.add SpellCast(ability:ability,heroId:source,targetId:target,level:1,
    released:true,impact:w.tick,ends:w.tick+10)
  w.advanceSpells()

proc physical(w:World,source,target,amount:int32,rank=0'i32) =
  var point=w.heroes[w.heroIndex(target)].position
  point.y+=WorldScale
  w.towerShots.add TowerShot(sourceId:source,targetId:target,team:BlueTeam,
    damage:amount,causticRank:rank,position:point,started:w.tick-1)
  w.advanceTowerShots()

echo "Checking source stats, at least twelve choices, rank tables and gates"
doAssert HeroClassCount>=12 and MatchPlayerCount==10
doAssert VenomArcher.heroSpec.name=="Venom Archer"
doAssert VenomArcher.heroMaxHp(1)==530 and VenomArcher.heroMaxHp(25)==1385
doAssert VenomArcher.heroMaxMana(1)==195 and VenomArcher.heroMaxMana(25)==754
doAssert VenomArcher.heroDamage(1)==45 and VenomArcher.heroDamage(25)==105
doAssert VenomArcher.heroArmorHundredths(1)==194
doAssert VenomArcher.heroMovePerTick(25)==referenceStep(285)
doAssert VenomArcher.heroAttackRange==referenceDistance(575)
doAssert VenomArcher.heroSpec.reference.projectileSpeed==1200
for rank in 1'i32 .. 4:
  let q=CausticBolts.abilitySpec(rank)
  let w=WitheringVenom.abilitySpec(rank)
  let e=BarbedScales.abilitySpec(rank)
  doAssert q.damage==4+6*rank and q.attackBonus==1
  doAssert q.slowPercent==10*rank and q.manaCost==20 and q.durationTicks==ticks(2)
  doAssert q.cooldownTicks==ticks([4'i32,3,0,0][rank-1]) and q.autocast
  doAssert w.passive and w.bonusPercent==40*rank
  doAssert e.passive and e.damage==5+5*rank and e.bonusPercent==5+5*rank
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==2*rank-1
for rank in 1'i32 .. 3:
  let r=VirulentSting.abilitySpec(rank)
  doAssert r.damage==[60'i32,100,145][rank-1] and r.slowPercent==20+20*rank
  doAssert r.manaCost==[125'i32,175,250][rank-1]
  doAssert r.cooldownTicks==ticks([80'i32,50,30][rank-1])
  doAssert r.durationTicks==millisecondsToTicks(5100) and r.range==referenceDistance(500)
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)

echo "Checking all five health bands, inclusive boundaries, flooring and non-heroes"
for rank in 1'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[SecondaryAbility]=rank
  let e=w.heroes[1]
  e.maxHp=1000
  for (health,factor) in [(1000,1),(801,1),(800,2),(601,2),(600,4),(401,4),(400,8),(201,8),(200,16),(1,16)]:
    e.hp=health.int32
    doAssert w.venomBandBonus(h,e.id)==5*rank*factor.int32 div 2
  w.footmen[0].hp=FootmanHp
  doAssert w.venomBandBonus(h,1000)==5*rank div 4
  w.footmen[0].hp=1
  doAssert w.venomBandBonus(h,1000)==20*rank
  e.team=RedTeam
  doAssert w.venomBandBonus(h,e.id)==0

block:
  let w=fixture()
  w.heroes[1].maxHp=1000;w.heroes[1].hp=801;w.heroes[1].damageRemainder=9999
  doAssert w.venomBandBonus(w.heroes[0],101)==10 # 800.0001 HP is still above 80%.
  w.heroes[1].hp=800
  doAssert w.venomBandBonus(w.heroes[0],101)==20

echo "Checking two nonstacking poison pulses, phase-preserving refresh and lethal damage"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.applyVenomPoison(CausticBolts,100,101,rank)
  w.advance(1)
  doAssert w.heroes[1].venom.moveSlow==10*rank
  doAssert w.heroes[1].venom.attackSlow==10*rank
  w.advance(millisecondsToTicks(1000)-1)
  doAssert w.heroes[1].hp==10000-(4+6*rank)*75 div 100
  w.advance(millisecondsToTicks(2000)-millisecondsToTicks(1000))
  doAssert w.heroes[1].hp==10000-2*(4+6*rank)*75 div 100
  doAssert w.venomPoisons.len==0 and w.heroes[1].venom.moveSlow==0
block:
  let w=fixture()
  w.applyVenomPoison(CausticBolts,100,101,1)
  w.advance(20)
  w.applyVenomPoison(CausticBolts,100,101,4)
  doAssert w.venomPoisons.len==1
  w.advance(millisecondsToTicks(1000)-20)
  doAssert w.heroes[1].hp==9979 # Latest rank, original pulse clock.
  w.heroes[0].hp=0;w.heroes[0].state=Dying
  w.heroes[1].hp=1
  w.advance(ticks(2))
  doAssert w.heroes[1].hp<=0

block:
  let w=fixture()
  w.applyVenomPoison(CausticBolts,100,101,4)
  w.advance(1)
  inc w.heroes[1].venom.dispelSerial
  w.advance(ticks(3))
  doAssert w.heroes[1].hp==10000 and w.heroes[1].venom.moveSlow==0

echo "Checking extra magic resistance, pure damage, retaliation, pinned rank and immunity"
block:
  let w=fixture()
  let h=w.heroes[0]
  # Lina rank-one nuke is 450; ordinary hero resistance then 25% extra resistance.
  w.magic(101,100) # Rank-one Arcane Meteor supplies 450 magical damage.
  doAssert h.hp==9747 and h.damageRemainder==1250
  doAssert w.venomPoisons.len==1 and w.venomPoisons[0].kind==BarbedScales
  w.advance(ticks(1))
  doAssert w.heroes[1].hp==9982 # 25*75%, floored, fractional carry retained.
  doAssert w.heroes[1].venom.moveSlow==25
  h.abilityLevels[PassiveAbility]=1
  w.physical(101,100,10)
  doAssert w.venomPoisons.len==1 and w.venomPoisons[0].rank==4
  let before=h.hp
  w.casts.add SpellCast(ability:VoidBlade,heroId:101,targetId:100,level:4,
    released:true,position:h.position,effectStarted:w.tick-1,ends:w.tick+10)
  w.advanceSpells()
  doAssert h.hp==before-100 # Pure damage is not reduced by Barbed Scales.
block:
  let w=fixture()
  w.heroes[1].grove.repelTicks=ticks(10)
  w.physical(101,100,100)
  doAssert w.venomPoisons.len==0
  w.physical(10,100,100) # Tower sources are excluded.
  doAssert w.venomPoisons.len==0
block:
  let w=fixture()
  w.physical(101,100,100)
  w.advance(millisecondsToTicks(4000))
  doAssert w.heroes[1].hp==9925 # Four 25-damage pulses, hero resistance.
  doAssert w.venomPoisons.len==1 # Strict expiry is checked at the next callback.
  w.advance(ticks(1))
  doAssert w.venomPoisons.len==0 and w.heroes[1].venom.moveSlow==0

echo "Checking homing ultimate, five pulses, decaying slows, immunity and caster death"
for rank in 1'i32 .. 3:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[UltimateAbility]=rank
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,101)
  w.advance(millisecondsToTicks(300))
  doAssert w.venomPoisons.len==0
  w.advance(ticks(1))
  doAssert w.venomPoisons.len==1
  let impact=w.venomPoisons[0].started
  h.hp=0;h.state=Dying
  w.advance(1)
  doAssert w.heroes[1].venom.moveSlow==20+20*rank
  let remaining=impact+millisecondsToTicks(1000)-w.tick
  w.advance(remaining)
  doAssert w.heroes[1].venom.moveSlow==(20+20*rank)*4 div 5
  w.advance(impact+millisecondsToTicks(5100)-w.tick)
  doAssert w.heroes[1].hp==10000-VirulentSting.abilitySpec(rank).damage*5*75 div 100
  doAssert w.venomPoisons.len==0 and w.heroes[1].venom.strikeTicks==0
block:
  let w=fixture()
  w.heroes[1].grove.repelTicks=ticks(10)
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,101)
  w.advance(ticks(1))
  doAssert w.venomPoisons.len==1
  w.advance(1)
  doAssert w.heroes[1].venom.moveSlow==80
  w.advance(ticks(6))
  doAssert w.heroes[1].hp==10000

echo "Checking allied hero deny boundary, original deny rewards and clone/hash state"
block:
  let w=fixture()
  let ally=w.heroes[1]
  let denier=w.heroes[2]
  ally.maxHp=1000;ally.hp=250
  w.applyVenomPoison(VirulentSting,100,101,1)
  doAssert not w.canDeny(denier,ally.id)
  ally.hp=249
  doAssert w.canDeny(denier,ally.id)
  doAssert not w.canDeny(ally,ally.id)
  let gold=denier.gold
  let xp=denier.totalXp
  doAssert w.applyAttackTarget(105,101)
  w.physical(105,101,1000)
  doAssert ally.hp<=0 and w.denyEffects.len==1
  doAssert denier.gold==gold and denier.totalXp==xp
  let c=w.clone()
  let old=Game(world:w).stateHash()
  inc w.venomPoisons[0].rank
  doAssert Game(world:w).stateHash()!=old
  w.restore(c)
  doAssert Game(world:w).stateHash()==old

echo "Checking real manual/autocast attacks, mana/cooldown, target rank snapshot and evasion"
proc battle():Game =
  result=newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for h in w.heroes:
    h.hp=0;h.state=Dying;h.deathTicks= -100000
  for b in w.buildings.mitems:b.hp=0
  let h=w.heroes[0]
  h.class=VenomArcher;h.level=1;h.abilityLevels=[1'i32,1,0,0]
  h.refreshHeroStats();h.hp=h.maxHp;h.state=Marching;h.mana=1000;h.maxMana=1000;h.spellsReady=false
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  let e=w.heroes[5]
  e.class=DemonHunter;e.hp=10000;e.maxHp=10000;e.state=Marching
  e.abilityLevels=[0'i32,0,4,0];e.night.evadeFailures=100
  var point=h.position;point.z+=referenceDistance(500);e.place(point)
  w.applyControl(e.id,StunControl,ticks(100))
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255

block:
  let g=battle()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,h.id)
  doAssert h.abilityToggled(PrimaryAbility)
  doAssert w.applyAttackTarget(h.id,e.id)
  var fired=0
  for i in 0 ..< 100:
    g.tickWorld(nil)
    for shot in w.towerShots:
      if shot.sourceId==h.id and shot.started==w.tick and shot.causticRank>0:
        inc fired
        doAssert shot.causticRank==1 and shot.damage in 47 .. 49
        doAssert h.cooldowns[PrimaryAbility]==ticks(4)
    if e.night.evadeFailures==0:break
  doAssert fired==1 and e.hp==10000 and w.venomPoisons.len==0
  doAssert h.mana in 980 .. 981
  doAssert not w.applyCastTarget(h.id,PrimaryAbility.ord.int32,e.id)
  doAssert h.lastActionError==ActionCooldown
  e.abilityLevels[PassiveAbility]=0
  h.cooldowns[PrimaryAbility]=0
  h.abilityLevels[PrimaryAbility]=4
  h.swingTicks= -1;h.damageLanded=false
  for i in 0 ..< 100:
    g.tickWorld(nil)
    if w.venomPoisons.len>0:break
  doAssert w.venomPoisons.len==1 and w.venomPoisons[0].rank==4
  h.abilityLevels[PrimaryAbility]=1
  doAssert w.venomPoisons[0].rank==4

block:
  let g=battle()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  doAssert not h.abilityToggled(PrimaryAbility)
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,e.id)
  doAssert not h.abilityToggled(PrimaryAbility)
  doAssert h.heroAttackRange==referenceDistance(600)
  doAssert h.mana==1000
  let c=w.clone()
  for i in 0 ..< 14:g.tickWorld(nil)
  doAssert h.mana<1000
  w.restore(c)
  doAssert w.heroes[0].mana==1000 and w.heroes[0].ranger.manualArrowTarget==e.id

echo "Checking every due poison pulse before expiry and retaliation cleanup"
for kind in [CausticBolts,BarbedScales,VirulentSting]:
  for rank in 1'i32 .. (if kind==VirulentSting:3'i32 else:4'i32):
    let w=fixture()
    w.applyVenomPoison(kind,100,101,rank)
    let started=w.tick
    let count=if kind==CausticBolts:2'i32 elif kind==BarbedScales:4'i32 else:5'i32
    w.heroes[0].hp=0;w.heroes[0].state=Dying
    let snapshot=w.clone()
    w.tick=started+millisecondsToTicks(count*1000+100)
    w.updateVenomMechanics()
    let expected=int64(kind.abilitySpec(rank).damage)*count*7500
    doAssert (10000'i64-w.heroes[1].hp)*10000+w.heroes[1].damageRemainder==expected
    if kind==BarbedScales:
      doAssert w.venomPoisons.len==1 and w.venomPoisons[0].pulses==4
      doAssert w.heroes[1].venom.moveSlow==kind.abilitySpec(rank).slowPercent
    else:
      doAssert w.venomPoisons.len==0 and w.heroes[1].venom.moveSlow==0
    let hash=Game(world:w).stateHash()
    w.updateVenomMechanics()
    doAssert Game(world:w).stateHash()==hash # Same step cannot spend pulses twice.
    w.restore(snapshot)
    w.tick=started+millisecondsToTicks(count*1000+100);w.updateVenomMechanics()
    doAssert Game(world:w).stateHash()==hash
    if kind==BarbedScales:
      w.tick=started+millisecondsToTicks(5000);w.updateVenomMechanics()
      doAssert w.venomPoisons.len==0 and w.heroes[1].venom.moveSlow==0
      doAssert (10000'i64-w.heroes[1].hp)*10000+w.heroes[1].damageRemainder==expected
block:
  let w=fixture()
  w.applyVenomPoison(CausticBolts,100,101,1)
  w.advance(millisecondsToTicks(1500))
  w.applyVenomPoison(CausticBolts,100,101,1)
  let expires=w.venomPoisons[0].ends
  w.tick=expires;w.updateVenomMechanics()
  doAssert w.venomPoisons.len==0
  doAssert (10000'i64-w.heroes[1].hp)*10000+w.heroes[1].damageRemainder==3*10*7500

proc finishBonusWindows(g:Game,firstDeadline,secondDeadline,rank:int32):uint64 =
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  doAssert w.applyStop(h.id)
  w.advance(firstDeadline-w.tick-1)
  doAssert h.venom.bonusDamage==40*rank
  w.advance(1)
  doAssert h.venom.bonusDamage==0 and h.venom.bonusTicks==0
  e.hp=10000
  doAssert w.applyAttackTarget(h.id,e.id)
  g.tickWorld(nil)
  doAssert h.venom.bonusDamage==5*rank div 2
  let laterDeadline=w.venomBonusClears[^1].ends
  doAssert w.applyStop(h.id)
  w.advance(secondDeadline-w.tick-1)
  doAssert h.venom.bonusDamage==5*rank div 2
  w.advance(1)
  doAssert h.venom.bonusDamage==0 and h.venom.bonusTicks==0
  doAssert w.venomBonusClears.len==1
  w.advance(laterDeadline-w.tick)
  doAssert w.venomBonusClears.len==0
  g.stateHash()

echo "Checking manual poison recomputes the health-band bonus during its lock"
for rank in 1'i32 .. 4:
  let g=battle()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  h.level=7;h.abilityLevels=[4'i32,rank,0,0]
  h.refreshHeroStats();h.hp=h.maxHp;h.spellsReady=false
  e.abilityLevels=[0'i32,0,0,0]
  doAssert w.applyAttackTarget(h.id,e.id)
  g.tickWorld(nil)
  doAssert h.venom.bonusDamage==5*rank div 2
  doAssert w.applyStop(h.id)
  w.advance(3)
  e.hp=2000
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,e.id)
  g.tickWorld(nil)
  doAssert h.venom.bonusDamage==40*rank
  doAssert w.venomBonusClears.len==2
  let firstDeadline=w.venomBonusClears[0].ends
  let secondDeadline=w.venomBonusClears[1].ends
  let snapshot=w.clone()
  let hash=g.stateHash()
  inc w.venomBonusClears[0].ends
  doAssert g.stateHash()!=hash and Game(map:g.map,world:snapshot).stateHash()==hash
  w.restore(snapshot)
  let finalHash=g.finishBonusWindows(firstDeadline,secondDeadline,rank)
  w.restore(snapshot)
  doAssert g.finishBonusWindows(firstDeadline,secondDeadline,rank)==finalHash
block:
  let g=battle()
  let h=g.world.heroes[0]
  h.abilityLevels=[4'i32,0,0,0]
  doAssert g.world.applyCastTarget(h.id,PrimaryAbility.ord.int32,g.world.heroes[5].id)
  g.tickWorld(nil)
  doAssert h.venom.bonusTicks==0 and h.venom.bonusDamage==0
  doAssert g.world.venomBonusClears.len==0

echo "Checking posthumous damage creates a retaliation timer on the dead source"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=rank
  w.heroes[1].hp=0;w.heroes[1].state=Dying
  w.magic(101,100)
  doAssert w.venomPoisons.len==1 and w.venomPoisons[0].awaitsRevival
  let snapshot=w.clone()
  let hash=Game(world:w).stateHash()
  w.venomPoisons[0].awaitsRevival=false
  doAssert Game(world:w).stateHash()!=hash
  doAssert Game(world:snapshot).stateHash()==hash
  w.restore(snapshot)
  let started=w.tick
  w.advance(millisecondsToTicks(1000))
  doAssert w.venomPoisons.len==1 and w.venomPoisons[0].pulses==1
  doAssert w.heroes[1].hp==0 and w.heroes[1].venom.moveSlow==0
  w.heroes[1].hp=10000;w.heroes[1].state=Marching
  w.advance(started+millisecondsToTicks(2000)-w.tick)
  let damage=BarbedScales.abilitySpec(rank).damage
  doAssert w.heroes[1].hp==10000-damage*75 div 100
  doAssert w.heroes[1].venom.moveSlow==damage
  doAssert not w.venomPoisons[0].awaitsRevival
  w.heroes[1].hp=0;w.heroes[1].state=Dying
  w.advance(1)
  doAssert w.venomPoisons.len==0 # A later death cancels the registered timer.
  w.restore(snapshot)
  w.advance(millisecondsToTicks(1000))
  w.heroes[1].hp=10000;w.heroes[1].state=Marching
  w.advance(started+millisecondsToTicks(5000)-w.tick)
  doAssert w.heroes[1].hp==10000-3*damage*75 div 100
  doAssert w.venomPoisons.len==0 # Only the three remaining pulses can land.
block:
  let w=fixture()
  w.heroes[1].hp=0;w.heroes[1].state=Dying
  w.magic(101,100)
  w.advance(millisecondsToTicks(5000))
  doAssert w.venomPoisons.len==0 and w.heroes[1].hp==0
block:
  let g=battle()
  let w=g.world
  let h=w.heroes[0]
  let e=w.heroes[5]
  h.abilityLevels=[0'i32,0,4,0]
  e.hp=0
  e.gold=100000
  g.tickWorld(nil)
  doAssert e.state==Dying
  w.magic(e.id,h.id)
  doAssert w.venomPoisons.len==1
  let started=w.tick
  let pending=w.clone()
  w.advance(millisecondsToTicks(1000))
  doAssert w.applyBuyback(e.id)
  let revived=w.heroes[5].hp
  w.advance(started+millisecondsToTicks(2000)-w.tick)
  doAssert w.heroes[5].hp==revived-25*75 div 100
  let hash=g.stateHash()
  w.restore(pending)
  w.advance(millisecondsToTicks(1000))
  doAssert w.applyBuyback(e.id)
  w.advance(started+millisecondsToTicks(2000)-w.tick)
  doAssert g.stateHash()==hash

block:
  let w=fixture()
  w.footmen[0].hp=0;w.footmen[0].state=Dying
  w.physical(1000,100,100)
  doAssert w.venomPoisons.len==1 and w.venomPoisons[0].awaitsRevival
  let started=w.tick
  w.advance(millisecondsToTicks(500))
  w.footmen[0].hp=FootmanHp;w.footmen[0].state=Marching
  w.advance(started+millisecondsToTicks(1000)-w.tick)
  doAssert w.footmen[0].hp==FootmanHp-25
  doAssert not w.venomPoisons[0].awaitsRevival
for kind in [CausticBolts,VirulentSting]:
  let w=fixture()
  w.heroes[1].hp=0;w.heroes[1].state=Dying
  w.applyVenomPoison(kind,100,101,1)
  w.advance(1)
  doAssert w.venomPoisons.len==0

echo "Checking retaliation strict refresh boundary and shared timer deadline"
for rank in 1'i32 .. 4:
  for offset in [0'i32,1]:
    let w=fixture()
    w.applyVenomPoison(BarbedScales,100,101,rank)
    let deadline=w.venomPoisons[0].ends
    w.tick=deadline+offset
    w.updateVenomMechanics()
    let oldPulses=w.venomPoisons[0].pulses
    w.applyVenomPoison(BarbedScales,105,101,rank)
    doAssert w.venomPoisons.len==2
    doAssert w.venomPoisons[0].source==100 and w.venomPoisons[1].source==105
    doAssert w.venomPoisons[0].ends==w.venomPoisons[1].ends
    let snapshot=w.clone()
    let before=int64(w.heroes[1].hp)*10000-w.heroes[1].damageRemainder
    w.advance(millisecondsToTicks(1000))
    let after=int64(w.heroes[1].hp)*10000-w.heroes[1].damageRemainder
    doAssert before-after==2'i64*BarbedScales.abilitySpec(rank).damage*7500
    doAssert w.venomPoisons[0].pulses==oldPulses+1
    doAssert w.heroes[1].venom.moveSlow==BarbedScales.abilitySpec(rank).slowPercent
    let hash=Game(world:w).stateHash()
    w.restore(snapshot)
    w.advance(millisecondsToTicks(1000))
    doAssert Game(world:w).stateHash()==hash

echo "Checking a hit at the boundary before that tick's pending callback"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.applyVenomPoison(BarbedScales,100,101,rank)
  let deadline=w.venomPoisons[0].ends
  w.advance(deadline-w.tick-1)
  w.tick=deadline
  w.applyVenomPoison(BarbedScales,105,101,rank)
  doAssert w.venomPoisons.len==2
  w.updateVenomMechanics()
  doAssert w.venomPoisons[0].pulses==4 and w.venomPoisons[1].pulses==0
  doAssert w.heroes[1].venom.moveSlow==BarbedScales.abilitySpec(rank).slowPercent

echo "Checking pre-deadline refresh retains source/rank and late cleanup clears shared helpers"
for rank in 1'i32 .. 4:
  block:
    let w=fixture()
    w.applyVenomPoison(BarbedScales,100,101,rank)
    let deadline=w.venomPoisons[0].ends
    w.advance(deadline-w.tick-1)
    let phase=w.venomPoisons[0].next
    w.applyVenomPoison(BarbedScales,105,101,1)
    doAssert w.venomPoisons.len==1
    doAssert w.venomPoisons[0].source==100 and w.venomPoisons[0].rank==rank
    doAssert w.venomPoisons[0].next==phase and w.venomPoisons[0].ends>deadline
  block:
    let w=fixture()
    w.applyVenomPoison(BarbedScales,100,101,1)
    let firstDeadline=w.venomPoisons[0].ends
    w.advance(firstDeadline-w.tick+1)
    w.applyVenomPoison(BarbedScales,105,101,rank)
    let sharedDeadline=w.venomPoisons[1].ends
    w.advance(sharedDeadline-w.tick)
    doAssert w.venomPoisons.len==2
    let cleanup=w.venomPoisons[0].next
    doAssert cleanup<w.venomPoisons[1].next
    w.advance(cleanup-w.tick)
    doAssert w.venomPoisons.len==1
    doAssert w.venomPoisons[0].ends==0 and not w.venomPoisons[0].scalesHelper
    doAssert w.heroes[1].venom.moveSlow==0 and w.heroes[1].venom.attackSlow==0
    let remaining=w.venomPoisons[0].next
    let snapshot=w.clone()
    let hash=Game(world:w).stateHash()
    w.venomPoisons[0].scalesHelper=true
    doAssert Game(world:w).stateHash()!=hash
    w.restore(snapshot)
    doAssert Game(world:w).stateHash()==hash
    w.advance(remaining-w.tick)
    doAssert w.venomPoisons.len==0
    # A new hit before that remaining callback restores the shared deadline;
    # the old timer can pulse again, without restoring its removed helper.
    w.restore(snapshot)
    w.applyVenomPoison(BarbedScales,100,101,1)
    doAssert w.venomPoisons.len==2
    doAssert not w.venomPoisons[0].scalesHelper and w.venomPoisons[1].scalesHelper
    let before=int64(w.heroes[1].hp)*10000-w.heroes[1].damageRemainder
    w.advance(remaining-w.tick)
    let after=int64(w.heroes[1].hp)*10000-w.heroes[1].damageRemainder
    doAssert before-after==int64(BarbedScales.abilitySpec(rank).damage)*7500
    doAssert w.heroes[1].venom.moveSlow==10
    let replayHash=Game(world:w).stateHash()
    w.restore(snapshot)
    w.applyVenomPoison(BarbedScales,100,101,1)
    w.advance(remaining-w.tick)
    doAssert Game(world:w).stateHash()==replayHash

block:
  let w=fixture()
  w.applyVenomPoison(BarbedScales,100,101,1)
  w.advance(w.venomPoisons[0].ends-w.tick+1)
  w.applyVenomPoison(BarbedScales,105,101,4)
  w.heroes[1].grove.repelTicks=ticks(5)
  let cleanup=w.venomPoisons[0].next
  w.advance(cleanup-w.tick)
  doAssert w.venomPoisons.len==1 and w.venomPoisons[0].ends==0
  doAssert w.heroes[1].venom.moveSlow==0
  w.advance(w.venomPoisons[0].next-w.tick)
  doAssert w.venomPoisons.len==0

echo "Checking Virulent Sting release position and impact-anchored poison"
for rank in 1'i32 .. 3:
  for offset in [-80'i32,80]:
    let w=fixture()
    let h=w.heroes[0]
    let e=w.heroes[1]
    h.abilityLevels[UltimateAbility]=rank
    e.position=WorldPoint(x:referenceDistance(300))
    let spec=VirulentSting.abilitySpec(rank)
    doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,e.id)
    w.advance(millisecondsToTicks(150))
    h.position=WorldPoint(x:referenceDistance(offset))
    let pending=w.clone()
    w.advance(spec.castTicks-millisecondsToTicks(150)-1)
    doAssert not w.casts[0].released and h.mana==10000
    w.advance(1)
    doAssert w.casts[0].released and w.casts[0].origin==h.position
    doAssert w.casts[0].position==h.position # Travel starts on the next step.
    doAssert h.mana==10000-spec.manaCost and h.cooldowns[UltimateAbility]==spec.cooldownTicks
    doAssert w.venomPoisons.len==0 and e.hp==10000 and e.venom.strikeTicks==0
    let distance=referenceDistance(300-offset)
    let travel=(distance+referenceStep(1200)-1) div referenceStep(1200)
    h.position.x=referenceDistance(7000);h.hp=0;h.state=Dying
    w.advance(travel-1)
    doAssert not w.casts[0].resolved and w.venomPoisons.len==0
    w.advance(1)
    doAssert w.casts[0].resolved and w.venomPoisons.len==1
    doAssert w.venomPoisons[0].started==w.tick and e.hp==10000
    let impact=w.tick
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    w.advance(spec.castTicks-millisecondsToTicks(150))
    let restored=w.heroes[0]
    restored.position.x=referenceDistance(7000);restored.hp=0;restored.state=Dying
    w.advance(travel)
    doAssert Game(world:w).stateHash()==hash
    let victim=w.heroes[1]
    w.advance(1)
    doAssert victim.venom.moveSlow==spec.slowPercent
    w.advance(impact+millisecondsToTicks(1000)-w.tick-1)
    doAssert victim.hp==10000
    w.advance(1)
    doAssert (10000'i64-victim.hp)*10000+victim.damageRemainder==int64(spec.damage)*7500
    doAssert victim.venom.moveSlow==spec.slowPercent*4 div 5

echo "Venom Archer tests passed"
