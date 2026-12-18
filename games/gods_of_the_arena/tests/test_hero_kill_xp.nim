import std/algorithm
import polyworld/metrics
import ../[content,sim]

proc fixture(count=1,level=1):World =
  result=World(tick:1,stats:newCombatStats(count+1),heroes: @[
    Hero(id:100,class:Ranger,team:RedTeam,level:1,hp:10000,maxHp:10000),
    Hero(id:105,class:Ranger,team:BlueTeam,level:level,hp:1,maxHp:10000)])
  for i in 1..<count:
    result.heroes.add Hero(id:int32(100+i),class:Arcanist,team:RedTeam,
      level:1,hp:10000,maxHp:10000)
  for i,h in result.heroes:result.stats.teams[i]=h.team.ord

proc kill(w:World,source=100'i32) =
  w.towerShots.add TowerShot(sourceId:source,targetId:105,team:RedTeam,
    damage:100000,started:w.tick-1,position:w.heroes[w.heroIndex(105)].position)
  w.advanceTowerShots()

proc xp(w:World,id:int32):int = w.heroes[w.heroIndex(id)].totalXp

echo "Checking inherited table plus authored per-recipient supplement"
for pair in [(1,100),(2,120),(3,160),(4,220),(5,300),(6,400),(10,800),(25,2300)]:
  doAssert nativeHeroKillXp(pair[0])==pair[1]
for row in [(1,[240,155,70,50,39]),(6,[640,380,205,150,119]),
    (25,[2920,1615,971,720,575])]:
  for count in 1..5:
    let w=fixture(count,row[0])
    w.kill()
    for h in w.heroes:
      if h.team==RedTeam:doAssert h.totalXp==row[1][count-1],$row & " / " & $count
    doAssert w.heroes[1].totalXp==0
    doAssert w.heroes[0].gold==200+9*row[0]+200

echo "Checking range, remote killer, layer, dead and transformed exclusions"
block:
  let w=fixture(2)
  w.heroes[0].position.x=referenceDistance(1226)
  w.kill()
  doAssert w.xp(100)==0 and w.xp(101)==240
  doAssert w.heroes[0].gold==409 # Gold attribution remains independent.
block:
  let w=fixture(2)
  w.heroes[0].position.x=referenceDistance(1225)
  w.heroes[2].position.x=referenceDistance(1226)
  w.kill()
  doAssert w.xp(100)==240 and w.xp(101)==0
for mode in 0..3:
  let w=fixture(2)
  case mode
  of 0:w.heroes[2].hp=0
  of 1:w.heroes[2].navLayer=1
  of 2:w.heroes[2].hexState.ticks=100
  else:w.heroes[2].team=BlueTeam
  w.kill()
  doAssert w.xp(100)==240 and w.xp(101)==0
block:
  let w=fixture(2)
  w.heroes[0].hp=0 # A released projectile may outlive its owner.
  w.kill()
  doAssert w.xp(100)==0 and w.xp(101)==240
block:
  let w=fixture()
  w.heroes[0].position.x=referenceDistance(1226)
  w.kill()
  doAssert w.xp(100)==0 # GlobalExperience=0: no fallback remote award.

# MaxLevelHeroesDrainExp=1: capped recipients count, but gain no more XP.
echo "Checking capped heroes drain shares and XP stops exactly at level 25"
block:
  let w=fixture(2)
  w.heroes[0].level=25
  w.kill()
  doAssert w.xp(100)==0 and w.xp(101)==155
block:
  let w=fixture()
  w.heroes[0].level=24
  w.heroes[0].xp=xpForNextLevel(24)-10
  w.kill()
  doAssert w.xp(100)==10 and w.heroes[0].level==25 and w.heroes[0].xp==0

# Native BuildingKillsGiveExp=1 and T11 both apply to ordinary team finishers.
echo "Checking creep/tower finishes share XP independently of recent damage"
for source in [1000'i32,10]:
  let w=fixture(3,6)
  w.footmen= @[Footman(id:1000,team:RedTeam,hp:500,state:Marching)]
  w.buildings= @[Building(id:10,team:RedTeam,hp:1000,maxHp:1000)]
  w.kill(source)
  for id in [100'i32,101,102]:doAssert w.xp(id)==205

echo "Checking denied/neutral kills and prevented deaths award no XP"
block:
  let w=fixture(2)
  w.heroes[1].team=RedTeam
  w.heroes[1].venom.strikeTicks=ticks(5)
  doAssert w.canDeny(w.heroes[0],105)
  w.kill()
  doAssert w.xp(100)==0 and w.xp(101)==0
block:
  let w=fixture(2)
  w.footmen= @[Footman(id:1000,camp:1,hp:500,state:Marching)]
  w.camps= @[Camp(state:FightingCamp,targetId:105)]
  w.kill(1000)
  doAssert w.xp(100)==0 and w.xp(101)==0
for relic in [false,true]:
  let w=fixture(2)
  if relic:w.heroes[1].relicUntil=1000
  else:w.heroes[1].veil.graveTicks=1000
  w.kill()
  doAssert w.xp(100)==0 and w.xp(101)==0

echo "Checking presentation, positive XP events, storage order and replay"
block:
  let w=fixture(2)
  w.kill()
  for effect in w.rewardEffects:
    if effect.victimId==105:doAssert effect.xp==155
  when defined(replayEvents):
    var count=0
    for e in w.events:
      if e.kind==XpGained and e.amount>0:
        inc count
        doAssert e.amount==155 and e.actor.id==105
        doAssert w.events[e.related].kind==Death
    doAssert count==2
for reordered in [false,true]:
  let w=fixture(3,6)
  if reordered:w.heroes.reverse()
  let g=Game(world:w)
  let saved=w.clone()
  w.kill()
  let hash=g.stateHash()
  for id in [100'i32,101,102]:doAssert w.xp(id)==205
  w.restore(saved);w.kill()
  doAssert g.stateHash()==hash

echo "Hero kill XP checks passed"
