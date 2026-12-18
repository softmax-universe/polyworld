import polyworld/metrics
import ../[content,maps,replays,sim]

let navigation=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)

proc fixture(class=VanguardKnight):World =
  result=World(tick:1,stats:newCombatStats(1),
    heroes: @[Hero(id:100,class:class,team:RedTeam,level:16,hp:10000,maxHp:10000,
      mana:5000,maxMana:5000,state:Marching,abilityLevels:[1'i32,1,1,1])],
    footmen: @[Footman(id:1000,boss:true,camp:1,campTier:3,hp:7500,state:Marching)],
    camps: @[Camp(boss:true,state:FightingCamp,targetId:100)])
  result.footmen[0].place(WorldPoint(x:referenceDistance(100)))
  for cells in result.teamVisible.mitems:
    cells=newSeq[uint8](mapTiles()*mapTiles())
    for cell in cells.mitems:cell=255

proc settle(w:World,count=150) =
  for step in 1..count:
    inc w.tick
    w.advanceSpells()

proc ready(w:World) =
  w.heroes[0].cooldowns=default(typeof(w.heroes[0].cooldowns))
  w.heroes[0].recharges=default(typeof(w.heroes[0].recharges))
  w.heroes[0].spellsReady=false

proc start(w:World,slot=0'i32) =
  doAssert w.applyCastTarget(100,slot,1000),$w.heroes[0].lastActionError

proc absorbed(w:World):int =
  when defined(replayEvents):
    for e in w.events:
      if e.kind==SpellAbsorbed:inc result

echo "Checking source cooldown, spent resources and no spell payload"
doAssert RuneCarapace.spellSpec.reference=="ANss"
doAssert RuneCarapace.spellSpec.cooldownMs==15000
block:
  let w=fixture()
  w.start()
  doAssert w.footmen[0].bossBlockUntil==0 # Orders alone cannot spend the block.
  w.settle()
  let spec=FirebrandSword.abilitySpec(1)
  doAssert w.footmen[0].hp==7500 and w.footmen[0].damageRemainder==0
  doAssert w.footmen[0].controls[StunControl].ends==0 and w.casts.len==0
  doAssert w.heroes[0].mana==5000-spec.manaCost
  doAssert w.heroes[0].cooldowns[PrimaryAbility]==spec.cooldownTicks
  doAssert w.heroes[0].charges[PrimaryAbility]==0
  doAssert w.footmen[0].bossBlockUntil==1+spec.castTicks+500
  when defined(replayEvents):
    doAssert w.absorbed==1
    var releases,manaEvents=0
    for e in w.events:
      if e.kind==SpellReleased and e.actor.id==100:inc releases
      if e.kind==ManaChanged and e.actor.id==100:inc manaEvents
      if e.kind==SpellAbsorbed:
        doAssert e.actor.id==100 and e.target.id==1000
        doAssert e.detail==FirebrandSword.ord and e.after==w.footmen[0].bossBlockUntil
    doAssert releases==1 and manaEvents==1
  let deadline=w.footmen[0].bossBlockUntil
  w.ready();w.start();w.settle()
  doAssert w.footmen[0].hp<7500 and w.footmen[0].bossBlockUntil==deadline

# Release-time interception must also suppress immediate scripted debuffs,
# bounce carriers and channels, rather than only suppressing damage at impact.
echo "Checking unit-targeted control, poison, projectile and instant spells"
for pick in [(DeathKnight,0'i32),(DemonHunter,0'i32),(Crossbowman,3'i32),
    (Arcanist,3'i32),(FrostRegent,0'i32),(FrostRegent,3'i32),(Warlock,0'i32),
    (FrostWarden,1'i32),(Hexcaster,1'i32),(Hexcaster,3'i32),
    (VenomArcher,3'i32),(Stormcaller,0'i32),(Stormcaller,1'i32)]:
  let w=fixture(pick[0])
  if pick[0]==Stormcaller:w.heroes[0].abilityLevels[PassiveAbility]=0
  w.start(pick[1]);w.settle()
  doAssert w.footmen[0].bossBlockUntil>0,$pick
  doAssert w.footmen[0].hp==7500,$pick
  doAssert w.footmen[0].hexState.ticks==0 and w.footmen[0].venom.moveSlow==0,$pick
  doAssert w.footmen[0].controls[StunControl].ends==0,$pick
  doAssert w.venomPoisons.len==0 and w.casts.len==0,$pick
  if pick[0]==Arcanist:doAssert w.heroes[0].cinder.stacks>0

# The independent area pulse is a cast reaction, not a targeted payload.
block:
  let w=fixture(Stormcaller)
  w.start();w.settle()
  let pulse=int64(7500)*10000*Stormfield.abilitySpec(1).bonusPercent div 100*25 div 100
  let life=int64(w.footmen[0].hp)*10000-w.footmen[0].damageRemainder
  doAssert life==75000000-pulse
  doAssert w.footmen[0].bossBlockUntil>0 and w.casts.len==0
  doAssert w.stormSights.len==0

# A release exactly at the deadline is absorbable; one tick earlier is not.
echo "Checking exact cooldown boundary and interrupted/invalid casts"
for offset in [-1'i32,0'i32]:
  let w=fixture()
  let castTicks=FirebrandSword.abilitySpec(1).castTicks
  w.footmen[0].bossBlockUntil=100
  w.tick=100-castTicks+offset
  w.start();w.settle()
  if offset==0:
    doAssert w.footmen[0].hp==7500 and w.footmen[0].bossBlockUntil==600
  else:
    doAssert w.footmen[0].hp<7500 and w.footmen[0].bossBlockUntil==100
block:
  let w=fixture()
  w.start()
  w.heroes[0].controls[SilenceControl].ends=1000
  w.settle()
  doAssert w.footmen[0].bossBlockUntil==0 and w.heroes[0].mana==5000
block:
  let w=fixture()
  w.start()
  w.footmen[0].hp=0
  w.settle()
  doAssert w.footmen[0].bossBlockUntil==0 and w.heroes[0].mana==5000
block:
  let w=fixture(Hexcaster)
  doAssert not w.applyCastTarget(100,2,1000) # Boss has no mana pool to drain.
  doAssert w.footmen[0].bossBlockUntil==0
block:
  let w=fixture()
  w.footmen[0].effects[SpellImmunityEffect]=EffectTimer(ends:1000)
  doAssert not w.applyCastTarget(100,0,1000)
  doAssert w.footmen[0].bossBlockUntil==0

# Area casts, attack modifiers and basic attacks do not consume the ward.
echo "Checking area/attack exclusions and caster-side reaction"
block:
  let w=fixture(Arcanist)
  w.start(1);w.settle()
  doAssert w.footmen[0].bossBlockUntil==0 and w.footmen[0].hp<7500
block:
  let w=fixture(Hexcaster)
  w.start();w.settle() # Unit-selected direction remains a point/line cast.
  w.updateHexMechanics() # Riftspikes applies damage on its landing callback.
  doAssert w.footmen[0].bossBlockUntil==0 and w.footmen[0].hp<7500
block:
  let w=fixture(Ranger)
  w.start()
  doAssert w.footmen[0].bossBlockUntil==0
block:
  let w=fixture()
  w.towerShots.add TowerShot(sourceId:100,targetId:1000,team:RedTeam,
    damage:100,started:0,position:w.footmen[0].position)
  w.advanceTowerShots()
  doAssert w.footmen[0].hp<7500 and w.footmen[0].bossBlockUntil==0
block:
  let w=fixture()
  w.footmen[0].boss=false
  w.start();w.settle()
  doAssert w.footmen[0].hp<7500 and w.footmen[0].bossBlockUntil==0
block:
  let w=fixture()
  w.footmen[0].controls[SilenceControl].ends=1000
  w.start();w.settle()
  doAssert w.footmen[0].hp==7500 and w.footmen[0].bossBlockUntil>0
  let deadline=w.footmen[0].bossBlockUntil
  discard w.dispelEffects(1000,StrongDispel)
  doAssert w.footmen[0].bossBlockUntil==deadline

echo "Checking simultaneous releases consume the protection once"
block:
  let w=fixture()
  w.stats=newCombatStats(2)
  w.heroes.add Hero(id:101,class:VanguardKnight,team:BlueTeam,level:16,
    hp:10000,maxHp:10000,mana:5000,maxMana:5000,state:Marching,
    abilityLevels:[1'i32,1,1,1])
  w.start()
  doAssert w.applyCastTarget(101,0,1000)
  w.settle()
  doAssert w.footmen[0].hp<7500
  when defined(replayEvents):doAssert w.absorbed==1

# Existing snapshot/hash infrastructure must include the new cooldown.
echo "Checking cooldown hash sensitivity and snapshot replay"
block:
  let g=newGame(generateMap(54),1000000,10,false,ReplayData(),drafting=false)
  let w=g.world
  w.footmen=fixture().footmen
  let saved=w.clone()
  let hash=g.stateHash()
  inc w.footmen[0].bossBlockUntil
  doAssert g.stateHash()!=hash
  w.restore(saved)
  doAssert g.stateHash()==hash
block:
  let w=fixture()
  w.start()
  let saved=w.clone()
  w.settle()
  let deadline=w.footmen[0].bossBlockUntil
  let mana=w.heroes[0].mana
  w.restore(saved);w.settle()
  doAssert w.footmen[0].bossBlockUntil==deadline and w.heroes[0].mana==mana
  doAssert w.footmen[0].hp==7500

echo "Boss spell block checks passed"
