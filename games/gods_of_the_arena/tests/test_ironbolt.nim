## Normal 6.78c marksman rules, including persistent fields and travelling procs.
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture(): World =
  result=World(stats:newCombatStats(2),rng:initRng(54),heroes: @[
    Hero(id:100,class:Crossbowman,team:RedTeam,level:25,hp:10000,maxHp:10000,
      mana:5000,maxMana:5000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:105,class:Berserker, veil:VeilStatus(loomArmor: -552),team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(x:referenceDistance(256)))])
  for i,hero in result.heroes: result.stats.teams[i]=hero.team.ord
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in result.teamVisible[team.ord].mitems: cell=255

proc advance(w:World,count:int32) =
  for i in 0 ..< count:
    inc w.tick
    w.advanceSpells()
    w.advanceTowerShots()

echo "Checking authoritative attributes, dice, rank values and unlocks"
doAssert Crossbowman.heroSpec.name=="Ironbolt"
doAssert Crossbowman.heroMaxHp(1)==454 and Crossbowman.heroMaxHp(25)==1214
doAssert Crossbowman.heroMaxMana(1)==195 and Crossbowman.heroMaxMana(25)==1001
doAssert Crossbowman.heroDamage(1)==39
doAssert Crossbowman.heroArmorHundredths(1)==194
doAssert Crossbowman.heroMovePerTick(25)==referenceStep(290)
doAssert Crossbowman.heroSpec.reference.projectileSpeed==3000
doAssert Crossbowman.heroSpec.reference.damageDice==2
for rank in 1'i32 .. 4:
  doAssert SiegeScarab.abilitySpec(rank).damage==12*rank
  doAssert SiegeScarab.abilitySpec(rank).manaCost==120
  doAssert SiegeScarab.abilitySpec(rank).slowPercent==10+5*rank
  doAssert LodestoneSurge.abilitySpec(rank).damage==25*rank-10
  let w=fixture()
  w.heroes[0].abilityLevels[PassiveAbility]=rank
  doAssert w.heroes[0].heroAttackRange==referenceDistance(550+75*rank)
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==rank*2-1
for rank in 1'i32 .. 3:
  let spec=ClockworkCharge.abilitySpec(rank)
  doAssert spec.damage==205+150*rank
  doAssert spec.manaCost==75+100*rank
  doAssert spec.cooldownTicks==ticks(25-5*rank)
  doAssert spec.range==referenceDistance(1500+500*rank)
  doAssert spec.castTicks==millisecondsToTicks([2000'i32,1950,1800][rank-1])
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)

echo "Checking nine delayed pulses, entry/exit and caster death"
block:
  let w=fixture()
  let h=w.heroes[0]
  let e=w.heroes[1]
  doAssert w.applyCastTarget(h.id,int32(PrimaryAbility),e.id)
  w.advance(millisecondsToTicks(300))
  doAssert h.mana==4880 and h.cooldowns[PrimaryAbility]==ticks(15)
  w.advance(millisecondsToTicks(800)-1)
  doAssert e.hp==10000
  w.advance(1)
  doAssert e.hp==9964 and e.ranger.splinterTicks==ticks(2)
  doAssert e.ranger.splinterRank==4
  h.hp=0;h.state=Dying
  let saved=e.position
  e.position.x+=referenceDistance(1000)
  w.advance(millisecondsToTicks(1000))
  doAssert e.hp==9964
  e.position=saved
  w.advance(millisecondsToTicks(8000))
  doAssert e.hp==10000-8*36
  doAssert w.casts.len==0

echo "Checking long aim cancellation, source costs, homing and released-caster death"
block:
  let w=fixture()
  let h=w.heroes[0]
  let e=w.heroes[1]
  doAssert w.applyCastTarget(h.id,int32(UltimateAbility),e.id)
  w.advance(30)
  doAssert h.mana==5000 and e.hp==10000
  inc h.castSerial
  w.advance(40)
  doAssert h.mana==5000 and h.cooldowns[UltimateAbility]==0
  doAssert w.applyCastTarget(h.id,int32(UltimateAbility),e.id)
  w.advance(millisecondsToTicks(1800))
  doAssert h.mana==4625 and h.cooldowns[UltimateAbility]==ticks(10)
  h.hp=0;h.state=Dying
  e.position.x+=referenceDistance(600)
  w.advance(ticks(2))
  doAssert e.hp==9509
  doAssert e.controls[StunControl].ends>0
  w.advance(ticks(2))
  doAssert e.hp==9509

echo "Checking progressive rolls, snapshot determinism and physical stun projectiles"
block:
  let w=fixture()
  var procs=0
  for i in 0 ..< 100000:
    if w.rollVitalBolt(w.heroes[0]): inc procs
  doAssert procs in 39500 .. 40500
  let snapshot=w.clone()
  for i in 0 ..< 100:
    doAssert w.rollVitalBolt(w.heroes[0])==snapshot.rollVitalBolt(snapshot.heroes[0])
  w.tick=1
  w.towerShots.add TowerShot(sourceId:100,targetId:105,team:RedTeam,
    damage:129,vitalStun:millisecondsToTicks(250),position:w.heroes[1].position)
  w.advance(1)
  doAssert w.heroes[1].hp==9871
  doAssert w.heroes[1].controls[StunControl].ends==w.tick+millisecondsToTicks(250)
  w.advance(1)
  doAssert w.heroes[1].hp==9871

echo "Checking planned attacks actually carry the proc through tick publication"
block:
  let game=newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w=game.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
  for building in w.buildings.mitems: building.hp=0
  let h=w.heroes[0]
  h.class=Crossbowman;h.level=1;h.abilityLevels=[0'i32,4,4,0]
  h.refreshHeroStats();h.hp=h.maxHp;h.state=Marching
  h.vitalFailures=10 # Next eligible attack must proc.
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  let e=w.heroes[5]
  e.class=Berserker;e.veil.loomArmor= -552;e.hp=10000;e.maxHp=10000;e.state=Marching
  var point=h.position;point.z+=referenceDistance(700);e.place(point)
  w.applyControl(e.id,StunControl,ticks(100))
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255
  doAssert w.applyAttackTarget(h.id,e.id)
  var found=false
  for i in 0 ..< 25:
    game.tickWorld(nil)
    for shot in w.towerShots:
      if shot.sourceId==h.id and shot.started==w.tick:
        doAssert shot.damage in 126 .. 132
        doAssert shot.vitalStun==millisecondsToTicks(250)
        found=true
    if found:break
  doAssert found
  for i in 0 ..< 40:game.tickWorld(nil)
  doAssert e.hp<9900

  echo "Checking temporary field vision survives death and expires from the cache"
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying
  for fort in w.forts.mitems: fort.hp=0
  w.casts.setLen(0)
  w.rebuildVision()
  doAssert not w.visible(RedTeam,e.position)
  w.casts.add SpellCast(ability:SiegeScarab,heroId:h.id,released:true,
    position:e.position,started:w.tick,ends:w.tick+10)
  w.rebuildVision()
  doAssert w.visible(RedTeam,e.position)
  w.tick+=10
  w.rebuildVision()
  doAssert not w.visible(RedTeam,e.position)

  echo "Checking aim vision stops after interruption"
  w.casts.setLen(0)
  h.hp=h.maxHp;h.state=Marching;h.castSerial=7
  e.hp=10000;e.state=Marching
  var target=h.position;target.x+=referenceDistance(2200);e.place(target)
  w.rebuildVision()
  doAssert not w.visible(RedTeam,e.position)
  w.casts.add SpellCast(ability:ClockworkCharge,heroId:h.id,targetId:e.id,
    serial:7,started:w.tick,ends:w.tick+100)
  w.rebuildVision()
  doAssert w.visible(RedTeam,e.position)
  inc h.castSerial
  w.rebuildVision()
  doAssert not w.visible(RedTeam,e.position)

echo "Checking release-anchored field pulses and rank snapshot"
for rank in 1'i32 .. 4:
  let w=fixture()
  w.heroes[0].abilityLevels[PrimaryAbility]=rank
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  w.advance(millisecondsToTicks(800))
  doAssert w.casts[0].bouncesLeft==1
  w.advance(33) # 1800ms since release, not 1000ms after the rounded first pulse.
  doAssert w.casts[0].bouncesLeft==2
  doAssert w.heroes[1].hp==10000-2*12*rank*75 div 100
block:
  let w=fixture()
  w.heroes[0].abilityLevels[PrimaryAbility]=1
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  let prediction=w.clone()
  for i in 0 ..< 10:
    discard prediction.rng.below(450001)
    discard prediction.rng.below(360001)
  w.advance(millisecondsToTicks(400)-1)
  doAssert w.casts[0].effectStep==0 and w.heroes[1].hp==10000
  w.heroes[0].abilityLevels[PrimaryAbility]=2
  w.advance(1)
  doAssert w.casts[0].effectStep==1 and w.heroes[1].hp==10000
  doAssert w.rng==prediction.rng
  let snapshot=w.clone()
  w.heroes[0].abilityLevels[PrimaryAbility]=3
  w.advance(13) # 810ms from release: first pulse snapshots rank three.
  doAssert w.casts[0].level==3 and w.heroes[1].hp==10000-27
  w.heroes[0].abilityLevels[PrimaryAbility]=4
  w.advance(33)
  doAssert w.casts[0].level==3 and w.heroes[1].hp==10000-54
  doAssert w.rng==prediction.rng # Scatter runs once; damage does not draw again.
  let hash=Game(world:w).stateHash()
  w.restore(snapshot)
  w.heroes[0].abilityLevels[PrimaryAbility]=3;w.advance(13)
  w.heroes[0].abilityLevels[PrimaryAbility]=4;w.advance(33)
  doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,105)
  w.advance(millisecondsToTicks(300))
  w.heroes[0].hp=0;w.heroes[0].state=Dying
  w.advance(millisecondsToTicks(400))
  doAssert w.casts[0].effectStep==1 and w.heroes[1].hp==10000
  w.advance(13)
  doAssert w.casts[0].bouncesLeft==1 and w.heroes[1].hp==9964
  w.tick+=ticks(8)
  w.advanceSpells() # All remaining scheduled pulses are now due.
  doAssert w.casts[0].resolved and w.casts[0].bouncesLeft==9
  doAssert w.heroes[1].hp==10000-9*36

echo "Checking Final Verdict launches at the live release position for every rank"
for rank in 1'i32 .. 3:
  for offset in [-250'i32,250]:
    let w=fixture()
    let h=w.heroes[0]
    let e=w.heroes[1]
    h.abilityLevels[UltimateAbility]=rank
    e.position=WorldPoint(x:referenceDistance(1000))
    let spec=ClockworkCharge.abilitySpec(rank)
    doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,e.id)
    let half=spec.castTicks div 2
    w.advance(half)
    h.position=WorldPoint(x:referenceDistance(offset))
    let pending=w.clone()
    w.advance(spec.castTicks-half-1)
    doAssert not w.casts[0].released and h.mana==5000 and e.hp==10000
    w.advance(1)
    doAssert w.casts[0].released and w.casts[0].origin==h.position
    doAssert w.casts[0].position.x==h.position.x+referenceStep(1000)
    doAssert h.mana==5000-spec.manaCost and h.cooldowns[UltimateAbility]==spec.cooldownTicks
    let distance=referenceDistance(1000-offset)
    let travel=(distance+referenceStep(1000)-1) div referenceStep(1000)
    # The launched missile does not follow later caster displacement/death.
    h.position.x=referenceDistance(7000);h.hp=0;h.state=Dying
    w.advance(travel-2)
    doAssert not w.casts[0].resolved and e.hp==10000
    w.advance(1)
    doAssert w.casts[0].resolved and e.controls[StunControl].ends>w.tick
    doAssert (10000'i64-e.hp)*10000+e.damageRemainder==int64(spec.damage)*7500
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    w.advance(spec.castTicks-half)
    let restored=w.heroes[0]
    restored.position.x=referenceDistance(7000);restored.hp=0;restored.state=Dying
    w.advance(travel-1)
    doAssert Game(world:w).stateHash()==hash

echo "Ironbolt checks passed"
