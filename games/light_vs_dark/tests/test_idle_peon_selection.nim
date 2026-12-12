## Idle-worker cycling selects owned available peons without changing the world.
import trafficfixture, constructionfixture
import ../[replays, shortcuts, unitselection]

block stableCycleAndReadOnlySelection:
  let
    w = trafficFixture(0, "open").world
    first = w.spawnUnit(0, PeonUnit, tile2(30, 30))
    foreign = w.spawnUnit(1, PeonUnit, tile2(31, 30))
    soldier = w.spawnUnit(0, SoldierUnit, tile2(32, 30))
    second = w.spawnUnit(0, PeonUnit, tile2(33, 30))
    last = w.spawnUnit(0, PeonUnit, tile2(34, 30))
  w.units[w.unitIndex(last)].carryWood = 17
  let before = Game(world: w).stateHash()
  doAssert w.nextIdlePeon(0, NoEntity) == first
  doAssert w.nextIdlePeon(0, first) == second
  doAssert w.nextIdlePeon(0, second) == last
  doAssert w.nextIdlePeon(0, last) == first
  doAssert w.nextIdlePeon(0, soldier) == second
  doAssert w.nextIdlePeon(1, NoEntity) == foreign
  doAssert w.nextIdlePeon(0, FirstBuildingId) == first
  for i in 0 ..< 20:
    discard w.nextIdlePeon(0, first)
  doAssert Game(world: w).stateHash() == before,
    "Cycling selection must not issue orders or change simulation state"
  w.units[w.unitIndex(second)].hp = 0
  doAssert w.nextIdlePeon(0, first) == last

echo "Idle peons cycle in stable order, wrap and preserve simulation state"

block busyAndQueuedPeonsAreExcluded:
  for state in [UnitMoving, UnitChasing, UnitBuilding, UnitToBuild,
      UnitToTree, UnitChopping, UnitToMine, UnitInMine, UnitToDropWood,
      UnitDepositWood, UnitDying]:
    let
      w = trafficFixture(0, "open").world
      id = w.spawnUnit(0, PeonUnit, tile2(30, 30))
    w.units[w.unitIndex(id)].state = state
    doAssert w.nextIdlePeon(0, NoEntity) == NoEntity
  let
    w = trafficFixture(0, "open").world
    id = w.spawnUnit(0, PeonUnit, tile2(30, 30))
    unit = w.units[w.unitIndex(id)]
  unit.hasGoal = true
  doAssert w.nextIdlePeon(0, NoEntity) == NoEntity
  unit.hasGoal = false
  unit.orderQueue = @[UnitOrder(kind: ActionMove, first: 35, second: 30)]
  doAssert w.nextIdlePeon(0, NoEntity) == NoEntity,
    "An idle transition before a queued order is not an available worker"
  unit.orderQueue.setLen(0)
  doAssert w.nextIdlePeon(0, id) == id
  unit.hp = 0
  doAssert w.nextIdlePeon(0, NoEntity) == NoEntity

block invalidScopesAndEmptySelection:
  let w = trafficFixture(0, "open").world
  doAssert World(nil).nextIdlePeon(0, NoEntity) == NoEntity
  doAssert w.nextIdlePeon(0, NoEntity) == NoEntity
  discard w.spawnUnit(0, PeonUnit, tile2(30, 30))
  doAssert w.nextIdlePeon(-1, NoEntity) == NoEntity
  doAssert w.nextIdlePeon(w.players.len.int32, NoEntity) == NoEntity

echo "Busy, dead, queued and out-of-scope workers are excluded"

block townHallCycle:
  let
    w = trafficFixture(0, "open").world
    first = w.nextTownHall(0, NoEntity)
    worker = w.spawnUnit(0, PeonUnit, tile2(29, 30))
  w.players[0].gold = 20000
  w.players[0].wood = 20000
  var halls = @[first]
  for (x, y) in [(30'i32, 30'i32), (40'i32, 30'i32)]:
    doAssert w.applyBuild(0, worker, TownHallBuilding.ord.int32, x, y)
    halls.add w.awaitFoundation(0, TownHallBuilding, x, y)
    doAssert w.applyCancel(0, worker)
  let before = Game(world: w).stateHash()
  var state: ShortcutState
  var primary = worker
  for expected in halls & @[first]:
    let matched = state.pressShortcut(DefaultShortcuts, 'H', 0,
      actions = w.contextualActions(0, [primary]) + {TownHallCycleShortcut})
    doAssert matched.action == TownHallCycleShortcut.ord
    primary = w.nextTownHall(0, primary)
    doAssert primary == expected
    doAssert state.pressShortcut(DefaultShortcuts, 'H', 0).action == -1
    state.releaseShortcut('H')
  doAssert w.nextTownHall(1, first) notin halls
  doAssert w.nextTownHall(-1, NoEntity) == NoEntity
  doAssert Game(world: w).stateHash() == before
  w.damageEntity(halls[1], w.buildings[w.buildingIndex(halls[1])].hp)
  doAssert w.nextTownHall(0, first) == halls[2]

echo "Town Hall hotkey wraps, skips destroyed Halls and preserves simulation state"
