## Real BASIC commands share the human validators, queues, and replay path.
import std/strformat
import bassy
import constructionfixture, trafficfixture, ../[bots, mappings, replays]

const Duration = TickRate * 120

proc fixture(): tuple[game: Game, worker: Unit, hall, enemyHall: int32] =
  ## Creates a funded match with one owned worker and real registered depots.
  let world = trafficFixture(0, "open").world
  result.game = newGame(world.map, Duration)
  result.game.world = world
  world.players[0].gold = 20000
  world.players[0].wood = 20000
  world.players[0].foodUsed = 0
  let id = world.spawnUnit(0, PeonUnit, tile2(20, 20))
  result.worker = world.units[world.unitIndex(id)]
  for building in world.buildings:
    if building.kind == TownHallBuilding:
      if building.owner == 0: result.hall = building.id
      else: result.enemyHall = building.id

proc execute(game: Game, source: string, flush = true): seq[int32] =
  ## Compiles and runs the actual player host, collecting BASIC assertions.
  game.loadBots([source, ""])
  var values: seq[int32]
  game.brains[0].output = proc(event: PrintEvent) =
    ## Collects numeric results without coupling tests to runtime variables.
    if event.kind == ValuePrint: values.add event.value
  game.runBotDecisions()
  doAssert not game.brains[0].failed, game.brains[0].lastError
  if flush and game.delayedBotActions.len > 0:
    game.world.tick += BotCommandDelayTicks
    game.flushDelayedBotActions()
  values

proc allTrue(values: seq[int32]) =
  ## Requires every printed command acceptance or query assertion to succeed.
  doAssert values.len > 0
  for index, value in values:
    doAssert value != 0, &"BASIC assertion {index} returned {value}"

proc tree(world: World, x, y: int32): int32 =
  ## Adds a resource with its normal terrain blocker.
  result = world.map.tileIndex(x, y)
  world.treeWood[result] = WoodPerTree
  world.blocker[result] = TreeBlocker

block mapPingCommandsKeepRapidPingsAndTheirTypesForTheSameAudience:
  let game = newGame(openTrafficMap(3), Duration,
    DiplomacySettings(teams: @[0'i32, 0, 1]))
  var setup = Setup(mapSeed: game.world.map.seed, tickRate: TickRate.uint16,
    gridTiles: game.world.map.side.uint16, decisionTicks: DecisionTicks.uint16,
    maximumTicks: Duration.uint32, mapHash: 1, contentHash: contentHash())
  for player, origin in game.world.map.hallOrigin:
    setup.players.add ReplayPlayerSetup(id: player.int32,
      startX: origin.x.int32, startY: origin.y.int32)
  game.recorder = initReplayRecorder(setup)
  const Policy = """
if worldTick = 0 then
  if selfPlayer = 0 then
    print sendMapPing(-1, 31) = 0
    print sendMapPing(30, 31) = 0
    print sendTypedMapPing(32, 31, 3) = 0
    print sendTypedMapPing(32, 31, -1) = 0
    print sendTypedMapPing(32, 31, 7) = 0
  end if
elseif worldTick = 3 then
  if selfPlayer < 2 then
    print mapPingCount() = 2
    print mapPingPlayer(0) = 0
    print mapPingX(0) = 30
    print mapPingY(0) = 31
    print mapPingTick(0) = 3
    print mapPingKind(0) = 0
    print mapPingX(1) = 32
    print mapPingKind(1) = 3
  else
    print mapPingCount() = 0
  end if
  print mapPingX(-1) = -1
  print mapPingPlayer(2) = -1
  print mapPingKind(2) = -1
else
  print mapPingCount() = 0
end if
"""
  game.loadBots([Policy, Policy, Policy])
  var values: seq[int32]
  for brain in game.brains:
    brain.output = proc(event: PrintEvent) =
      if event.kind == ValuePrint: values.add event.value
  game.runBotDecisions()
  game.world.tick = BotCommandDelayTicks
  game.runBotDecisions()
  doAssert values.len == 31
  values.allTrue()
  let actions = game.recorder.data.actions
  doAssert actions.len == 2
  for action in actions:
    doAssert action.kind == ActionPing and action.pingAudience() == 3'u64
  doAssert actions[0].pingKind() == NeutralPing
  doAssert actions[1].pingKind() == WarningPing
  game.world.tick = MapPingTicks + BotCommandDelayTicks
  values.setLen(0)
  game.runBotDecisions()
  doAssert values.len == 3
  values.allTrue()

block placementQueriesUseTheBotsSight:
  let
    (game, worker, _, _) = fixture()
    world = game.world
    rivalBuilding = world.addFixtureBuilding(1, BarracksBuilding, 38, 35)
    rivalUnit = world.spawnUnit(1, PeonUnit, tile2(45, 38))
  for spotted in [false, true]:
    if spotted: discard world.spawnUnit(0, PeonUnit, tile2(47, 35))
    world.rebuildVision()
    doAssert world.unitVisible(0, world.units[world.unitIndex(rivalUnit)]) == spotted
    doAssert world.buildingVisible(0, world.buildings[world.buildingIndex(rivalBuilding)]) == spotted
    # Only the distant edge of the Barracks is revealed, outside the planned Farm.
    doAssert not world.visible(0, 38, 35)
    for origin in [tile2(37, 35), tile2(44, 37)]:
      let expected = int32(not spotted)
      game.execute(&"""
print canPlace({FarmBuilding.ord}, {origin.x}, {origin.y}) = {expected}
print canPlaceFor({worker.id}, {FarmBuilding.ord}, {origin.x}, {origin.y}) = {expected}
print canQueueBuild({worker.id}, {FarmBuilding.ord}, {origin.x}, {origin.y}) = {expected}
""").allTrue()

block casterSpellCommands:
  let
    (game, _, _, _) = fixture()
    world = game.world
    caster = world.spawnUnit(0, MageUnit, tile2(40, 40))
    foreign = world.spawnUnit(1, MageUnit, tile2(50, 50))
  world.players[0].researchLevels[SpidersResearch] = 1
  game.execute(&"""
print mana({caster}) = {CasterStartingMana}
print manaMax({caster}) = {CasterMaxMana}
print mana({foreign}) = 0
print spellManaCost({SpidersSpell.ord}) = 60
print canCast({caster}, {SpidersSpell.ord}, 0, 0)
print castSpell({caster}, {SpidersSpell.ord}, 0, 0) = 0
print castSpell({caster}, {DaemonSpell.ord}, 0, 0) = 0
print unitCostGold({SummonUnit.ord}) = 0
print unitTrainTicks({SummonUnit.ord}) = 0
print unitFood({SummonUnit.ord}) = 0
""").allTrue()
  doAssert world.unitCount(0) == 2
  for _ in 0 ..< SpellWindupTicks: world.tickWorld(nil)
  game.execute(&"""
print mana({caster}) = {CasterStartingMana - 60}
print canCast({caster}, {SpidersSpell.ord}, 0, 0) = 0
""").allTrue()
  doAssert world.unitCount(0) == 3

block workerRepairCommands:
  let
    (game, worker, hall, enemyHall) = fixture()
    world = game.world
    index = world.buildingIndex(hall)
  world.buildings[index].hp -= WorkerRepairHp * 2
  game.execute(&"""
print repair({worker.id}, {hall}) = 0
print queueRepair({worker.id}, {hall}) = 0
print repair({worker.id}, {enemyHall}) = 0
print attackUnit({worker.id}, {enemyHall}) = 0
print attackMove({worker.id}, -1, 20) = 0
""").allTrue()
  game.execute(&"""
print queuedOrderCount({worker.id}) = 1
print queuedOrderKind({worker.id}, 0) = {ActionRepair}
print queuedOrderFirst({worker.id}, 0) = {hall}
""").allTrue()
  doAssert worker.state in {UnitToRepair, UnitRepairing}
  game.execute(&"""
print attackMove({worker.id}, 22, 20) = 0
""").allTrue()
  game.execute(&"""
print queuedOrderCount({worker.id}) = 0
""").allTrue()
  doAssert worker.state == UnitMoving and worker.attackMove
  doAssert worker.attackMoveGoal == tile2(22, 20)

block churchCastersAndTowerUpgradeCommands:
  let
    (game, _, _, enemyHall) = fixture()
    world = game.world
    mill = world.addFixtureBuilding(0, LumberMillBuilding, 16, 15)
    tower = world.addFixtureBuilding(0, TowerBuilding, 20, 12)
    barracks = world.addFixtureBuilding(0, BarracksBuilding, 24, 12)
    church = world.addFixtureBuilding(0, ChurchBuilding, 28, 12)
    guard = towerUpgradeStats(GuardTowerUpgrade)
  world.players[0].gold += researchStats(SpidersResearch, 1).gold
  game.execute(&"""
print canTrain({tower}, {MageUnit.ord}) = 0
print canTrain({church}, {MageUnit.ord})
print canResearch({tower}, {SpidersResearch.ord}) = 0
print canResearch({church}, {SpidersResearch.ord})
print research({church}, {SpidersResearch.ord}) = 0
""").allTrue()
  game.execute(&"""
print canTrain({church}, {MageUnit.ord}) = 0
print cancel({church}) = 0
print train({church}, {MageUnit.ord}) = 0
print towerUpgradeGold(1) = {guard.gold}
print towerUpgradeWood(1) = {guard.wood}
print towerUpgradeTime(1) = {guard.ticks}
print canUpgradeTower({tower}, 1)
print canUpgradeTower({tower}, 2) = 0
print canUpgradeTower({church}, 1) = 0
print upgradeTower({tower}, 1) = 0
print upgradeTower({enemyHall}, 1) = 0
print towerUpgradeTicks({enemyHall}) = 0
""").allTrue()
  game.execute(&"""
print towerUpgrade({tower}) = 0
print towerUpgradeTarget({tower}) = 1
print towerUpgradeTicks({tower}) = {guard.ticks}
print upgradeTower({tower}, 1) = 0
""").allTrue()
  for tick in 0 ..< guard.ticks: world.tickWorld(nil)
  game.execute(&"""
print towerUpgrade({tower}) = 1
print towerUpgradeTarget({tower}) = 0
print towerUpgradeTicks({tower}) = 0
print canUpgradeTower({tower}, 2) = 0
""").allTrue()
  for _ in guard.ticks ..< unitOf(0, MageUnit).trainTicks:
    world.tickWorld(nil)
  doAssert world.units[^1].kind == MageUnit
  doAssert world.buildings[world.buildingIndex(mill)].queueLength == 0
  doAssert world.buildings[world.buildingIndex(barracks)].queueLength == 0

block queuePayloadsDecimalsAndOwnership:
  let
    (game, worker, _, enemyHall) = fixture()
    world = game.world
    soldier = world.spawnUnit(0, SoldierUnit, tile2(18, 20))
    enemy = world.spawnUnit(1, SoldierUnit, tile2(22, 21))
    resource = world.tree(25, 25)
  world.diplomacy.pairs[world.diplomacy.pairIndex(0, 1)].state = AtWar
  world.rebuildVision()
  worker.carryWood = 7
  let opponent = world.units[world.unitIndex(enemy)]
  opponent.carryGold = 42
  opponent.orderQueue.add UnitOrder(kind: ActionMove, first: 30, second: 30)
  game.execute(&"""
print canPlace({FarmBuilding.ord}, 20, 20)
print canPlace({FarmBuilding.ord}, 22, 21) = 0
print canPlaceFor({worker.id}, {FarmBuilding.ord}, 20, 20)
print canQueueBuild({worker.id}, {FarmBuilding.ord}, 26, 22)
print canBuild({TownHallBuilding.ord})
print canPlace({TownHallBuilding.ord}, 30, 30)
print canPlaceFor({worker.id}, {TownHallBuilding.ord}, 30, 30)
print canQueueBuild({worker.id}, {TownHallBuilding.ord}, 30, 30)
print queueBuild({worker.id}, {TownHallBuilding.ord}, 30, 30) = 0
print moveUnit({worker.id}, 21, 20) = 0
print queueMove({worker.id}, 22.25, 20.25) = 0
print queueHarvest({worker.id}, {resource}, 1) = 0
print queueBuild({worker.id}, {FarmBuilding.ord}, 26, 22) = 0
print attackMove({soldier}, 19.25, 20.25) = 0
print queueAttackMove({soldier}, 23.25, 20.25) = 0
print queueAttack({soldier}, {enemy}) = 0
print queueMove({enemy}, 30, 30) = 0
print queueAttackMove({enemy}, 30, 30) = 0
print queueBuild({enemy}, {FarmBuilding.ord}, 30, 30) = 0
print canPlaceFor({enemy}, {FarmBuilding.ord}, 30, 30) = 0
""").allTrue()
  game.execute(&"""
print queuedOrderCount({worker.id}) = 3
print queuedOrderKind({worker.id}, 0) = {ActionMove}
print queuedOrderFirst({worker.id}, 0) = 22
print queuedOrderSecond({worker.id}, 0) = 20
print queuedOrderX({worker.id}, 0) = 22.25
print queuedOrderY({worker.id}, 0) = 20.25
print queuedOrderKind({worker.id}, 1) = {ActionHarvest}
print queuedOrderFirst({worker.id}, 1) = {resource}
print queuedOrderX({worker.id}, 1) = -1
print queuedOrderKind({worker.id}, 2) = {ActionBuild}
print queuedOrderFirst({worker.id}, 2) = {FarmBuilding.ord}
print queuedOrderSecond({worker.id}, 2) = 26
print queuedOrderThird({worker.id}, 2) = 22
print queuedOrderX({worker.id}, 2) = 26
print queuedOrderY({worker.id}, 2) = 22
print carriedWood({worker.id}) = 7
print carriedGold({worker.id}) = 0
print queuedOrderCount({soldier}) = 2
print queuedOrderKind({soldier}, 0) = {ActionAttackMove}
print queuedOrderKind({soldier}, 1) = {ActionAttack}
print queuedOrderCount({enemy}) = 0
print queuedOrderKind({enemy}, 0) = 0
print queuedOrderFirst({enemy}, 0) = -1
print queuedOrderX({enemy}, 0) = -1
print queuedOrderThird({worker.id}, 99) = -1
print queuedOrderKind({worker.id}, -1) = 0
print carriedGold({enemy}) = 0
print plannedBuildKind({worker.id}) = -1
print trainingCount({enemyHall}) = 0
print trainingKind({enemyHall}, 0) = -1
print rallyKind({enemyHall}) = -1
print rallyX({enemyHall}) = -1
print researchKind({enemyHall}) = -1
print researchTicks({enemyHall}) = 0
print cancel({worker.id}) = 0
""").allTrue()
  game.execute(&"""
print queuedOrderCount({worker.id}) = 0
""").allTrue()
  doAssert world.units[world.unitIndex(soldier)].attackMove
  doAssert opponent.orderQueue.len == 1 and opponent.carryGold == 42
  doAssert worker.carryWood == 7 and worker.orderQueue.len == 0

block directAndQueuedWoodDepositsAcceptTheMill:
  let
    (game, worker, hall, enemyHall) = fixture()
    world = game.world
    mill = world.addFixtureBuilding(0, LumberMillBuilding, 16, 15)
  worker.carryWood = WoodPerTrip
  game.execute(&"""
print deposit({worker.id}, {hall}) = 0
print deposit({worker.id}, {mill}) = 0
print cancel({worker.id}) = 0
print moveUnit({worker.id}, 21, 20) = 0
print queueDeposit({worker.id}, {mill}) = 0
""").allTrue()
  game.execute(&"""
print queuedOrderCount({worker.id}) = 1
print queuedOrderKind({worker.id}, 0) = {ActionDeposit}
print queuedOrderFirst({worker.id}, 0) = {mill}
""").allTrue()
  for tick in 0 ..< TickRate * 30: world.tickWorld(nil)
  doAssert world.players[0].woodGathered == WoodPerTrip
  doAssert worker.carryWood == 0
  worker.carryGold = GoldPerTrip
  game.execute(&"""
print deposit({worker.id}, {mill}) = 0
print deposit({worker.id}, {enemyHall}) = 0
print deposit({worker.id}, {hall}) = 0
""").allTrue()
  doAssert worker.state == UnitToDropGold and worker.targetId == hall

block productionResearchAndResourceRallies:
  let
    (game, _, hall, enemyHall) = fixture()
    world = game.world
    barracks = world.addFixtureBuilding(0, BarracksBuilding, 24, 12)
    smith = world.addFixtureBuilding(0, BlacksmithBuilding, 28, 12)
    mine = world.buildings[world.buildingIndex(FirstMineId)]
    resource = world.tree(25, 25)
    cost = researchStats(TemperedEdges, 1)
  game.execute(&"""
print canResearch({smith}, {TemperedEdges.ord})
print research({smith}, {TemperedEdges.ord}) = 0
print research({enemyHall}, {TemperedEdges.ord}) = 0
print setRally({hall}, 25, 25) = 0
print train({hall}, {PeonUnit.ord}) = 0
print train({hall}, {PeonUnit.ord}) = 0
""").allTrue()
  game.execute(&"""
print researchKind({smith}) = {TemperedEdges.ord}
print researchTicks({smith}) = {cost.ticks}
print researchLevel({TemperedEdges.ord}) = 0
print canResearch({smith}, {RunedPlating.ord}) = 0
print cancel({smith}) = 0
print rallyKind({hall}) = {RallyWood.ord}
print rallyX({hall}) = 25
print rallyY({hall}) = 25
print setRally({hall}, {mine.origin.x}, {mine.origin.y}) = 0
print trainingCount({hall}) = 2
print trainingKind({hall}, 0) = {PeonUnit.ord}
print trainingKind({hall}, 1) = {PeonUnit.ord}
print trainingKind({hall}, 2) = -1
print trainingTicks({hall}) = {unitOf(0, PeonUnit).trainTicks}
print cancel({hall}) = 0
""").allTrue()
  game.execute(&"""
print researchKind({smith}) = -1
print researchTicks({smith}) = 0
print research({smith}, {TemperedEdges.ord}) = 0
print rallyKind({hall}) = {RallyGold.ord}
print rallyX({hall}) = {mine.origin.x}
print rallyY({hall}) = {mine.origin.y}
print trainingCount({hall}) = 1
""").allTrue()
  let before = world.units.len
  for tick in 0 ..< unitOf(0, PeonUnit).trainTicks: world.tickWorld(nil)
  doAssert world.units.len == before + 1
  doAssert world.units[^1].state == UnitToMine
  doAssert world.units[^1].sourceId == mine.id
  for tick in 0 ..< cost.ticks: world.tickWorld(nil)
  game.execute(&"print researchLevel({TemperedEdges.ord}) = 1").allTrue()
  doAssert world.buildings[world.buildingIndex(barracks)].queueLength == 0
  doAssert world.treeWood[resource] == WoodPerTree

block nearestTreeUsesDistanceAndStableTies:
  let (game, _, _, _) = fixture()
  discard game.world.tree(23, 23)
  let axial = game.world.tree(24, 20)
  game.execute(&"print nearestTree(20, 20) = {axial}").allTrue()
  let tied = game.world.tree(16, 20)
  doAssert tied < axial
  game.execute(&"""
print nearestTree(20, 20) = {tied}
print nearestTree(-1, 20) = -1
print nearestTree(20, -1) = -1
print nearestTree({game.world.map.side}, 20) = -1
print nearestTree(20, {game.world.map.side}) = -1
""").allTrue()

block waitingBuildWorkersAreNotIdle:
  let (game, worker, _, _) = fixture()
  let foreign = game.world.spawnUnit(1, PeonUnit, tile2(50, 50))
  game.world.players[0].gold = 0
  game.world.players[0].wood = 0
  game.world.players[1].gold = 0
  doAssert game.world.applyBuild(1, foreign, FarmBuilding.ord, 52, 50, append = true)
  game.execute(&"""
print canBuild({FarmBuilding.ord}) = 0
print build({worker.id}, {FarmBuilding.ord}, 24, 20) = 0
print queueBuild({worker.id}, {FarmBuilding.ord}, 24, 20) = 0
print queueBuild({worker.id}, {FarmBuilding.ord}, 28, 20) = 0
""").allTrue()
  for _ in 0 ..< 15 * TickRate: game.world.tickWorld(nil)
  doAssert game.world.buildingCount(0) == 1 and worker.hasBuildPlan
  let before = game.stateHash()
  game.execute(&"""
print obsIdle(obsIndexOf({worker.id})) = 0
print nearestOwnIdle({PeonUnit.ord}, 20, 20) = {NoEntity}
print queuedOrderCount({worker.id}) = 1
print plannedBuildKind({worker.id}) = {FarmBuilding.ord}
print plannedBuildKind({foreign}) = -1
""").allTrue()
  doAssert game.stateHash() == before

block recordedScriptQueuesReplayEveryTick:
  let
    (game, worker, hall, _) = fixture()
    world = game.world
    soldier = world.spawnUnit(0, SoldierUnit, tile2(18, 18))
    initial = world.clone()
  var setup = Setup(mapSeed: world.map.seed, tickRate: TickRate.uint16,
    gridTiles: world.map.side.uint16, decisionTicks: DecisionTicks.uint16,
    maximumTicks: Duration.uint32, mapHash: 1, contentHash: contentHash())
  for player, origin in world.map.hallOrigin:
    setup.players.add ReplayPlayerSetup(id: player.int32,
      startX: origin.x.int32, startY: origin.y.int32)
  game.recorder = initReplayRecorder(setup)
  game.loadBots([&"""
if worldTick = {DecisionTicks} then
  accepted = moveUnit({worker.id}, 22.25, 20.25)
  accepted = queueBuild({worker.id}, {FarmBuilding.ord}, 24, 20)
  accepted = queueMove({worker.id}, 28.25, 20.25)
  accepted = attackMove({soldier}, 20.25, 18.25)
  accepted = queueAttackMove({soldier}, 26.25, 18.25)
  accepted = setRally({hall}, 58, 40)
  accepted = train({hall}, {PeonUnit.ord})
end if
""", ""])
  proc decide(w: World) =
    ## Runs the compiled script only through the normal decision callback.
    game.runBotDecisions()
  for tick in 0 ..< TickRate * 60:
    world.tickWorld(decide)
    game.recorder.recordHash(game.stateHash())
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert game.recorder.data.actions.len == 7
  doAssert world.buildingCount(0) == 2
  let
    data = decodeReplay(encodeReplay(game.recorder.data))
    playback = Game(world: initial)
    cursor = initReplayPlayer(data)
  proc replay(w: World) =
    ## Replays serialized accepted actions without rerunning the script.
    var action: ReplayAction
    while cursor.takeActionAt(w.tick.uint32, action):
      doAssert w.applyReplayAction(action)
  for hash in data.hashes:
    playback.world.tickWorld(replay)
    doAssert playback.stateHash() == hash
  doAssert cursor.finished

block ghostTowerUpgradeAndAttackRallyCommands:
  let
    (game, worker, _, _) = fixture()
    world = game.world
  discard world.addFixtureBuilding(0, LumberMillBuilding, 16, 15)
  world.players[0].gold = 0
  world.players[0].wood = 0
  game.execute(&"""
print queueBuild({worker.id}, {TowerBuilding.ord}, 25, 20) = 0
print queueBuild({worker.id}, {BarracksBuilding.ord}, 30, 20) = 0
""").allTrue()
  var ghostTower, ghostBarracks: int32
  for order in worker.plannedBuilds:
    if order.first == TowerBuilding.ord.int32: ghostTower = order.buildId
    elif order.first == BarracksBuilding.ord.int32: ghostBarracks = order.buildId
  doAssert ghostTower.isPlayerBuildingId and ghostBarracks.isPlayerBuildingId
  game.execute(&"""
print canUpgradeTower({ghostTower}, 1) = 0
print canQueueUpgradeTower({ghostTower}, 1)
print towerUpgradeDeferred({ghostTower}) = 0
print queueUpgradeTower({ghostTower}, 1) = 0
print setAttackRally({ghostBarracks}, 40, 20) = 0
""").allTrue()
  game.execute(&"""
print towerUpgradeTarget({ghostTower}) = 1
print towerUpgradeDeferred({ghostTower}) = 1
print towerUpgradeTicks({ghostTower}) = 0
print canQueueUpgradeTower({ghostTower}, 1) = 0
print rallyKind({ghostBarracks}) = {RallyAttackMove.ord}
print rallyX({ghostBarracks}) = 40
print rallyY({ghostBarracks}) = 20
""").allTrue()

echo "BASIC commands: queues, resources, research, ownership and replay passed"
