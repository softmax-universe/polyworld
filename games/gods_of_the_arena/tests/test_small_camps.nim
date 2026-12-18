import polyworld/[metrics, rngs]
import ../[content, maps, replays, sim]

const Types = [MistStalker, AshHound, ThicketSkirmisher, BurrowMarshal, FenSkulker,
  BurrowScavenger, BurrowDigger, ThicketKeeper, CliffScout, CliffTempest]
const Health = [500'i32,400,500,400,370,240,325,450,400,550]
const MinDamage = [30'i32,14,28,24,28,10,14,25,28,30]
const MaxDamage = [35'i32,15,37,27,36,11,15,32,37,37]
const MinGold = [30,20,22,23,21,7,17,21,24,34]
const MaxGold = [40,23,26,29,29,9,19,25,27,37]

proc member(kind: NeutralKind): Footman =
  let spec = kind.neutralSpec
  result = Footman(id:1000,team:BlueTeam,camp:1,campTier:1,neutral:kind,
    hp:spec.hp,state:Marching,swingTicks: -1,
    kind:(if spec.ranged:RangedCreep else:MeleeCreep),
    combat:CombatProfile(enabled:true,weapon:spec.weapon,defense:spec.defense,
      armorHundredths:spec.armorHundredths))

proc fixture(kind: NeutralKind, seed: int32): World =
  World(tick:1,rng:initRng(seed),stats:newCombatStats(1),
    camps: @[Camp(tier:1,state:FightingCamp,targetId:100)],
    heroes: @[Hero(id:100,class:Ranger,team:RedTeam,level:1,hp:10000,maxHp:10000)],
    footmen: @[member(kind)])

echo "Checking ten physical prototypes and active damage fields"
for i,kind in Types:
  let unit = member(kind)
  let spec = kind.neutralSpec
  doAssert unit.unitMaxHp == Health[i]
  doAssert unit.unitDamage == MinDamage[i]
  doAssert spec.damageBase + spec.damageDice * spec.damageSides == MaxDamage[i]
  doAssert unit.unitMovePerTick == referenceStep(spec.moveSpeed)
  doAssert unit.footmanAttackRange == referenceDistance(spec.reach)
  doAssert unit.footmanAttackTicks == millisecondsToTicks(spec.intervalMs)
  doAssert unit.footmanHitTicks == max(1'i32,millisecondsToTicks(spec.pointMs))
  doAssert unit.defenseClass == spec.defense
  doAssert spec.regenHundredths == 50
  doAssert SmallCampMembers[3].len == 5 and SmallCampMembers[2].len == 3

echo "Checking native bounty dice, not a doubled generic leader reward"
for i,kind in Types:
  var lo = int.high
  var hi = int.low
  for seed in 1'i32..300:
    let w = fixture(kind,seed)
    w.footmen[0].leader = true
    w.towerShots.add TowerShot(sourceId:100,targetId:1000,team:RedTeam,damage:10000,started:0)
    w.advanceTowerShots()
    doAssert w.footmen[0].hp <= 0
    let gold = w.heroes[0].gold
    doAssert gold in MinGold[i]..MaxGold[i]
    lo=min(lo,gold);hi=max(hi,gold)
  doAssert lo == MinGold[i] and hi == MaxGold[i]

echo "Checking generated small pools, mirror pairs, minute rerolls and snapshots"
block:
  let g = newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w = g.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -1000000
  for building in w.buildings.mitems:building.hp=0
  w.tick=ticks(30)-1
  g.tickWorld(nil)
  var groups=0
  for i,camp in w.camps:
    if camp.tier!=1 or camp.poolVariant<0:continue
    inc groups
    var kinds:seq[NeutralKind]
    for unit in w.footmen:
      if unit.camp==i+1:
        kinds.add unit.neutral
        doAssert unit.hp==unit.unitMaxHp
        doAssert unit.combat.enabled
    doAssert kinds==SmallCampMembers[camp.poolVariant]
    doAssert camp.count==kinds.len
    doAssert w.camps[i xor 1].poolVariant==camp.poolVariant
  doAssert groups==6
  let saved=w.clone()
  var sawReroll=false
  for minute in [1'i32,2,5]:
    w.footmen.setLen(0)
    w.tick=ticks(minute*60)-1
    g.tickWorld(nil)
    for i,camp in w.camps:
      if camp.tier==1 and camp.poolVariant>=0:
        doAssert camp.count==SmallCampMembers[camp.poolVariant].len
        doAssert w.camps[i xor 1].poolVariant==camp.poolVariant
        sawReroll=sawReroll or camp.poolVariant!=saved.camps[i].poolVariant
  doAssert sawReroll
  let after=g.stateHash()
  w.restore(saved)
  for minute in [1'i32,2,5]:
    w.footmen.setLen(0)
    w.tick=ticks(minute*60)-1
    g.tickWorld(nil)
  doAssert g.stateHash()==after

echo "Checking actual neutral attack windups, ranged flight and retained profiles"
for kind in Types:
  let spec=kind.neutralSpec
  let g=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -1000000
  for building in w.buildings.mitems:building.hp=0
  w.syncBuildings()
  let point=w.heroSpawns[RedTeam.ord]
  let hero=w.heroes[0]
  hero.hp=10000;hero.maxHp=10000;hero.state=Marching
  hero.controls[StunControl].ends=1000000
  hero.combat=CombatProfile(enabled:true,defense:HeroDefense)
  var target=point
  target.x+=referenceDistance(if spec.ranged:min(spec.reach-50,300'i32) else:80'i32)
  hero.place(target)
  var npc=member(kind)
  npc.place(point)
  npc.home=point
  w.footmen= @[npc]
  w.camps= @[Camp(tier:1,state:FightingCamp,targetId:hero.id,center:point,started:true,count:1)]
  for step in 1..<npc.footmanHitTicks:
    g.tickWorld(nil)
    doAssert hero.hp==10000
  g.tickWorld(nil)
  if spec.ranged:
    doAssert hero.hp==10000 and w.towerShots.len==1
    doAssert w.towerShots[0].projectileStep==referenceStep(spec.missileSpeed)
    # The projectile retains its weapon category even after its owner is removed.
    w.footmen.setLen(0)
    for step in 1..100:
      if hero.hp<10000:break
      g.tickWorld(nil)
  let loss=100000000'i64-(int64(hero.hp)*10000-hero.damageRemainder)
  let percent=AttackPercent[spec.weapon][HeroDefense]
  doAssert loss>=int64(spec.damageBase+spec.damageDice)*percent*100
  doAssert loss<=int64(spec.damageBase+spec.damageDice*spec.damageSides)*percent*100

echo "Checking injured neutral regeneration and the health cap"
block:
  let g=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -1000000
  for building in w.buildings.mitems:building.hp=0
  w.syncBuildings()
  let point=w.heroSpawns[RedTeam.ord]
  var npc=member(MistStalker)
  npc.place(point);npc.home=point;npc.hp=498
  w.footmen= @[npc]
  w.camps= @[Camp(tier:1,state:RestingCamp,center:point,started:true,count:1)]
  for step in 1..200:g.tickWorld(nil) # Six seconds at 0.5 HP/s, capped at 500.
  doAssert w.footmen[0].hp==500

echo "Small camp physical profile checks passed"
