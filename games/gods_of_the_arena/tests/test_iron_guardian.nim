## Map-derived frontend initiator: forced orders, killing curse, reactive spins.
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(tick:1,stats:newCombatStats(3),rng:initRng(61),heroes: @[
    Hero(id:100,class:IronGuardian,team:RedTeam,level:25,hp:10000,maxHp:10000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:101,class:Ranger,team:RedTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(200))),
    Hero(id:105,class:Ranger,team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(100)))])
  for i,h in result.heroes:result.stats.teams[i]=h.team.ord
  result.footmen= @[
    Footman(id:1000,team:BlueTeam,hp:10000,position:WorldPoint(z:referenceDistance(300))),
    Footman(id:1001,team:BlueTeam,hp:10000,position:WorldPoint(z:referenceDistance(301)))]
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems:cell=255

proc advance(w:World,count:int32) =
  for i in 0 ..< count:
    inc w.tick
    for h in w.heroes:
      var unit=h
      w.tickGroveStatus(unit)
    for unit in w.footmen.mitems:w.tickGroveStatus(unit)
    w.updateGuardianMechanics()
    w.advanceSpells()
    w.advanceTowerShots()

let arena=generateMap(54)
echo "Checking expansion draft choices, ten seats, stats and gates"
doAssert HeroClassCount>=11 and MatchPlayerCount==10
doAssert IronGuardian.heroSpec.name=="Iron Guardian"
doAssert IronGuardian.heroMaxHp(1)==625 and IronGuardian.heroMaxHp(25)==1765
doAssert IronGuardian.heroMaxMana(1)==234 and IronGuardian.heroMaxMana(25)==728
doAssert IronGuardian.heroDamage(1)==51 and IronGuardian.heroDamage(25)==111
doAssert IronGuardian.heroArmorHundredths(1)==180
doAssert IronGuardian.heroMovePerTick(25)==referenceStep(290)
doAssert IronGuardian.heroSpec.reference.baseHealthRegenHundredths==200
for rank in 1'i32 .. 4:
  let q=IronChallenge.abilitySpec(rank)
  let w=SearingGrudge.abilitySpec(rank)
  let e=ReprisalWhirl.abilitySpec(rank)
  doAssert q.armorBonus==40 and q.range==referenceDistance(300)
  doAssert q.cooldownTicks==ticks(10) and q.manaCost==70+10*rank
  doAssert q.durationTicks==millisecondsToTicks(1000+500*rank)
  doAssert w.damage==9+6*rank and w.durationTicks==ticks(7+3*rank)
  doAssert w.cooldownTicks==ticks(25-5*rank) and w.manaCost==65+10*rank
  doAssert w.range==referenceDistance(900) and w.slowPercent==8
  doAssert e.passive and e.damage==65+35*rank and e.procPercent==17
  doAssert e.cooldownTicks==millisecondsToTicks(600-50*rank)
  doAssert e.damageKind==PhysicalDamage and e.range==referenceDistance(300)
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==2*rank-1
for rank in 1'i32 .. 3:
  let r=SeveringVerdict.abilitySpec(rank)
  doAssert r.damage==[150'i32,250,300][rank-1]
  doAssert r.bonusPercent==[300'i32,450,625][rank-1]
  doAssert r.range==referenceDistance(150) and r.manaCost==80+40*rank
  doAssert r.cooldownTicks==ticks(85-10*rank)
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)

block:
  let g=newGame(arena,100000,MatchPlayerCount,false,ReplayData())
  let w=g.world
  let picker=w.heroes[w.draftOrder[w.draftTurn]]
  doAssert w.heroAvailable(IronGuardian.ord.int32,picker.id)
  doAssert w.applyDraft(picker.id,IronGuardian.ord.int32)
  doAssert picker.class==IronGuardian and picker.maxHp==625
  doAssert w.heroes.len==10

echo "Checking fixed taunt cohort, immunity, command rejection and armor timer"
for rank in 1'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[2]
  h.abilityLevels[PrimaryAbility]=rank
  enemy.grove.repelTicks=ticks(10)
  enemy.portalEnds=w.tick+ticks(10)
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,h.id)
  w.advance(millisecondsToTicks(300))
  doAssert h.guardian.callTicks==IronChallenge.abilitySpec(rank).durationTicks
  doAssert enemy.guardian.tauntSource==h.id and enemy.guardian.tauntTicks>0
  doAssert enemy.portalEnds==0
  doAssert w.footmen[0].guardian.tauntTicks>0
  doAssert w.footmen[1].guardian.tauntTicks==0
  doAssert w.heroes[1].guardian.tauntTicks==0
  doAssert not w.applyWalkTo(enemy.id,60,60)
  doAssert enemy.lastActionError==ActionTaunted
  doAssert not w.applyAttackTarget(enemy.id,101)
  enemy.position.z=referenceDistance(1000)
  w.advance(1)
  doAssert enemy.attackObjectId==h.id
  w.advance(IronChallenge.abilitySpec(rank).durationTicks)
  doAssert h.guardian.callTicks==0 and enemy.guardian.tauntTicks==0
  doAssert w.applyWalkTo(enemy.id,60,60)

block:
  let w=fixture()
  let h=w.heroes[0]
  h.level=1
  h.guardian.callTicks=ticks(3)
  var point=h.position;point.y+=WorldScale
  w.towerShots.add TowerShot(sourceId:105,targetId:100,team:BlueTeam,
    damage:100,position:point,started:w.tick-1)
  w.advanceTowerShots()
  doAssert h.hp==9972 # 100 damage against 1.8 + 40 armor, with fractional carry.
  h.guardian.callTicks=0
  w.towerShots.add TowerShot(sourceId:105,targetId:100,team:BlueTeam,
    damage:100,position:point,started:w.tick-1)
  w.advanceTowerShots()
  doAssert h.hp==9882

echo "Checking fixed rank, one-second poison clock, full duration and caster death"
for rank in 1'i32 .. 4:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[2]
  h.abilityLevels[SecondaryAbility]=rank
  doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,enemy.id)
  w.advance(millisecondsToTicks(300))
  doAssert enemy.hp==10000 and enemy.guardian.hungerTicks>0
  let launched=w.tick
  h.abilityLevels[SecondaryAbility]=4
  h.hp=0;h.state=Dying
  w.advance(millisecondsToTicks(1000)-1)
  doAssert enemy.hp==10000
  w.advance(1)
  doAssert enemy.hp==10000-(9+6*rank)*75 div 100
  w.advance(millisecondsToTicks(1000*(7+3*rank))-millisecondsToTicks(1000))
  doAssert w.tick==launched+millisecondsToTicks(1000*(7+3*rank))
  doAssert w.grudges.len==0 and enemy.guardian.hungerTicks==0
  doAssert enemy.hp==10000-(9+6*rank)*(7+3*rank)*75 div 100

block:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[2]
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300)+4)
  doAssert h.guardian.hungerMovePercent==8
  let normal=Ranger.heroMovePerTick(1)
  doAssert enemy.heroMoveSpeed==normal*92 div 100
  # A curse persists through immunity, but its magical pulses cannot damage it.
  enemy.grove.repelTicks=ticks(30)
  w.advance(ticks(2))
  doAssert enemy.hp==10000
  # Recasting replaces the old source/target timer rather than stacking it.
  h.cooldowns[SecondaryAbility]=0;h.recharges[SecondaryAbility]=0;h.charges[SecondaryAbility]=1
  enemy.grove.repelTicks=0
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  doAssert w.grudges.len==1
  let copy=w.clone()
  inc w.grudges[0].pulses
  doAssert copy.grudges[0].pulses!=w.grudges[0].pulses
  w.restore(copy)
  # The victim's deny ends the curse too, not just an enemy kill.
  w.footmen[0].hp=1
  var point=w.footmen[0].position;point.y+=WorldScale
  w.towerShots.add TowerShot(sourceId:105,targetId:1000,team:BlueTeam,
    damage:100,position:point,started:w.tick-1)
  w.advanceTowerShots()
  doAssert w.footmen[0].hp<=0
  doAssert w.grudges.len==0 and w.heroes[2].guardian.hungerTicks==0

block:
  let w=fixture()
  for unit in w.heroes:
    if unit.team==BlueTeam:unit.guardian.hungerTicks=ticks(100)
  for unit in w.footmen.mitems:unit.guardian.hungerTicks=ticks(100)
  for i in 0 ..< 5:
    w.footmen.add Footman(id:1010+i.int32,team:BlueTeam,hp:1000,
      guardian:GuardianStatus(hungerTicks:ticks(100)))
  w.advance(4)
  doAssert w.heroes[0].guardian.hungerMovePercent==48

echo "Checking uniform reactive rolls, cooldown, physical damage and mechanical exclusion"
block:
  let w=fixture()
  let h=w.heroes[0]
  h.abilityLevels[PassiveAbility]=1
  w.footmen[0].position.z=referenceDistance(200)
  w.footmen[1].position.z=referenceDistance(301)
  w.heroes[2].grove.repelTicks=ticks(100)
  var spins=0
  for i in 0 ..< 100000:
    h.guardian.spinTicks=0
    h.hp=10000
    for e in w.heroes:
      if e.team!=h.team:e.hp=10000
    for e in w.footmen.mitems:e.hp=10000
    w.guardianAttackStart(105,100)
    if h.guardian.spinTicks>0:inc spins
  doAssert spins in 16500 .. 17500
  let before=w.footmen[0].hp
  let beforeLife=before.int64*10000-w.footmen[0].damageRemainder
  h.guardian.spinTicks=ticks(10)
  for i in 0 ..< 100:w.guardianAttackStart(105,100)
  doAssert w.footmen[0].hp==before
  h.guardian.spinTicks=0
  w.guardianAttackStart(10,100) # Towers never trigger a spin.
  doAssert h.guardian.spinTicks==0
  while h.guardian.spinTicks==0:w.guardianAttackStart(105,100)
  doAssert w.footmen[0].hp.int64*10000-w.footmen[0].damageRemainder ==
    beforeLife-mitigateArmor(1000000,200)
  doAssert w.footmen[1].hp==10000
  doAssert w.heroes[2].hp<10000 # Physical spin goes through immunity.

echo "Checking inclusive execute thresholds, immunity, protection, haste and cooldown"
for rank in 1'i32 .. 3:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[2]
  h.abilityLevels[UltimateAbility]=rank
  let threshold=SeveringVerdict.abilitySpec(rank).bonusPercent
  enemy.hp=threshold
  enemy.grove.repelTicks=ticks(100)
  enemy.veil.graveTicks=ticks(100)
  enemy.dusk.shellRemaining=999999999
  enemy.dusk.shellCaster=101
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  doAssert enemy.hp<=0 and enemy.veil.graveTicks==0
  doAssert h.guardian.victoryTicks==ticks(6)
  doAssert w.heroes[1].guardian.victoryTicks==ticks(6)
  doAssert h.cooldowns[UltimateAbility]==SeveringVerdict.abilitySpec(rank).cooldownTicks
  doAssert w.footmen[0].guardian.victoryTicks==0

for immune in [false,true]:
  let w=fixture()
  let h=w.heroes[0]
  let enemy=w.heroes[2]
  h.abilityLevels[UltimateAbility]=1
  enemy.hp=301
  if immune:enemy.grove.repelTicks=ticks(100)
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  doAssert enemy.hp==301 and h.guardian.victoryTicks==0
  w.advance(millisecondsToTicks(250))
  doAssert enemy.hp==(if immune:301'i32 else:189'i32)
  doAssert h.guardian.victoryTicks==0

echo "Checking live ten-seat draft, forced attacks, replay roundtrip and hashes"
block:
  let game=newGame(arena,100000,MatchPlayerCount,false,ReplayData(),drafting=false)
  doAssert game.world.heroes.len==10
  let w=game.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
  for b in w.buildings.mitems:b.hp=0
  let h=w.heroes[0]
  h.class=IronGuardian;h.level=1;h.abilityLevels=[4'i32,4,4,3]
  h.refreshHeroStats();h.hp=h.maxHp;h.state=Marching;h.mana=10000;h.spellsReady=false
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  let e=w.heroes[5]
  e.class=Berserker;e.hp=10000;e.maxHp=10000;e.state=Marching
  var point=h.position;point.z+=referenceDistance(100);e.place(point)
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,h.id)
  for i in 0 ..< 15:game.tickWorld(nil)
  doAssert e.guardian.tauntTicks>0 and e.attackObjectId==h.id
  let copy=w.clone()
  let old=game.stateHash()
  inc w.heroes[5].guardian.tauntTicks
  doAssert game.stateHash()!=old
  w.restore(copy)
  doAssert game.stateHash()==old
  let setup=game.currentSetup(1000)
  var data=initReplayData(setup)
  let encoded=data.encodeReplay()
  let decoded=decodeReplay(encoded)
  doAssert decoded.header.setup.heroes[0].class==IronGuardian.ord.uint8
  doAssert decoded.config.players.len==10
  # The map authors 2 HP/s base regeneration, plus 0.75 from level-one strength.
  for i in 1 ..< w.heroes.len:
    w.heroes[i].hp=0;w.heroes[i].state=Dying
  let live=w.heroes[0]
  live.hp=400
  w.applyControl(live.id,StunControl,ticks(100))
  for i in 0 ..< ticks(4):game.tickWorld(nil)
  doAssert live.hp==411

echo "Checking overdue curse callbacks, final slow removal and shared target helpers"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[0].abilityLevels[SecondaryAbility]=rank
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  let started=w.grudges[0].started
  let snapshot=w.clone()
  w.tick=started+millisecondsToTicks(3500)
  w.updateGuardianMechanics()
  doAssert w.grudges[0].pulses==3
  let damage=SearingGrudge.abilitySpec(rank).damage
  doAssert (10000'i64-w.heroes[2].hp)*10000+w.heroes[2].damageRemainder==int64(damage)*3*7500
  let hash=Game(world:w).stateHash()
  w.restore(snapshot)
  w.tick=started+millisecondsToTicks(3500);w.updateGuardianMechanics()
  doAssert Game(world:w).stateHash()==hash
  let count=7+3*rank
  w.tick=started+millisecondsToTicks(count*1000)
  w.updateGuardianMechanics()
  doAssert w.grudges.len==0 and w.heroes[2].guardian.hungerTicks==0
  doAssert (10000'i64-w.heroes[2].hp)*10000+w.heroes[2].damageRemainder==int64(damage)*count*7500
block:
  let w=fixture()
  w.camps= @[Camp(state:FightingCamp)]
  w.footmen[0].camp=1;w.footmen[0].campTier=1
  w.heroes[0].abilityLevels[SecondaryAbility]=1
  w.heroes[2].class=IronGuardian
  w.heroes[2].abilityLevels[SecondaryAbility]=4
  w.heroes[2].mana=10000;w.heroes[2].maxMana=10000
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,1000)
  w.advance(millisecondsToTicks(300))
  let expires=w.grudges[0].started+ticks(10)
  w.advance(ticks(1))
  doAssert w.applyCastTarget(105,SecondaryAbility.ord.int32,1000)
  w.advance(millisecondsToTicks(300))
  doAssert w.grudges.len==2
  w.advance(expires-w.tick)
  doAssert w.grudges.len==1 and w.grudges[0].source==105
  doAssert w.footmen[0].guardian.hungerTicks==0 # Earlier timer removes shared helper.
  let hp=w.footmen[0].hp
  w.advance(ticks(1))
  doAssert w.footmen[0].hp<hp # The other script's damage timer continues.
  doAssert w.footmen[0].guardian.hungerTicks==0

block:
  let w=fixture()
  w.footmen[0].hp=1
  w.heroes[2].class=IronGuardian
  w.heroes[2].abilityLevels[SecondaryAbility]=4
  w.heroes[2].mana=10000;w.heroes[2].maxMana=10000
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,1000)
  w.advance(millisecondsToTicks(300))
  let first=w.grudges[0].next
  doAssert w.applyCastTarget(105,SecondaryAbility.ord.int32,100)
  w.advance(millisecondsToTicks(300))
  doAssert w.grudges.len==2
  w.advance(first-w.tick)
  doAssert w.footmen[0].hp<=0 and w.heroes[0].guardian.hungerTicks==0
  for timer in w.grudges:doAssert timer.target!=100 # Kill callback removed incoming curse.
  w.advance(1)
  doAssert w.grudges.len==0 # The dead victim's timer is pruned too.

echo "Checking active abilities capture trained rank at release"
for slot in [PrimaryAbility,SecondaryAbility]:
  for rank in 2'i32 .. 4:
    let w=fixture()
    let h=w.heroes[0]
    h.level=7;h.abilityLevels=[0'i32,0,0,0]
    h.abilityLevels[slot]=rank-1
    let target=if slot==PrimaryAbility:h.id else:105'i32
    doAssert w.applyCastTarget(h.id,slot.ord.int32,target)
    w.advance(millisecondsToTicks(150))
    let pending=w.clone()
    doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.advance(millisecondsToTicks(150))
    let spec=heroAbility(h.class,slot).abilitySpec(rank)
    if slot==PrimaryAbility:
      doAssert h.guardian.callTicks==spec.durationTicks
      doAssert w.heroes[2].guardian.tauntTicks==spec.durationTicks
    else:
      doAssert w.grudges.len==1 and w.grudges[0].rank==rank
      doAssert w.heroes[2].hp==10000
    if rank<4:doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.advance(spec.durationTicks-1)
    if slot==PrimaryAbility:
      doAssert h.guardian.callTicks==1 and w.heroes[2].guardian.tauntTicks==1
    else:doAssert w.grudges.len==1
    w.advance(1)
    if slot==PrimaryAbility:
      doAssert h.guardian.callTicks==0 and w.heroes[2].guardian.tauntTicks==0
    else:
      doAssert w.grudges.len==0 and w.heroes[2].guardian.hungerTicks==0
      doAssert w.heroes[2].hp==10000-spec.damage*(7+3*rank)*75 div 100
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.advance(millisecondsToTicks(150))
    if rank<4:doAssert w.applyLevelAbility(h.id,slot.ord.int32)
    w.advance(spec.durationTicks)
    doAssert Game(world:w).stateHash()==hash
for rank in 2'i32 .. 3:
  for execute in [false,true]:
    let w=fixture()
    let h=w.heroes[0]
    h.level=16;h.abilityLevels=[0'i32,0,0,rank-1]
    let spec=SeveringVerdict.abilitySpec(rank)
    w.heroes[2].hp=if execute:spec.bonusPercent else:10000
    doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,105)
    w.advance(millisecondsToTicks(150))
    let pending=w.clone()
    doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
    w.advance(millisecondsToTicks(150))
    if execute:
      doAssert w.heroes[2].hp<=0 and h.guardian.victoryTicks==ticks(6)
    else:
      doAssert w.heroes[2].hp==10000 and w.casts[0].level==rank
      doAssert h.guardian.victoryTicks==0
    if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
    w.advance(spec.effectDelayTicks)
    if not execute:doAssert w.heroes[2].hp==10000-spec.damage*75 div 100
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
    w.advance(millisecondsToTicks(150))
    if rank<3:doAssert w.applyLevelAbility(h.id,UltimateAbility.ord.int32)
    w.advance(spec.effectDelayTicks)
    doAssert Game(world:w).stateHash()==hash

echo "Checking the Grudge aura clock survives death, corpse sampling and both revival paths"
for rank in 1'i32 .. 4:
  for initialPhase in [0'i32,20,50,80,90]:
    let g=newGame(arena,100000,MatchPlayerCount,false,ReplayData(),drafting=false)
    let w=g.world
    w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
    w.preparationTicks=PreparationTicks
    for hero in w.heroes:
      hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
    for building in w.buildings.mitems:building.hp=0
    let h=w.heroes[0]
    h.class=IronGuardian;h.level=25;h.abilityLevels=[0'i32,rank,0,0]
    h.maxHp=10000;h.hp=0;h.state=Marching;h.gold=100000
    h.guardian=GuardianStatus(auraMilliseconds:initialPhase,callTicks:10,
      spinTicks:10,victoryTicks:10,hungerTicks:10,hungerMovePercent:48)
    g.tickWorld(nil)
    var expected=(initialPhase+TickMilliseconds) mod 100
    doAssert h.state==Dying and h.guardian.auraMilliseconds==expected
    doAssert h.guardian.callTicks==0 and h.guardian.spinTicks==0 and
      h.guardian.victoryTicks==0 and h.guardian.hungerTicks==0
    # N53 has no life guard on its caster: a marked living enemy is counted
    # on the continuing clock even while the provider is a corpse.
    let enemy=w.heroes[5]
    enemy.hp=10000;enemy.maxHp=10000;enemy.state=Marching
    enemy.place(WorldPoint(x:referenceDistance(2000)))
    enemy.guardian.hungerTicks=ticks(100)
    for step in 1 .. 4:
      g.tickWorld(nil)
      expected=(expected+TickMilliseconds) mod 100
      doAssert h.guardian.auraMilliseconds==expected
    doAssert h.guardian.hungerMovePercent==8
    let corpse=w.clone()
    doAssert w.applyBuyback(h.id)
    doAssert h.guardian.auraMilliseconds==expected
    doAssert h.guardian.hungerMovePercent==0 # Ordinary life-state cleanup remains.
    let revived=g.stateHash()
    w.restore(corpse)
    doAssert w.applyBuyback(h.id)
    doAssert g.stateHash()==revived
    # Timer-based respawn passes through the same cleanup, with the due
    # sample phase carried through the actor planning/publication buffers.
    w.restore(corpse)
    w.heroes[0].deathTicks=100000
    let pending=w.clone()
    g.tickWorld(nil)
    doAssert w.heroes[0].state!=Dying and w.heroes[0].hp>0
    doAssert w.heroes[0].guardian.auraMilliseconds==(expected+TickMilliseconds) mod 100
    let respawned=g.stateHash()
    w.restore(pending)
    g.tickWorld(nil)
    doAssert g.stateHash()==respawned

echo "Iron Guardian tests passed"


echo "Checking Searing Grudge ends on victim death before polling or revival"
proc strike(w:World,target:int32,damage:int32) =
  let hi=w.heroIndex(target)
  var ci = -1
  for i,c in w.footmen:
    if c.id==target:ci=i
  var point=if hi>=0:w.heroes[hi].position else:w.footmen[ci].position
  point.y+=WorldScale
  w.towerShots.add TowerShot(sourceId:100,targetId:target,team:RedTeam,
    damage:damage,position:point,started:w.tick-1)
  w.advanceTowerShots()

for rank in 1'i32 .. 4:
  for creep in [false,true]:
    let w=fixture()
    let h=w.heroes[0]
    h.abilityLevels=[0'i32,rank,0,0]
    let id=if creep:1000'i32 else:105'i32
    doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,id)
    w.advance(millisecondsToTicks(300))
    doAssert w.grudges.len==1
    # Mark a second unrelated unit; victim cleanup must not remove its timer.
    let other=if creep:105'i32 else:1000'i32
    w.grudges.add GrudgeTimer(source:h.id,target:other,rank:rank,
      started:w.tick,next:w.tick+ticks(1),limit:10+3*(rank-1))
    if creep:w.footmen[0].hp=100;w.footmen[0].veil.graveTicks=ticks(2)
    else:w.heroes[2].hp=100;w.heroes[2].veil.graveTicks=ticks(2)
    if creep:
      w.footmen[0].dusk=DuskStatus(shellCaster:100,shellRemaining:1000000000)
    else:
      w.heroes[2].dusk=DuskStatus(shellCaster:100,shellRemaining:1000000000)
    w.strike(id,20000)
    doAssert w.grudges.len==2 # Full shield absorption is not a death.
    if creep:
      doAssert w.footmen[0].hp==100
      w.footmen[0].dusk=DuskStatus()
    else:
      doAssert w.heroes[2].hp==100
      w.heroes[2].dusk=DuskStatus()
    w.strike(id,20000)
    doAssert w.grudges.len==2 # Last Ember prevents the death event.
    if creep:
      doAssert w.footmen[0].hp==1
      w.footmen[0].veil.graveTicks=0
    else:
      doAssert w.heroes[2].hp==1
      w.heroes[2].veil.graveTicks=0
    let pending=w.clone()
    w.strike(id,20000)
    doAssert w.grudges.len==1 and w.grudges[0].target==other
    if creep:doAssert w.footmen[0].guardian.hungerTicks==0
    else:doAssert w.heroes[2].guardian.hungerTicks==0
    # Revive the same handle before updateGuardianMechanics can poll it.
    if creep:w.footmen[0].hp=10000;w.footmen[0].state=Marching
    else:w.heroes[2].hp=10000;w.heroes[2].state=Marching
    w.advance(ticks(2))
    if creep:doAssert w.footmen[0].hp==10000
    else:doAssert w.heroes[2].hp==10000
    let hash=Game(world:w).stateHash()
    w.restore(pending);w.strike(id,20000)
    if creep:w.footmen[0].hp=10000;w.footmen[0].state=Marching
    else:w.heroes[2].hp=10000;w.heroes[2].state=Marching
    w.advance(ticks(2))
    doAssert Game(world:w).stateHash()==hash


block:
  let w=fixture()
  let h=w.heroes[1]
  h.class=FrostRegent;h.level=25;h.mana=1000;h.abilityLevels=[0'i32,0,1,0]
  w.footmen[0].team=RedTeam
  w.grudges.add GrudgeTimer(source:105,target:1000,rank:1,
    started:w.tick,next:w.tick+ticks(1),limit:10)
  w.footmen[0].guardian.hungerTicks=ticks(10)
  doAssert w.applyCastTarget(h.id,PassiveAbility.ord.int32,1000)
  let pending=w.clone()
  w.advance(BoneMarionette.abilitySpec(1).castTicks)
  doAssert w.footmen[0].hp==0 and w.grudges.len==0
  doAssert w.footmen[0].guardian.hungerTicks==0
  let hash=Game(world:w).stateHash()
  w.restore(pending);w.advance(BoneMarionette.abilitySpec(1).castTicks)
  doAssert Game(world:w).stateHash()==hash


echo "Checking Searing Grudge's movement clock starts at first learning"
for learnTick in [0'i32,17,200]:
  let w=fixture()
  let h=w.heroes[0]
  w.phase=Playing;w.tick=learnTick
  h.abilityLevels=[0'i32,0,0,0]
  # N53 counts marked enemies regardless of which caster supplied the curse.
  w.heroes[2].guardian.hungerTicks=ticks(10)
  doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
  w.updateGuardianMechanics()
  doAssert h.guardian.auraMilliseconds==0 and h.guardian.hungerMovePercent==0
  let pending=w.clone()
  w.advance(3)
  doAssert h.guardian.auraMilliseconds==90 and h.guardian.hungerMovePercent==0
  doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
  w.advance(1)
  doAssert h.guardian.auraMilliseconds==20 and h.guardian.hungerMovePercent==8
  let hash=Game(world:w).stateHash()
  w.restore(pending);w.advance(3)
  doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
  w.advance(1)
  doAssert Game(world:w).stateHash()==hash


block:
  let g=newGame(arena,100000,MatchPlayerCount,false,ReplayData(),drafting=false)
  let w=g.world
  let h=w.heroes[0]
  h.class=IronGuardian;h.level=25;h.abilityLevels=[0'i32,0,0,0]
  h.gold=100000
  doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
  let starts=h.guardian.auraClockStarts
  h.hp= -1000
  g.tickWorld(nil)
  doAssert h.state==Dying and h.guardian.auraClockStarts==starts
  let phase=h.guardian.auraMilliseconds
  let pending=w.clone()
  doAssert w.applyBuyback(h.id)
  doAssert h.guardian.auraClockStarts==starts and h.guardian.auraMilliseconds==phase
  let hash=g.stateHash()
  w.restore(pending)
  doAssert w.applyBuyback(h.id)
  doAssert g.stateHash()==hash


echo "Checking threshold execution triggers an active shell's full-rank burst"
for executionRank in 1'i32 .. 3:
  for shellRank in 1'i32 .. 4:
    for creep in [false,true]:
      for capacityParts in 0'i32 .. 2:
        let w=fixture()
        let h=w.heroes[0]
        h.abilityLevels=[0'i32,0,0,executionRank]
        let shieldCaster=w.heroes[2]
        shieldCaster.class=DeathKnight;shieldCaster.level=25
        shieldCaster.mana=10000;shieldCaster.maxMana=10000
        shieldCaster.abilityLevels=[0'i32,shellRank,0,0]
        w.footmen[0].position.z=referenceDistance(100)
        let target=if creep:1000'i32 else:shieldCaster.id
        doAssert w.applyCastTarget(shieldCaster.id,SecondaryAbility.ord.int32,target), $shieldCaster.lastActionError
        w.advance(WitheringIdol.abilitySpec(shellRank).castTicks)
        let capacity=WitheringIdol.abilitySpec(shellRank).damage.int64*10000
        let threshold=SeveringVerdict.abilitySpec(executionRank).bonusPercent
        if creep:
          doAssert w.footmen[0].dusk.shellCaster==shieldCaster.id
          w.footmen[0].hp=threshold
          w.footmen[0].dusk.shellRemaining=capacity*capacityParts div 2
          w.footmen[0].veil.graveTicks=ticks(10)
          w.footmen[0].grove.repelTicks=ticks(10)
        else:
          doAssert shieldCaster.dusk.shellCaster==shieldCaster.id
          shieldCaster.hp=threshold
          shieldCaster.dusk.shellRemaining=capacity*capacityParts div 2
          shieldCaster.veil.graveTicks=ticks(10)
          shieldCaster.grove.repelTicks=ticks(10)
        doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,target)
        let pending=w.clone()
        let windup=SeveringVerdict.abilitySpec(executionRank).castTicks
        w.advance(windup-1)
        doAssert h.hp==10000 # Nothing explodes before the execution releases.
        w.advance(1)
        if creep:
          doAssert w.footmen[0].hp<=0 and w.footmen[0].dusk.shellCaster==0, $(executionRank,shellRank,capacityParts,w.footmen[0].hp,w.footmen[0].dusk.shellCaster)
        else:
          doAssert shieldCaster.hp<=0 and shieldCaster.dusk.shellCaster==0
        let expected=10000-WitheringIdol.abilitySpec(shellRank).damage*75 div 100
        doAssert h.hp==expected # Saved full rank, even at zero remaining capacity.
        doAssert w.heroes[1].hp==expected
        w.advance(ticks(1))
        doAssert h.hp==expected # No duplicate burst from the consumed shell.
        let hash=Game(world:w).stateHash()
        w.restore(pending);w.advance(windup+ticks(1))
        doAssert Game(world:w).stateHash()==hash


block:
  let w=fixture()
  let h=w.heroes[0]
  let target=w.heroes[2]
  h.abilityLevels=[0'i32,0,0,3]
  target.hp=625
  target.dusk=DuskStatus(shellCaster:target.id,shellRank:4,
    shellRemaining:2000000,shellTicks:ticks(15),reclaimTicks:ticks(5))
  doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,target.id)
  w.advance(SeveringVerdict.abilitySpec(3).castTicks)
  doAssert target.hp<=0 and target.dusk.shellCaster==0
  doAssert h.hp==10000 and w.heroes[1].hp==10000
