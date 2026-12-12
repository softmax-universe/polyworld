## Archers must penetrate the siege dead zone rather than stop at bow range.
import
  polyworld/rngs,
  ../games/light_vs_dark/tests/trafficfixture,
  ../tools/lvd/cost_analysis

for tier in 0'i32 .. 2'i32:
  for side in 0'i32 .. 1'i32:
    let w = trafficFixture(0, "open").world
    w.rng = initRng(42)
    for p in w.players.mitems:
      for research in [KeenflightArrows, TemperedEdges, RunedPlating, WindrunnerTraining]:
        p.researchLevels[research] = tier
    let
      aid = w.spawnUnit(side, ArcherUnit, tile2(28, 40))
      cid = w.spawnUnit(1-side, CatapultUnit, tile2(52, 40))
      archer = w.units[w.unitIndex(aid)]
      catapult = w.units[w.unitIndex(cid)]
    doAssert archer.selfPreservation and archer.fireOnMove
    w.rebuildVision()
    doAssert w.applyAttackMove(side, aid, 58, 40)
    doAssert w.applyAttackMove(1-side, cid, 22, 40)
    var entered, damagedInside: bool
    for tick in 0 ..< 180 * TickRate:
      let before = catapult.hp
      w.tickWorld(costMicro)
      let separation = length(archer.body.pos - catapult.body.pos)
      if separation <= 2.6'fx: entered = true
      if separation < fixed(CatapultMinRangeTiles):
        if catapult.hp < before: damagedInside = true
      if archer.hp <= 0 or catapult.hp <= 0: break
    doAssert entered, "Archer never closed well inside the catapult's firing dead zone"
    doAssert damagedInside, "Archer never damaged the catapult from inside its dead zone"
    doAssert catapult.hp <= 0 and archer.hp > 0, "Archer failed to finish isolated siege"
echo "Archers enter the catapult dead zone and kill it with dodging enabled at all tiers"
