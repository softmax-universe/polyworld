import polyworld/[metrics, rngs]
import ../[combat, content, maps, replays, sim]

let navigation = newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)

proc npc(kind:NeutralKind,id=1000'i32):Footman =
  let spec=kind.neutralSpec
  Footman(id:id,neutral:kind,camp:1,campTier:2,team:BlueTeam,hp:spec.hp,
    state:Marching,kind:(if spec.ranged:RangedCreep else:MeleeCreep),combat:CombatProfile(enabled:true,weapon:spec.weapon,
      defense:spec.defense,armorHundredths:spec.armorHundredths))

proc fixture():World =
  World(tick:1,rng:initRng(73),stats:newCombatStats(0),camps: @[Camp(tier:2)],
    footmen: @[npc(CragBruiser)])

proc strike(w:World,weapon=NormalWeapon,damage=100'i32,fraction=0'i32) =
  w.towerShots.add TowerShot(sourceId:999,targetId:1000,team:RedTeam,
    damage:damage,damageFraction:fraction,weaponOverride:true,attackWeapon:weapon,
    started:w.tick-1,position:w.footmen[0].position)
  w.advanceTowerShots()

echo "Checking permanent native immunity, dispels and attack categories"
block:
  let w=fixture()
  w.footmen[0]=npc(ClaySentinel)
  doAssert w.spellImmune(1000)
  doAssert w.spellBlocked(1000,AfterlightSickle)
  w.applyControl(1000,StunControl,100,ability=AfterlightSickle.ord.int32)
  doAssert w.footmen[0].controls[StunControl].ends==0
  doAssert not w.applyEffect(1000,DisarmEffect,100)
  w.strike(MagicWeapon)
  doAssert w.footmen[0].hp==800
  discard w.dispelEffects(1000,StrongDispel)
  doAssert w.spellImmune(1000)
  w.strike(NormalWeapon)
  doAssert w.footmen[0].hp<800

echo "Checking aura radius, self, neutral ownership and non-stacking"
for kind in [SlateAlpha,HornColossus,BriarOverseer,GaleBehemoth]:
  let w=fixture()
  w.footmen.add npc(kind,1001)
  w.footmen.add npc(kind,1002)
  w.footmen[0].team=RedTeam # Navigation-side color is not neutral ownership.
  w.updateNeutralAuras()
  let expected=kind.nativeAura
  doAssert w.footmen[0].neutralAura.damagePercent==expected.damagePercent
  doAssert w.footmen[0].neutralAura.attackSpeed==expected.attackSpeed
  doAssert w.footmen[0].neutralAura.armorHundredths==expected.armorHundredths
  doAssert w.footmen[0].neutralAura.regenHundredths==expected.regenHundredths
  doAssert w.footmen[1].neutralAura.damagePercent==expected.damagePercent
  w.footmen[0].position.x=referenceDistance(900)
  w.updateNeutralAuras()
  doAssert w.footmen[0].neutralAura.damagePercent==expected.damagePercent
  inc w.footmen[0].position.x
  inc w.tick
  w.updateNeutralAuras()
  if kind==GaleBehemoth:
    doAssert w.footmen[0].neutralAura.armorHundredths==300
    w.tick=w.footmen[0].neutralAura.armorUntil
    w.updateNeutralAuras()
  doAssert w.footmen[0].neutralAura.armorHundredths==0
  doAssert w.footmen[0].neutralAura.damagePercent==0
  doAssert w.footmen[0].neutralAura.attackSpeed==0
  doAssert w.footmen[0].neutralAura.regenHundredths==0

block:
  let w=fixture()
  w.footmen.add npc(BriarOverseer,1001)
  w.footmen.add Footman(id:1002,camp:1,boss:true,hp:7500)
  w.footmen.add Footman(id:1003,camp:0,team:RedTeam,hp:550)
  w.updateNeutralAuras()
  doAssert w.footmen[0].neutralAura.regenHundredths==400
  doAssert w.footmen[2].neutralAura.regenHundredths==0
  doAssert w.footmen[3].neutralAura.regenHundredths==0
  w.footmen[1].hp=0
  w.updateNeutralAuras()
  doAssert w.footmen[0].neutralAura.regenHundredths==0

echo "Checking live armor mitigation and speed-scaled attack points"
block:
  let w=fixture()
  w.footmen.add npc(GaleBehemoth,1001)
  w.footmen.add npc(HornColossus,1002)
  w.updateNeutralAuras()
  doAssert w.footmen[0].footmanAttackTicks==40 # ceil(1350 / 1.15 / 30)
  doAssert w.footmen[0].footmanHitTicks==9
  w.strike()
  let expected=mitigateArmor(1250000,400) # Heavy, 1 base + 3 aura armor.
  let lost=int64(850-w.footmen[0].hp)*10000+w.footmen[0].damageRemainder
  doAssert lost==expected

echo "Checking critical rolls, damage aura fractions and deterministic RNG"
for kind in [SlateWolf,SlateAlpha]:
  var normal,critical=0
  let w=fixture()
  let unit=npc(kind)
  let saved=w.clone()
  var rolls:seq[int64]
  for i in 0..<1000:
    let damage=w.neutralStrikeDamage(unit)
    rolls.add damage
    if damage>=2*int64(unit.unitDamage)*10000:inc critical
    else:inc normal
  doAssert normal>0 and critical>0
  w.restore(saved)
  for damage in rolls:doAssert w.neutralStrikeDamage(unit)==damage
block:
  let w=fixture()
  var unit=npc(BurrowScavenger)
  unit.neutralAura.damagePercent=30
  for i in 0..100:
    doAssert w.neutralStrikeDamage(unit) in [130000'i64,143000'i64]
  # A stored projectile's fractional damage must survive loss of its source.
  w.footmen[0].combat.armorHundredths=0
  w.strike(NormalWeapon,14,3000)
  doAssert w.footmen[0].hp==833 and w.footmen[0].damageRemainder==8750

echo "Checking an actual aura-boosted ranged launch through the queued hit path"
block:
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
  hero.combat=CombatProfile(enabled:true,defense:HeroDefense)
  hero.controls[StunControl].ends=100000
  var target=point
  target.x+=referenceDistance(300)
  hero.place(target)
  w.footmen= @[npc(RavineHunter),npc(SlateAlpha,1001)]
  for unit in w.footmen.mitems:
    unit.place(point);unit.home=point
  w.footmen[1].controls[StunControl].ends=100000
  w.camps= @[Camp(tier:3,started:true,count:2,center:point,state:FightingCamp,targetId:hero.id)]
  for i in 1..30:
    if w.towerShots.len>0:break
    g.tickWorld(nil)
  doAssert w.towerShots.len==1
  let shot=w.towerShots[0]
  doAssert shot.damageFraction>0 and shot.attackWeapon==PierceWeapon
  let expected=(int64(shot.damage)*10000+shot.damageFraction)*50 div 100
  let saved=w.clone()
  let hash=g.stateHash()
  inc w.towerShots[0].damageFraction
  doAssert g.stateHash()!=hash
  w.restore(saved)
  inc w.footmen[0].neutralAura.damagePercent
  doAssert g.stateHash()!=hash
  w.restore(saved)
  w.footmen.setLen(0)
  let recipient=w.heroes[0]
  for i in 1..100:
    if recipient.hp<10000:break
    g.tickWorld(nil)
  let lost=int64(10000-recipient.hp)*10000+recipient.damageRemainder
  doAssert lost==expected

# Actual regeneration through the tick loop and snapshot/hash replay.
block:
  let g=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.spawnTimerTicks=1000000;w.heroTurnTicks=1000000
  for hero in w.heroes:
    hero.hp=0;hero.state=Dying;hero.deathTicks= -1000000
  for building in w.buildings.mitems:building.hp=0
  w.syncBuildings()
  w.footmen= @[npc(CragBruiser),npc(BriarOverseer,1001)]
  let point=w.heroSpawns[RedTeam.ord]
  for unit in w.footmen.mitems:
    unit.place(point);unit.home=point;unit.hp-=100
  w.camps= @[Camp(tier:2,started:true,count:2,center:point)]
  let saved=w.clone()
  for i in 1..200:g.tickWorld(nil) # Six seconds, 0.5 base + 4 aura HP/sec.
  doAssert w.footmen[0].hp==777
  let hash=g.stateHash()
  w.restore(saved)
  for i in 1..200:g.tickWorld(nil)
  doAssert g.stateHash()==hash

echo "Neutral passive checks passed"
