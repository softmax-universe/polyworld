import std/[os,tempfiles]
import bassy
import polyworld/[cli,metrics,rngs]
import ../[bots,content,maps,replays,sim]

let navigation=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)

proc fixture(kind=ThicketKeeper):World =
  result=World(tick:1,phase:Playing,stats:newCombatStats(1),rng:initRng(81),heroes: @[
    Hero(id:100,class:Hexcaster,team:RedTeam,level:25,hp:10000,maxHp:10000,
      mana:1000,maxMana:1000,abilityLevels:[4'i32,4,4,3])],
    camps: @[Camp(tier:1,state:RestingCamp,started:true)])
  result.footmen= @[Footman(id:1000,camp:1,campTier:1,team:RedTeam,neutral:kind,
    hp:kind.neutralSpec.hp,state:Marching,position:WorldPoint(z:referenceDistance(200)))]
  result.footmen[0].neutralCast.mana=kind.neutralSpell.spellSpec.mana
  for team in Team:
    result.teamVisible[team.ord]=newSeq[uint8](mapTiles()*mapTiles())
    for cell in result.teamVisible[team.ord].mitems:cell=255

proc advance(w:World,n:int32) =
  for i in 0..<n:
    inc w.tick
    w.updateHexMechanics()
    w.advanceSpells()

proc release(w:World,rank:int32) =
  let deadline=w.tick+ticks(4)
  w.heroes[0].hexState.drainEnds=deadline
  w.heroes[0].castPoseUntil=deadline
  w.casts.add SpellCast(ability:AetherLeech,level:rank,heroId:100,targetId:1000,
    released:true,started:w.tick,effectStarted:w.tick,ends:deadline+12)

echo "Checking all ported neutral mana pools accept real unit-target casts"
for kind in [HornColossus,BrambleCrusher,ThicketKeeper,BriarOverseer]:
  let w=fixture(kind)
  doAssert w.unitMaxMana(1000)==kind.neutralSpell.spellSpec.mana
  doAssert w.unitMana(1000)==w.unitMaxMana(1000)
  doAssert w.applyCastTarget(100,PassiveAbility.ord.int32,1000),$w.heroes[0].lastActionError
  w.advance(AetherLeech.abilitySpec(4).castTicks)
  doAssert w.heroes[0].mana==990
  doAssert w.heroes[0].hexState.drainEnds>w.tick
  let old=w.unitMana(1000)
  w.advance(millisecondsToTicks(250))
  doAssert w.unitMana(1000)==old-30
  doAssert w.heroes[0].mana==1020

block:
  let w=fixture()
  doAssert w.applyCastTarget(100,2,1000)
  w.footmen.setLen(0)
  w.advance(AetherLeech.abilitySpec(4).castTicks)
  doAssert w.heroes[0].mana==1000 and w.heroes[0].cooldowns[PassiveAbility]==0
  doAssert w.heroChannelTicks(w.heroes[0])==0

for rank in 1'i32..4:
  let w=fixture()
  w.heroes[0].mana=0
  w.release(rank)
  w.advance(millisecondsToTicks(250)-1)
  doAssert w.heroes[0].mana==0
  w.advance(1)
  doAssert w.heroes[0].mana==[5'i32,10,15,30][rank-1]
  w.advance(ticks(4))
  let amount=[80'i32,160,240,480][rank-1]
  doAssert w.heroes[0].mana==amount and w.unitMana(1000)==500-amount
  doAssert w.heroChannelTicks(w.heroes[0])==0

echo "Checking invalid categories, organic filtering and empty-pool admission"
block:
  let w=fixture(CragBruiser)
  doAssert w.unitMaxMana(1000)==0
  doAssert not w.applyCastTarget(100,2,1000)
for mechanical in [false,true]:
  let w=fixture()
  if mechanical:w.footmen[0].siege=true
  else:w.footmen[0].effects[SpellImmunityEffect]=EffectTimer(ends:10000)
  doAssert not w.applyCastTarget(100,2,1000)
block:
  let w=fixture()
  w.footmen[0].neutralCast.mana=0
  doAssert w.applyCastTarget(100,2,1000)
  doAssert w.unitMana(-1)==0 and w.unitMaxMana(-1)==0

for interruption in 0..5:
  let w=fixture()
  w.heroes[0].mana=0
  w.release(4)
  case interruption
  of 0:w.footmen[0].hp=0
  of 1:w.footmen.setLen(0)
  of 2:w.footmen[0].effects[SpellImmunityEffect]=EffectTimer(ends:10000)
  of 3:w.footmen[0].position.z=referenceDistance(1200)+1
  of 4:w.heroes[0].controls[SilenceControl].ends=w.tick+1000
  else:w.heroes[0].castPoseUntil=0
  w.advance(millisecondsToTicks(250))
  doAssert w.heroes[0].mana==0
  doAssert w.heroChannelTicks(w.heroes[0])==0
block:
  let w=fixture()
  w.footmen[0].position.z=referenceDistance(1200)
  w.heroes[0].mana=0
  w.release(4)
  w.advance(millisecondsToTicks(250))
  doAssert w.heroes[0].mana==30

echo "Checking conservation, receiving cap, resource exhaustion and neutral cast denial"
block:
  let w=fixture()
  w.heroes[0].mana=195;w.heroes[0].maxMana=100
  w.release(4)
  w.advance(ticks(4))
  doAssert w.heroes[0].mana==200 and w.unitMana(1000)==495
  doAssert w.heroes[0].hexState.excessMana
block:
  let w=fixture(HornColossus)
  w.heroes[0].mana=0
  w.footmen[0].neutralCast.mana=12
  w.release(4)
  w.advance(ticks(4))
  doAssert w.unitMana(1000)==0 and w.heroes[0].mana==12
  w.camps[0].state=FightingCamp;w.camps[0].targetId=100
  w.updateNeutralSpells()
  doAssert w.footmen[0].neutralCast.release==0
block:
  let w=fixture(HornColossus)
  w.heroes[0].mana=0;w.footmen[0].neutralCast.mana=100
  w.camps[0].state=FightingCamp;w.camps[0].targetId=100
  w.release(4)
  w.updateNeutralSpells()
  let due=w.footmen[0].neutralCast.release
  doAssert due>0
  w.advance(due-w.tick)
  w.updateNeutralSpells()
  doAssert w.footmen[0].neutralCast.release==0
  doAssert w.footmen[0].neutralCast.nextCast==0
  doAssert w.unitMana(1000)==40

echo "Checking unit observations and actual BASIC objectMana queries"
block:
  let w=fixture()
  var target:WorldObject
  doAssert w.spellTarget(1000,target) and target.mana==500 and target.maxMana==500
  doAssert w.worldObjectById(100,1000,target) and target.mana==500 and target.maxMana==500
  let g=Game(world:w)
  let directory=createTempDir("gota-unit-mana-","","tmp")
  let path=directory/"mana.bas"
  writeFile(path,"""
seen = 0
limit = 0
for i = 0 to objectCount() - 1
  if objectId(i) = 1000 then
    seen = objectMana(i)
    limit = objectMaxMana(i)
  end if
next i
""")
  g.loadBots([BotGroup(path:path,count:1)])
  g.runBotDecisions()
  doAssert not g.heroVms[0].failed,g.heroVms[0].lastError
  doAssert g.heroVms[0].runtime.getGlobal("seen")==500
  doAssert g.heroVms[0].runtime.getGlobal("limit")==500
  removeFile(path);removeDir(directory)

echo "Checking live regeneration can be intercepted by an empty-pool channel"
block:
  let g=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for h in w.heroes:
    h.hp=0;h.state=Dying;h.deathTicks= -1000000
  for b in w.buildings.mitems:b.hp=0
  w.syncBuildings()
  let point=w.heroSpawns[RedTeam.ord]
  let h=w.heroes[0]
  h.class=Hexcaster;h.level=25;h.hp=10000;h.maxHp=10000;h.state=Marching
  h.mana=1000;h.maxMana=1000;h.abilityLevels=[4'i32,4,4,3]
  h.charges=[1'i32,1,1,1]
  h.place(point)
  var target=Footman(id:1000,camp:1,campTier:1,neutral:ThicketKeeper,
    hp:450,state:Marching,swingTicks: -1)
  var at=point
  at.x+=referenceDistance(200)
  target.place(at);target.home=at
  target.controls[StunControl].ends=100000
  w.footmen= @[target]
  w.camps= @[Camp(tier:1,state:RestingCamp,center:at,started:true,count:1)]
  w.rebuildVision()
  doAssert w.applyCastTarget(h.id,2,1000),$h.lastActionError
  var lost,gained:int64
  for i in 1..145:
    g.tickWorld(nil)
    when defined(replayEvents):
      for event in w.events:
        if event.kind==ManaChanged and event.cause==AbilityEffect and event.detail==AetherLeech.ord.int32:
          if event.target.id==1000:lost-=event.amount
          elif event.target.id==h.id and event.amount>0:gained+=event.amount
  when defined(replayEvents):doAssert lost==11 and gained==11
  doAssert w.unitMana(1000)==0

echo "Checking transfers are paired events and replay through snapshots"
block:
  let w=fixture()
  let g=Game(world:w)
  w.heroes[0].mana=0
  w.release(4)
  let saved=w.clone()
  w.advance(millisecondsToTicks(250))
  when defined(replayEvents):
    var lost,gained:int64
    for event in w.events:
      if event.kind==ManaChanged and event.cause==AbilityEffect:
        if event.target.id==1000:lost+=event.amount
        elif event.target.id==100:gained+=event.amount
    doAssert lost == -30 and gained==30
  let hash=g.stateHash()
  w.restore(saved)
  w.advance(millisecondsToTicks(250))
  doAssert g.stateHash()==hash

echo "Unit mana siphon checks passed"
