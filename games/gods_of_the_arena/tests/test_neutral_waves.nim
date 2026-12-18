import std/algorithm
import polyworld/metrics
import ../[content, maps, replays, sim]

proc point(x,z:int32):WorldPoint =
  WorldPoint(x:referenceDistance(x),z:referenceDistance(z))

proc wave():NeutralWave =
  NeutralWave(source:999,spell:FaultSurge,remaining:99999,
    direction:heading(WorldScale,0))

proc fixture():World =
  World(tick:0,stats:newCombatStats(1),neutralWaves: @[wave()],heroes: @[
    Hero(id:100,class:Ranger,team:RedTeam,level:1,hp:10000,maxHp:10000,
      position:point(400,0),combat:CombatProfile(enabled:true,defense:HeroDefense))])

proc finish(w:World) =
  for i in 1..40:
    if w.neutralWaves.len==0:break
    inc w.tick
    w.advanceNeutralWaves()
  doAssert w.neutralWaves.len==0

echo "Checking source constants and swept expanding radius boundaries"
let spec=FaultSurge.spellSpec
doAssert spec.mana==600 and spec.cost==100 and spec.cooldownMs==8000
doAssert spec.castRange==700 and spec.waveDistance==800 and spec.waveSpeed==1050
doAssert spec.radius==180 and spec.finalRadius==200 and spec.damage==125
doAssert spec.castPointMs==500 and spec.castBackswingMs==1200
block:
  let v=wave()
  let length=referenceDistance(800)
  doAssert v.waveRadius(0)==referenceDistance(180)
  doAssert v.waveRadius(length)==referenceDistance(200)
  doAssert v.waveContact(0,length,point(400,189))
  doAssert not v.waveContact(0,length,point(400,191))
  doAssert v.waveContact(0,length,point(800,200))
  doAssert not v.waveContact(0,length,point(800,201))
  doAssert v.waveContact(0,length,point(-180,0))
  doAssert not v.waveContact(0,length,point(-181,0))

echo "Checking actual travel, one hit per unit and enemy type exclusions"
block:
  let w=fixture()
  w.footmen= @[
    Footman(id:1001,camp:0,hp:10000,state:Marching,position:point(500,0)),
    Footman(id:1002,camp:1,hp:10000,state:Marching,position:point(400,0)),
    Footman(id:1003,camp:0,ward:true,hp:200,state:Marching,position:point(400,0)),
    Footman(id:1004,camp:0,hp:10000,state:Marching,position:point(400,0))]
  w.footmen[^1].effects[SpellImmunityEffect]=EffectTimer(ends:10000)
  w.advanceNeutralWaves()
  doAssert w.neutralWaves[0].travelled==0
  w.tick=1;w.advanceNeutralWaves()
  doAssert w.neutralWaves[0].travelled==referenceStep(1050)
  doAssert w.heroes[0].hp==10000
  w.finish()
  doAssert w.heroes[0].hp==9907 and w.heroes[0].damageRemainder==7500
  doAssert w.footmen[0].hp==9875
  doAssert w.footmen[1].hp==10000 and w.footmen[2].hp==200
  doAssert w.footmen[3].hp==10000

block:
  let w=fixture()
  w.heroes[0].position=point(1001,0)
  w.finish()
  doAssert w.heroes[0].hp==10000

echo "Checking raw damage budget and contact ordering ignore unit storage"
for reverse in [false,true]:
  let w=fixture()
  w.heroes[0].position=point(2000,0)
  w.neutralWaves[0].remaining=150
  w.footmen= @[
    Footman(id:1001,hp:10000,state:Marching,position:point(200,0)),
    Footman(id:1002,hp:10000,state:Marching,position:point(200,0))]
  if reverse:w.footmen.reverse()
  w.finish()
  for unit in w.footmen:
    doAssert unit.hp==(if unit.id==1001:9875 else:9975)

echo "Checking a live cast, mana, locked aim, recovery and shooter removal"
block:
  let g=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -1000000
  for building in w.buildings.mitems:building.hp=0
  w.syncBuildings()
  let origin=w.heroSpawns[RedTeam.ord]
  var caster=Footman(id:1000,camp:1,campTier:3,neutral:BriarOverseer,
    hp:1100,state:Marching,swingTicks: -1)
  caster.neutralCast.mana=600
  caster.place(origin);caster.home=origin
  caster.controls[RootControl].ends=100000
  w.footmen= @[caster]
  let hero=w.heroes[0]
  hero.hp=10000;hero.maxHp=10000;hero.state=Marching
  hero.controls[StunControl].ends=100000
  hero.combat=CombatProfile(enabled:true,defense:HeroDefense)
  var target=origin
  target.x+=referenceDistance(400)
  hero.place(target)
  w.camps= @[Camp(tier:3,started:true,state:FightingCamp,center:origin,targetId:hero.id,count:1)]
  g.tickWorld(nil)
  let due=w.footmen[0].neutralCast.release
  doAssert due==w.tick+millisecondsToTicks(500)
  let aim=w.footmen[0].neutralCast.aimX
  let aimed=w.clone()
  while w.tick<due:g.tickWorld(nil)
  doAssert w.neutralWaves.len==1 and w.neutralWaves[0].travelled==0
  doAssert w.footmen[0].neutralCast.mana==500
  doAssert w.footmen[0].neutralCast.nextCast==w.tick+millisecondsToTicks(8000)
  doAssert w.footmen[0].neutralCast.recoverUntil==w.tick+millisecondsToTicks(1200)
  doAssert w.footmen[0].neutralCast.aimX==aim
  let saved=w.clone()
  let hash=g.stateHash()
  inc w.neutralWaves[0].remaining
  doAssert g.stateHash()!=hash
  w.restore(saved)
  w.neutralWaves[0].hitIds.add 123456
  doAssert g.stateHash()!=hash
  w.restore(saved)
  w.footmen.setLen(0)
  var minimumHp=10000'i32
  for i in 1..30:
    g.tickWorld(nil)
    minimumHp=min(minimumHp,w.heroes[0].hp)
  doAssert w.neutralWaves.len==0
  doAssert minimumHp==9907 # Own-spawn recovery can heal the later frames.
  let after=g.stateHash()
  w.restore(saved)
  w.footmen.setLen(0)
  for i in 1..30:g.tickWorld(nil)
  doAssert g.stateHash()==after
  # A point-target wave retains its original line when the victim dodges.
  w.restore(aimed)
  var dodge=w.heroes[0].position
  dodge.z+=referenceDistance(400)
  w.heroes[0].place(dodge)
  while w.tick<due:g.tickWorld(nil)
  doAssert w.neutralWaves.len==1
  doAssert w.footmen[0].neutralCast.aimX==aim
  doAssert w.neutralWaves[0].direction.x==WorldScale and w.neutralWaves[0].direction.z==0
  w.footmen.setLen(0)
  minimumHp=10000
  for i in 1..30:
    g.tickWorld(nil)
    minimumHp=min(minimumHp,w.heroes[0].hp)
  doAssert minimumHp==10000
  # Degenerate point orders retain a deterministic facing-based direction.
  w.restore(aimed)
  w.footmen[0].neutralCast.release=0
  w.footmen[0].facing=heading(-WorldScale,0)
  w.heroes[0].place(w.footmen[0].position)
  w.updateNeutralSpells()
  doAssert w.footmen[0].neutralCast.aimX==w.footmen[0].position.x-WorldScale
  doAssert w.footmen[0].neutralCast.aimZ==w.footmen[0].position.z

block:
  let w=fixture()
  w.heroes[0].position=point(2000,0)
  for i in 1..25:
    inc w.tick
    w.advanceNeutralWaves()
  doAssert w.neutralWaves.len==1
  inc w.tick;w.advanceNeutralWaves()
  doAssert w.neutralWaves.len==0

echo "Neutral travelling wave checks passed"
