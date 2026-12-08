## A search through fog is not visible combat support for a wounded soldier.
import trafficfixture

proc addUnit(w: World, owner: int32, kind: UnitKind, at: Tile2): Unit =
  ## Keeps fixture units stationary until their explicit command begins.
  let id = w.spawnUnit(owner, kind, at)
  result = w.units[w.unitIndex(id)]
  result.holdPosition = true

for targetPoint in [tile2(37, 34), tile2(50, 34), tile2(33, 33)]:
  let
    w = trafficFixture(0, "open").world
    soldier = w.addUnit(0, SoldierUnit, tile2(30, 30))
    ally = w.addUnit(0, SoldierUnit, tile2(29, 33))
    opponent = w.addUnit(1, PeonUnit, tile2(31, 30))
    target = w.addUnit(1, PeonUnit, tile2(33, 33))
    hidden = targetPoint != tile2(33, 33)
  opponent.body.pos.x -= 0.35'fx
  soldier.hp = 1
  w.rebuildVision()
  doAssert w.applyAttack(0, ally.id, target.id)
  w.place(target, targetPoint)
  w.rebuildVision()
  doAssert w.unitVisible(0, target) != hidden
  w.tickWorld(nil)
  doAssert ally.targetId == target.id
  doAssert ally.pursuingLastSeen == hidden
  doAssert w.applyAttackMove(0, soldier.id, 40, 30)
  for tick in 0 ..< AcquireStagger:
    w.tickWorld(nil)
  doAssert w.unitVisible(0, target) != hidden
  doAssert soldier.attackMoveFallingBack != hidden
  if hidden:
    doAssert soldier.state == UnitAttacking
    doAssert soldier.targetId == opponent.id
    doAssert ally.pursuingLastSeen

echo "Lost-target searches do not count as visible combat support"
