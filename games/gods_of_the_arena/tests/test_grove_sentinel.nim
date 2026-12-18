## Normal 6.78c protection support: targeted heal, immunity, aura and armor/regen.
import polyworld/[metrics,pathing,rngs]
import ../[content,maps,replays,sim]

proc fixture():World =
  result=World(stats:newCombatStats(5),rng:initRng(59),heroes: @[
    Hero(id:100,class:DruidWarden,team:RedTeam,level:25,hp:10000,maxHp:10000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:101,class:Berserker, veil:VeilStatus(loomArmor: -552),team:RedTeam,level:1,hp:200,maxHp:1000,
      position:WorldPoint(z:referenceDistance(500))),
    Hero(id:105,class:FrostRegent,team:BlueTeam,level:1,hp:10000,maxHp:10000,
      mana:10000,maxMana:10000,abilityLevels:[4'i32,4,4,3],
      position:WorldPoint(z:referenceDistance(600))),
    Hero(id:106,class:Berserker, veil:VeilStatus(loomArmor: -552),team:BlueTeam,level:1,hp:10000,maxHp:10000,
      position:WorldPoint(z:referenceDistance(751))),
    Hero(id:102,class:Berserker, veil:VeilStatus(loomArmor: -552),team:RedTeam,level:1,hp:200,maxHp:1000,
      position:WorldPoint(z:referenceDistance(500)))])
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
    w.updateGroveAura()
    w.advanceSpells()
    w.advanceTowerShots()

echo "Checking source attributes, normal attacks, ranks and unlocks"
doAssert DruidWarden.heroSpec.name=="Grove Sentinel"
doAssert DruidWarden.heroSpec.attackStyle==MeleeAttack
doAssert DruidWarden.heroMaxHp(1)==530 and DruidWarden.heroMaxHp(25)==1727
doAssert DruidWarden.heroMaxMana(1)==221 and DruidWarden.heroMaxMana(25)==780
doAssert DruidWarden.heroDamage(1)==56 and DruidWarden.heroDamage(25)==119
doAssert DruidWarden.heroArmorHundredths(1)==410
doAssert DruidWarden.heroMovePerTick(25)==referenceStep(305)
doAssert DruidWarden.heroAttackRange==referenceDistance(128)
for rank in 1'i32 .. 4:
  let q=HealingBloom.abilitySpec(rank)
  doAssert q.heal==90*rank and q.damage==q.heal and q.damageKind==PureDamage
  doAssert q.manaCost==80+20*rank and q.cooldownTicks==ticks(10)
  doAssert q.range==referenceDistance(700)
  doAssert KindredWisps.abilitySpec(rank).durationTicks==ticks(4+2*rank)
  doAssert KindredWisps.abilitySpec(rank).manaCost==50
  doAssert KindredWisps.abilitySpec(rank).cooldownTicks==ticks(14)
  doAssert NatureTalisman.abilitySpec(rank).slowPercent==7*rank
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==rank*2-1
for rank in 1'i32 .. 3:
  let r=GolemSeed.abilitySpec(rank)
  doAssert r.armorBonus==1000 and r.heal==25
  doAssert r.durationTicks==ticks(4+rank)
  doAssert r.manaCost==[125'i32,175,250][rank-1]
  doAssert r.cooldownTicks==ticks(150)
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+5*(rank-1)

echo "Checking only the selected ally is healed, pure burst, radius and allied creeps"
block:
  let w=fixture()
  let h=w.heroes[0]
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,101)
  w.advance(millisecondsToTicks(500)-1)
  doAssert w.heroes[1].hp==200 and h.mana==10000
  w.advance(1)
  doAssert w.heroes[1].hp==560
  doAssert w.heroes[4].hp==200 and h.hp==10000
  doAssert w.heroes[2].hp==9640 # Pure: reference hero resistance/armor do not reduce it.
  doAssert w.heroes[3].hp==10000 # Outside 250 around the patient, not the caster.
  doAssert h.mana==9840 and h.cooldowns[PrimaryAbility]==ticks(10)
  let c=fixture()
  c.footmen= @[Footman(id:1000,team:RedTeam,hp:20,
    position:WorldPoint(z:referenceDistance(500)))]
  doAssert c.applyCastTarget(100,PrimaryAbility.ord.int32,1000)
  c.advance(millisecondsToTicks(500))
  doAssert c.footmen[0].hp==min(c.footmen[0].unitMaxHp,380)
  doAssert c.heroes[2].hp==9640

block:
  let w=fixture()
  w.heroes[1].hp=1
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,101)
  w.advance(millisecondsToTicks(500))
  doAssert w.heroes[1].hp==1 # Source script's explicit >1 life healing check.
  doAssert w.heroes[2].hp==9640

echo "Checking immunity dispels, targeting rejection, area damage/control and physical attacks"
block:
  let w=fixture()
  let ally=w.heroes[1]
  ally.controls[SilenceControl].ends=ticks(10)
  ally.frost.armorTicks=ticks(10)
  ally.grove.guardTicks=ticks(10)
  ally.ranger.splinterTicks=ticks(10)
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,ally.id)
  w.advance(millisecondsToTicks(500))
  doAssert ally.grove.repelTicks==ticks(12)
  doAssert ally.controls[SilenceControl].ends==0
  doAssert ally.frost.armorTicks==0 and ally.grove.guardTicks==0
  doAssert ally.ranger.splinterTicks==0
  doAssert not w.applyCastTarget(100,PrimaryAbility.ord.int32,ally.id)
  doAssert not w.applyCastTarget(105,PrimaryAbility.ord.int32,ally.id)
  let hp=ally.hp
  w.casts.add SpellCast(ability:MeteorStrike,heroId:105,level:4,released:true,
    position:ally.position,impact:w.tick+1,ends:w.tick+20)
  w.advance(1)
  doAssert ally.hp==hp and ally.controls[StunControl].ends==0
  w.applyControl(ally.id,SilenceControl,ticks(3),105,RicochetDisc.ord.int32)
  doAssert ally.controls[SilenceControl].ends==0
  var point=ally.position;point.y+=WorldScale
  w.towerShots.add TowerShot(sourceId:105,targetId:ally.id,damage:50,
    team:BlueTeam,position:point,started:w.tick-1)
  w.advanceTowerShots()
  doAssert ally.hp==hp-50
  w.advance(ticks(12))
  doAssert not w.spellImmune(ally.id)

block:
  let w=fixture()
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,100)
  w.advance(millisecondsToTicks(500))
  doAssert w.spellImmune(100)

echo "Checking enemy wards are allowed and prevent burst damage without stopping a universal aura"
block:
  let w=fixture()
  let enemy=w.heroes[2]
  enemy.position.z=referenceDistance(300)
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,enemy.id)
  w.advance(millisecondsToTicks(500))
  doAssert w.spellImmune(enemy.id)
  w.heroes[1].position=enemy.position
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,101)
  w.advance(millisecondsToTicks(500))
  doAssert enemy.hp==10000
  w.advance(ticks(2))
  doAssert enemy.grove.auraRank==4 and enemy.grove.auraTicks>0

echo "Checking aura speed, strongest provider, fog independence and lingering"
block:
  let w=fixture()
  let enemy=w.heroes[2]
  enemy.position.z=referenceDistance(315)
  let move=enemy.heroMoveSpeed
  let attack=w.heroAttackTicks(enemy)
  for cell in w.teamVisible[RedTeam.ord].mitems:cell=0
  w.updateGroveAura()
  doAssert enemy.grove.auraRank==4
  doAssert enemy.heroMoveSpeed<move and w.heroAttackTicks(enemy)>attack
  enemy.position.z+=referenceDistance(1000)
  w.advance(ticks(1))
  doAssert enemy.grove.auraTicks>0
  w.advance(ticks(4))
  doAssert enemy.grove.auraTicks==0
  doAssert enemy.heroMoveSpeed==move and w.heroAttackTicks(enemy)==attack

echo "Checking 1000 armor, fractional physical damage, 25/s healing and protection after immunity"
block:
  let w=fixture()
  let ally=w.heroes[1]
  ally.hp=800
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,100)
  w.advance(millisecondsToTicks(500))
  doAssert ally.grove.guardTicks==ticks(7)
  doAssert w.heroes[2].grove.guardTicks==0
  var point=ally.position;point.y+=WorldScale
  w.towerShots.add TowerShot(sourceId:105,targetId:ally.id,damage:61,
    team:BlueTeam,position:point,started:w.tick-1)
  let before=ally.hp
  w.advanceTowerShots()
  doAssert ally.hp==before-1 # 1000 armor => 61 raw physical damage becomes one.
  w.advance(ticks(1))
  doAssert ally.hp==before-1+25
  let beforeBurst=ally.hp
  w.casts.add SpellCast(ability:HealingBloom,heroId:105,targetId:105,level:4,
    released:true,impact:w.tick,ends:w.tick+1)
  w.advanceSpells()
  doAssert ally.hp==beforeBurst-360 # Pure damage bypasses the protection's armor.
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,ally.id)
  w.advance(millisecondsToTicks(500))
  doAssert ally.grove.guardTicks==0 and ally.grove.repelTicks>0
  # The protection can be applied after the immunity ward.
  w.heroes[0].cooldowns[UltimateAbility]=0
  w.heroes[0].charges[UltimateAbility]=1
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,100)
  w.advance(millisecondsToTicks(500))
  doAssert ally.grove.guardTicks>0 and ally.grove.repelTicks>0

block:
  let w=fixture()
  w.footmen= @[Footman(id:1000,team:RedTeam,hp:20,
    position:WorldPoint(z:referenceDistance(500)))]
  doAssert w.applyCastTarget(100,SecondaryAbility.ord.int32,1000)
  w.advance(millisecondsToTicks(500))
  doAssert w.spellImmune(1000)
  w.casts.add SpellCast(ability:MeteorStrike,heroId:105,level:4,released:true,
    position:w.footmen[0].position,impact:w.tick+1,ends:w.tick+20)
  w.advance(1)
  doAssert w.footmen[0].hp==20
  doAssert w.footmen[0].controls[StunControl].ends==0
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,100)
  w.advance(millisecondsToTicks(500))
  doAssert w.footmen[0].grove.guardTicks>0
  w.advance(ticks(1))
  doAssert w.footmen[0].hp==45

echo "Checking real ticks publish protection, regen, clone state and replay hashes"
block:
  let game=newGame(generateMap(59),100000,10,false,ReplayData(),drafting=false)
  let w=game.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
  for building in w.buildings.mitems:building.hp=0
  let h=w.heroes[0]
  h.class=DruidWarden;h.level=25;h.abilityLevels=[4'i32,4,4,3]
  h.refreshHeroStats();h.hp=100;h.mana=10000;h.maxMana=10000
  h.state=Marching;h.spellsReady=false
  let mid=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:mid.x*Unit,y:mid.y*Unit,z:mid.z*Unit))
  doAssert w.applyCastTarget(h.id,UltimateAbility.ord.int32,h.id)
  for i in 0 ..< ticks(2):game.tickWorld(nil)
  doAssert h.grove.guardTicks>0 and h.hp>130
  let snapshot=w.clone()
  let hash=game.stateHash()
  inc h.grove.repelTicks
  doAssert game.stateHash()!=hash
  w.restore(snapshot)
  doAssert game.stateHash()==hash
  for i in 0 ..< ticks(8):game.tickWorld(nil)
  doAssert w.heroes[0].grove.guardTicks==0

echo "Checking real-life healing at and around the maximum-health boundary"
for rank in 1'i32 .. 4:
  for offset in [-1'i32,0'i32,1'i32]:
    let w=fixture()
    let hero=w.heroes[0]
    let patient=w.heroes[1]
    hero.abilityLevels[PrimaryAbility]=rank
    patient.hp=patient.maxHp-90*rank+offset
    patient.damageRemainder=5000
    let before=int64(patient.hp)*10000-patient.damageRemainder
    let snapshot=w.clone()
    doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,101)
    w.advance(millisecondsToTicks(500))
    let expected=min(int64(patient.maxHp)*10000,before+90'i64*rank*10000)
    doAssert int64(patient.hp)*10000-patient.damageRemainder==expected
    doAssert patient.damageRemainder==(if offset>0:0'i32 else:5000'i32)
    let hash=Game(world:w).stateHash()
    w.restore(snapshot)
    doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,101)
    w.advance(millisecondsToTicks(500))
    doAssert Game(world:w).stateHash()==hash
  block:
    let w=fixture()
    w.heroes[0].abilityLevels[PrimaryAbility]=rank
    w.footmen.add Footman(id:1000,team:RedTeam,hp:20,damageRemainder:5000,
      position:WorldPoint(z:referenceDistance(500)))
    doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,1000)
    w.advance(millisecondsToTicks(500))
    doAssert w.footmen[0].hp==w.footmen[0].unitMaxHp
    doAssert w.footmen[0].damageRemainder==0
block:
  let w=fixture()
  w.heroes[1].hp=1
  w.heroes[1].damageRemainder=5000
  doAssert w.applyCastTarget(100,PrimaryAbility.ord.int32,101)
  w.advance(millisecondsToTicks(500))
  doAssert w.heroes[1].hp==1 and w.heroes[1].damageRemainder==5000
  doAssert w.heroes[2].hp==9640 # Guarded healing still emits the pure burst.

echo "Checking Renewing Burst captures trained healing and damage rank at release"
for rank in 2'i32 .. 4:
  for creepPatient in [false,true]:
    let w=fixture()
    let h=w.heroes[0]
    h.level=7;h.abilityLevels=[rank-1,0,0,0]
    if creepPatient:
      w.footmen.add Footman(id:1000,team:RedTeam,hp:2,
        position:w.heroes[1].position)
    let patient=if creepPatient:1000'i32 else:101'i32
    let windup=HealingBloom.abilitySpec(rank).castTicks
    doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,patient)
    w.advance(windup div 2)
    let pending=w.clone()
    doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(windup-windup div 2-1)
    doAssert w.heroes[2].hp==10000 and w.heroes[1].hp==200
    if creepPatient:doAssert w.footmen[0].hp==2
    w.advance(1)
    if creepPatient:
      doAssert w.footmen[0].hp==w.footmen[0].unitMaxHp
      doAssert w.heroes[1].hp==200
    else:doAssert w.heroes[1].hp==200+90*rank
    doAssert w.heroes[2].hp==10000-90*rank # Pure: no hero magic reduction.
    doAssert w.heroes[3].hp==10000 # Outside the patient's 250-radius burst.
    doAssert w.heroes[4].hp==200 # No area healing.
    if rank<4:doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(1)
    doAssert w.heroes[2].hp==10000-90*rank # No retroactive damage upgrade.
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(windup-windup div 2)
    if rank<4:doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(1)
    doAssert Game(world:w).stateHash()==hash

echo "Checking protection regeneration reaches actual maximum creep life"
for rank in 1'i32 .. 3:
  for sample in [(FootmanHp,0'i32,FootmanHp,0'i32),
                 (FootmanHp,1'i32,FootmanHp,0'i32),
                 (FootmanHp,5000'i32,FootmanHp,0'i32),
                 (FootmanHp,9999'i32,FootmanHp,0'i32),
                 (FootmanHp-1,5000'i32,FootmanHp,5000'i32),
                 (FootmanHp-3,5000'i32,FootmanHp-2,5000'i32)]:
    let w=fixture()
    w.heroes[0].abilityLevels[UltimateAbility]=rank
    w.footmen= @[Footman(id:1000,team:RedTeam,hp:sample[0],
      damageRemainder:sample[1],position:WorldPoint(z:referenceDistance(500)))]
    doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,100)
    w.advance(millisecondsToTicks(500))
    doAssert w.footmen[0].grove.guardTicks==ticks(4+rank)
    let snapshot=w.clone()
    w.advance(1)
    doAssert w.footmen[0].hp==sample[0] and w.footmen[0].damageRemainder==sample[1]
    w.advance(1) # The existing integer-heal adapter grants its first whole HP.
    doAssert w.footmen[0].hp==sample[2] and w.footmen[0].damageRemainder==sample[3]
    var steps=2'i32
    if sample[2]==FootmanHp and sample[3]>0:
      w.advance(1)
      inc steps
      doAssert w.footmen[0].hp==FootmanHp and w.footmen[0].damageRemainder==0
    let hash=Game(world:w).stateHash()
    w.restore(snapshot)
    w.advance(steps)
    doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  w.footmen= @[Footman(id:1000,team:RedTeam,hp:FootmanHp,
    position:WorldPoint(z:referenceDistance(500)))]
  doAssert w.applyCastTarget(100,UltimateAbility.ord.int32,100)
  w.advance(millisecondsToTicks(500))
  var point=w.footmen[0].position;point.y+=WorldScale
  w.towerShots.add TowerShot(sourceId:105,targetId:1000,team:BlueTeam,
    damage:1,position:point,started:w.tick-1)
  w.advanceTowerShots()
  doAssert w.footmen[0].hp==FootmanHp and w.footmen[0].damageRemainder>0
  let snapshot=w.clone()
  w.advance(2)
  doAssert w.footmen[0].hp==FootmanHp and w.footmen[0].damageRemainder==0
  let hash=Game(world:w).stateHash()
  w.restore(snapshot)
  w.advance(2)
  doAssert Game(world:w).stateHash()==hash

echo "Grove Sentinel checks passed"
