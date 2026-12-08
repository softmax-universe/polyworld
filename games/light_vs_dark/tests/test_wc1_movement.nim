## Measures straight-line speeds and mounted steering through real pathing.
import constructionfixture
import std/strformat
import polyworld/bodies
import trafficfixture

const
  WalkTicks = TickRate * 2
  MoveMilliTiles: array[UnitKind, int32] = [
    PeonUnit: 1224'i32,
    SoldierUnit: 1046'i32,
    ArcherUnit: 1224'i32,
    MageUnit: 1046'i32,
    KnightUnit: 1469'i32,
    CatapultUnit: 562'i32,
    ClericUnit: 1046'i32,
    SummonUnit: 1121'i32,
    SkeletonUnit: 747'i32,
    SpiderUnit: 1900'i32
  ]

proc run(world: World, ticks: int32) =
  ## Advances authoritative movement without bot or rendering work.
  for tick in 0 ..< ticks:
    world.tickWorld(nil)

proc center(tile: Tile2): FixedVec2 =
  ## Converts a fixture tile into its exact body-space center.
  fixedVec2(fixed(tile.x.int32) + FixedHalf, fixed(tile.y.int32) + FixedHalf)

proc addUnit(world: World, player: int32, kind: UnitKind,
    at: Tile2): Unit =
  ## Registers one unobstructed subject with normal food accounting.
  let id = world.spawnUnit(player, kind, at)
  result = world.units[world.unitIndex(id)]
  result.holdPosition = true
  world.players[player].foodUsed += unitOf(player, kind).food

proc walkDistance(world: World, unit: Unit): Fixed =
  ## Measures steady straight walking after the initial route is established.
  doAssert world.applyMove(unit.owner, unit.id, 70, unit.tile.y.int32)
  world.run(3 * TickRate)
  let start = unit.body.pos
  world.run(WalkTicks)
  doAssert abs(unit.body.pos.y - start.y) < 0.01'fx
  length(unit.body.pos - start)

block straightLineTopSpeeds:
  for player in 0'i32 .. 1'i32:
    for kind in UnitKind:
      let
        world = trafficFixture(0, "open").world
        unit = world.addUnit(player, kind, tile2(20, 20))
        expected = fixed(MoveMilliTiles[kind]) / fixed(1000) * 1.2'fx *
          fixed(WalkTicks) / fixed(TickRate)
        actual = world.walkDistance(unit)
      doAssert abs(actual - expected) < 0.01'fx,
        &"Player {player} {kind} walked {actual}, expected {expected}"

block knightsAccelerateAndArcWhileArchersTurnImmediately:
  let
    world = trafficFixture(0, "open").world
    knight = world.addUnit(0, KnightUnit, tile2(20, 20))
    archer = world.addUnit(0, ArcherUnit, tile2(30, 20))
    knightTop = world.unitMoveSpeed(0, KnightUnit)
    archerTop = world.unitMoveSpeed(0, ArcherUnit)
    start = knight.body.pos
  knight.body.facing = FixedZero
  doAssert (knightTop / archerTop) in 1.195'fx .. 1.205'fx
  doAssert world.applyMove(0, knight.id, 45, 20)
  doAssert world.applyMove(0, archer.id, 45, 20)
  world.run(1)
  let launch = length(knight.body.pos - start)
  doAssert launch in 0.0020'fx .. 0.0022'fx
  world.run(TickRate)
  let beforeAcceleration = knight.body.pos
  world.run(1)
  let accelerating = length(knight.body.pos - beforeAcceleration)
  doAssert accelerating > launch and accelerating < knightTop * 0.9'fx
  world.run(TickRate)
  let beforeCruise = knight.body.pos
  world.run(1)
  doAssert abs(length(knight.body.pos - beforeCruise) - knightTop) < 0.001'fx

  let
    beforeTurn = knight.body.pos
    archerBeforeTurn = archer.body.pos
    facing = knight.body.facing
  doAssert world.applyMove(0, knight.id, knight.tile.x.int32, 40)
  doAssert world.applyMove(0, archer.id, archer.tile.x.int32, 40)
  let snapshot = world.clone()
  world.run(1)
  snapshot.run(1)
  doAssert Game(world: world).stateHash() == Game(world: snapshot).stateHash()
  let
    knightTurn = knight.body.pos - beforeTurn
    archerTurn = archer.body.pos - archerBeforeTurn
  doAssert knightTurn.x > knightTurn.y and knightTurn.y > FixedZero
  doAssert abs(shortestTurn(facing, knight.body.facing)) in 0.048'fx .. 0.065'fx
  doAssert length(knightTurn) < knightTop and length(knightTurn) > knightTop * 0.9'fx
  doAssert archerTurn.y > abs(archerTurn.x) * 4
  for tick in 0 ..< 15:
    world.run(1)
    snapshot.run(1)
    doAssert Game(world: world).stateHash() == Game(world: snapshot).stateHash()
  doAssert knight.body.pos.y > beforeTurn.y + 0.25'fx

block fullSpeedReversalKeepsMovingAndFacesTheArc:
  let
    world = trafficFixture(0, "open").world
    knight = world.addUnit(0, KnightUnit, tile2(25, 25))
  knight.body.facing = FixedZero
  doAssert world.applyMove(0, knight.id, 50, 25)
  world.run(2 * TickRate)
  let start = knight.body.pos
  doAssert world.applyMove(0, knight.id, 20, 25)
  var
    furthest = start.x
    sideways = FixedZero
    reversing = false
  for tick in 0 ..< 2 * TickRate:
    let before = knight.body.pos
    world.run(1)
    let step = knight.body.pos - before
    doAssert length(step) > 0.02'fx
    doAssert abs(shortestTurn(knight.body.facing, angle(step))) <= 0.002'fx
    furthest = max(furthest, knight.body.pos.x)
    sideways = max(sideways, abs(knight.body.pos.y - start.y))
    if step.x < FixedZero:
      reversing = true
      break
  let overshoot = furthest - start.x
  doAssert reversing and overshoot > 0.4'fx and sideways > 0.25'fx,
    &"Reversed: {reversing}, forward carry: {overshoot}, sideways arc: {sideways}"

block stopBrakesOnTheCurrentHeadingAndClearsQueuedOrders:
  let
    world = trafficFixture(0, "open").world
    knight = world.addUnit(0, KnightUnit, tile2(25, 25))
  knight.body.facing = FixedZero
  doAssert world.applyMove(0, knight.id, 50, 25)
  doAssert world.applyMove(0, knight.id, 49, 27, append = true)
  world.run(2 * TickRate)
  let stop = knight.body.pos
  var previousSpeed = world.unitMoveSpeed(0, KnightUnit)
  doAssert world.applyCancel(0, knight.id)
  doAssert not knight.hasGoal and knight.orderQueue.len == 0
  for tick in 0 ..< 2 * TickRate:
    let before = knight.body.pos
    world.run(1)
    let speed = length(knight.body.pos - before)
    if tick == 0:
      doAssert previousSpeed - speed in 0.0030'fx .. 0.0032'fx
    doAssert speed <= previousSpeed
    previousSpeed = speed
  let endPoint = knight.body.pos
  doAssert previousSpeed == FixedZero and knight.animation == IdleAnimation
  doAssert endPoint.x - stop.x in 0.8'fx .. 0.9'fx
  doAssert endPoint.y == stop.y
  world.run(TickRate)
  doAssert knight.body.pos == endPoint
  doAssert world.applyMove(0, knight.id, 50, 25)
  world.run(1)
  let restart = length(knight.body.pos - endPoint)
  doAssert restart > FixedZero and restart < 0.006'fx

block closeReversalSettlesAtAnExactDestination:
  let
    world = trafficFixture(0, "open").world
    unit = world.addUnit(0, KnightUnit, tile2(20, 20))
  doAssert world.applyMove(0, unit.id, 50, 20)
  world.run(2 * TickRate)
  let
    goal = tile2(unit.tile.x.int32 - 1, 20)
    offset = fixedVec2(0.17'fx, -0.21'fx)
    destination = center(goal) + offset
  doAssert world.applyAttackMove(0, unit.id, goal.x.int32, goal.y.int32,
    offset)
  world.run(4 * TickRate)
  doAssert unit.state == UnitIdle and not unit.orderFailed
  doAssert length(unit.body.pos - destination) <= 0.001'fx

block coastingStopsAtAnObstacle:
  let
    world = trafficFixture(0, "open").world
    knight = world.addUnit(0, KnightUnit, tile2(25, 25))
  knight.body.facing = FixedZero
  knight.body.pos.x += 0.25'fx
  doAssert world.applyMove(0, knight.id, 50, 25)
  world.run(2 * TickRate)
  let
    before = knight.body.pos
    wall = whole(before.x + knight.body.radius + 0.25'fx) + 1
    limit = fixed(wall) - knight.body.radius
  world.blocker[world.map.tileIndex(wall, 25)] = TreeBlocker
  doAssert world.applyCancel(0, knight.id)
  for tick in 0 ..< TickRate:
    world.run(1)
    doAssert knight.body.pos.x < limit
  doAssert knight.body.pos.x > before.x and knight.animation == IdleAnimation
  doAssert knight.body.pos.x - before.x < 0.8'fx

block knightsFollowTightRoutes:
  let
    world = trafficFixture(0, "open").world
    unit = world.addUnit(0, KnightUnit, tile2(31, 40))
  # A one-tile-wide right angle with solid sides.
  for y in 37'i32 .. 51'i32:
    for x in 30'i32 .. 43'i32:
      if (y == 40 and x in 31 .. 40) or (x == 40 and y in 40 .. 50):
        continue
      world.blocker[world.map.tileIndex(x, y)] = TreeBlocker
  let goal = tile2(40, 50)
  doAssert world.applyMove(0, unit.id, goal.x.int32, goal.y.int32)
  for tick in 0 ..< 20 * TickRate:
    world.run(1)
    for dx in [-unit.body.radius, unit.body.radius]:
      for dy in [-unit.body.radius, unit.body.radius]:
        let corner = cell(unit.body.pos + fixedVec2(dx, dy))
        doAssert world.tileOpen(corner.x, corner.z)
    if unit.state == UnitIdle:
      break
  doAssert unit.state == UnitIdle and not unit.orderFailed
  doAssert length(unit.body.pos - center(goal)) <= 0.1'fx

block bothCargoKindsApplyTheLoadedWorkerSpeed:
  for player in 0'i32 .. 1'i32:
    for gold in [false, true]:
      let
        world = trafficFixture(0, "open").world
        worker = world.addUnit(player, PeonUnit, tile2(20, 20))
        expected = 1.046'fx * 1.2'fx * fixed(WalkTicks) / fixed(TickRate)
      if gold: worker.carryGold = GoldPerTrip
      else: worker.carryWood = WoodPerTrip
      doAssert abs(world.walkDistance(worker) - expected) < 0.01'fx
      doAssert worker.carryGold == (if gold: GoldPerTrip else: 0'i32)
      doAssert worker.carryWood == (if gold: 0'i32 else: WoodPerTrip)

block windrunnerTrainingOnlyRaisesTheSpeedCap:
  for level in 1'i32 .. CavalryResearchLevels:
    let
      world = trafficFixture(0, "open").world
      knight = world.addUnit(0, KnightUnit, tile2(25, 25))
      upgraded = world.clone()
      other = upgraded.units[upgraded.unitIndex(knight.id)]
      start = knight.body.pos
    upgraded.players[0].researchLevels[WindrunnerTraining] = level
    for scenario in [world, upgraded]:
      doAssert scenario.applyMove(0, knight.id, 50, 25)
    # Both Knights start facing south and turn east while accelerating.
    for tick in 0 ..< TickRate:
      world.run(1)
      upgraded.run(1)
      doAssert knight.body.pos == other.body.pos
      doAssert knight.body.facing == other.body.facing
    doAssert knight.body.pos != start

    for scenario in [world, upgraded]:
      doAssert scenario.applyCancel(0, knight.id)
    for tick in 0 ..< TickRate:
      world.run(1)
      upgraded.run(1)
      doAssert knight.body.pos == other.body.pos

    var braking: array[2, Fixed]
    for i, scenario in [world, upgraded]:
      let unit = scenario.units[scenario.unitIndex(knight.id)]
      scenario.place(unit, tile2(25, 25))
      unit.body.facing = FixedZero
      doAssert scenario.applyMove(0, unit.id, 50, 25)
      scenario.run(3 * TickRate)
      let beforeCruise = unit.body.pos.x
      scenario.run(1)
      let
        beforeBrake = unit.body.pos.x
        cruising = beforeBrake - beforeCruise
      doAssert cruising == scenario.unitMoveSpeed(0, KnightUnit)
      doAssert scenario.applyCancel(0, unit.id)
      scenario.run(1)
      braking[i] = cruising - (unit.body.pos.x - beforeBrake)
    doAssert braking[0] > FixedZero and braking[0] == braking[1]

block twoMountedUpgradesAffectExistingAndFutureUnits:
  for player in 0'i32 .. 1'i32:
    let
      world = trafficFixture(0, "open").world
      worker = world.addUnit(player, PeonUnit, tile2(18, 18))
      existing = world.addUnit(player, KnightUnit, tile2(30, 30))
    world.players[player].gold = 20000
    world.players[player].wood = 20000
    discard world.addFixtureBuilding(worker.owner, BarracksBuilding, 20, 20)
    let stables = world.addFixtureBuilding(worker.owner, StablesBuilding, 24, 20)
    doAssert researchMaxLevel(WindrunnerTraining) == 2
    for level in 1'i32 .. 2'i32:
      let cost = researchStats(WindrunnerTraining, level)
      doAssert world.applyResearch(player, stables,
        WindrunnerTraining.ord.int32)
      world.run(cost.ticks - 1)
      doAssert world.researchLevel(player, WindrunnerTraining) == level - 1
      world.run(1)
      doAssert world.researchLevel(player, WindrunnerTraining) == level
      let
        fresh = world.addUnit(player, KnightUnit, tile2(30, 35))
        milliTiles = if level == 1: 1624'i32 else: 1874'i32
        expected = fixed(milliTiles) / fixed(1000) * 1.2'fx *
          fixed(WalkTicks) / fixed(TickRate)
      world.place(existing, tile2(30, 30))
      doAssert abs(world.walkDistance(existing) - expected) < 0.01'fx
      doAssert abs(world.walkDistance(fresh) - expected) < 0.01'fx
    let finalHash = Game(world: world).stateHash()
    doAssert not world.canResearch(player, stables, WindrunnerTraining)
    doAssert not world.applyResearch(player, stables,
      WindrunnerTraining.ord.int32)
    doAssert Game(world: world).stateHash() == finalHash
    let snapshot = world.clone()
    for tick in 0 ..< TickRate:
      world.tickWorld(nil)
      snapshot.tickWorld(nil)
      doAssert Game(world: world).stateHash() ==
        Game(world: snapshot).stateHash()

echo "Travel speeds, mounted steering, cargo, and cavalry research passed"
