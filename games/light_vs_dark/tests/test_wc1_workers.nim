import constructionfixture
import polyworld/tapes, trafficfixture,
  ../[multiplayer, passiveresearch, replays]

proc run(world: World, ticks: int32) =
  ## Advances the normal simulation without bots or graphics.
  for tick in 0 ..< ticks:
    world.tickWorld(nil)

proc repairFixture(): tuple[world: World, worker: Unit, building: int32] =
  ## Starts the worker next to a damaged completed farm.
  let world = trafficFixture(0, "open").world
  world.players[0].gold = 10000
  world.players[0].wood = 10000
  let
    id = world.spawnUnit(0, PeonUnit, tile2(21, 20))
    farm = world.addFixtureBuilding(0, FarmBuilding, 22, 20)
    index = world.buildingIndex(farm)
  world.buildings[index].hp = world.buildings[index].maxHp - 17
  result = (world, world.units[world.unitIndex(id)], index)
  world.rebuildVision()

block workerStatsAndCargoSpeed:
  var levels: array[ResearchKind, int32]
  levels[RunedPlating] = MaxResearchLevel
  levels[TemperedEdges] = MaxResearchLevel
  for player in 0'i32 .. 1'i32:
    let stats = passiveUnitStats(player, PeonUnit, levels)
    doAssert stats.hp == 40
    doAssert stats.sightTiles == unitOf(player, ArcherUnit).sightTiles
    doAssert stats.armorTenths == 40
    doAssert stats.basicTenths == 15 and stats.piercingTenths == 15
    doAssert stats.attackDamageTenths(0) == 30
    doAssert stats.attackDamageTenths(10) == 20
    doAssert stats.attackDamageTenths(20) == 15
    doAssert stats.cooldownTicks == 36 and stats.rangeTiles == 1
    doAssert stats.gold == 400 and stats.wood == 0
    let
      empty = passiveMoveSpeed(player, PeonUnit, levels)
      loaded = passiveMoveSpeed(player, PeonUnit, levels, carrying = true)
    doAssert abs(empty * fixed(TickRate) - 1.224'fx * 1.2'fx) < 0.001'fx
    doAssert abs(loaded * fixed(TickRate) - 1.046'fx * 1.2'fx) < 0.001'fx

  for gold in [false, true]:
    let
      emptyWorld = trafficFixture(0, "open").world
      loadedWorld = trafficFixture(0, "open").world
      emptyId = emptyWorld.spawnUnit(0, PeonUnit, tile2(20, 20))
      loadedId = loadedWorld.spawnUnit(0, PeonUnit, tile2(20, 20))
      empty = emptyWorld.units[emptyWorld.unitIndex(emptyId)]
      loaded = loadedWorld.units[loadedWorld.unitIndex(loadedId)]
      start = empty.body.pos
    if gold:
      loaded.carryGold = 100
    else:
      loaded.carryWood = 100
    doAssert emptyWorld.applyMove(0, emptyId, 50, 20)
    doAssert loadedWorld.applyMove(0, loadedId, 50, 20)
    emptyWorld.run(TickRate * 2)
    loadedWorld.run(TickRate * 2)
    doAssert length(empty.body.pos - start) >
      length(loaded.body.pos - start) + 0.3'fx,
      "Both gold and wood cargo must slow actual worker movement"

block workersFightOnlyWhenOrdered:
  for player in 0'i32 .. 1'i32:
    let world = trafficFixture(0, "open").world
    world.diplomacy.pairs[world.diplomacy.pairIndex(0, 1)].state = AtWar
    let
      workerId = world.spawnUnit(player, PeonUnit, tile2(40, 40))
      enemyId = world.spawnUnit(1 - player, SoldierUnit, tile2(41, 40))
      worker = world.units[world.unitIndex(workerId)]
      enemy = world.units[world.unitIndex(enemyId)]
    enemy.holdPosition = true
    worker.carryWood = 100
    world.rebuildVision()
    world.run(TickRate)
    doAssert worker.state == UnitIdle and enemy.hp == 60,
      "Idle workers must not automatically start fights"
    let action = ReplayAction(playerId: player, kind: ActionAttack,
      entityId: workerId, first: enemyId)
    doAssert world.applyReplayAction(decodeSubmission(encodeSubmission(action)))
    world.run(attackWindupTicks(PeonUnit))
    doAssert enemy.hp == 60, "An unfinished worker attack must do no damage"
    world.tickWorld(nil)
    let afterFirstHit = enemy.hp
    doAssert 60 - afterFirstHit in 1 .. 2, "1.5 piercing damage rounds to 1 or 2 HP"
    doAssert worker.state == UnitAttacking
    world.damageEntity(workerId, 1, 1 - player, enemy.tile)
    doAssert worker.state == UnitAttacking and worker.targetId == enemyId,
      "A worker explicitly ordered to fight must not flee on the first hit"
    let snapshot = world.clone()
    for tick in 1 .. 36:
      world.tickWorld(nil)
      snapshot.tickWorld(nil)
      doAssert Game(world: world).stateHash() ==
        Game(world: snapshot).stateHash()
      if tick < 36:
        doAssert enemy.hp == afterFirstHit
      else:
        doAssert afterFirstHit - enemy.hp in 1 .. 2
    doAssert worker.carryWood == 100

block queuedWorkerAttackMoveFindsTargets:
  let world = trafficFixture(0, "open").world
  world.diplomacy.pairs[world.diplomacy.pairIndex(0, 1)].state = AtWar
  let
    workerId = world.spawnUnit(0, PeonUnit, tile2(40, 40))
    enemyId = world.spawnUnit(1, SoldierUnit, tile2(41, 40))
    worker = world.units[world.unitIndex(workerId)]
    enemy = world.units[world.unitIndex(enemyId)]
  enemy.holdPosition = true
  worker.carryGold = 100
  world.rebuildVision()
  doAssert world.applyMove(0, workerId, 40, 40)
  let action = ReplayAction(playerId: 0, kind: ActionAttackMove,
    entityId: workerId, first: 45, second: 40, append: true)
  doAssert world.applyReplayAction(decodeSubmission(encodeSubmission(action)))
  for tick in 0 ..< TickRate * 2:
    world.tickWorld(nil)
    if enemy.hp < 60: break
  doAssert enemy.hp < 60 and worker.attackMove
  doAssert worker.carryGold == 100

block attackedWorkersFleeAndKeepTheirCargo:
  for player in 0'i32 .. 1'i32:
    let world = trafficFixture(0, "open").world
    world.diplomacy.pairs[world.diplomacy.pairIndex(0, 1)].state = AtWar
    let
      workerId = world.spawnUnit(player, PeonUnit, tile2(40, 40))
      worker = world.units[world.unitIndex(workerId)]
      attackerTile = tile2(39, 40)
      start = worker.body.pos
    worker.carryGold = 100
    doAssert world.applyMove(player, workerId, 30, 40)
    doAssert world.applyMove(player, workerId, 30, 30, append = true)
    world.damageEntity(workerId, 1, 1 - player, attackerTile)
    doAssert worker.hp == 39
    doAssert worker.state notin {UnitAttacking, UnitChasing}
    doAssert worker.orderQueue.len == 0
    doAssert worker.carryGold == 100
    let snapshot = world.clone()
    for tick in 0 ..< TickRate * 2:
      world.tickWorld(nil)
      snapshot.tickWorld(nil)
      doAssert Game(world: world).stateHash() ==
        Game(world: snapshot).stateHash()
    doAssert worker.body.pos.x > start.x,
      "A worker hit from the west must retreat east on open ground"
    doAssert worker.carryGold == 100

block repairsPayPerPulseClampHealthAndContinueTheQueue:
  let
    fixture = repairFixture()
    world = fixture.world
    worker = fixture.worker
    index = fixture.building
    initialGold = world.players[0].gold
    initialWood = world.players[0].wood
    buildingId = world.buildings[index].id
  doAssert world.applyMove(0, worker.id, 21, 21)
  doAssert world.applyRepair(0, worker.id, buildingId, append = true)
  doAssert world.applyMove(0, worker.id, 18, 20, append = true)
  let snapshot = world.clone()
  for tick in 0 ..< TickRate * 30:
    world.tickWorld(nil)
    snapshot.tickWorld(nil)
    doAssert Game(world: world).stateHash() ==
      Game(world: snapshot).stateHash()
    doAssert world.buildings[index].hp <= world.buildings[index].maxHp
    if worker.state == UnitIdle and worker.tile == tile2(18, 20):
      break
  doAssert world.buildings[index].hp == world.buildings[index].maxHp
  doAssert world.players[0].gold == initialGold - 3
  doAssert world.players[0].wood == initialWood - 3
  doAssert worker.state == UnitIdle and worker.tile == tile2(18, 20)
  doAssert worker.orderQueue.len == 0

block repairStopsWithoutFundsAndCanBeOrderedAgain:
  for missingGold in [false, true]:
    let
      fixture = repairFixture()
      world = fixture.world
      worker = fixture.worker
      index = fixture.building
      initialHp = world.buildings[index].hp
      buildingId = world.buildings[index].id
    world.players[0].gold = if missingGold: 0 else: 10
    world.players[0].wood = if missingGold: 10 else: 0
    discard world.applyRepair(0, worker.id, buildingId)
    world.run(TickRate * 3)
    doAssert world.buildings[index].hp == initialHp
    doAssert world.players[0].gold == (if missingGold: 0 else: 10)
    doAssert world.players[0].wood == (if missingGold: 10 else: 0)
    doAssert worker.state == UnitIdle
    world.players[0].gold = 10
    world.players[0].wood = 10
    doAssert world.applyRepair(0, worker.id, buildingId)
    world.run(TickRate * 10)
    doAssert world.buildings[index].hp == world.buildings[index].maxHp
    doAssert world.players[0].gold == 7
    doAssert world.players[0].wood == 7

block invalidRepairsPreserveExistingOrders:
  let
    fixture = repairFixture()
    world = fixture.world
    worker = fixture.worker
    index = fixture.building
    buildingId = world.buildings[index].id
    soldierId = world.spawnUnit(0, SoldierUnit, tile2(20, 22))
  doAssert world.applyMove(0, worker.id, 18, 20)
  doAssert world.applyMove(0, worker.id, 18, 22, append = true)
  for state in [BuildingComplete, BuildingUnderConstruction, BuildingDying]:
    world.buildings[index].state = state
    world.buildings[index].hp =
      if state == BuildingComplete: world.buildings[index].maxHp else: 1
    let before = Game(world: world).stateHash()
    for append in [false, true]:
      doAssert not world.applyRepair(0, worker.id, buildingId, append)
      doAssert not world.applyRepair(0, soldierId, buildingId, append)
      doAssert not world.applyRepair(1, worker.id, buildingId, append)
      doAssert Game(world: world).stateHash() == before
  world.buildings[index].state = BuildingComplete
  world.buildings[index].hp = world.buildings[index].maxHp - 10
  world.buildings[index].owner = 1
  let before = Game(world: world).stateHash()
  doAssert not world.applyRepair(0, worker.id, buildingId)
  doAssert Game(world: world).stateHash() == before

block repairCommandsSurviveNetworkAndReplayCodecs:
  let game = newGame(generateMap(DefaultSeed), TickRate * 10)
  var setup = Setup(mapSeed: DefaultSeed, tickRate: TickRate.uint16,
    gridTiles: game.world.map.side.uint16,
    decisionTicks: DecisionTicks.uint16,
    maximumTicks: game.maximumTicks.uint32, mapHash: game.world.map.hash,
    contentHash: contentHash())
  for player, origin in game.world.map.hallOrigin:
    setup.players.add ReplayPlayerSetup(id: player.int32,
      startX: origin.x.int32, startY: origin.y.int32)
  game.recorder = initReplayRecorder(setup)
  var hall = NoEntity
  for building in game.world.buildings:
    if building.owner == 0 and building.kind == TownHallBuilding:
      hall = building.id
  doAssert hall != NoEntity
  for append in [false, true]:
    let action = ReplayAction(kind: ActionRepair,
      tick: DecisionTicks.uint32, playerId: 0,
      entityId: game.world.units[0].id, first: hall, append: append)
    let wire = decodeSubmission(encodeSubmission(action))
    doAssert wire.kind == ActionRepair and wire.playerId == 0
    doAssert wire.entityId == action.entityId and wire.first == hall
    doAssert wire.append == append
    action.validateAction(game.recorder.data.header.setup)
    game.recorder.record(action)
  for tick in 1 .. DecisionTicks:
    game.world.tickWorld(nil)
    game.recorder.recordHash(game.stateHash())
  let decoded = decodeReplay(encodeReplay(game.recorder.data))
  doAssert decoded.actions.len == 2
  for index, action in decoded.actions:
    doAssert action.kind == ActionRepair and action.first == hall
    doAssert action.append == (index == 1)

echo "Worker combat, cargo, retreat and repair tests passed"
