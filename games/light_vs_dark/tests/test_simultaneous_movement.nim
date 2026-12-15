## Movement proposals and contact resolution must not favor a slot or unit ID.
import trafficfixture

type Pair = array[2, FixedVec2]

proc crossing(reverse, swap: bool): seq[Pair] =
  let w = trafficFixture(0, "open", withMine = false).world
  var movers: array[2, Unit]
  for i in 0'i32 .. 1:
    let
      side = if reverse: 1 - i else: i
      owner = if swap: 1 - side else: side
      id = w.spawnUnit(owner, PeonUnit, tile2(39 + side, 40))
    movers[side] = w.units[w.unitIndex(id)]
    # Either step alone would clear the stationary peer. Together their
    # proposed steps would close more than the available 0.08-tile gap.
    movers[side].body.pos.x = if side == 0: 39.74'fx else: 40.26'fx
    doAssert w.applyMove(owner, id, (if side == 0: 43'i32 else: 36'i32), 40)
  let
    start = [movers[0].body.pos, movers[1].body.pos]
    clearance = movers[0].body.radius + movers[1].body.radius
  for step in 0 ..< TickRate * 6:
    w.tickWorld(nil)
    let positions = [movers[0].body.pos, movers[1].body.pos]
    if step == 0:
      let
        left = positions[0].x - start[0].x
        right = start[1].x - positions[1].x
      doAssert left > 0.03'fx and right > 0.03'fx
      doAssert abs(left - right) <= 0.0001'fx
      doAssert abs(positions[0].y + positions[1].y - 81'fx) <= 0.0001'fx
    doAssert length(positions[0] - positions[1]) >= clearance - 0.002'fx
    result.add positions
  doAssert movers[0].tile == tile2(43, 40) and movers[1].tile == tile2(36, 40)

block opposedMoves:
  let reference = crossing(false, false)
  doAssert crossing(true, false) == reference
  doAssert crossing(false, true) == reference
  doAssert crossing(true, true) == reference

block symmetricContactPressure:
  for reverse in [false, true]:
    let w = trafficFixture(0, "open", withMine = false).world
    var bodies: array[3, Unit]
    for i in 0'i32 .. 2:
      let
        side = if reverse: 2 - i else: i
        id = w.spawnUnit(0, PeonUnit, tile2(39 + side, 40))
      bodies[side] = w.units[w.unitIndex(id)]
      bodies[side].body.pos.x = 40.5'fx + fixed(side - 1) * 0.375'fx
    for _ in 0 ..< 6:
      w.tickWorld(nil)
      doAssert bodies[1].body.pos == fixedVec2(40.5'fx, 40.5'fx)
      doAssert abs(bodies[0].body.pos.x + bodies[2].body.pos.x - 81'fx) <= 0.0001'fx
      doAssert w.occupancy[w.map.tileIndex(40, 40)] == bodies[1].id
    doAssert bodies[1].body.pos.x - bodies[0].body.pos.x > 0.43'fx

block simultaneousFoundation:
  for seed in 0'i32 .. 7:
    let
      w = trafficFixture(0, "open", withMine = false).world
      builder = w.spawnUnit(0, PeonUnit, tile2(44, 40))
      id = w.spawnUnit(0, PeonUnit, tile2(39, 40))
      mover = w.units[w.unitIndex(id)]
    w.map.seed = seed
    doAssert w.applyBuild(0, builder, FarmBuilding.ord.int32, 40, 40)
    w.place(w.units[w.unitIndex(builder)], tile2(41, 39))
    mover.body.pos.x = 39.77'fx
    doAssert w.applyMove(0, id, 45, 40)
    w.tickWorld(nil)
    doAssert w.blocker[w.map.tileIndex(40, 40)] != NoEntity
    doAssert mover.body.pos.x + mover.body.radius < 40'fx

echo "Simultaneous motion, shared clearance and contact pressure passed"
