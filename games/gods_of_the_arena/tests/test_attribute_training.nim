## Aamk's normal ten-rank progression, derived stats and existing action path.
import std/os
import bassy
import polyworld/[metrics,rngs,pathing,cli,tapes]
import ../[content,maps,replays,sim,bots]

proc fixture(class:HeroClass,level=25):World =
  let h=Hero(id:100,class:class,level:level,hp:1,mana:0,state:Marching)
  h.refreshHeroStats()
  h.hp=h.maxHp;h.mana=h.maxMana
  result=World(phase:Playing,stats:newCombatStats(1),rng:initRng(1),heroes: @[h])

echo "Checking all fifteen stat sets, ten shared ranks and real armor mitigation"
for class in HeroClass:
  let w=fixture(class)
  let h=w.heroes[0]
  let hp=h.maxHp
  let mana=h.maxMana
  let attack=h.heroAttackDamage
  for rank in 1'i32 .. 10:
    doAssert w.applyLevelAbility(h.id,AttributeTrainingSlot)
    doAssert h.attributeLevel==rank and h.abilityPoints==25-rank
    doAssert h.maxHp==hp+rank*38 and h.hp==h.maxHp
    doAssert h.maxMana==mana+rank*26 and h.mana==h.maxMana
    doAssert h.heroAttackDamage==attack+rank*2
    doAssert h.rangerAgility==class.heroAgility(25)+rank*200
  doAssert not w.applyLevelAbility(h.id,AttributeTrainingSlot)
  doAssert h.lastActionError==ActionAbilityMaxLevel
  for slot in HeroAbilitySlot:
    while h.abilityLevelError(slot)==NoActionError:
      doAssert w.applyLevelAbility(h.id,slot.ord.int32)
  doAssert h.abilityPoints==0
  # Isolate physical armor from learned passives and damage-conversion ultimates.
  h.abilityLevels=[0'i32,0,0,0]
  let life=int64(h.hp)*10000-h.damageRemainder
  let armor=class.heroArmorHundredths(25)+280
  w.towerShots.add TowerShot(sourceId:99,targetId:h.id,team:BlueTeam,
    damage:500,position:WorldPoint(y:WorldScale),started:w.tick-1)
  w.advanceTowerShots()
  doAssert int64(h.hp)*10000-h.damageRemainder==life-50000000000'i64 div (10000+6*armor)

echo "Checking gates, point competition, invalid commands and hashes"
block:
  let w=fixture(FrostRegent,1)
  let h=w.heroes[0]
  doAssert w.applyLevelAbility(h.id,4)
  doAssert h.abilityPoints==0
  doAssert not w.applyLevelAbility(h.id,0)
  doAssert h.lastActionError==ActionNoAbilityPoints
  h.level=2
  doAssert not w.applyLevelAbility(h.id,4)
  doAssert h.lastActionError==ActionHeroLevelRequired
  h.level=3
  let pending=w.clone()
  doAssert w.applyLevelAbility(h.id,4)
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyReplayAction(ReplayAction(kind:ActionLevelAbility,heroId:100,slot:4))
  doAssert Game(world:w).stateHash()==hash
  w.heroes[0].hp=0
  doAssert not w.applyLevelAbility(100,4)
  doAssert w.heroes[0].lastActionError==ActionNotAlive
  w.heroes[0].hp=100
  doAssert not w.applyLevelAbility(100,5)
  doAssert w.heroes[0].lastActionError==ActionInvalidSlot

block:
  let w=fixture(VanguardKnight)
  let h=w.heroes[0]
  h.knight.mightTicks=100;h.knight.mightRank=1
  let old=h.heroAttackDamage
  doAssert w.applyLevelAbility(100,4)
  doAssert h.heroAttackDamage==old+4 # Primary stat participates in base amplification.

block:
  let w=fixture(Ranger)
  let h=w.heroes[0]
  h.gold=100000;h.hp=0;h.state=Dying
  h.attributeLevel=10
  h.refreshHeroStats()
  let pending=w.clone()
  doAssert w.applyBuyback(100)
  doAssert h.attributeLevel==10 and h.maxHp==Ranger.heroMaxHp(25)+380
  let hash=Game(world:w).stateHash()
  w.restore(pending)
  doAssert w.applyBuyback(100)
  doAssert Game(world:w).stateHash()==hash

proc regenGame(trained:bool):Game =
  result=newGame(generateMap(54),10000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.preparationTicks=PreparationTicks
  w.camps.setLen(0);w.footmen.setLen(0)
  w.spawnTimerTicks=100000;w.heroTurnTicks=100000
  for unit in w.heroes:
    unit.hp=0;unit.state=Dying;unit.deathTicks= -100000
  for building in w.buildings.mitems:building.hp=0
  let h=w.heroes[0]
  h.class=Arcanist;h.level=25;h.abilityLevels=[0'i32,0,0,0]
  h.refreshHeroStats();h.hp=h.maxHp;h.state=Marching
  if trained:
    for rank in 1 .. 10:doAssert w.applyLevelAbility(h.id,4)
  h.hp=100;h.mana=0
  let p=lanePathPoints[1][lanePathPoints[1].len div 2]
  h.place(WorldPoint(x:p.x*WorldScale div PathUnitsPerTile,
    y:p.y*WorldScale div PathUnitsPerTile,z:p.z*WorldScale div PathUnitsPerTile))

block:
  let plain=regenGame(false)
  let trained=regenGame(true)
  for tick in 1 .. 1000:
    plain.tickWorld(nil);trained.tickWorld(nil)
  doAssert trained.world.heroes[0].hp-plain.world.heroes[0].hp==18
  doAssert trained.world.heroes[0].mana-plain.world.heroes[0].mana==24

echo "Attribute training checks passed"


block:
  let root=currentSourcePath().parentDir.parentDir.parentDir.parentDir
  let path=root / "tmp/map-scale/potential-policy.bas"
  createDir(path.parentDir)
  writeFile(path,"""
if initialized = 0 then
  before = abilityPoints()
  legal = canLevelAbility(4)
  learned = levelAbility(4)
  rank = abilityLevel(4)
  maximum = abilityMaxLevel(4)
  required = abilityRequiredLevel(4)
  after = abilityPoints()
  damage = abilityDamage(4)
  initialized = 1
end if
""")
  let g=regenGame(false)
  g.loadBots([BotGroup(path:path,count:10)])
  g.recorder=initReplayRecorder(g.currentSetup(1000),g.map.preset)
  g.runBotDecisions()
  let vm=g.heroVms[0]
  doAssert not vm.failed,vm.lastError
  for pair in [("before",25),("legal",1),("learned",1),("rank",1),
      ("maximum",10),("required",3),("after",24),("damage",0)]:
    doAssert vm.runtime.getGlobal(pair[0])==pair[1].int32
  var recorded=false
  for action in g.recorder.data.actions:
    if action.heroId==g.world.heroes[0].id and action.kind==ActionLevelAbility and action.slot==4:
      recorded=true
  doAssert recorded

echo "Attribute BASIC host and command recording checks passed"


block:
  let g=regenGame(true)
  let h=g.world.heroes[0]
  h.hp=0;h.state=Dying;h.deathTicks=100000
  let pending=g.world.clone()
  g.tickWorld(nil)
  doAssert g.world.heroes[0].attributeLevel==10
  doAssert g.world.heroes[0].maxHp==Arcanist.heroMaxHp(25)+380
  doAssert g.world.heroes[0].hp>0
  let hash=g.stateHash()
  g.world.restore(pending);g.tickWorld(nil)
  doAssert g.stateHash()==hash

for trained in [0'i32,10]:
  let w=fixture(Arcanist)
  let h=w.heroes[0]
  h.attributeLevel=trained;h.refreshHeroStats();h.mana=h.maxMana
  h.abilityLevels=[0'i32,1,0,0]
  w.heroes.add Hero(id:105,class:FrostRegent,team:BlueTeam,hp:10000,maxHp:10000,
    position:WorldPoint(z:referenceDistance(100)))
  w.stats=newCombatStats(2)
  for i,hero in w.heroes:w.stats.teams[i]=hero.team.ord
  for team in Team:
    w.teamVisible[team.ord]=newSeq[uint8](GridTiles*GridTiles)
    for cell in w.teamVisible[team.ord].mitems:cell=255
  doAssert w.applyCastTarget(h.id,SecondaryAbility.ord.int32,105)
  for tick in 1 .. 40:
    inc w.tick
    w.advanceSpells()
  let target=w.heroes[1]
  doAssert int64(target.hp)*10000-target.damageRemainder==100000000-675000

echo "Permanent respawn stats and unchanged spell damage passed"
