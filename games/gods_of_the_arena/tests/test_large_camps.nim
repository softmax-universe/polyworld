import std/algorithm
import polyworld/[metrics, rngs]
import ../[content, maps, replays, sim]

const Types = [ClaySentinel, CragBruiser, CragMystic, BriarLeech,
  BriarTrickster, SlateWolf, SlateAlpha, HornRunner, HornColossus,
  BrambleMauler, BrambleCrusher, BriarOverseer, GaleBehemoth, GaleFledgling,
  RavineHunter, RavineBinder]
const Health = [800'i32,850,600,600,240,500,600,550,1100,950,1100,1100,950,350,500,1100]
const MinDamage = [29'i32,24,24,24,7,21,30,18,49,39,49,49,50,20,24,49]
const MaxDamage = [33'i32,27,27,27,10,24,33,21,55,44,55,55,56,25,27,54]
const MinGold = [54,23,43,27,15,22,37,20,66,60,76,97,67,15,26,54]
const MaxGold = [62,47,61,33,17,26,45,24,78,70,88,111,87,20,33,62]
const Regen = [50'i32,50,50,50,50,50,50,50,100,50,100,100,50,50,50,50]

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

echo "Checking sixteen physical prototypes and active damage fields"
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
  doAssert spec.regenHundredths == Regen[i]
  doAssert spec.defense == HeavyArmor
  doAssert spec.reference.len == 4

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
  doAssert lo < hi # Multi-die extremes are intentionally rare.
  doAssert lo >= MinGold[i] and hi <= MaxGold[i]

echo "Checking generated medium/large pools, mirror pairs, minute rerolls and snapshots"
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
    if camp.tier notin [2,3] or camp.poolVariant<0:continue
    inc groups
    var kinds:seq[NeutralKind]
    for unit in w.footmen:
      if unit.camp==i+1:
        kinds.add unit.neutral
        doAssert unit.hp==unit.unitMaxHp
        doAssert unit.combat.enabled
    doAssert kinds==campMembers(camp.tier,camp.poolVariant)
    doAssert camp.count==kinds.len
    doAssert w.camps[i xor 1].poolVariant==camp.poolVariant
  doAssert groups==8
  let saved=w.clone()
  var sawReroll=false
  var seen:array[2,array[5,bool]]
  for minute in 1'i32..20:
    w.footmen.setLen(0)
    w.tick=ticks(minute*60)-1
    g.tickWorld(nil)
    for i,camp in w.camps:
      if camp.tier in [2,3] and camp.poolVariant>=0:
        doAssert camp.count==campMembers(camp.tier,camp.poolVariant).len
        var kinds:seq[NeutralKind]
        for unit in w.footmen:
          if unit.camp==i+1:kinds.add unit.neutral
        doAssert kinds==campMembers(camp.tier,camp.poolVariant)
        doAssert w.camps[i xor 1].poolVariant==camp.poolVariant
        seen[camp.tier-2][camp.poolVariant]=true
        sawReroll=sawReroll or camp.poolVariant!=saved.camps[i].poolVariant
  doAssert sawReroll
  for pools in seen:
    for selected in pools:doAssert selected, "Every medium/large pool must be exercised"
  let after=g.stateHash()
  w.restore(saved)
  for minute in 1'i32..20:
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
  npc.neutralAura=kind.nativeAura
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
  let aura=kind.nativeAura
  let crit=if kind.nativeCritical:2'i64 else:1'i64
  doAssert loss>=int64(spec.damageBase+spec.damageDice)*percent*(100+aura.damagePercent)
  doAssert loss<=int64(spec.damageBase+spec.damageDice*spec.damageSides)*percent*(100+aura.damagePercent)*crit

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
  var npc=member(HornColossus)
  npc.place(point);npc.home=point;npc.hp=1098
  w.footmen= @[npc]
  w.camps= @[Camp(tier:1,state:RestingCamp,center:point,started:true,count:1)]
  for step in 1..200:g.tickWorld(nil) # Six seconds at 1 HP/s, capped at 1100.
  doAssert w.footmen[0].hp==1100

doAssert SlateWolf.neutralSpec.weapon==PierceWeapon and not SlateWolf.neutralSpec.ranged
for kind in [HornColossus,BrambleMauler,BrambleCrusher,BriarOverseer,GaleBehemoth]:
  doAssert kind.neutralSpec.weapon==ChaosWeapon and not kind.neutralSpec.ranged

echo "Checking return-slot exchanges preserve identity and ignore storage order"
var canonical: seq[tuple[id, x, z: int32]]
for reverse in [false,true]:
  let g=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -1000000
  for building in w.buildings.mitems:building.hp=0
  w.syncBuildings()
  let point=w.heroSpawns[RedTeam.ord]
  var slots:array[3,WorldPoint]
  for i in 0..2:
    slots[i]=point
    slots[i].x+=i.int32*WorldScale
  w.footmen.setLen(0)
  for i,kind in [CragBruiser,CragMystic,BriarLeech]:
    var npc=member(kind)
    npc.id+=i.int32
    npc.home=slots[i]
    npc.place(slots[(i+1) mod 3])
    npc.hp-=7
    npc.controls[StunControl].ends=100
    w.footmen.add npc
  if reverse:w.footmen.reverse()
  w.camps= @[Camp(tier:2,state:FightingCamp,targetId:9999,center:point,started:true,count:3)]
  g.tickWorld(nil)
  var assigned:seq[tuple[id,x,z:int32]]
  for npc in w.footmen:
    doAssert npc.home==npc.position
    doAssert npc.hp==npc.unitMaxHp-7
    doAssert npc.controls[StunControl].ends==100
    assigned.add (npc.id,npc.home.x,npc.home.z)
  assigned.sort()
  if not reverse:canonical=assigned
  else:doAssert assigned==canonical

echo "Medium and large camp physical profile checks passed"
