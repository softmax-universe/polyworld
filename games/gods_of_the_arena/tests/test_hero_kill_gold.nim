## Normal player-credited kill economy traced to T31, TR1 and T11/TI1.
import polyworld/metrics
import ../[content, sim]

proc fixture(allies=0, victimLevel=1):World =
  result=World(stats:newCombatStats(2+allies),heroes: @[
    Hero(id:100,class:Ranger,team:RedTeam,level:1,hp:1000,maxHp:1000,gold:500),
    Hero(id:105,class:DruidWarden,team:BlueTeam,level:victimLevel,hp:1,maxHp:2000)])
  for i in 0 ..< allies:
    result.heroes.add Hero(id:int32(101+i),class:Arcanist,team:RedTeam,
      level:1,hp:1000,maxHp:1000,gold:500)
  for i,h in result.heroes:result.stats.teams[i]=h.team.ord

proc kill(w:World) =
  w.towerShots.add TowerShot(sourceId:100,targetId:105,team:RedTeam,damage:100000,
    position:w.heroes[1].position,started:w.tick-1)
  w.advanceTowerShots()
  doAssert w.heroes[1].hp<=0

echo "Checking level bounties, shutdown bands and first blood exactly once"
for level in [1,6,25]:
  for streak in [0'i32,1,2,3,4,9,10,20]:
    let w=fixture(victimLevel=level)
    w.heroes[1].killStreak=streak
    let expected=200+9*level+75*min(8,max(0,streak.int-2))
    w.kill()
    doAssert w.heroes[0].gold==500+expected+200
    doAssert w.heroes[0].reliableGold==expected+200
    doAssert w.heroes[0].killStreak==1 and w.heroes[1].killStreak==0
    doAssert w.firstBloodClaimed
    w.heroes[1].hp=1
    w.heroes[1].state=Marching
    let before=w.heroes[0].gold
    w.kill()
    doAssert w.heroes[0].gold-before==200+9*level
    doAssert w.heroes[0].killStreak==2

echo "Checking each nearby recipient's count-dependent assist gold"
for count in 1 .. 4:
  let w=fixture(count,10)
  w.kill()
  let each=case count
    of 1:245
    of 2:140
    else:60
  for i in 2 ..< w.heroes.len:
    doAssert w.heroes[i].gold==500+each
    doAssert w.heroes[i].reliableGold==each
    doAssert w.heroes[i].totalXp==0 # XP remains a separate migration.
  doAssert w.heroes[0].gold==500+290+200

block:
  let w=fixture(5,10)
  w.heroes[0].position=WorldPoint(x:referenceDistance(1226))
  w.kill()
  for i in 2 ..< w.heroes.len:doAssert w.heroes[i].gold==560

echo "Checking range, dead recipients, team ownership and victim location"
block:
  let w=fixture(4,10)
  w.heroes[2].position=WorldPoint(x:referenceDistance(1225))
  w.heroes[3].position=WorldPoint(x:referenceDistance(1226))
  w.heroes[4].hp=0
  w.heroes[5].team=BlueTeam
  w.kill()
  doAssert w.heroes[2].gold==745
  for i in 3 .. 5:doAssert w.heroes[i].gold==500
  for effect in w.rewardEffects:doAssert effect.position==w.heroes[1].position

echo "Checking denied kills and prevented deaths do not claim rewards"
block:
  let w=fixture()
  w.heroes[1].team=RedTeam
  w.heroes[1].killStreak=4
  w.heroes[1].venom.strikeTicks=ticks(5)
  doAssert w.canDeny(w.heroes[0],105)
  w.towerShots.add TowerShot(sourceId:100,targetId:105,team:RedTeam,damage:100000,
    position:w.heroes[1].position,started:w.tick-1)
  w.advanceTowerShots()
  doAssert not w.firstBloodClaimed and w.heroes[0].gold==500
  doAssert w.heroes[1].hp<=0 and w.heroes[1].killStreak==4
block:
  let w=fixture()
  w.heroes[1].veil.graveTicks=ticks(5)
  w.towerShots.add TowerShot(sourceId:100,targetId:105,team:RedTeam,damage:100000,
    position:w.heroes[1].position,started:w.tick-1)
  w.advanceTowerShots()
  doAssert w.heroes[1].hp==1
  doAssert not w.firstBloodClaimed and w.heroes[0].gold==500

block:
  let w=fixture()
  w.heroes[0].hp=1
  w.heroes[0].killStreak=5
  w.footmen= @[Footman(id:1000,team:BlueTeam,hp:500,state:Marching)]
  w.towerShots.add TowerShot(sourceId:1000,targetId:100,team:BlueTeam,damage:100000,
    position:w.heroes[0].position,started:w.tick-1)
  w.advanceTowerShots()
  doAssert w.heroes[0].hp<=0 and w.heroes[0].killStreak==0
  doAssert not w.firstBloodClaimed # Unattributed team rewards remain separate.

echo "Checking independent snapshots, new hash fields and deterministic reward replay"
block:
  let w=fixture(2,6)
  let g=Game(world:w)
  let before=g.stateHash()
  w.firstBloodClaimed=true
  doAssert g.stateHash()!=before
  w.firstBloodClaimed=false
  w.heroes[1].killStreak=3
  doAssert g.stateHash()!=before
  let saved=w.clone()
  w.kill()
  let after=g.stateHash()
  let gold=w.heroes[0].gold
  doAssert saved.heroes[1].killStreak==3 and not saved.firstBloodClaimed
  w.restore(saved)
  w.kill()
  doAssert g.stateHash()==after and w.heroes[0].gold==gold

echo "Hero kill gold checks passed"
