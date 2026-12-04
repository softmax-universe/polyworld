## Repeated BASIC orders must preserve movement and each player's path budget.
import trafficfixture
import ../bots

proc addMover(world: World, owner, x, y: int32): Unit =
  ## Places a worker without automatic combat pursuit.
  let id = world.spawnUnit(owner, PeonUnit, tile2(x, y))
  world.units[world.unitIndex(id)]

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
    Steps = (UnitsPerSeat + PathBudgetPerPlayerTick - 1) div
      PathBudgetPerPlayerTick
  var
    starts: seq[FixedVec2]
    sources: array[6, string]
  for player in 0'i32 ..< sources.len.int32:
    let x = 9 + player * 11
    for y in 8'i32 ..< 8'i32 + UnitsPerSeat:
      let unit = world.addMover(player, x, y)
      starts.add unit.body.pos
      sources[player].add "ok = moveUnit(" & $unit.id & ", " & $(x + 7) &
        ".5, " & $y & ".5)\n"
  let peer = newGame(map, 1000, teams)
  peer.world = world.clone()
  game.loadBots(sources)
  peer.loadBots(sources)
  for step in 1 .. Steps + 1:
    let previousSearches = pathSearches
    world.tickWorld(proc(w: World) = game.runBotDecisions())
    let served = min(PathBudgetPerPlayerTick,
      max(0, UnitsPerSeat - (step - 1) * PathBudgetPerPlayerTick))
    doAssert pathSearches - previousSearches == sources.len * served
    for player in 0 ..< sources.len:
      let waiting = max(0, UnitsPerSeat - step * PathBudgetPerPlayerTick)
      doAssert world.pathQueues[player].len == waiting
      let first = player * UnitsPerSeat
      for i in first ..< first + UnitsPerSeat - waiting:
        doAssert world.units[i].body.pos.x > starts[i].x
    peer.world.tickWorld(proc(w: World) = peer.runBotDecisions())
    doAssert peer.stateHash() == game.stateHash()
  for brain in game.brains:
    doAssert not brain.failed, brain.lastError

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
  for y in 8'i32 .. 13'i32:
    let filler = world.addMover(0, 9, y)
    doAssert world.applyMove(0, filler.id, 16, y)
  doAssert world.applyMove(0, runner.id, 25, 56)
  doAssert world.applyMove(0, runner.id, 24, 55)
  doAssert world.pathQueues[0].len == 7
  doAssert world.pathQueues[0][^1] ==
    PathRequest(unitId: runner.id, goal: tile2(24, 55))
  doAssert runner.routeWaypoint(runner.path.high) == oldWaypoint
  world.tickWorld(nil)
  doAssert runner.pathGoal == oldGoal and runner.body.pos.x > oldPosition.x
  world.tickWorld(nil)
  doAssert runner.pathGoal == tile2(24, 55)
  doAssert world.pathQueues[0].len == 0

block repeatedAttackMoveAndStoppedRequests:
  let
    world = trafficFixture(0, "open").world
    mover = world.addMover(0, 18, 40)
  for y in 8'i32 .. 13'i32:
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

echo "Per-player path budgets, BASIC move spam, and route replacement passed"
