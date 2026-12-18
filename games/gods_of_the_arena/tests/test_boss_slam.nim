import ../[content,maps,replays,sim]

proc fixture(count=3):Game =
  result=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=result.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for h in w.heroes:
    h.hp=0;h.state=Dying;h.deathTicks= -1000000
  for b in w.buildings.mitems:b.hp=0
  w.syncBuildings()
  let point=w.heroSpawns[RedTeam.ord]
  var boss=Footman(id:1000,boss:true,camp:1,campTier:3,hp:7500,state:Marching,swingTicks: -1)
  boss.place(point);boss.home=point
  boss.controls[RootControl].ends=100000
  w.footmen= @[boss]
  for i in 0..<count:
    let h=w.heroes[i]
    h.class=VanguardKnight;h.hp=10000;h.maxHp=10000;h.state=Marching
    h.abilityLevels=[0'i32,0,0,0]
    h.combat=CombatProfile(enabled:true,defense:HeroDefense)
    h.controls[RootControl].ends=100000
    h.effects[DisarmEffect]=EffectTimer(ends:100000)
    var at=point
    at.x+=referenceDistance(200)
    at.z+=referenceDistance((i.int32-1)*80)
    h.place(at)
  w.camps= @[Camp(tier:3,boss:true,state:FightingCamp,targetId:w.heroes[0].id,
    center:point,started:true,count:1)]

proc release(g:Game) =
  g.tickWorld(nil)
  let due=g.world.footmen[0].neutralCast.release
  doAssert due==g.world.tick+millisecondsToTicks(470)
  while g.world.tick<due:g.tickWorld(nil)

echo "Checking source profile and actor dispatch without a fabricated mana pool"
let spec=ArenaTremor.spellSpec
doAssert spec.damage==70 and spec.radius==250 and spec.cooldownMs==6000
doAssert spec.heroSlowMs==2000 and spec.unitSlowMs==4000 and spec.slowPercent==50
doAssert spec.castPointMs==470 and spec.castBackswingMs==560 and spec.cost==0
doAssert Footman(boss:true).creatureSpell==ArenaTremor
doAssert Footman(neutral:BrambleCrusher).creatureSpell==SeismicCrash
block:
  let g=fixture(2)
  g.tickWorld(nil)
  doAssert g.world.footmen[0].neutralCast.release==0
block:
  let g=fixture()
  let w=g.world
  doAssert w.unitMaxMana(1000)==0
  let move=w.heroes[0].heroMoveSpeed
  let attack=w.heroAttackTicks(w.heroes[0])
  g.release()
  for i in 0..2:
    doAssert w.heroes[i].hp==9948 and w.heroes[i].damageRemainder==5000
    doAssert w.heroes[i].bossSlamTicks==millisecondsToTicks(2000)
  doAssert w.heroes[0].heroMoveSpeed==move*50 div 100
  doAssert w.heroAttackTicks(w.heroes[0])>attack
  doAssert w.footmen[0].neutralCast.mana==0
  doAssert w.footmen[0].neutralCast.nextCast==w.tick+millisecondsToTicks(6000)
  doAssert w.footmen[0].neutralCast.recoverUntil==w.tick+millisecondsToTicks(560)
  when defined(replayEvents):
    var released=false
    for event in w.events:
      if event.cause==NeutralAbility and event.actor.id==1000:
        doAssert event.kind!=ManaChanged
        if event.kind==SpellReleased:released=true
    doAssert released

# The cast is admitted by three eligible units; ground mechanical units count.
echo "Checking ordinary unit duration, friendly/ward exclusion and immunity"
block:
  let g=fixture(2)
  let w=g.world
  var lane=Footman(id:1001,camp:0,siege:true,team:RedTeam,hp:10000,state:Marching,
    combat:CombatProfile(enabled:true,defense:Unarmored))
  var at=w.footmen[0].position
  at.x+=referenceDistance(50)
  lane.place(at);lane.home=at
  lane.controls[RootControl].ends=100000
  lane.effects[DisarmEffect]=EffectTimer(ends:100000)
  w.footmen.add lane
  g.release()
  doAssert w.footmen[1].hp==9930
  doAssert w.footmen[1].bossSlamTicks==millisecondsToTicks(4000)
  doAssert w.footmen[1].footmanAttackTicks>Footman(siege:true).footmanAttackTicks
for ward in [false,true]:
  let g=fixture(2)
  let w=g.world
  w.footmen.add Footman(id:1001,camp:(if ward:0 else:1),ward:ward,
    hp:1000,state:Marching,position:w.footmen[0].position)
  w.updateNeutralSpells()
  doAssert w.footmen[0].neutralCast.release==0
block:
  let g=fixture(4)
  let w=g.world
  # Move the fourth hero inside, but make it immune; it neither counts nor takes the effect.
  w.heroes[3].place(w.heroes[1].position)
  w.heroes[3].grove.repelTicks=10000
  w.tick=1;w.updateNeutralSpells()
  let due=w.footmen[0].neutralCast.release
  doAssert due>1
  w.tick=due;w.updateNeutralSpells()
  doAssert w.heroes[3].hp==10000 and w.heroes[3].bossSlamTicks==0

echo "Checking radius dodge, interruption and protected return"
block:
  let g=fixture()
  let w=g.world
  g.tickWorld(nil)
  var at=w.footmen[0].position
  at.x+=referenceDistance(251)
  w.heroes[0].place(at)
  let due=w.footmen[0].neutralCast.release
  while w.tick<due:g.tickWorld(nil)
  doAssert w.heroes[0].hp==10000 and w.heroes[0].bossSlamTicks==0
  doAssert w.heroes[1].bossSlamTicks>0
for mode in 0..2:
  let g=fixture()
  let w=g.world
  w.tick=1;w.updateNeutralSpells()
  case mode
  of 0:w.footmen[0].controls[StunControl].ends=1000
  of 1:w.footmen[0].controls[SilenceControl].ends=1000
  else:w.camps[0].state=ReturningCamp
  inc w.tick;w.updateNeutralSpells()
  doAssert w.footmen[0].neutralCast.release==0
  doAssert w.footmen[0].neutralCast.nextCast==0

echo "Checking slow expiry, weaker overlap, basic dispel and hash replay"
block:
  let g=fixture()
  let w=g.world
  g.release()
  let h=w.heroes[0]
  h.neutralClapTicks=millisecondsToTicks(3000)
  doAssert h.neutralSlowPercent==75
  for i in 1..millisecondsToTicks(2000):g.tickWorld(nil)
  doAssert h.bossSlamTicks==0 and h.neutralClapTicks>0
  doAssert h.neutralSlowPercent==25
  doAssert w.dispelEffects(h.id,BasicDispel)>0
  doAssert h.neutralSlowPercent==0
block:
  let g=fixture()
  let w=g.world
  g.tickWorld(nil)
  let saved=w.clone()
  let hash=g.stateHash()
  inc w.heroes[0].bossSlamTicks
  doAssert g.stateHash()!=hash
  w.restore(saved)
  let due=w.footmen[0].neutralCast.release
  while w.tick<due:g.tickWorld(nil)
  let after=g.stateHash()
  w.restore(saved)
  while w.tick<due:g.tickWorld(nil)
  doAssert g.stateHash()==after

echo "Boss slam checks passed"
