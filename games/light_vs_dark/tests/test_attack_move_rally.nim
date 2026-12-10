## Attack-move rally points work on built, under-construction, and ghost producers.
import trafficfixture, ../[attackorders, controls, multiplayer, ordermarkers, replays]

proc fixture(): tuple[game: Game, world: World, worker: int32] =
  let w = trafficFixture(0, "open").world
  w.players[0].gold = 10000
  w.players[0].wood = 10000
  w.players[0].foodUsed = 0
  let worker = w.spawnUnit(0, PeonUnit, tile2(10, 10))
  let game = Game(world: w)
  (game, w, worker)

proc nextTrained(w: World): Unit =
  let before = w.units.len
  for tick in 0 ..< TickRate * 30:
    w.tickWorld(nil)
    if w.units.len > before:
      return w.units[^1]
  doAssert false, "The queued unit must finish training"

proc planBuildId(w: World, workerId, x, y: int32): int32 =
  for order in w.units[w.unitIndex(workerId)].plannedBuilds:
    if order.second == x and order.third == y:
      return order.buildId
  doAssert false, "Missing production blueprint"

block ghostFoundationAndBuiltBarracksAttackMoveRally:
  clearPlayerCommands()
  let (game, w, worker) = fixture()
  let rallyTile = tile2(28, 12)

  # Ghost Barracks blueprint (worker walks from (10,10) to build at (14,12)).
  doAssert w.applyBuild(0, worker, BarracksBuilding.ord.int32, 14, 12)
  let ghostId = w.planBuildId(worker, 14, 12)
  doAssert ghostId.isPlayerBuildingId and w.buildingIndex(ghostId) < 0

  # Non-producer building does not arm attack-move.
  doAssert w.applyBuild(0, worker, FarmBuilding.ord.int32, 14, 16, append = true)
  let farmGhostId = w.planBuildId(worker, 14, 16)
  doAssert not w.armSelectedAttackMove(0, [farmGhostId])
  doAssert not attackMoveArmed

  # Ghost Barracks arms attack-move and sets a red AttackTrail rally.
  doAssert w.armSelectedAttackMove(0, [ghostId])
  doAssert attackMoveArmed
  doAssert w.queueArmedAttackMove(0, [ghostId], rallyTile.x.int32, rallyTile.y.int32)
  doAssert not attackMoveArmed
  game.flushPlayerCommands()

  let ghostSite = w.productionSite(ghostId)
  doAssert ghostSite.hasRally
  doAssert ghostSite.rally == rallyTile
  doAssert ghostSite.rallyKind == RallyAttackMove

  var trailCache: OrderTrailCache
  let ghostTrails = trailCache.selectedOrderTrails(w, [ghostId], 0)
  doAssert ghostTrails.len > 0
  doAssert ghostTrails[0].kind == AttackTrail

  # Wait for foundation to be laid and confirm RallyAttackMove survives promotion.
  var underConstruction = false
  for tick in 0 ..< TickRate * 15:
    w.tickWorld(nil)
    let idx = w.buildingIndex(ghostId)
    if idx >= 0 and w.buildings[idx].state == BuildingUnderConstruction:
      underConstruction = true
      doAssert w.buildings[idx].hasRally
      doAssert w.buildings[idx].rally == rallyTile
      doAssert w.buildings[idx].rallyKind == RallyAttackMove
      # Re-arming and updating the rally while under construction also works.
      let updatedRally = tile2(30, 12)
      doAssert w.armSelectedAttackMove(0, [ghostId])
      doAssert w.queueArmedAttackMove(0, [ghostId],
        updatedRally.x.int32, updatedRally.y.int32)
      game.flushPlayerCommands()
      doAssert w.buildings[idx].rally == updatedRally
      doAssert w.buildings[idx].rallyKind == RallyAttackMove
      break
  doAssert underConstruction

  # Finish construction and train a Soldier.
  var completed = false
  for tick in 0 ..< BuildingTable[BarracksBuilding].buildTicks + TickRate * 10:
    w.tickWorld(nil)
    let idx = w.buildingIndex(ghostId)
    if idx >= 0 and w.buildings[idx].state == BuildingComplete:
      completed = true
      break
  doAssert completed

  # Re-arming on a completed Barracks also works and keeps AttackTrail.
  let finalRally = tile2(32, 12)
  doAssert w.armSelectedAttackMove(0, [ghostId])
  doAssert w.queueArmedAttackMove(0, [ghostId], finalRally.x.int32, finalRally.y.int32)
  game.flushPlayerCommands()
  let builtSite = w.productionSite(ghostId)
  doAssert builtSite.hasRally
  doAssert builtSite.rally == finalRally
  doAssert builtSite.rallyKind == RallyAttackMove

  let builtTrails = trailCache.selectedOrderTrails(w, [ghostId], 0)
  doAssert builtTrails.len > 0
  doAssert builtTrails[0].kind == AttackTrail

  # Place an enemy soldier along the rally path so an attack-move engages it.
  let enemy = w.spawnUnit(1, SoldierUnit, tile2(22, 12))
  let enemyStartHp = w.units[w.unitIndex(enemy)].hp
  doAssert w.applyTrain(0, ghostId, SoldierUnit.ord.int32)
  let soldier = w.nextTrained()
  doAssert soldier.kind == SoldierUnit
  doAssert soldier.state == UnitMoving
  doAssert soldier.attackMove
  doAssert soldier.attackMoveGoal == finalRally

  var engaged = false
  for tick in 0 ..< TickRate * 20:
    w.tickWorld(nil)
    let enemyIdx = w.unitIndex(enemy)
    if enemyIdx < 0 or w.units[enemyIdx].hp < enemyStartHp:
      engaged = true
      break
  doAssert engaged, "Soldier spawned from an attack-move rally must engage enemies on the way"

block regularRallyUsesGoldTrailAndMoveOrder:
  clearPlayerCommands()
  let (game, w, worker) = fixture()
  doAssert w.applyBuild(0, worker, BarracksBuilding.ord.int32, 14, 12)
  let barracksId = w.planBuildId(worker, 14, 12)
  let rallyTile = tile2(28, 12)
  doAssert w.queueSelectedRally(0, [barracksId], rallyTile.x.int32, rallyTile.y.int32)
  game.flushPlayerCommands()
  let site = w.productionSite(barracksId)
  doAssert site.hasRally
  doAssert site.rallyKind == RallyMove
  var trailCache: OrderTrailCache
  let trails = trailCache.selectedOrderTrails(w, [barracksId], 0)
  doAssert trails.len > 0
  doAssert trails[0].kind == RallyTrail

block replayRoundTripPreservesAttackMoveRally:
  let setup = Setup(
    gridTiles: 48,
    mapHash: 1'u64,
    contentHash: 1'u64,
    tickRate: TickRate.uint16,
    maximumTicks: (TickRate * 20).uint32,
    decisionTicks: DecisionTicks.uint16,
    players: @[
      ReplayPlayerSetup(id: 0, startX: 4, startY: 4),
      ReplayPlayerSetup(id: 1, startX: 40, startY: 40)
    ]
  )
  let (game, w, worker) = fixture()
  let w2 = w.clone()
  w.tickWorld(nil)
  w2.tickWorld(nil)
  game.recorder = initReplayRecorder(setup)
  doAssert game.applyBuild(0, worker, BarracksBuilding.ord.int32, 14, 12)
  let barracksId = w.planBuildId(worker, 14, 12)
  doAssert game.applySetRally(0, barracksId, 28, 12, attackMove = true)

  game.recorder.recordHash(game.stateHash())
  let raw = encodeReplay(game.recorder.data)
  let parsed = decodeReplay(raw)
  doAssert parsed.actions.len == 2
  doAssert parsed.actions[1].kind == ActionSetRally
  doAssert parsed.actions[1].append

  for action in parsed.actions:
    doAssert w2.applyReplayAction(decodeSubmission(action.encodeSubmission()))
  let site2 = w2.productionSite(barracksId)
  doAssert site2.hasRally
  doAssert site2.rally == tile2(28, 12)
  doAssert site2.rallyKind == RallyAttackMove
  doAssert Game(world: w).stateHash() == Game(world: w2).stateHash()

echo "Attack-move rally tests passed"
