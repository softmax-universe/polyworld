## Verifies paused single-player Shift-queue previews, overlap rejection, and replay determinism.
import constructionfixture, trafficfixture, ../[content, controls, maps, ordermarkers, replays, sim]

proc main() =
  clearPlayerCommands()
  let
    fx = trafficFixture(0, "open")
    w = fx.world
  w.players[0].gold = 5000
  w.players[0].wood = 5000

  var hallId = NoEntity
  for b in w.buildings:
    if b.owner == 0 and b.kind == TownHallBuilding:
      hallId = b.id
      break
  doAssert hallId != NoEntity

  let workerId = w.spawnUnit(0, PeonUnit, tile2(22, 22))
  let millId = w.addFixtureBuilding(0, LumberMillBuilding, 16, 22)
  let towerId = w.addFixtureBuilding(0, TowerBuilding, 26, 22)
  doAssert millId != NoEntity and towerId != NoEntity

  let setup = Setup(
    mapSeed: DefaultSeed,
    tickRate: TickRate.uint16,
    gridTiles: w.map.side.uint16,
    decisionTicks: DecisionTicks.uint16,
    maximumTicks: (TickRate * 60).uint32,
    mapHash: w.map.hash,
    contentHash: contentHash(),
    players: @[
      ReplayPlayerSetup(id: 0, startX: w.map.hallOrigin[0].x.int32,
        startY: w.map.hallOrigin[0].y.int32),
      ReplayPlayerSetup(id: 1, startX: w.map.hallOrigin[1].x.int32,
        startY: w.map.hallOrigin[1].y.int32)
    ]
  )
  let
    initialSnapshot = w.clone()
    game = Game(world: w, recorder: initReplayRecorder(setup))
    baselineHash = game.stateHash()

  # 1. Paused Shift-queued ghost buildings appear immediately and block overlap.
  doAssert w.previewWorld().plannedBuildMarkers(0).len == 0
  doAssert w.previewWorld().canOrderBuild(0, workerId, FarmBuilding.ord.int32,
    24, 24, append = true)

  queueBuild(0, workerId, FarmBuilding.ord.int32, 24, 24, append = true)
  doAssert game.stateHash() == baselineHash,
    "Paused preview must not mutate authoritative world state"
  doAssert w.plannedBuildMarkers(0).len == 0
  let firstMarkers = w.previewWorld().plannedBuildMarkers(0)
  doAssert firstMarkers.len == 1 and firstMarkers[0].origin == tile2(24, 24) and
    not firstMarkers[0].paid

  doAssert not w.previewWorld().canOrderBuild(0, workerId, FarmBuilding.ord.int32,
    24, 24, append = true),
    "Exact overlap with a paused Shift-queued ghost building must be rejected"
  doAssert not w.previewWorld().canOrderBuild(0, workerId, FarmBuilding.ord.int32,
    25, 24, append = true),
    "Partial overlap with a paused Shift-queued ghost building must be rejected"
  doAssert w.previewWorld().canOrderBuild(0, workerId, FarmBuilding.ord.int32,
    26, 24, append = true),
    "Adjacent non-overlapping tile must remain valid"

  queueBuild(0, workerId, FarmBuilding.ord.int32, 26, 24, append = true)
  doAssert w.previewWorld().plannedBuildMarkers(0).len == 2

  # 2. Paused Shift-queued unit training, untrain, research, tower upgrade, and move orders.
  queueTrain(0, hallId, PeonUnit.ord.int32, deferred = true)
  let previewHall = w.previewWorld().productionSite(hallId)
  doAssert previewHall.queueLength == 1 and
    previewHall.queueFunding[0] == TrainingWaiting
  doAssert w.productionSite(hallId).queueLength == 0

  # Undo pending train while paused updates preview immediately.
  doAssert queueSelectedUntrain(w, 0, [hallId], PeonUnit)
  doAssert w.previewWorld().productionSite(hallId).queueLength == 0
  queueTrain(0, hallId, PeonUnit.ord.int32, deferred = true)
  doAssert w.previewWorld().productionSite(hallId).queueLength == 1

  queueResearch(0, millId, KeenflightArrows, deferred = true)
  let previewMill = w.previewWorld().productionSite(millId)
  doAssert previewMill.researchQueue.len == 1 and
    previewMill.researchQueue[0].kind == KeenflightArrows

  queueUpgradeTower(0, towerId, GuardTowerUpgrade.ord.int32, deferred = true)
  let previewTower = w.previewWorld().productionSite(towerId)
  doAssert previewTower.towerUpgradeTarget == GuardTowerUpgrade and
    previewTower.towerUpgradeTicks == 0

  queueMove(0, workerId, 28, 28, append = true)
  let markers = w.previewWorld().selectedOrderMarkers([workerId], 0)
  doAssert markers.len > 0

  doAssert game.stateHash() == baselineHash,
    "All paused preview queries must leave authoritative world untouched"

  # 3. Unpausing flushes commands cleanly and replays deterministically with 0 hash mismatches.
  proc liveDecide(world: World) =
    game.flushPlayerCommands()

  for tick in 1 .. 12:
    game.world.tickWorld(liveDecide)
    game.recorder.recordHash(game.stateHash())
    if tick == 1:
      doAssert game.world.plannedBuildMarkers(0).len == 2
      doAssert game.world.productionSite(towerId).towerUpgradeTarget == GuardTowerUpgrade

  doAssert game.recorder.data.actions.len >= 5

  let
    replayWorld = initialSnapshot.clone()
    replayGame = Game(world: replayWorld)
  var player = ReplayPlayer(data: game.recorder.data)
  proc replayDecide(world: World) =
    var action: ReplayAction
    while player.takeActionAt(uint32(world.tick), action):
      discard world.applyReplayAction(action)

  for _ in 0 ..< 12:
    replayWorld.tickWorld(replayDecide)
    let tickIdx = int(replayWorld.tick) - 1
    doAssert game.recorder.data.hashes[tickIdx] == replayGame.stateHash(),
      "Paused Shift-queue replay hash mismatch at tick " & $replayWorld.tick

  doAssert replayGame.stateHash() == game.stateHash()
  echo "Paused Shift-queue preview, overlap rejection, and replay determinism passed"

main()
