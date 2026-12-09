## Planned construction stays visible to its owner until a foundation exists.
import trafficfixture
import ../[ordermarkers, replays]

proc worker(world: World, owner = 0'i32, x = 30'i32, y = 30'i32): Unit =
  ## Spawns one worker in the open fixture.
  let id = world.spawnUnit(owner, PeonUnit, tile2(x, y))
  world.units[world.unitIndex(id)]

proc plan(x, y: int32, kind = FarmBuilding): UnitOrder =
  ## Encodes a future building's type and footprint origin.
  UnitOrder(kind: ActionBuild, first: kind.ord.int32, second: x, third: y)

proc ghost(x, y: int32, kind = FarmBuilding, owner = 0'i32,
    paid = false): BuildMarker =
  ## Builds an expected marker for a worker's planned construction site.
  BuildMarker(owner: owner, kind: kind, origin: tile2(x, y), paid: paid)

block ownerAndSpectatorScope:
  let
    world = trafficFixture(0, "open").world
    first = world.worker()
    second = world.worker(x = 30, y = 33)
    enemy = world.worker(owner = 1, x = 30, y = 36)
  first.orderQueue = @[plan(34, 30), plan(38, 30, LumberMillBuilding)]
  second.orderQueue = @[plan(34, 30), plan(34, 34)]
  enemy.orderQueue = @[plan(34, 30)]
  let
    friendly = @[ghost(34, 30), ghost(38, 30, LumberMillBuilding), ghost(34, 34)]
    opposing = @[ghost(34, 30, owner = 1)]
    before = Game(world: world).stateHash()
  doAssert world.plannedBuildMarkers(0) == friendly
  doAssert world.plannedBuildMarkers(1) == opposing
  doAssert world.plannedBuildMarkers(-1) == friendly & opposing
  doAssert World(nil).plannedBuildMarkers(0).len == 0
  doAssert Game(world: world).stateHash() == before
echo "Build plans show once per owner, independently of selection"

block sharedVisionPlans:
  let
    world = newWorld(openTrafficMap(3), 100000,
      DiplomacySettings(teams: @[0'i32, 0, 1]))
    first = world.worker()
    ally = world.worker(owner = 1, x = 30, y = 33)
    enemy = world.worker(owner = 2, x = 30, y = 36)
    alliedPlans = @[ghost(34, 30, paid = true), ghost(38, 30, owner = 1)]
    enemyPlans = @[ghost(42, 30, owner = 2, paid = true)]
  doAssert world.applyBuild(0, first.id, FarmBuilding.ord.int32, 34, 30)
  doAssert world.applyBuild(1, ally.id, FarmBuilding.ord.int32, 38, 30, append = true)
  doAssert world.applyBuild(2, enemy.id, FarmBuilding.ord.int32, 42, 30)
  doAssert world.plannedBuildMarkers(0) == alliedPlans
  doAssert world.plannedBuildMarkers(1) == alliedPlans
  doAssert world.plannedBuildMarkers(2) == enemyPlans
  doAssert world.plannedBuildMarkers(-1) == alliedPlans & enemyPlans
  doAssert not world.canQueueBuild(0, first.id, FarmBuilding.ord.int32, 38, 30)
  doAssert world.canQueueBuild(2, enemy.id, FarmBuilding.ord.int32, 38, 30)
echo "Shared-vision teammates see each other's plans and respect the planned footprints"

block malformedPlansAndUnavailableWorkers:
  let
    world = trafficFixture(0, "open").world
    unit = world.worker()
    side = world.map.side
  unit.orderQueue = @[
    plan(34, 30), plan(34, 30),
    plan(34, 30, LumberMillBuilding),
    plan(-1, 30), plan(34, -1), plan(side, 30), plan(34, side),
    plan(side - 1, 30), plan(34, side - 1),
    plan(high(int32), 30), plan(34, high(int32)),
    plan(34, 30, GoldMineBuilding),
    UnitOrder(kind: ActionBuild, first: -1, second: 34, third: 30),
    UnitOrder(kind: ActionBuild, first: high(int32), second: 34, third: 30),
    UnitOrder(kind: ActionBuild, first: FarmBuilding.ord.int32,
      second: 34, third: 30, offset: fixedVec2(FixedHalf, FixedZero)),
    UnitOrder(kind: ActionMove, first: 34, second: 30),
    UnitOrder(kind: ActionHarvest, first: 34, second: 30)]
  doAssert world.plannedBuildMarkers(0) ==
    @[ghost(34, 30), ghost(34, 30, LumberMillBuilding)]
  unit.state = UnitInMine
  doAssert world.plannedBuildMarkers(0) ==
    @[ghost(34, 30), ghost(34, 30, LumberMillBuilding)]
  unit.state = UnitDying
  doAssert world.plannedBuildMarkers(0).len == 0
  unit.state = UnitIdle
  unit.hp = 0
  doAssert world.plannedBuildMarkers(0).len == 0
  unit.hp = 100
  unit.kind = SoldierUnit
  doAssert world.plannedBuildMarkers(0).len == 0
echo "Invalid footprints and unavailable or non-peon workers have no ghosts"

block buildQueueLifecycle:
  let
    world = trafficFixture(0, "open").world
    unit = world.worker()
    buildingsBefore = world.buildings.len
  world.players[0].gold = 0
  world.players[0].wood = 0
  doAssert world.applyBuild(0, unit.id, FarmBuilding.ord.int32, 34, 30,
    append = true)
  doAssert world.applyBuild(0, unit.id, FarmBuilding.ord.int32, 38, 30,
    append = true)
  doAssert world.buildings.len == buildingsBefore
  doAssert world.plannedBuildMarkers(0) ==
    @[ghost(34, 30), ghost(38, 30)]
  for tick in 0 ..< TickRate * 10:
    world.tickWorld(nil)
    doAssert world.plannedBuildMarkers(0) == @[ghost(34, 30), ghost(38, 30)]
  doAssert unit.tile != tile2(30, 30)
  doAssert world.buildings.len == buildingsBefore
  world.players[0].gold = 10000
  world.players[0].wood = 10000

  var firstActivated, secondActivated, completed = false
  for tick in 0 ..< TickRate * 120:
    world.tickWorld(nil)
    let markers = world.plannedBuildMarkers(0)
    if world.buildings.len == buildingsBefore + 1:
      doAssert markers == @[ghost(38, 30)]
      firstActivated = true
    elif world.buildings.len == buildingsBefore + 2:
      doAssert markers.len == 0
      secondActivated = true
    if secondActivated and unit.state == UnitIdle:
      completed = true
      break
  doAssert firstActivated and secondActivated and completed
  doAssert world.plannedBuildMarkers(0).len == 0
  doAssert world.applyBuild(0, unit.id, FarmBuilding.ord.int32, 42, 30,
    append = true)
  doAssert world.plannedBuildMarkers(0) == @[ghost(42, 30)]
  doAssert world.applyCancel(0, unit.id)
  doAssert world.plannedBuildMarkers(0).len == 0
  doAssert world.applyBuild(0, unit.id, FarmBuilding.ord.int32, 42, 30,
    append = true)
  doAssert world.applyMove(0, unit.id, 45, 30)
  doAssert world.plannedBuildMarkers(0).len == 0
echo "Build ghosts disappear as sites activate, finish, cancel or are replaced"

block resumingAnExistingFoundation:
  let
    world = trafficFixture(0, "open").world
    first = world.worker()
    second = world.worker(x = 35, y = 35)
  world.players[0].gold = 10000
  world.players[0].wood = 10000
  doAssert world.applyBuild(0, first.id, FarmBuilding.ord.int32, 31, 30)
  for tick in 0 ..< TickRate:
    if world.blocker[world.map.tileIndex(31, 30)].isBuildingId: break
    world.tickWorld(nil)
  doAssert world.blocker[world.map.tileIndex(31, 30)].isBuildingId
  doAssert world.applyCancel(0, first.id)
  doAssert world.applyBuild(0, second.id, FarmBuilding.ord.int32, 31, 30, append = true)
  doAssert world.plannedBuildMarkers(0).len == 0
echo "Queued resume orders keep the existing foundation visible without an extra ghost"
