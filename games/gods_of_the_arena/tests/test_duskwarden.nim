## Functional checks against the normal, unupgraded local 6.78c script paths.
import std/tables
import polyworld/[metrics, pathing, rngs]
import ../[content, maps, replays, sim, controls]

proc fixture(): World =
  result = World(stats: newCombatStats(4), rng: initRng(54), heroes: @[
    Hero(id:100, class:DeathKnight, team:RedTeam, level:25,
      hp:3000,maxHp:5000,mana:5000,maxMana:5000,abilityLevels:[4'i32,4,4,3]),
    Hero(id:105, class:FrostRegent, team:BlueTeam, level:1,
      hp:10000,maxHp:10000,position:WorldPoint(x:referenceDistance(128))),
    Hero(id:101, class:Berserker, veil:VeilStatus(loomArmor: -552), team:RedTeam, level:1,
      hp:3000,maxHp:5000,position:WorldPoint(x:referenceDistance(100))),
    Hero(id:106, class:Berserker, veil:VeilStatus(loomArmor: -552), team:BlueTeam, level:1,
      hp:10000,maxHp:10000,position:WorldPoint(x:referenceDistance(700)))])
  for i,hero in result.heroes: result.stats.teams[i] = hero.team.ord
  for team in Team:
    result.teamVisible[team.ord] = newSeq[uint8](GridTiles * GridTiles)
    for cell in result.teamVisible[team.ord].mitems: cell = 255

proc advance(w:World, duration:int32) =
  for tick in 0 ..< duration:
    inc w.tick
    for hero in w.heroes:
      var recipient = hero
      w.tickDuskStatus(recipient)
    for creep in w.footmen.mitems: w.tickDuskStatus(creep)
    w.advanceSpells()

proc invoke(w:World, slot:HeroAbilitySlot, target=100'i32):bool =
  w.applyCastTarget(100,slot.ord.int32,target)

proc reset(w:World, slot:HeroAbilitySlot) =
  w.heroes[0].cooldowns[slot] = 0
  w.heroes[0].recharges[slot] = 0
  w.heroes[0].charges[slot] = 1

proc hit(w:World, amount:int32, target=100'i32) =
  inc w.tick
  let index = if target==100:0 else:2
  w.towerShots.add TowerShot(sourceId:106,targetId:target,team:BlueTeam,damage:amount,
    position:w.heroes[index].position,started:w.tick-1)
  w.advanceTowerShots()

echo "Checking attributes, multiple attack dice, growth, rank tables and unlock gates"
doAssert DeathKnight.heroSpec.name == "Duskwarden"
doAssert DeathKnight.heroMaxHp(1)==587 and DeathKnight.heroMaxHp(25)==1803
doAssert DeathKnight.heroMaxMana(1)==273 and DeathKnight.heroMaxMana(25)==897
doAssert DeathKnight.heroDamage(1)==60
doAssert DeathKnight.heroSpec.reference.damageDice==2
doAssert DeathKnight.heroArmorHundredths(1)==238
doAssert DeathKnight.heroMovePerTick(25)==referenceStep(310)
doAssert DeathKnight.heroAttackRange==referenceDistance(128)
for rank in 1'i32 .. 4:
  let q=AfterlightSickle.abilitySpec(rank)
  let w=WitheringIdol.abilitySpec(rank)
  doAssert q.damage==50+rank*50 and q.heal==q.damage
  doAssert q.selfDamage==25+rank*25 and q.manaCost==75
  doAssert q.cooldownTicks==ticks(5) and q.castTicks==millisecondsToTicks(452)
  doAssert w.damage==80+rank*30 and w.manaCost==95+rank*5
  doAssert w.cooldownTicks==ticks(14-rank*2) and w.durationTicks==ticks(15)
  doAssert SanguineChalice.abilitySpec(rank).bonusPercent==rank*10
  doAssert q==AfterlightSickle.abilitySpec(rank,25)
  for slot in PrimaryAbility .. PassiveAbility:
    doAssert slot.abilityRequiredLevel(rank)==rank*2-1
for rank in 1'i32 .. 3:
  doAssert DarkEclipse.abilitySpec(rank).durationTicks==ticks(2+rank)
  doAssert DarkEclipse.abilitySpec(rank).cooldownTicks==ticks(70-rank*10)
  doAssert UltimateAbility.abilityRequiredLevel(rank)==6+(rank-1)*5

block:
  let w=fixture()
  doAssert not w.invoke(PassiveAbility)
  doAssert not activatePlayerAbility(w,100,PassiveAbility.ord)
  doAssert not w.invoke(PrimaryAbility) # No self targeting.
  doAssert not w.invoke(SecondaryAbility,105)
  doAssert not w.applyCastPoint(100,PrimaryAbility.ord,64,64)

echo "Checking heal-or-damage targeting, interruption, health cost and friendly creeps"
block:
  let w=fixture()
  let hero=w.heroes[0]
  doAssert w.invoke(PrimaryAbility,105)
  doAssert w.applyStop(100)
  w.advance(millisecondsToTicks(452))
  doAssert hero.mana==5000 and hero.hp==3000 and w.heroes[1].hp==10000
  doAssert w.invoke(PrimaryAbility,105)
  w.advance(millisecondsToTicks(452))
  doAssert hero.mana==4925 and hero.hp==2875
  doAssert w.heroes[1].hp==10000-187 and w.heroes[1].damageRemainder==5000
  w.reset(PrimaryAbility)
  doAssert w.invoke(PrimaryAbility,101)
  w.advance(millisecondsToTicks(452))
  doAssert w.heroes[2].hp==3250 and hero.hp==2750
  w.footmen.add Footman(id:1000,team:RedTeam,hp:FootmanHp-20,position:hero.position)
  w.reset(PrimaryAbility)
  doAssert w.invoke(PrimaryAbility,1000)
  w.advance(millisecondsToTicks(452))
  doAssert w.footmen[0].hp==FootmanHp

block:
  let w=fixture()
  w.heroes[0].hp=100
  w.heroes[0].abilityLevels[UltimateAbility]=0
  let gold=w.heroes[1].gold
  doAssert w.invoke(PrimaryAbility,101)
  w.advance(millisecondsToTicks(452))
  doAssert w.heroes[0].hp<=0
  doAssert w.teamHeroKills[BlueTeam.ord]==0
  doAssert w.teamHeroDeaths[RedTeam.ord]==1
  doAssert w.heroes[1].gold==gold

echo "Checking shield cleanse, exact exhaustion, overflow, full burst and replacement"
block:
  let w=fixture()
  let hero=w.heroes[0]
  hero.frost.slowTicks=ticks(4)
  hero.knight.rallyTicks=ticks(7)
  w.applyControl(101,StunControl,ticks(10))
  w.heroes[2].frost.slowTicks=ticks(4)
  doAssert w.invoke(SecondaryAbility,101)
  w.advance(millisecondsToTicks(452))
  doAssert w.heroes[2].controls[StunControl].ends==0
  doAssert w.heroes[2].frost.slowTicks==0
  doAssert hero.knight.rallyTicks>0 # Positive effects survive the dispel.
  doAssert w.heroes[2].dusk.shellRemaining==2000000
  let hp=w.heroes[2].hp
  w.hit(200,101)
  doAssert w.heroes[2].hp==hp
  doAssert w.heroes[2].dusk.shellCaster==100 and w.heroes[2].dusk.shellRemaining==0
  doAssert w.heroes[1].hp==10000
  w.hit(1,101)
  doAssert w.heroes[2].hp==hp-1 and w.heroes[2].dusk.shellCaster==0
  doAssert w.heroes[1].hp==9850
  doAssert w.heroes[3].hp==9850 # 700 search range, not 200 forked-lightning UI area.
  w.reset(SecondaryAbility)
  doAssert w.invoke(SecondaryAbility,101)
  w.advance(millisecondsToTicks(452))
  w.reset(SecondaryAbility)
  doAssert w.invoke(SecondaryAbility,101)
  w.advance(millisecondsToTicks(452))
  doAssert w.heroes[1].hp==9700 # Replacing a live shell bursts the old one.
  doAssert w.heroes[2].dusk.shellRemaining==2000000

block:
  let w=fixture()
  doAssert w.invoke(SecondaryAbility)
  w.advance(millisecondsToTicks(452))
  doAssert w.invoke(PrimaryAbility,101)
  w.advance(millisecondsToTicks(452))
  doAssert w.heroes[0].hp==3000 # A shell can absorb the coil's self damage.
  doAssert w.heroes[0].dusk.shellRemaining==750000

block:
  let w=fixture()
  doAssert w.invoke(SecondaryAbility,101)
  w.advance(millisecondsToTicks(452))
  w.advance(ticks(15)-1)
  doAssert w.heroes[1].hp==10000
  w.advance(1)
  doAssert w.heroes[1].hp==9850 and w.heroes[2].dusk.shellCaster==0

echo "Checking manual instant ultimate, damage becoming healing and shield priority"
block:
  let w=fixture()
  let hero=w.heroes[0]
  doAssert w.invoke(SecondaryAbility)
  w.advance(millisecondsToTicks(452))
  hero.frost.slowTicks=ticks(4)
  doAssert w.invoke(UltimateAbility)
  doAssert hero.cooldowns[UltimateAbility]==ticks(40)
  doAssert hero.charges[UltimateAbility]==0 and hero.dusk.reclaimTicks==ticks(5)
  doAssert hero.frost.slowTicks==0
  let shield=hero.dusk.shellRemaining
  let hp=hero.hp
  let armor=DeathKnight.heroArmorHundredths(25)
  w.hit(100)
  let restored=1000000'i64*10000 div (10000+6*armor) div 10000
  doAssert hero.hp==hp+restored.int32
  doAssert hero.dusk.shellRemaining==shield
  w.reset(PrimaryAbility)
  let before=hero.hp
  doAssert w.invoke(PrimaryAbility,101)
  w.advance(millisecondsToTicks(452))
  doAssert hero.hp==before+125 # Coil's pure self hit is healing during the ultimate.
  w.advance(hero.dusk.reclaimTicks)
  doAssert hero.dusk.reclaimTicks==0

echo "Checking strict pre-hit automatic threshold, activation damage, dispel and cooldown"
block:
  let w=fixture()
  let hero=w.heroes[0]
  hero.level=1
  hero.hp=400
  w.hit(1)
  doAssert hero.dusk.reclaimTicks==0 # Strictly below, not at 400.
  hero.hp=399
  w.applyControl(hero.id,StunControl,ticks(10))
  hero.frost.slowTicks=ticks(4)
  w.hit(10)
  doAssert hero.dusk.reclaimTicks==ticks(5)
  doAssert hero.hp<399 # The event that activates the ultimate still damages him.
  doAssert hero.controls[StunControl].ends==0 and hero.frost.slowTicks==0
  let hp=hero.hp
  w.hit(10000)
  doAssert hero.hp>hp and hero.hp>0 # Already active: even a lethal-sized hit heals.
  hero.hp=1000
  hero.dusk.reclaimTicks=0
  hero.cooldowns[UltimateAbility]=0
  w.hit(2000)
  doAssert hero.hp<=0 and hero.dusk.reclaimTicks==0 # No predictive modern trigger.

block:
  let w=fixture()
  w.heroes[0].hp=399
  w.heroes[0].cooldowns[UltimateAbility]=1
  w.hit(10)
  doAssert w.heroes[0].dusk.reclaimTicks==0

echo "Checking Winterbrand mark, ally attack-start boon, fractions, clone and replay hash"
block:
  let w=fixture()
  let hero=w.heroes[0]
  w.winterAttackBoon(hero.id,105) # The native attack-start event saves slot 203.
  w.heroes[1].dusk.winterMarkRank=4
  w.heroes[1].dusk.winterMarkTicks=millisecondsToTicks(2500)
  w.heroes[1].dusk.winterMarkSource=hero.id
  w.winterAttackBoon(101,105)
  doAssert w.heroes[2].dusk.winterBoonRank==4
  doAssert w.heroes[2].dusk.winterBoonTicks==millisecondsToTicks(4500)
  let speed=Berserker.heroMovePerTick(1)
  doAssert w.heroes[2].heroMoveSpeed==speed*115 div 100
  doAssert w.heroes[1].heroMoveSpeed==FrostRegent.heroMovePerTick(1)*80 div 100
  w.advance(10)
  doAssert w.heroes[1].damageRemainder==0 # No damage before the native poison pulse.
  w.advance(millisecondsToTicks(1000)-10)
  doAssert w.heroes[1].damageRemainder==75 # 0.01 HP pulse, then 25% hero resistance.
  let hash=Game(world:w).stateHash()
  let clone=w.clone()
  doAssert Game(world:clone).stateHash()==hash
  inc clone.heroes[1].dusk.winterMarkTicks
  doAssert Game(world:clone).stateHash()!=hash
  dec clone.heroes[1].dusk.winterMarkTicks
  inc clone.heroes[0].dusk.shellRemaining
  doAssert Game(world:clone).stateHash()!=hash

echo "Checking real melee dice rolls and passive mark/boon without casting"
block:
  let game=newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w=game.world
  w.camps.setLen(0)
  w.spawnTimerTicks=100000
  w.heroTurnTicks=100000
  for hero in w.heroes:
    hero.hp=0
    hero.state=Dying
    hero.deathTicks= -100000
  let hero=w.heroes[0]
  hero.class=DeathKnight
  hero.level=7
  hero.hp=5000
  hero.maxHp=5000
  hero.state=Marching
  hero.abilityLevels=[0'i32,0,4,0]
  let middle=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  hero.place(WorldPoint(x:middle.x*Unit,y:middle.y*Unit,z:middle.z*Unit))
  for building in w.buildings.mitems: building.hp=0
  let enemy=w.heroes[5]
  enemy.class=Berserker
  enemy.veil.loomArmor= -552
  enemy.hp=10000
  enemy.maxHp=10000
  enemy.state=Marching
  var point=hero.position
  point.z+=referenceDistance(100)
  enemy.place(point)
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems: cell=255
  w.applyControl(enemy.id,StunControl,ticks(10))
  doAssert w.applyAttackTarget(hero.id,enemy.id)
  for i in 0 ..< 40:
    game.tickWorld(nil)
    if enemy.hp<10000: break
  doAssert 10000-enemy.hp in 71'i32 .. 81'i32
  doAssert enemy.dusk.winterMarkRank==4 and enemy.dusk.winterMarkTicks>0
  doAssert hero.dusk.winterBoonRank==4 and hero.dusk.winterBoonTicks>0
  doAssert w.casts.len==0
  var creep=Footman(id:9000,team:RedTeam,hp:FootmanHp,
    dusk:DuskStatus(shellCaster:hero.id,shellRank:4,shellTicks:1,shellRemaining:2000000))
  creep.place(hero.position)
  w.footmen.add creep
  let before=enemy.hp
  game.tickWorld(nil)
  doAssert w.footmen[0].dusk.shellCaster==0 # Expiry survives plan/publish.
  doAssert enemy.hp==before-150
  let ally=w.heroes[6]
  ally.class=Berserker
  ally.team=RedTeam
  ally.hp=5000
  ally.maxHp=5000
  ally.state=Marching
  ally.place(hero.position)
  doAssert w.applyAttackTarget(ally.id,enemy.id)
  game.tickWorld(nil)
  doAssert ally.dusk.winterBoonRank==4 and ally.dusk.winterBoonTicks>0

echo "Checking fractional pre-hit life at the strict automatic threshold"
for rank in 1'i32 .. 3:
  for sample in [(401'i32,9999'i32,false),(400'i32,0'i32,false),
      (400'i32,1'i32,true),(400'i32,5000'i32,true),(399'i32,9999'i32,true)]:
    let w=fixture()
    let hero=w.heroes[0]
    hero.level=1
    hero.abilityLevels[UltimateAbility]=rank
    hero.veil.loomArmor= -DeathKnight.heroArmorHundredths(1)
    hero.hp=sample[0];hero.damageRemainder=sample[1]
    let before=int64(hero.hp)*10000-hero.damageRemainder
    let snapshot=w.clone()
    w.hit(1)
    doAssert (hero.dusk.reclaimTicks>0)==sample[2]
    doAssert int64(hero.hp)*10000-hero.damageRemainder==before-10000
    if sample[2]:
      doAssert hero.dusk.reclaimTicks==DarkEclipse.abilitySpec(rank).durationTicks
      doAssert hero.cooldowns[UltimateAbility]==DarkEclipse.abilitySpec(rank).cooldownTicks
      # Later hits heal, preserving the existing fractional health deficit.
      w.hit(1)
      doAssert int64(hero.hp)*10000-hero.damageRemainder==before
    let expected=Game(world:w).stateHash()
    w.restore(snapshot)
    w.hit(1)
    if sample[2]:w.hit(1)
    doAssert Game(world:w).stateHash()==expected
block:
  let w=fixture()
  let hero=w.heroes[0]
  hero.level=1;hero.veil.loomArmor= -DeathKnight.heroArmorHundredths(1)
  inc hero.veil.loomArmor # Small positive armor makes the first hit fractional.
  hero.hp=400
  w.hit(1)
  doAssert hero.hp==400 and hero.damageRemainder==9994
  doAssert hero.dusk.reclaimTicks==0 # Crossing below 400 is not predictive.
  w.hit(1)
  doAssert hero.dusk.reclaimTicks>0 and hero.hp==399 and hero.damageRemainder==9988
block:
  let w=fixture()
  let hero=w.heroes[0]
  hero.hp=400;hero.damageRemainder=1;hero.cooldowns[UltimateAbility]=1
  w.hit(1)
  doAssert hero.dusk.reclaimTicks==0 # Fractions do not bypass cooldown.

echo "Checking Coil's real-life ally boundary and friendly damage branch"
for rank in 1'i32 .. 4:
  for low in [false,true]:
    for creep in [false,true]:
      let w=fixture()
      let hero=w.heroes[0]
      hero.abilityLevels[PrimaryAbility]=rank
      let target=if creep:1000'i32 else:101'i32
      if creep:
        w.footmen.add Footman(id:1000,team:RedTeam,hp:(if low:1'i32 else:2'i32),
          damageRemainder:(if low:0'i32 else:9999'i32),position:hero.position)
      else:
        w.heroes[2].hp=if low:1'i32 else:2'i32
        w.heroes[2].damageRemainder=if low:0'i32 else:9999'i32
      let snapshot=w.clone()
      doAssert w.invoke(PrimaryAbility,target)
      w.advance(millisecondsToTicks(452))
      if low:
        doAssert (if creep:w.footmen[0].hp else:w.heroes[2].hp)<=0
        doAssert hero.gold==0 and hero.totalXp==0
        doAssert w.teamHeroKills[BlueTeam.ord]==0 and w.teamHeroKills[RedTeam.ord]==0
        if not creep:doAssert w.teamHeroDeaths[RedTeam.ord]==1
      elif creep:
        doAssert w.footmen[0].hp==2+AfterlightSickle.abilitySpec(rank).heal and w.footmen[0].damageRemainder==9999
      else:
        doAssert w.heroes[2].hp==2+AfterlightSickle.abilitySpec(rank).heal
        doAssert w.heroes[2].damageRemainder==9999
      doAssert hero.hp==3000-AfterlightSickle.abilitySpec(rank).selfDamage
      doAssert hero.mana==4925
      let hash=Game(world:w).stateHash()
      w.restore(snapshot)
      doAssert w.invoke(PrimaryAbility,target)
      w.advance(millisecondsToTicks(452))
      doAssert Game(world:w).stateHash()==hash
block:
  let w=fixture()
  let patient=w.heroes[2]
  patient.hp=1
  patient.veil.graveTicks=ticks(5)
  doAssert not w.applyAttackTarget(100,101) # The ability exception does not enable basic denies.
  doAssert w.invoke(PrimaryAbility,101)
  w.advance(millisecondsToTicks(452))
  doAssert patient.hp==1 and patient.damageRemainder==0 # Grave prevents damage, not a heal.
  doAssert w.heroes[0].hp==2875 and w.heroes[0].mana==4925

echo "Checking coil and shell capture learned rank at release"
for rank in 2'i32 .. 4:
  for target in [101'i32,105'i32]:
    let w=fixture()
    let h=w.heroes[0]
    h.level=7;h.abilityLevels=[rank-1,0,0,0]
    let windup=AfterlightSickle.abilitySpec(rank).castTicks
    doAssert w.invoke(PrimaryAbility,target)
    w.advance(windup div 2)
    let pending=w.clone()
    doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(windup-windup div 2-1)
    doAssert h.hp==3000 and w.heroes[1].hp==10000 and w.heroes[2].hp==3000
    w.advance(1)
    let spec=AfterlightSickle.abilitySpec(rank)
    doAssert h.hp==3000-spec.selfDamage
    if target==101:
      doAssert w.heroes[2].hp==3000+spec.heal
      doAssert w.heroes[1].hp==10000
    else:
      doAssert w.heroes[1].hp==10000-spec.damage*75 div 100
      doAssert w.heroes[2].hp==3000
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    doAssert w.applyLevelAbility(h.id,PrimaryAbility.ord.int32)
    w.advance(windup-windup div 2)
    doAssert Game(world:w).stateHash()==hash
  block:
    let w=fixture()
    let h=w.heroes[0]
    h.level=7;h.abilityLevels=[0'i32,rank-1,0,0]
    let windup=WitheringIdol.abilitySpec(rank).castTicks
    doAssert w.invoke(SecondaryAbility,101)
    w.advance(windup div 2)
    let pending=w.clone()
    doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
    w.advance(windup-windup div 2)
    let spec=WitheringIdol.abilitySpec(rank)
    doAssert w.heroes[2].dusk.shellRank==rank
    doAssert w.heroes[2].dusk.shellRemaining==int64(spec.damage)*10000
    if rank<4:doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
    w.advance(spec.durationTicks-1)
    doAssert w.heroes[2].dusk.shellRemaining==int64(spec.damage)*10000
    doAssert w.heroes[1].hp==10000
    w.advance(1)
    doAssert w.heroes[2].dusk.shellCaster==0
    doAssert w.heroes[1].hp==10000-spec.damage*75 div 100
    doAssert w.heroes[3].hp==10000-spec.damage*75 div 100
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
    w.advance(windup-windup div 2)
    if rank<4:doAssert w.applyLevelAbility(h.id,SecondaryAbility.ord.int32)
    w.advance(spec.durationTicks)
    doAssert Game(world:w).stateHash()==hash

echo "Checking Winterbrand grants attack-start haste against enemy structures"
for rank in 1'i32 .. 4:
  for target in [10'i32,11,12]:
    let w=fixture()
    let h=w.heroes[0]
    h.abilityLevels[PassiveAbility]=rank
    w.buildings= @[
      Building(id:10,team:BlueTeam,kind:TowerBuilding,hp:10000,maxHp:10000),
      Building(id:11,team:BlueTeam,kind:BarracksBuilding,hp:10000,maxHp:10000),
      Building(id:20,team:RedTeam,kind:TowerBuilding,hp:10000,maxHp:10000)]
    w.forts[0]=Fort(id:12,team:BlueTeam,hp:10000)
    w.forts[1]=Fort(id:21,team:RedTeam,hp:10000)
    let normal=w.heroAttackTicks(h)
    let pending=w.clone()
    w.winterAttackBoon(h.id,target)
    doAssert h.dusk.winterBoonRank==rank and h.dusk.winterBoonTicks==millisecondsToTicks(4500)
    doAssert w.heroAttackTicks(h)<normal
    doAssert h.heroMoveSpeed==DeathKnight.heroMovePerTick(h.level)*115 div 100
    doAssert h.mana==5000 and w.casts.len==0 # No impact or spell cast required.
    doAssert w.buildings[0].hp==10000 and w.buildings[1].hp==10000 and w.forts[0].hp==10000
    w.advance(ticks(1))
    let remaining=h.dusk.winterBoonTicks
    for ignored in [20'i32,21,0,999999]:
      w.winterAttackBoon(h.id,ignored)
      doAssert h.dusk.winterBoonTicks==remaining
    w.winterAttackBoon(101,target)
    doAssert w.heroes[2].dusk.winterBoonTicks==0 # No passive or marked structure to borrow.
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    w.winterAttackBoon(100,target)
    w.advance(ticks(1))
    for ignored in [20'i32,21,0,999999]:w.winterAttackBoon(100,ignored)
    w.winterAttackBoon(101,target)
    doAssert Game(world:w).stateHash()==hash
    w.advance(millisecondsToTicks(4500)-ticks(1))
    doAssert w.heroes[0].dusk.winterBoonTicks==0

block:
  let g=newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000;w.preparationTicks=PreparationTicks
  for unit in w.heroes:
    unit.hp=0;unit.state=Dying;unit.deathTicks= -100000
  var towerIndex = -1
  for i,building in w.buildings.mpairs:
    building.hp=0
    if towerIndex<0 and building.team==BlueTeam and building.kind==TowerBuilding and not building.guardsGod:
      towerIndex=i
  doAssert towerIndex>=0
  let h=w.heroes[0]
  h.class=DeathKnight;h.level=7;h.hp=5000;h.maxHp=5000;h.state=Marching
  h.abilityLevels=[0'i32,0,4,0]
  let middle=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:middle.x*Unit,y:middle.y*Unit,z:middle.z*Unit))
  var point=h.position;point.z+=referenceDistance(100)
  w.buildings[towerIndex].position=point
  w.buildings[towerIndex].footprint.setLen(0)
  w.buildings[towerIndex].occupied=false
  w.buildings[towerIndex].hp=10000;w.buildings[towerIndex].maxHp=10000
  w.buildings[towerIndex].attackTicks=100000
  for cell in w.teamVisible[RedTeam.ord].mitems:cell=255
  doAssert w.applyAttackTarget(h.id,w.buildings[towerIndex].id)
  var steps=0
  while h.dusk.winterBoonTicks==0 and steps<10:
    g.tickWorld(nil)
    inc steps
  doAssert h.dusk.winterBoonRank==4 and h.dusk.winterBoonTicks>0
  doAssert w.buildings[towerIndex].hp==10000 # The attack has started but not landed.
  doAssert w.applyStop(h.id)
  let pending=w.clone()
  g.tickWorld(nil)
  doAssert h.dusk.winterBoonTicks>0 and w.buildings[towerIndex].hp==10000
  let hash=g.stateHash()
  w.restore(pending)
  g.tickWorld(nil)
  doAssert g.stateHash()==hash

block:
  let w=fixture()
  w.buildings= @[Building(id:10,team:BlueTeam,kind:TowerBuilding,hp:0)]
  w.forts[0]=Fort(id:12,team:BlueTeam,hp:0)
  for target in [10'i32,12]:w.winterAttackBoon(100,target)
  doAssert w.heroes[0].dusk.winterBoonTicks==0

echo "Checking attack-start support rank changes independently of the victim poison rank"
for rank in 2'i32 .. 4:
  for target in [105'i32,1000]:
    let w=fixture()
    let h=w.heroes[0]
    h.abilityLevels[PassiveAbility]=1
    w.footmen= @[Footman(id:1000,team:BlueTeam,hp:10000)]
    w.winterAttackBoon(h.id,target)
    if target==105:
      w.heroes[1].dusk.winterMarkTicks=millisecondsToTicks(2500)
      w.heroes[1].dusk.winterMarkRank=1
    else:
      w.footmen[0].dusk.winterMarkTicks=millisecondsToTicks(2500)
      w.footmen[0].dusk.winterMarkRank=1
    w.winterAttackBoon(101,target)
    doAssert w.heroes[2].dusk.winterBoonRank==1
    h.abilityLevels[PassiveAbility]=rank
    let pending=w.clone()
    w.winterAttackBoon(h.id,target) # A cancelled attack still updates NO3's stored rank.
    w.winterAttackBoon(101,target)
    doAssert w.heroes[2].dusk.winterBoonRank==rank
    if target==105:doAssert w.heroes[1].dusk.winterMarkRank==1
    else:doAssert w.footmen[0].dusk.winterMarkRank==1
    let hash=Game(world:w).stateHash()
    w.restore(pending)
    w.winterAttackBoon(100,target)
    w.winterAttackBoon(101,target)
    doAssert Game(world:w).stateHash()==hash

block:
  let w=fixture()
  w.footmen= @[Footman(id:1000,team:RedTeam,hp:10)]
  w.heroes[1].class=DeathKnight
  w.heroes[1].abilityLevels[PassiveAbility]=1
  w.winterAttackBoon(105,1000)
  w.footmen[0].dusk.winterMarkTicks=millisecondsToTicks(2500)
  w.footmen[0].dusk.winterMarkRank=1
  w.heroes[0].dusk.winterBoonTicks=0
  w.winterAttackBoon(100,1000) # Friendly deny: saves rank before the enemy check.
  doAssert w.heroes[0].dusk.winterBoonTicks==0
  w.winterAttackBoon(106,1000)
  doAssert w.heroes[3].dusk.winterBoonRank==4
  doAssert w.footmen[0].dusk.winterMarkRank==1

proc rankBattle():Game =
  result=newGame(generateMap(54),100000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000;w.preparationTicks=PreparationTicks
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
  for building in w.buildings.mitems:building.hp=0
  let h=w.heroes[0]
  h.class=DeathKnight;h.level=7;h.hp=5000;h.maxHp=5000;h.state=Marching
  h.abilityLevels=[0'i32,0,1,0]
  let middle=lanePathPoints[1][lanePathPoints[1].len div 2]
  const Unit=WorldScale div PathUnitsPerTile
  h.place(WorldPoint(x:middle.x*Unit,y:middle.y*Unit,z:middle.z*Unit))
  let enemy=w.heroes[5]
  enemy.class=FrostRegent;enemy.hp=10000;enemy.maxHp=10000;enemy.state=Marching
  var point=h.position;point.z+=referenceDistance(100);enemy.place(point)
  w.applyControl(enemy.id,StunControl,ticks(100))
  for team in Team:
    for cell in w.teamVisible[team.ord].mitems:cell=255

block:
  let g=rankBattle()
  let w=g.world
  let h=w.heroes[0]
  let enemy=w.heroes[5]
  doAssert w.applyAttackTarget(h.id,enemy.id)
  var steps=0
  while enemy.dusk.winterMarkTicks==0 and steps<50:
    g.tickWorld(nil);inc steps
  doAssert enemy.dusk.winterMarkRank==1 and enemy.dusk.winterMarkTicks>0
  doAssert w.applyStop(h.id)
  doAssert w.applyLevelAbility(h.id,PassiveAbility.ord.int32)
  doAssert w.applyAttackTarget(h.id,enemy.id)
  steps=0
  while w.winterAttackRanks.getOrDefault(enemy.id)!=2 and steps<50:
    g.tickWorld(nil);inc steps
  doAssert w.winterAttackRanks.getOrDefault(enemy.id)==2
  doAssert enemy.dusk.winterMarkRank==1 and enemy.dusk.winterMarkTicks>0
  doAssert w.applyStop(h.id)
  let ally=w.heroes[1]
  ally.class=Berserker;ally.hp=5000;ally.maxHp=5000;ally.state=Marching
  var point=enemy.position;point.z+=referenceDistance(100);ally.place(point)
  doAssert w.applyAttackTarget(ally.id,enemy.id)
  let pending=w.clone()
  g.tickWorld(nil)
  doAssert ally.dusk.winterBoonRank==2 and ally.dusk.winterBoonTicks>0
  doAssert enemy.dusk.winterMarkRank==1
  let hash=g.stateHash()
  w.restore(pending)
  g.tickWorld(nil)
  doAssert g.stateHash()==hash

block:
  let w=fixture()
  w.winterAttackBoon(100,105)
  w.winterAttackBoon(100,106)
  let hash=Game(world:w).stateHash()
  let reordered=w.clone()
  reordered.winterAttackRanks.clear()
  reordered.winterAttackRanks[106]=4
  reordered.winterAttackRanks[105]=4
  doAssert Game(world:reordered).stateHash()==hash
  let saved=w.clone()
  w.winterAttackRanks[105]=1
  doAssert saved.winterAttackRanks[105]==4 and Game(world:w).stateHash()!=hash
  w.restore(saved)
  doAssert Game(world:w).stateHash()==hash
  w.heroes[1].dusk.winterMarkTicks=0
  w.winterAttackBoon(101,105)
  doAssert w.heroes[2].dusk.winterBoonTicks==0 # A stored rank alone is not a mark.

block:
  let g=rankBattle()
  let w=g.world
  let enemy=w.heroes[5]
  w.winterAttackBoon(100,enemy.id)
  enemy.gold=100000;enemy.hp=0
  g.tickWorld(nil)
  doAssert enemy.state==Dying and w.winterAttackRanks[enemy.id]==1
  let corpse=w.clone()
  doAssert w.applyBuyback(enemy.id)
  doAssert w.winterAttackRanks[enemy.id]==1 and w.heroes[5].dusk.winterMarkTicks==0
  let hash=g.stateHash()
  w.restore(corpse)
  doAssert w.applyBuyback(w.heroes[5].id)
  doAssert g.stateHash()==hash

block:
  let g=rankBattle()
  let w=g.world
  w.footmen= @[
    Footman(id:1000,team:BlueTeam,hp:10000),
    Footman(id:1001,team:BlueTeam,hp:10000)]
  for target in [1000'i32,1001]:w.winterAttackBoon(100,target)
  w.footmen[0].hp=0;w.footmen[0].state=Dying;w.footmen[0].deathTicks=100000
  let pending=w.clone()
  g.tickWorld(nil)
  doAssert not w.winterAttackRanks.hasKey(1000) and w.winterAttackRanks[1001]==1
  let hash=g.stateHash()
  w.restore(pending)
  g.tickWorld(nil)
  doAssert g.stateHash()==hash

echo "Checking collected Coil target damage precedes the zero-delay self cost"
for rank in 1'i32 .. 4:
  for casterIndex in [0,5]:
    for lethal in [false,true]:
      let g=rankBattle()
      let w=g.world
      let h=w.heroes[casterIndex]
      let enemy=w.heroes[5-casterIndex]
      h.class=DeathKnight;h.level=7;h.abilityLevels=[rank,0'i32,0,0]
      h.mana=5000;h.maxMana=5000
      h.hp=5000;h.maxHp=5000;h.state=Marching
      h.controls=default(typeof(h.controls))
      h.spellsReady=false
      enemy.class=FrostRegent;enemy.abilityLevels=[0'i32,0,0,0]
      enemy.hp=10000;enemy.maxHp=10000;enemy.state=Marching
      w.applyControl(enemy.id,StunControl,ticks(100))
      doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,enemy.id)
      for i in 1 ..< AfterlightSickle.abilitySpec(rank).castTicks:g.tickWorld(nil)
      if lethal:h.hp=1;enemy.hp=1
      let pending=w.clone()
      proc releaseTargets(g:Game):seq[int32] =
        g.tickWorld(nil)
        for event in g.world.events:
          if event.kind==Damage and event.actor.id==h.id and
              event.cause==AbilityEffect and event.detail==AfterlightSickle.ord.int32:
            result.add event.target.id
      doAssert g.releaseTargets() == @[enemy.id,h.id]
      if lethal:doAssert h.state==Dying and enemy.state==Dying
      let hash=g.stateHash()
      w.restore(pending)
      doAssert g.releaseTargets() == @[enemy.id,h.id]
      doAssert g.stateHash()==hash

block:
  let g=rankBattle()
  let w=g.world
  let h=w.heroes[0]
  let enemy=w.heroes[5]
  h.abilityLevels=[1'i32,0,0,1];h.spellsReady=false
  h.mana=5000;h.maxMana=5000
  doAssert w.applyCastTarget(h.id,PrimaryAbility.ord.int32,enemy.id)
  for i in 1 ..< AfterlightSickle.abilitySpec(1).castTicks:g.tickWorld(nil)
  h.hp=425
  h.dusk.shellCaster=h.id;h.dusk.shellRank=1
  h.dusk.shellRemaining=1100000;h.dusk.shellTicks=ticks(15)
  enemy.dusk.shellCaster=enemy.id;enemy.dusk.shellRank=4
  enemy.dusk.shellRemaining=10000;enemy.dusk.shellTicks=ticks(15)
  let pending=w.clone()
  g.tickWorld(nil)
  # The patient hit bursts its shell, exhausting the caster's shell before
  # MX3's self cost. That later cost now sees pre-hit life below 400.
  doAssert h.dusk.shellCaster==0 and enemy.dusk.shellCaster==0
  doAssert h.dusk.reclaimTicks>0 and h.hp<400
  let hash=g.stateHash()
  w.restore(pending);g.tickWorld(nil)
  doAssert g.stateHash()==hash

echo "Duskwarden checks passed"


echo "Checking the scripted shell lifetime survives hero death and revival"
for rank in 1'i32 .. 4:
  for revival in 0 .. 2:
    let g=newGame(generateMap(54),100000,MatchPlayerCount,false,ReplayData(),drafting=false)
    let w=g.world
    w.camps.setLen(0);w.spawnTimerTicks=100000;w.heroTurnTicks=100000
    w.preparationTicks=PreparationTicks
    for hero in w.heroes:
      hero.hp=0;hero.state=Dying;hero.deathTicks= -100000
      hero.abilityLevels=[0'i32,0,0,0]
    for tower in w.buildings.mitems:tower.hp=0
    let caster=w.heroes[0]
    caster.class=DeathKnight
    let patient=w.heroes[1]
    patient.class=VanguardKnight;patient.level=25;patient.maxHp=10000
    patient.hp= -1000;patient.state=Marching;patient.gold=100000
    let capacity=WitheringIdol.abilitySpec(rank).damage.int64*10000
    patient.dusk=DuskStatus(shellCaster:caster.id,shellRank:rank,
      shellRemaining:capacity div 2,shellTicks:ticks(15))
    g.tickWorld(nil)
    doAssert patient.state==Dying
    doAssert patient.dusk.shellCaster==caster.id and patient.dusk.shellRank==rank
    doAssert patient.dusk.shellRemaining==capacity div 2
    doAssert patient.dusk.shellTicks==ticks(15)-1
    if revival==1:
      doAssert w.applyBuyback(patient.id)
      doAssert patient.dusk.shellRemaining==capacity div 2
      doAssert patient.dusk.shellTicks==ticks(15)-1
    elif revival==2:
      # Reach the natural respawn branch without waiting out level-25 death.
      patient.deathTicks+=patient.respawnTicks()-1
      g.tickWorld(nil)
      doAssert patient.state==Marching and patient.hp>0
      doAssert patient.dusk.shellRemaining==capacity div 2
      doAssert patient.dusk.shellTicks==ticks(15)-2
    let enemy=w.heroes[5]
    enemy.hp=10000;enemy.maxHp=10000;enemy.state=Marching
    var point=patient.position
    point.x+=referenceDistance(100)
    enemy.place(point)
    for cell in w.teamVisible[RedTeam.ord].mitems:cell=255
    let pending=w.clone()
    let remaining=patient.dusk.shellTicks
    w.advance(remaining-1)
    doAssert enemy.hp==10000 and patient.dusk.shellTicks==1
    w.advance(1)
    doAssert patient.dusk.shellCaster==0 and patient.dusk.shellRemaining==0
    let expected=10000-WitheringIdol.abilitySpec(rank).damage*75 div 100
    doAssert enemy.hp==expected
    w.advance(2)
    doAssert enemy.hp==expected # One explosion, even around a dead patient.
    let hash=g.stateHash()
    w.restore(pending);w.advance(remaining+2)
    doAssert g.stateHash()==hash
