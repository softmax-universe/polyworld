import ../[content, maps, replays, sim]

proc fixture(kind:NeutralKind):Game =
  result=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -1000000
  for building in w.buildings.mitems:building.hp=0
  w.syncBuildings()
  let point=w.heroSpawns[RedTeam.ord]
  let spec=kind.neutralSpec
  var caster=Footman(id:1000,camp:1,campTier:3,neutral:kind,hp:spec.hp,state:Marching,
    swingTicks: -1,combat:CombatProfile(enabled:true,weapon:spec.weapon,
      defense:spec.defense,armorHundredths:spec.armorHundredths))
  caster.neutralCast.mana=kind.neutralSpell.spellSpec.mana
  caster.place(point);caster.home=point
  caster.controls[RootControl].ends=100000
  w.footmen= @[caster]
  let hero=w.heroes[0]
  hero.hp=10000;hero.maxHp=10000;hero.state=Marching
  hero.combat=CombatProfile(enabled:true,defense:HeroDefense)
  hero.controls[RootControl].ends=100000
  hero.effects[DisarmEffect]=EffectTimer(ends:100000,removal:BasicRemovable)
  var target=point
  target.x+=referenceDistance(200)
  hero.place(target)
  w.camps= @[Camp(tier:3,state:FightingCamp,targetId:hero.id,center:point,started:true,count:1)]

proc release(g:Game) =
  g.tickWorld(nil)
  let due=g.world.footmen[0].neutralCast.release
  doAssert due==g.world.tick+millisecondsToTicks(500)
  while g.world.tick<due:g.tickWorld(nil)

echo "Checking mana, cast point, damage, distinct stun durations and cooldown"
block:
  let g=fixture(HornColossus)
  let w=g.world
  var lane=Footman(id:1001,camp:0,team:RedTeam,hp:10000,state:Marching,
    combat:CombatProfile(enabled:true,defense:Unarmored))
  lane.place(w.heroes[0].position)
  lane.controls[RootControl].ends=100000
  lane.effects[DisarmEffect]=EffectTimer(ends:100000)
  w.footmen.add lane
  g.tickWorld(nil)
  let due=w.footmen[0].neutralCast.release
  doAssert w.footmen[0].neutralCast.mana==200
  while w.tick<due-1:g.tickWorld(nil)
  doAssert w.heroes[0].hp==10000
  g.tickWorld(nil)
  doAssert w.heroes[0].hp==9982 and w.heroes[0].damageRemainder==7500
  doAssert w.heroes[0].controls[StunControl].ends==w.tick+millisecondsToTicks(2000)
  doAssert w.footmen[1].controls[StunControl].ends==w.tick+millisecondsToTicks(3000)
  doAssert w.footmen[0].neutralCast.recoverUntil==w.tick+millisecondsToTicks(510)
  doAssert w.footmen[0].neutralCast.mana==100
  doAssert w.footmen[0].neutralCast.nextCast==w.tick+millisecondsToTicks(20000)
  when defined(replayEvents):
    var mana,released=false
    for event in w.events:
      if event.kind==ManaChanged and event.cause==NeutralAbility:
        doAssert event.amount == -100;mana=true
      if event.kind==SpellReleased and event.cause==NeutralAbility:released=true
    doAssert mana and released

echo "Checking clap damage, movement/attack slow and basic dispel"
block:
  let g=fixture(BrambleCrusher)
  let w=g.world
  let hero=w.heroes[0]
  let moveBefore=hero.heroMoveSpeed
  let attackBefore=w.heroAttackTicks(hero)
  g.release()
  doAssert hero.hp==9888 and hero.damageRemainder==5000
  doAssert hero.neutralClapTicks==millisecondsToTicks(3000)
  doAssert hero.heroMoveSpeed==moveBefore*75 div 100
  doAssert w.heroAttackTicks(hero)>attackBefore
  doAssert w.dispelEffects(hero.id,BasicDispel)>0
  doAssert hero.neutralClapTicks==0
  doAssert hero.heroMoveSpeed==moveBefore
  doAssert w.heroAttackTicks(hero)==attackBefore

echo "Checking interruption, no early spending and cooldown admission"
for effect in [StunControl,SilenceControl]:
  let g=fixture(HornColossus)
  let w=g.world
  g.tickWorld(nil)
  w.footmen[0].controls[effect].ends=w.tick+100
  g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.release==0
  doAssert w.footmen[0].neutralCast.mana==200 and w.footmen[0].neutralCast.nextCast==0
block:
  let g=fixture(BrambleCrusher)
  let w=g.world
  w.footmen[0].neutralCast.mana=99
  g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.release==0
  w.footmen[0].neutralCast.mana=100
  w.footmen[0].neutralCast.nextCast=w.tick+2
  g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.release==0
  g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.release>w.tick

echo "Checking source death, immunity, exact radius and dodge during windup"
for kind in [HornColossus,BrambleCrusher]:
  let g=fixture(kind)
  let w=g.world
  let spec=kind.neutralSpell.spellSpec
  w.heroes[0].grove.repelTicks=1000
  g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.release==0
  w.heroes[0].grove.repelTicks=0
  var target=w.footmen[0].position
  target.x+=referenceDistance(spec.radius)
  w.heroes[0].place(target)
  g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.release>w.tick
  target.x+=referenceDistance(1) # Stay outside after fixed-point body quantization.
  w.heroes[0].place(target)
  let due=w.footmen[0].neutralCast.release
  while w.tick<due:g.tickWorld(nil)
  doAssert w.heroes[0].hp==10000
  doAssert w.footmen[0].neutralCast.mana==spec.mana-spec.cost
block:
  let g=fixture(HornColossus)
  let w=g.world
  g.tickWorld(nil)
  w.footmen[0].hp=0
  g.tickWorld(nil)
  doAssert w.footmen[0].neutralCast.release==0
  doAssert w.heroes[0].hp==10000

block:
  let g=fixture(HornColossus)
  let w=g.world
  g.tickWorld(nil)
  let due=w.footmen[0].neutralCast.release
  w.heroes[0].grove.repelTicks=1000
  while w.tick<due:g.tickWorld(nil)
  doAssert w.heroes[0].hp==10000 and w.heroes[0].controls[StunControl].ends==0
  doAssert w.footmen[0].neutralCast.mana==100

echo "Checking organic filtering for clap and mechanical eligibility for stomp"
for kind in [HornColossus,BrambleCrusher]:
  let g=fixture(kind)
  let w=g.world
  w.heroes[0].hp=0;w.heroes[0].state=Dying
  var siege=Footman(id:1001,camp:0,siege:true,hp:550,state:Marching,team:RedTeam)
  siege.place(w.footmen[0].position)
  siege.controls[RootControl].ends=100000
  siege.effects[DisarmEffect]=EffectTimer(ends:100000)
  w.footmen.add siege
  w.camps[0].targetId=siege.id
  g.tickWorld(nil)
  if kind==BrambleCrusher:
    doAssert w.footmen[0].neutralCast.release==0
  else:
    doAssert w.footmen[0].neutralCast.release>w.tick

echo "Checking snapshot and hash sensitivity to casting and slow state"
block:
  let g=fixture(BrambleCrusher)
  let w=g.world
  g.tickWorld(nil)
  let saved=w.clone()
  let hash=g.stateHash()
  inc w.footmen[0].neutralCast.mana
  doAssert g.stateHash()!=hash
  w.restore(saved)
  inc w.heroes[0].neutralClapTicks
  doAssert g.stateHash()!=hash
  w.restore(saved)
  let due=w.footmen[0].neutralCast.release
  while w.tick<due:g.tickWorld(nil)
  let after=g.stateHash()
  w.restore(saved)
  while w.tick<due:g.tickWorld(nil)
  doAssert g.stateHash()==after

echo "Neutral close-range spell checks passed"
