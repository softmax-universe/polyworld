import std/algorithm
import ../[content, maps, replays, sim]

proc findUnit(w:World,id:int32):int =
  for i,u in w.footmen:
    if u.id==id:return i
  -1

proc member(kind:NeutralKind,id:int32):Footman =
  let spec=kind.neutralSpec
  result=Footman(id:id,camp:1,campTier:1,team:BlueTeam,neutral:kind,
    hp:spec.hp,state:Marching,swingTicks: -1,
    kind:(if spec.ranged:RangedCreep else:MeleeCreep),
    combat:CombatProfile(enabled:true,weapon:spec.weapon,defense:spec.defense,
      armorHundredths:spec.armorHundredths))
  result.neutralCast.mana=kind.neutralSpell.spellSpec.mana

proc fixture():Game =
  result=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -1000000
  for building in w.buildings.mitems:building.hp=0
  w.syncBuildings()
  let point=w.heroSpawns[RedTeam.ord]
  w.footmen= @[member(ThicketKeeper,1000),member(ThicketSkirmisher,1001),member(ThicketSkirmisher,1002)]
  for i,u in w.footmen.mpairs:
    var at=point
    at.x+=referenceDistance(i.int32*100)
    u.place(at);u.home=at
    u.controls[RootControl].ends=100000
  w.camps= @[Camp(tier:1,state:RestingCamp,center:point,started:true,count:3)]

proc complete(g:Game) =
  g.tickWorld(nil)
  let source=g.world.findUnit(1000)
  let due=g.world.footmen[source].neutralCast.release
  doAssert due>g.world.tick
  while g.world.tick<due:g.tickWorld(nil)

echo "Checking source-backed heal resources, injury choice and effective healing"
block:
  let g=fixture()
  let w=g.world
  w.footmen[1].hp=400
  w.footmen[2].hp=450
  g.tickWorld(nil)
  let due=w.footmen[0].neutralCast.release
  doAssert due==w.tick+millisecondsToTicks(500)
  doAssert w.footmen[0].neutralCast.targetId==1001
  doAssert w.footmen[0].neutralCast.mana==500
  while w.tick<due:g.tickWorld(nil)
  doAssert w.footmen[1].hp==415 and w.footmen[2].hp==450
  doAssert w.footmen[0].neutralCast.mana==495
  doAssert w.footmen[0].neutralCast.nextCast==w.tick+millisecondsToTicks(500)
  doAssert w.footmen[0].neutralCast.recoverUntil==w.tick+millisecondsToTicks(500)
  when defined(replayEvents):
    var healing,spending=false
    for event in w.events:
      if event.kind==Healing and event.cause==NeutralAbility:
        doAssert event.target.id==1001 and event.amount==15
        healing=true
      if event.kind==ManaChanged and event.cause==NeutralAbility:
        doAssert event.amount == -5
        spending=true
    doAssert healing and spending

echo "Checking self heal and fractional full-health deficit"
block:
  let g=fixture()
  let w=g.world
  w.footmen[0].hp=400
  g.complete()
  doAssert w.footmen[0].hp==415
block:
  let g=fixture()
  let w=g.world
  w.footmen[1].damageRemainder=5000
  g.complete()
  doAssert w.footmen[1].hp==500 and w.footmen[1].damageRemainder==0

echo "Checking no full-health casts, friend eligibility and target revalidation"
block:
  let g=fixture()
  g.tickWorld(nil)
  doAssert g.world.footmen[0].neutralCast.release==0
for excluded in 0..4:
  let g=fixture()
  let w=g.world
  w.footmen[1].hp=400
  case excluded
  of 0:w.footmen[1].boss=true
  of 1:w.footmen[1].siege=true
  of 2:w.footmen[1].ward=true
  of 3:w.footmen[1].camp=0
  else:w.footmen[1].effects[SpellImmunityEffect]=EffectTimer(ends:10000)
  g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.release==0
block:
  let g=fixture()
  let w=g.world
  w.footmen[1].hp=400
  g.tickWorld(nil)
  var outside=w.footmen[0].position
  outside.x+=referenceDistance(351)
  w.footmen[1].place(outside)
  let due=w.footmen[0].neutralCast.release
  while w.tick<due:g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.mana==500
  doAssert w.footmen[0].neutralCast.nextCast==0
  doAssert w.footmen[1].hp==400

for dead in [false,true]:
  let g=fixture()
  let w=g.world
  w.footmen[1].hp=400
  g.tickWorld(nil)
  let due=w.footmen[0].neutralCast.release
  w.footmen[1].hp=if dead:0 else:500
  while w.tick<due:g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.mana==500
  doAssert w.footmen[0].neutralCast.nextCast==0

echo "Checking interruption and deterministic patient ties"
for reverse in [false,true]:
  let g=fixture()
  let w=g.world
  w.footmen[1].hp=400;w.footmen[2].hp=400
  if reverse:w.footmen.reverse()
  g.tickWorld(nil)
  let source=w.findUnit(1000)
  doAssert w.footmen[source].neutralCast.targetId==1001
  w.footmen[source].controls[SilenceControl].ends=w.tick+100
  g.tickWorld(nil)
  doAssert w.footmen[source].neutralCast.release==0
  doAssert w.footmen[source].neutralCast.mana==500

echo "Checking simultaneous healers spend resources in stable ID order"
for reverse in [false,true]:
  let g=fixture()
  let w=g.world
  w.footmen[1].hp=490
  var second=member(ThicketKeeper,1003)
  second.place(w.footmen[0].position);second.home=second.position
  w.footmen.add second
  if reverse:w.footmen.reverse()
  w.tick=1
  w.updateNeutralSpells()
  let due=w.footmen[w.findUnit(1000)].neutralCast.release
  doAssert due>1
  w.tick=due
  w.updateNeutralSpells()
  doAssert w.footmen[w.findUnit(1000)].neutralCast.mana==495
  doAssert w.footmen[w.findUnit(1003)].neutralCast.mana==500
  doAssert w.footmen[w.findUnit(1001)].hp==500

echo "Checking base and aura mana regeneration, caps and dead source removal"
block:
  let g=fixture()
  let w=g.world
  w.footmen[0].neutralCast.mana=0
  w.footmen[0].controls[SilenceControl].ends=100000
  w.footmen[1]=member(HornColossus,1001)
  w.footmen[1].place(w.footmen[0].position)
  w.footmen[1].home=w.footmen[1].position
  w.footmen[1].neutralCast.mana=0
  for i in 1..200:g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.mana==16 # floor(6 seconds * 2.75 mana/sec).
  doAssert w.footmen[1].neutralCast.mana==12
  w.footmen[0].hp=0
  for i in 1..200:g.tickWorld(nil)
  doAssert w.footmen[w.findUnit(1001)].neutralCast.mana==12
block:
  let g=fixture()
  let w=g.world
  w.footmen[0].neutralCast.mana=499
  for i in 1..100:g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.mana==500

block:
  let g=fixture()
  let w=g.world
  w.footmen.add member(ThicketKeeper,1003)
  w.footmen[^1].position=w.footmen[0].position
  w.footmen[1]=member(HornColossus,1001)
  w.footmen[1].team=RedTeam
  w.footmen[1].position=w.footmen[0].position
  w.footmen[1].position.x+=referenceDistance(900)
  w.updateNeutralAuras()
  doAssert w.footmen[1].neutralAura.manaRegenHundredths==200
  inc w.footmen[1].position.x
  w.updateNeutralAuras()
  doAssert w.footmen[1].neutralAura.manaRegenHundredths==0

echo "Checking snapshot and hash replay across healing and mana restoration"
block:
  let g=fixture()
  let w=g.world
  w.footmen[1].hp=400
  g.tickWorld(nil)
  let saved=w.clone()
  let hash=g.stateHash()
  inc w.footmen[0].neutralCast.targetId
  doAssert g.stateHash()!=hash
  w.restore(saved)
  inc w.footmen[0].neutralAura.manaRegenHundredths
  doAssert g.stateHash()!=hash
  w.restore(saved)
  for i in 1..150:g.tickWorld(nil)
  let after=g.stateHash()
  w.restore(saved)
  for i in 1..150:g.tickWorld(nil)
  doAssert g.stateHash()==after

echo "Neutral healing and mana checks passed"
