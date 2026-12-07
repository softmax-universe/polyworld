## Catapult avoidance through real launch, movement, and splash resolution.
import trafficfixture, ../passiveresearch

proc addUnit(w: World, owner: int32, kind: UnitKind, at: Tile2, offset = FixedVec2Zero): Unit =
  let id = w.spawnUnit(owner, kind, at)
  result = w.units[w.unitIndex(id)]
  # Keep targets from advancing to attack the catapult before it fires.
  doAssert w.applyHoldFire(owner, id, true)
  result.hp = 500
  result.body.pos += offset

proc waitForLaunch(w: World, shooter: Unit): Projectile =
  for _ in 0 ..< 5 * TickRate:
    w.tickWorld(nil)
    for shot in w.projectiles:
      if shot.sourceId == shooter.id and shot.impactTick > 0:
        return shot
  doAssert false, "Catapult did not launch"

proc impactReached(w: World, shooter: Unit, aim: Tile2): bool =
  for impact in w.projectileImpacts:
    if impact.sourceId == shooter.id and impact.catapultSplashTile() == aim:
      return true

proc clearOf(unit: Unit, shot: Projectile): bool =
  let radius = int64(int32(CatapultSplashRadius))
  lengthSquared(unit.body.pos - shot.destination) > radius * radius

block realGroundShotThreatensEitherSide:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(28, 20)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    friendly = w.addUnit(0, SoldierUnit, tile2(27, 20), fixedVec2(0.10'fx, FixedZero))
    enemy = w.addUnit(1, ArcherUnit, tile2(29, 20), fixedVec2(-0.10'fx, FixedZero))
  # Expose the whole flight to the targets on both sides.
  discard w.addUnit(1, ArcherUnit, tile2(23, 16))
  doAssert friendly.selfPreservation and enemy.selfPreservation
  w.rebuildVision()
  doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y)
  let shot = w.waitForLaunch(shooter)
  doAssert not friendly.clearOf(shot) and not enemy.clearOf(shot)
  let peer = w.clone()
  while w.tick < shot.impactTick:
    let previous = [friendly.body.pos, enemy.body.pos]
    w.tickWorld(nil)
    peer.tickWorld(nil)
    doAssert Game(world: w).stateHash() == Game(world: peer).stateHash()
    for i, unit in [friendly, enemy]:
      let speed = passiveMoveSpeed(unit.owner, unit.kind, w.players[unit.owner].researchLevels)
      doAssert length(unit.body.pos - previous[i]) <= speed + 0.001'fx
  doAssert w.impactReached(shooter, aim)
  for unit in [friendly, enemy]:
    doAssert unit.hp == 500 and unit.clearOf(shot)

block diagonallyOutsideTheCircleNeedsNoDodge:
  for dodge in [true, false]:
    let
      w = trafficFixture(0, "open").world
      aim = tile2(28, 20)
      shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
      offset = if dodge: -0.14'fx else: -0.16'fx
      guard = w.addUnit(1, SoldierUnit, tile2(29, 21), fixedVec2(offset, offset))
      post = guard.body.pos
    doAssert w.applySelfPreservation(1, guard.id, dodge)
    doAssert w.applyHoldPosition(1, guard.id, true)
    w.rebuildVision()
    doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y)
    let shot = w.waitForLaunch(shooter)
    doAssert guard.clearOf(shot) == dodge
    while w.tick < shot.impactTick:
      w.tickWorld(nil)
      doAssert guard.body.pos == post
    if dodge: doAssert guard.hp == 500
    else: doAssert guard.hp == 500 - unitOf(0, CatapultUnit).splash

proc crowdPushAtImpact(holding: bool, leadTicks: int32) =
  let
    w = trafficFixture(0, "open").world
    aim = tile2(28, 20)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    guard = w.addUnit(0, ArcherUnit, tile2(29, 20), fixedVec2(-0.105'fx, FixedZero))
    passer = w.addUnit(0, ArcherUnit, tile2(31, 20), fixedVec2(-0.48'fx, FixedZero))
    post = guard.body.pos
    margin = CatapultSplashRadius * 1.20'fx
  doAssert w.applyHoldPosition(0, guard.id, holding)
  doAssert w.applySelfPreservation(0, passer.id, false)
  w.rebuildVision()
  doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y)
  let shot = w.waitForLaunch(shooter)
  doAssert w.applyCancel(0, shooter.id)
  if not holding:
    doAssert w.applyMove(0, guard.id, 29, 20, fixedVec2(0.48'fx, FixedZero))
  while w.tick < shot.impactTick - leadTicks: w.tickWorld(nil)
  doAssert length(guard.body.pos - shot.destination) >= margin
  if not holding:
    # The safe Move resumed and reached its exact destination before the push.
    doAssert guard.state == UnitIdle
    doAssert guard.body.pos == shot.destination + fixedVec2(1.48'fx, FixedZero)
  # A second Move takes an ally across the dodger's path just before impact.
  doAssert w.applyMove(0, passer.id, 27, 20)
  var pushedInsideMargin = false
  while w.tick < shot.impactTick:
    w.tickWorld(nil)
    if length(guard.body.pos - shot.destination) < margin: pushedInsideMargin = true
    doAssert guard.clearOf(shot)
  doAssert w.impactReached(shooter, aim) and pushedInsideMargin and guard.hp == 500
  if holding:
    for _ in 0 ..< 3 * TickRate: w.tickWorld(nil)
    doAssert guard.body.pos == post
  else:
    doAssert length(guard.body.pos - shot.destination) >= margin

crowdPushAtImpact(holding = true, leadTicks = 14)
crowdPushAtImpact(holding = false, leadTicks = 15)

block shortDeadlineStillAllowsAnEscape:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(28, 20)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    guard = w.addUnit(0, SoldierUnit, tile2(29, 20), fixedVec2(0.10'fx, FixedZero))
  doAssert w.applySelfPreservation(0, guard.id, false)
  w.rebuildVision()
  doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y)
  let shot = w.waitForLaunch(shooter)
  while w.tick < shot.impactTick - 2: w.tickWorld(nil)
  let
    speed = passiveMoveSpeed(0, SoldierUnit, w.players[0].researchLevels)
    farthest = length(guard.body.pos - shot.destination) + speed * 2
  doAssert not guard.clearOf(shot) and farthest > CatapultSplashRadius
  doAssert farthest < CatapultSplashRadius * 1.20'fx
  doAssert w.applySelfPreservation(0, guard.id, true)
  while w.tick < shot.impactTick: w.tickWorld(nil)
  doAssert w.impactReached(shooter, aim) and guard.clearOf(shot) and guard.hp == 500

block narrowAlcoveStillAllowsAnEscape:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(28, 20)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    guard = w.addUnit(0, ArcherUnit, tile2(29, 20))
  # The only open ground in the enclosure is two tiles wide and one deep.
  # Body clearance leaves just over 1.2 tiles of room east of the aim point.
  for y in 19 .. 21:
    for x in 27 .. 30:
      if y != 20 or x notin 28 .. 29: w.blocker[w.map.tileIndex(x.int32, y.int32)] = TreeBlocker
  w.rebuildVision()
  doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y)
  let shot = w.waitForLaunch(shooter)
  doAssert not guard.clearOf(shot)
  while w.tick < shot.impactTick: w.tickWorld(nil)
  doAssert w.impactReached(shooter, aim) and guard.clearOf(shot) and guard.hp == 500
  doAssert guard.tile == tile2(29, 20)
  doAssert length(guard.body.pos - shot.destination) < CatapultSplashRadius * 1.20'fx

block holdPositionReturnsToTheExactPostUntilGivenANewOrder:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(28, 20)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    guard = w.addUnit(0, ArcherUnit, aim)
    speed = passiveMoveSpeed(0, ArcherUnit, w.players[0].researchLevels)
  # Real formation slots and player clicks can fall between tile centers.
  doAssert w.applyMove(0, guard.id, aim.x, aim.y, fixedVec2(0.17'fx, -0.12'fx))
  for _ in 0 ..< TickRate: w.tickWorld(nil)
  let post = guard.body.pos
  doAssert guard.state == UnitIdle
  doAssert post != fixedVec2(fixed(guard.tile.x.int32) + FixedHalf,
    fixed(guard.tile.y.int32) + FixedHalf)
  doAssert w.applyHoldPosition(0, guard.id, true)
  doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y, offset = fixedVec2(0.17'fx, -0.12'fx))
  let shot = w.waitForLaunch(shooter)
  doAssert guard.body.pos == post
  doAssert w.applyCancel(0, shooter.id)
  while w.tick < shot.impactTick:
    let before = guard.body.pos
    w.tickWorld(nil)
    doAssert length(guard.body.pos - before) <= speed + 0.001'fx
  doAssert guard.hp == 500 and guard.standGround
  doAssert guard.clearOf(shot)

  let justDodged = w.clone()
  for _ in 0 ..< TickRate * 3:
    let before = guard.body.pos
    w.tickWorld(nil)
    doAssert length(guard.body.pos - before) <= speed + 0.001'fx,
      "Returning must use ordinary movement speed"
  doAssert guard.standGround and guard.body.pos == post and guard.state == UnitIdle

  let
    obstructed = justDodged.clone()
    returning = obstructed.units[obstructed.unitIndex(guard.id)]
    blocker = obstructed.addUnit(1, SoldierUnit, aim)
  for _ in 0 ..< TickRate:
    obstructed.tickWorld(nil)
    doAssert returning.body.pos != post, "A return cannot pass through an enemy body"
  doAssert obstructed.applyMove(1, blocker.id, 24, 24)
  for _ in 0 ..< 4 * TickRate: obstructed.tickWorld(nil)
  doAssert returning.body.pos == post, "The guard should finish returning when space opens"

  type Interrupt = enum NewMove, Stop, ReleasePost
  for command in Interrupt:
    let
      redirected = justDodged.clone()
      unit = redirected.units[redirected.unitIndex(guard.id)]
      start = unit.body.pos
    # Interrupt after return movement has started.
    for _ in 0 ..< TickRate:
      redirected.tickWorld(nil)
      if unit.body.pos != start: break
    let interruptedAt = unit.body.pos
    doAssert interruptedAt != start and interruptedAt != post
    case command
    of NewMove: doAssert redirected.applyMove(0, unit.id, 34, 23)
    of Stop: doAssert redirected.applyCancel(0, unit.id)
    of ReleasePost: doAssert redirected.applyHoldPosition(0, unit.id, false)
    for _ in 0 ..< 8 * TickRate:
      redirected.tickWorld(nil)
      doAssert unit.body.pos != post, "A replacement order cancels the return"
    if command == NewMove: doAssert unit.tile == tile2(34, 23)
    else: doAssert unit.body.pos == interruptedAt

block crossingTheCircleWithoutCrossingATileBoundary:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(28, 20)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    landingOffset = fixedVec2(FixedZero, 0.25'fx)
    entryTile = tile2(28, 19)
    archer = w.addUnit(0, ArcherUnit, entryTile,
      fixedVec2(FixedZero, FixedOne + landingOffset.y - CatapultSplashRadius - 0.0125'fx))
  w.rebuildVision()
  doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y, offset = landingOffset)
  let shot = w.waitForLaunch(shooter)
  while w.tick < shot.impactTick - 1: w.tickWorld(nil)
  doAssert archer.clearOf(shot)
  let withoutDodge = w.clone()
  let control = withoutDodge.units[withoutDodge.unitIndex(archer.id)]
  doAssert withoutDodge.applySelfPreservation(0, control.id, false)
  for match in [w, withoutDodge]:
    doAssert match.applyMove(0, archer.id, aim.x, aim.y, fixedVec2(FixedZero, 0.35'fx))
    match.tickWorld(nil)
    doAssert match.impactReached(shooter, aim)
  doAssert archer.tile == entryTile and control.tile == entryTile
  doAssert archer.clearOf(shot) and archer.hp == 500
  doAssert not control.clearOf(shot) and control.hp < 500

block slowCatapultIgnoresEvenAnEasyEscape:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(28, 20)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    siege = w.addUnit(0, CatapultUnit, tile2(28, 21), fixedVec2(FixedZero, 0.14'fx))
    start = siege.body.pos
  doAssert siege.state == UnitIdle and not siege.selfPreservation
  doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y)
  let shot = w.waitForLaunch(shooter)
  let speed = passiveMoveSpeed(0, CatapultUnit, w.players[0].researchLevels)
  doAssert not siege.clearOf(shot)
  doAssert fixed(shot.impactTick - w.tick) * speed > CatapultSplashRadius - length(start - shot.destination)
  while w.tick < shot.impactTick:
    w.tickWorld(nil)
    doAssert siege.body.pos == start, "Even a reachable edge must not tempt a catapult"
  doAssert siege.hp == 500 - unitOf(0, CatapultUnit).splash

block aHoldingUnitWaitsForTheLastStoneToLand:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(28, 20)
    first = w.addUnit(0, CatapultUnit, tile2(20, 20))
    second = w.addUnit(0, CatapultUnit, tile2(28, 12))
    guard = w.addUnit(0, SoldierUnit, aim)
    original = guard.body.pos
  w.rebuildVision()
  doAssert w.applyHoldPosition(0, guard.id, true)
  doAssert w.applyAttackGround(0, first.id, aim.x, aim.y)
  let firstStone = w.waitForLaunch(first)
  doAssert w.applyCancel(0, first.id)
  doAssert w.applyAttackGround(0, second.id, aim.x, aim.y)
  let secondStone = w.waitForLaunch(second)
  doAssert w.tick < firstStone.impactTick and firstStone.impactTick < secondStone.impactTick
  doAssert w.applyCancel(0, second.id)
  while w.tick < secondStone.impactTick:
    w.tickWorld(nil)
    if w.tick >= firstStone.impactTick:
      doAssert guard.clearOf(secondStone),
        "The held post is still unsafe until the second stone lands"
  for _ in 0 ..< 3 * TickRate: w.tickWorld(nil)
  doAssert guard.standGround and guard.hp == 500 and guard.body.pos == original

block directShotAtACenteredTarget:
  for kind in [SoldierUnit, ArcherUnit, CatapultUnit]:
    let
      w = trafficFixture(0, "open").world
      aim = tile2(28, 20)
      shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
      victim = w.addUnit(1, kind, aim)
      start = victim.body.pos
    w.rebuildVision()
    doAssert w.applyAttack(0, shooter.id, victim.id)
    let shot = w.waitForLaunch(shooter)
    doAssert victim.body.pos == start, "Winding up does not lock the impact point"
    while w.tick < shot.impactTick:
      w.tickWorld(nil)
    doAssert w.impactReached(shooter, aim)
    if kind == CatapultUnit:
      doAssert victim.body.pos == start and victim.hp < 500,
        "A stationary catapult is too slow to clear a centered stone"
    else:
      doAssert victim.clearOf(shot) and victim.hp == 500

block resumeMoveAndItsQueuedSuccessor:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(26, 20)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    traveler = w.addUnit(0, ArcherUnit, aim)
    finalGoal = tile2(26, 26)
  w.rebuildVision()
  doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y)
  let shot = w.waitForLaunch(shooter)
  doAssert w.applyCancel(0, shooter.id)
  doAssert w.applyMove(0, traveler.id, aim.x, aim.y, fixedVec2(0.08'fx, 0.01'fx))
  doAssert w.applyMove(0, traveler.id, finalGoal.x, finalGoal.y, append = true)
  while w.tick < shot.impactTick:
    w.tickWorld(nil)
    doAssert traveler.orderQueue.len == 1
  doAssert w.impactReached(shooter, aim)
  doAssert traveler.hp == 500 and traveler.clearOf(shot)
  var passedFirst = false
  for _ in 0 ..< 20 * TickRate:
    w.tickWorld(nil)
    if length(traveler.body.pos - (shot.destination + fixedVec2(0.08'fx, 0.01'fx))) < 0.01'fx:
      passedFirst = true
    if traveler.state == UnitIdle and traveler.tile == finalGoal: break
  doAssert passedFirst and traveler.orderQueue.len == 0 and traveler.tile == finalGoal

block woodcutterReturnsToTheTreeToResumeWork:
  let
    w = trafficFixture(0, "open").world
    tree = tile2(26, 20)
    treeIndex = w.map.tileIndex(tree)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    post = tile2(26, 19)
    offset = fixedVec2(FixedZero, -0.40'fx)
    worker = w.addUnit(0, PeonUnit, post, offset)
  w.blocker[treeIndex] = TreeBlocker
  w.treeWood[treeIndex] = WoodPerTree
  w.rebuildVision()
  doAssert w.applyHarvest(0, worker.id, treeIndex, 1)
  w.tickWorld(nil)
  doAssert worker.state == UnitChopping
  doAssert w.applyAttackGround(0, shooter.id, post.x, post.y, offset = offset)
  let stone = w.waitForLaunch(shooter)
  doAssert w.applyCancel(0, shooter.id)
  while w.tick < stone.impactTick: w.tickWorld(nil)
  doAssert worker.hp == 500 and worker.clearOf(stone)
  let savedCargo = worker.carryWood
  for _ in 0 ..< ChopTicks + 10 * TickRate:
    w.tickWorld(nil)
    if worker.carryWood > savedCargo: break
  doAssert worker.carryWood > savedCargo and tileDistance(worker.tile, tree) == 1

block noReachableExit:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(28, 20)
    shooter = w.addUnit(0, CatapultUnit, tile2(20, 20))
    trapped = w.addUnit(0, ArcherUnit, aim)
    start = trapped.body.pos
  # Four stationary hostile bodies leave no gap wide enough to exit.
  for offset in [fixedVec2(-0.46'fx, FixedZero), fixedVec2(0.46'fx, FixedZero),
                 fixedVec2(FixedZero, -0.46'fx), fixedVec2(FixedZero, 0.46'fx)]:
    let blocker = w.addUnit(1, SoldierUnit, aim, offset)
    doAssert w.applySelfPreservation(1, blocker.id, false)
  w.rebuildVision()
  doAssert w.applyAttackGround(0, shooter.id, aim.x, aim.y)
  let shot = w.waitForLaunch(shooter)
  while w.tick < shot.impactTick:
    w.tickWorld(nil)
    doAssert trapped.body.pos == start
  doAssert w.impactReached(shooter, aim) and trapped.hp < 500

block twoStonesShareAnEscapeRoute:
  let
    w = trafficFixture(0, "open").world
    aim = tile2(26, 20)
    first = w.addUnit(0, CatapultUnit, tile2(18, 20))
    second = w.addUnit(0, CatapultUnit, tile2(34, 20))
    between = w.addUnit(0, ArcherUnit, aim)
  w.rebuildVision()
  doAssert w.applyAttackGround(0, first.id, aim.x, aim.y, offset = fixedVec2(-0.18'fx, FixedZero))
  doAssert w.applyAttackGround(0, second.id, aim.x, aim.y, offset = fixedVec2(0.18'fx, FixedZero))
  let firstStone = w.waitForLaunch(first)
  let secondStone = w.projectiles[1]
  doAssert w.projectiles.len == 2 and secondStone.impactTick == firstStone.impactTick
  doAssert not between.clearOf(firstStone) and not between.clearOf(secondStone)
  while w.tick < firstStone.impactTick: w.tickWorld(nil)
  doAssert w.impactReached(first, aim) and w.impactReached(second, aim)
  doAssert between.hp == 500 and between.clearOf(firstStone) and between.clearOf(secondStone),
    "The Archer must clear both overlapping circles on the same tick"

echo "Self Preservation: both sides, stance overrides, movement deadlines, obstructions, and queued orders passed"
