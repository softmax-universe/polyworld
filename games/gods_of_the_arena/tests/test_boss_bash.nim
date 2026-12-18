import polyworld/[metrics,rngs]
import ../[combat,content,maps,replays,sim]

proc life[T: Hero | Footman](unit:T):int64 = int64(unit.hp)*10000-unit.damageRemainder

let navigation=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)

proc fixture():World =
  World(tick:1,rng:initRng(73),stats:newCombatStats(1),
    heroes: @[Hero(id:100,class:VanguardKnight,team:RedTeam,level:1,
      hp:10000,maxHp:10000,state:Marching,
      combat:CombatProfile(enabled:true,defense:HeroDefense))],
    footmen: @[Footman(id:1000,boss:true,camp:1,campTier:3,hp:7500,state:Fighting)],
    camps: @[Camp(boss:true,state:FightingCamp,targetId:100)])

proc chooseRoll(w:World,success:bool) =
  for seed in 0'i32..<10000:
    var rng=initRng(seed)
    if (rng.below(100)<15)==success:
      w.rng=initRng(seed)
      return
  doAssert false

proc strike(w:World,target=100'i32,damage=65'i32) =
  w.towerShots.add TowerShot(sourceId:1000,targetId:target,team:BlueTeam,
    damage:damage,started:w.tick-1,position:WorldPoint(y:WorldScale))
  w.advanceTowerShots()

proc creep(w:World,ward=false) =
  w.footmen.add Footman(id:1001,camp:0,team:RedTeam,hp:10000,state:Marching,
    ward:ward,combat:CombatProfile(enabled:true,defense:Unarmored))

echo "Checking source bash profile, success/failure and magical mitigation"
let spec=TitanImpact.spellSpec
doAssert spec.reference=="A14B" and spec.chancePercent==15 and spec.damage==50
doAssert spec.heroStunMs==1650 and spec.unitStunMs==1650
for success in [false,true]:
  let w=fixture()
  w.chooseRoll(success)
  w.strike()
  doAssert w.heroes[0].life==100000000-650000-(if success:375000 else:0)
  doAssert w.heroes[0].controls[StunControl].ends==(if success:56 else:0)
  when defined(replayEvents):
    var releases,stuns,bonuses=0
    for event in w.events:
      if event.cause==NeutralAbility and event.detail==TitanImpact.ord:
        if event.kind==SpellReleased:inc releases
        if event.kind==Stunned:
          inc stuns
          doAssert event.amount==55 and event.actor.id==1000 and event.target.id==100
        if event.kind==Damage:inc bonuses
    doAssert releases==(if success:1 else:0)
    doAssert stuns==releases and bonuses==releases
block:
  let w=fixture()
  w.chooseRoll(true)
  w.heroes[0].combat.armorHundredths=1000
  w.strike()
  doAssert w.heroes[0].life==100000000-mitigateArmor(650000,1000)-375000
block:
  let w=fixture()
  w.creep()
  w.chooseRoll(true)
  w.strike(1001)
  doAssert w.footmen[1].life==100000000-1150000
  doAssert w.footmen[1].controls[StunControl].ends==56

echo "Checking immunity, invalid targets, lethal primary hits and evasion"
block:
  let w=fixture()
  w.chooseRoll(true)
  w.heroes[0].effects[SpellImmunityEffect]=EffectTimer(ends:1000)
  w.strike()
  doAssert w.heroes[0].life==100000000-650000
  doAssert w.heroes[0].controls[StunControl].ends==56
for effect in [PhysicalImmunityEffect,EtherealEffect,BanishEffect]:
  let w=fixture()
  w.chooseRoll(true)
  let rng=w.rng
  w.heroes[0].effects[effect]=EffectTimer(ends:1000)
  w.strike()
  doAssert w.heroes[0].life==100000000
  doAssert w.heroes[0].controls[StunControl].ends==0
  doAssert w.rng==rng
block:
  let w=fixture()
  w.creep(true)
  w.chooseRoll(true)
  let rng=w.rng
  w.strike(1001)
  doAssert w.footmen[1].controls[StunControl].ends==0
  doAssert w.rng==rng
block:
  let w=fixture()
  w.heroes[0].hp=1
  w.chooseRoll(true)
  let rng=w.rng
  w.strike()
  doAssert w.heroes[0].hp<=0
  doAssert w.heroes[0].controls[StunControl].ends==0
  doAssert w.rng==rng
block:
  let w=fixture()
  w.heroes[0].class=DemonHunter
  w.heroes[0].abilityLevels[PassiveAbility]=4
  w.heroes[0].night.evadeFailures=100
  w.chooseRoll(true)
  var expected=w.rng
  discard expected.below(1000000) # The miss consumes only evasion's draw.
  w.strike()
  doAssert w.heroes[0].life==100000000 and w.rng==expected
  doAssert w.heroes[0].controls[StunControl].ends==0
block:
  let w=fixture()
  w.footmen[0].boss=false
  w.chooseRoll(true)
  let rng=w.rng
  w.strike()
  doAssert w.rng==rng and w.heroes[0].controls[StunControl].ends==0

# A passive needs neither mana nor an active-spell cast permission.
block:
  let w=fixture()
  w.footmen[0].controls[SilenceControl].ends=1000
  w.chooseRoll(true)
  w.strike()
  doAssert w.heroes[0].controls[StunControl].ends==56
  doAssert w.footmen[0].neutralCast.mana==0
# Bonus-lethal hits still go through the ordinary death pipeline, with no stun
# written onto a corpse. The primary and rider are separate damage events.
block:
  let w=fixture()
  w.heroes[0].hp=100
  w.chooseRoll(true)
  w.strike()
  doAssert w.heroes[0].hp<=0 and w.heroes[0].controls[StunControl].ends==0
  when defined(replayEvents):
    var damageEvents=0
    for event in w.events:
      if event.kind==Damage and event.target.id==100:inc damageEvents
    doAssert damageEvents==2
block:
  let w=fixture()
  w.creep()
  w.footmen[1].effects[SpellImmunityEffect]=EffectTimer(ends:1000)
  w.chooseRoll(true)
  w.strike(1001)
  doAssert w.footmen[1].life==100000000-650000
  doAssert w.footmen[1].controls[StunControl].ends==56

echo "Checking the real boss melee windup admits the passive at impact"
block:
  let g=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for h in w.heroes:
    h.hp=0;h.state=Dying;h.deathTicks= -1000000
  for b in w.buildings.mitems:b.hp=0
  w.syncBuildings()
  let point=w.heroSpawns[RedTeam.ord]
  var boss=Footman(id:1000,boss:true,camp:1,campTier:3,hp:7500,
    state:Marching,swingTicks: -1)
  boss.place(point);boss.home=point
  boss.controls[RootControl].ends=100000
  w.footmen= @[boss]
  let h=w.heroes[0]
  h.hp=10000;h.maxHp=10000;h.state=Marching;h.class=VanguardKnight
  h.abilityLevels=[0'i32,0,0,0]
  h.combat=CombatProfile(enabled:true,defense:HeroDefense)
  h.controls[RootControl].ends=100000
  h.effects[DisarmEffect]=EffectTimer(ends:100000)
  var at=point
  at.x+=referenceDistance(150)
  h.place(at)
  w.camps= @[Camp(tier:3,boss:true,state:FightingCamp,targetId:h.id,
    center:point,started:true,count:1)]
  for step in 1..9:
    g.tickWorld(nil)
    doAssert h.hp==10000 and h.controls[StunControl].ends==0
  w.chooseRoll(true)
  g.tickWorld(nil)
  doAssert h.life==100000000-1025000
  doAssert h.controls[StunControl].ends==w.tick+55

echo "Checking basic/strong dispels, refresh and deterministic RNG snapshots"
block:
  let w=fixture()
  w.chooseRoll(true)
  w.strike()
  discard w.dispelEffects(100,BasicDispel)
  doAssert w.heroes[0].controls[StunControl].ends==56
  w.tick=20
  w.chooseRoll(true)
  w.strike()
  doAssert w.heroes[0].controls[StunControl].ends==75
  discard w.dispelEffects(100,StrongDispel)
  doAssert w.heroes[0].controls[StunControl].ends==0
block:
  let w=fixture()
  let saved=w.clone()
  var sequence:seq[int64]
  var procs=0
  for i in 0..<1000:
    w.heroes[0].hp=10000;w.heroes[0].damageRemainder=0
    w.heroes[0].controls[StunControl].ends=0
    w.strike()
    sequence.add w.heroes[0].life
    if w.heroes[0].controls[StunControl].ends>0:inc procs
  doAssert procs>100 and procs<200
  let finalRng=w.rng
  w.restore(saved)
  for life in sequence:
    w.heroes[0].hp=10000;w.heroes[0].damageRemainder=0
    w.heroes[0].controls[StunControl].ends=0
    w.strike()
    doAssert w.heroes[0].life==life
  doAssert w.rng==finalRng

echo "Boss bash checks passed"
