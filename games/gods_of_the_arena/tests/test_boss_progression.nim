## Reference RO1/R00F/A142 growth, integrated with generated neutral camps.
import polyworld/metrics
import ../[content, maps, replays, sim]

proc life(unit:Footman):int64 = int64(unit.hp)*10000-unit.damageRemainder

proc fixture():World =
  World(stats:newCombatStats(1),heroes: @[
    Hero(id:100,class:Ranger,team:RedTeam,level:1,hp:1000,maxHp:1000)],
    camps: @[Camp(boss:true,tier:3,count:1,state:RestingCamp)],
    footmen: @[Footman(id:1000,boss:true,camp:1,campTier:3,hp:7500,state:Marching)])

echo "Checking five-minute boundaries, authored growth and both caps"
for level in 0'i32 .. 10:
  let at=ticks(300*level)
  if level>0:doAssert bossUpgradeLevel(at-1)==level-1
  doAssert bossUpgradeLevel(at)==level
  let w=fixture()
  w.tick=at
  w.updateBossProgression()
  let boss=w.footmen[0]
  doAssert boss.upgrades==level
  doAssert boss.hp==7500+500*level and boss.unitMaxHp==boss.hp
  doAssert boss.unitDamage==65+10*level
  doAssert boss.bossArmorHundredths==350+50*min(level,9)
  w.updateBossProgression()
  doAssert w.footmen[0].hp==boss.hp
for minute in [55'i32,90,180]:doAssert bossUpgradeLevel(ticks(60*minute))==10

echo "Checking damaged live bosses, catch-up, dead units and battle-clock offsets"
block:
  let w=fixture()
  w.footmen[0].hp=6500
  w.footmen[0].damageRemainder=4321
  w.draftTicks=ticks(90)
  w.preparationTicks=ticks(30)
  w.tick=ticks(900)+w.draftTicks+w.preparationTicks
  w.updateBossProgression()
  doAssert w.footmen[0].upgrades==3 and w.footmen[0].hp==8000
  doAssert w.footmen[0].unitMaxHp==9000 and w.footmen[0].damageRemainder==4321
  w.footmen[0].hp=0
  w.tick+=ticks(900)
  w.updateBossProgression()
  doAssert w.footmen[0].hp==0 and w.footmen[0].upgrades==3
block:
  let w=fixture()
  w.footmen[0].boss=false
  w.tick=ticks(1200)
  w.updateBossProgression()
  doAssert w.footmen[0].upgrades==0 and w.footmen[0].hp==7500

echo "Checking actual physical impacts use the grown armor"
for level in [0'i32,1,9,10]:
  let w=fixture()
  w.tick=ticks(300*level)
  w.updateBossProgression()
  let before=w.footmen[0].life
  w.towerShots.add TowerShot(sourceId:100,targetId:1000,team:RedTeam,
    damage:100,position:w.footmen[0].position,started:w.tick-1)
  w.advanceTowerShots()
  let expected=1000000'i64*10000 div (10000+6*w.footmen[0].bossArmorHundredths)
  doAssert before-w.footmen[0].life==expected

echo "Checking generated-map spawning and respawn inherit elapsed growth"
block:
  let g=newGame(generateMap(54),ticks(7200),10,false,ReplayData(),drafting=false)
  let w=g.world
  g.replayData.config.maxTicks=ticks(7200)
  w.heroTurnTicks=1000000
  w.spawnTimerTicks=1000000
  w.tick=ticks(900)
  g.tickWorld(nil)
  var found=false
  for unit in w.footmen:
    if unit.boss and unit.hp>0:
      doAssert unit.upgrades==3 and unit.unitMaxHp==9000
      found=true
  doAssert found
  for unit in w.footmen.mitems:
    if unit.boss:unit.hp=0
  w.camps[^1].state=EmptyCamp
  w.camps[^1].respawnTick=ticks(1800)
  w.tick=ticks(1800)
  g.tickWorld(nil)
  found=false
  for unit in w.footmen:
    if unit.boss and unit.hp>0:
      doAssert unit.upgrades==6 and unit.unitMaxHp==10500
      found=true
  doAssert found

echo "Checking independently restored progression and authoritative hashes"
block:
  let w=fixture()
  let g=Game(world:w)
  w.tick=ticks(1500)
  let saved=w.clone()
  let before=g.stateHash()
  w.updateBossProgression()
  let after=g.stateHash()
  doAssert before!=after and saved.footmen[0].upgrades==0
  w.restore(saved)
  w.updateBossProgression()
  doAssert g.stateHash()==after

echo "Boss progression checks passed"
