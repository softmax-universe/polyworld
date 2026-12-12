## Repeated BASIC orders must preserve movement and each player's path budget.
import trafficfixture
import ../bots

proc addMover(world: World, owner, x, y: int32): Unit =
  ## Places a worker without automatic combat pursuit.
  let id = world.spawnUnit(owner, PeonUnit, tile2(x, y))
  world.units[world.unitIndex(id)]

const SearchesPerSeat = 10

block sixBusyPlayers:
  var map = trafficFixture(0, "open").world.map
  map.hallOrigin = @[tile2(3, 3), tile2(36, 3), tile2(72, 3),
    tile2(3, 72), tile2(36, 72), tile2(72, 72)]
  let
    teams = DiplomacySettings(teams: @[0'i32, 0, 0, 1, 1, 1])
    game = newGame(map, 1000, teams)
    world = game.world
  world.units.setLen(0)
  for slot in world.unitSlot.mitems:
    slot = -1
  for occupant in world.occupancy.mitems:
    occupant = NoEntity
  const
    UnitsPerSeat = 52
    Steps = (UnitsPerSeat + SearchesPerSeat - 1) div SearchesPerSeat
  var
    starts: seq[FixedVec2]
    sources: array[6, string]
  for player in 0'i32 ..< sources.len.int32:
    let x = 9 + player * 11
    sources[player].add "if worldTick = 1 then\n"
    for y in 8'i32 ..< 8'i32 + UnitsPerSeat:
      let unit = world.addMover(player, x, y)
      starts.add unit.body.pos
      sources[player].add "  ok = moveUnit(" & $unit.id & ", " & $(x + 7) &
        ".5, " & $y & ".5)\n"
    sources[player].add "end if\n"
  let peer = newGame(map, 1000, teams)
  peer.world = world.clone()
  game.loadBots(sources)
  peer.loadBots(sources)
  for tick in 1 .. BotCommandDelayTicks:
    world.tickWorld(proc(w: World) = game.runBotDecisions())
    peer.world.tickWorld(proc(w: World) = peer.runBotDecisions())
    doAssert peer.stateHash() == game.stateHash()
  for step in 1 .. Steps + 1:
    let previousSearches = pathSearches
    world.tickWorld(proc(w: World) = game.runBotDecisions())
    let served = min(SearchesPerSeat,
      max(0, UnitsPerSeat - (step - 1) * SearchesPerSeat))
    doAssert pathSearches - previousSearches == sources.len * served
    for player in 0 ..< sources.len:
      let waiting = max(0, UnitsPerSeat - step * SearchesPerSeat)
      doAssert world.pathQueues[player].len == waiting
      let first = player * UnitsPerSeat
      for i in first ..< first + UnitsPerSeat - waiting:
        doAssert world.units[i].body.pos.x > starts[i].x
    peer.world.tickWorld(proc(w: World) = peer.runBotDecisions())
    doAssert peer.stateHash() == game.stateHash()
  for brain in game.brains:
    doAssert not brain.failed, brain.lastError

block noisyOpponent:
  # Send the same orders to player 1 in two otherwise identical matches.
  # Player 0 continually retargets 300 workers on a separate part of the map.
  let world = trafficFixture(0, "open").world
  var
    opponents: seq[Unit]
    workers: seq[Unit]
  for x in countup(8'i32, 43'i32, 7):
    for y in 10'i32 ..< 60'i32:
      opponents.add world.addMover(0, x, y)
  for y in 20'i32 ..< 41'i32:
    workers.add world.addMover(1, 62, y)
  let quiet = world.clone()
  for tick in 1 .. 8:
    for opponent in opponents:
      let start = quiet.units[quiet.unitIndex(opponent.id)].tile
      doAssert world.applyMove(0, opponent.id, start.x.int32 + 2 + int32(tick mod 2), start.y)
    doAssert world.pathQueues[0].len == opponents.len
    if tick == 2:
      for worker in workers:
        doAssert world.applyMove(1, worker.id, 72, worker.tile.y)
        doAssert quiet.applyMove(1, worker.id, 72, worker.tile.y)
    let waiting = world.pathQueues[1].len
    let searchesBefore = pathSearches
    world.tickWorld(nil)
    doAssert pathSearches - searchesBefore ==
      SearchesPerSeat + min(waiting, SearchesPerSeat)
    quiet.tickWorld(nil)
    doAssert world.pathQueues[1] == quiet.pathQueues[1]
    doAssert world.pathQueues[1].len == max(0, waiting - SearchesPerSeat)
    for i, worker in workers:
      let undisturbed = quiet.units[quiet.unitIndex(worker.id)]
      doAssert worker.body.pos == undisturbed.body.pos
      doAssert worker.path == undisturbed.path
      if tick >= 2 and i < workers.len - world.pathQueues[1].len:
        doAssert worker.pathGoal == worker.goal
        doAssert worker.body.pos.x > fixed(62) + FixedHalf

block retargetWhileTravelling:
  let
    world = trafficFixture(0, "open").world
    runner = world.addMover(0, 25, 40)
    oldGoal = tile2(42, 40)
    oldOffset = fixedVec2(0.2'fx, -0.1'fx)
  doAssert world.applyMove(0, runner.id, oldGoal.x, oldGoal.y, oldOffset)
  world.tickWorld(nil)
  doAssert runner.pathGoal == oldGoal and runner.path.len > 0
  let
    oldWaypoint = runner.routeWaypoint(runner.path.high)
    oldPosition = runner.body.pos
  for y in 8'i32 ..< 8'i32 + SearchesPerSeat:
    let filler = world.addMover(0, 9, y)
    doAssert world.applyMove(0, filler.id, 16, y)
  doAssert world.applyMove(0, runner.id, 25, 56)
  doAssert world.applyMove(0, runner.id, 24, 55)
  doAssert world.pathQueues[0].len == SearchesPerSeat + 1
  doAssert world.pathQueues[0][^1] ==
    PathRequest(unitId: runner.id, goal: tile2(24, 55))
  doAssert runner.routeWaypoint(runner.path.high) == oldWaypoint
  world.tickWorld(nil)
  doAssert runner.pathGoal == oldGoal and runner.body.pos.x > oldPosition.x
  world.tickWorld(nil)
  doAssert runner.pathGoal == tile2(24, 55)
  doAssert world.pathQueues[0].len == 0

block retargetWithinTheSameTile:
  for attack in [false, true]:
    let
      world = trafficFixture(0, "open").world
      runner = world.addMover(0, 25, 40)
      goal = tile2(42, 40)
      oldOffset = fixedVec2(0.2'fx, -0.1'fx)
      newOffset = fixedVec2(-0.15'fx, 0.25'fx)
    template issue(where: Tile2, offset: FixedVec2): bool =
      if attack:
        world.applyAttackMove(0, runner.id, where.x, where.y, offset)
      else:
        world.applyMove(0, runner.id, where.x, where.y, offset)

    doAssert issue(goal, oldOffset)
    world.tickWorld(nil)
    let
      route = runner.path
      waypoint = runner.pathIndex
      searches = pathSearches
      destination = fixedVec2(fixed(goal.x) + FixedHalf, fixed(goal.y) + FixedHalf) + newOffset
    doAssert runner.pathGoal == goal and route[^1] == goal

    # Reusing the route also supersedes a queued replacement to the same tile.
    let obstacle = world.map.tileIndex(tile2(34, 40))
    world.blocker[obstacle] = TreeBlocker
    doAssert issue(goal, fixedVec2(0.25'fx, 0.15'fx))
    doAssert world.pathQueues[0].len == 1
    world.blocker[obstacle] = NoEntity
    doAssert issue(goal, newOffset)
    doAssert world.pathQueues[0].len == 0 and runner.path == route
    doAssert runner.pathIndex == waypoint and runner.routeWaypoint(route.high) == destination

    for i in 0 ..< 20:
      let offset = if i mod 2 == 0: oldOffset else: newOffset
      doAssert issue(goal, offset)
      world.tickWorld(nil)
    for _ in 0 ..< 720:
      world.tickWorld(nil)
    doAssert pathSearches == searches
    doAssert length(runner.body.pos - destination) <= 0.001'fx

block unsafeFinalApproachStillRepaths:
  let
    world = trafficFixture(0, "open").world
    runner = world.addMover(0, 25, 40)
    goal = tile2(42, 40)
  doAssert world.applyMove(0, runner.id, goal.x, goal.y)
  world.tickWorld(nil)
  doAssert runner.pathIndex == runner.path.high.int32
  world.blocker[world.map.tileIndex(tile2(34, 40))] = TreeBlocker
  doAssert world.applyMove(0, runner.id, goal.x, goal.y, fixedVec2(0.2'fx, 0.1'fx))
  doAssert world.pathQueues[0].len == 1
  let searches = pathSearches
  world.tickWorld(nil)
  doAssert pathSearches == searches + 1

block incompleteRouteCannotBeRetargeted:
  let
    world = trafficFixture(0, "open").world
    runner = world.addMover(0, 25, 40)
    goal = tile2(42, 40)
  for y in 0'i32 ..< world.map.side:
    world.blocker[world.map.tileIndex(tile2(34, y))] = TreeBlocker
  doAssert world.applyMove(0, runner.id, goal.x, goal.y)
  world.tickWorld(nil)
  doAssert runner.pathGoal == goal and runner.path[^1] != goal
  doAssert world.applyMove(0, runner.id, goal.x, goal.y, fixedVec2(0.2'fx, 0.1'fx))
  doAssert world.pathQueues[0].len == 1

block repeatedAttackMoveAndStoppedRequests:
  let
    world = trafficFixture(0, "open").world
    mover = world.addMover(0, 18, 40)
  for y in 8'i32 .. 8'i32 + SearchesPerSeat:
    let cancelled = world.addMover(0, 10, y)
    doAssert world.applyMove(0, cancelled.id, 17, y)
    doAssert world.applyCancel(0, cancelled.id)
  doAssert world.applyAttackMove(0, mover.id, 34, 40)
  world.tickWorld(nil)
  doAssert mover.pathGoal == tile2(34, 40)
  doAssert world.pathQueues[0].len == 0
  let original = Game(world: world).stateHash()
  doAssert world.applyAttackMove(0, mover.id, 34, 40)
  doAssert Game(world: world).stateHash() == original
  doAssert world.applyCancel(0, mover.id)
  doAssert mover.path.len == 0 and not mover.hasGoal

echo "Independent 10-search player budgets, opponent spam, and route replacement passed"
