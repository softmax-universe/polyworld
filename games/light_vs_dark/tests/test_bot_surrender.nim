import
  bassy,
  constructionfixture, trafficfixture, ../[bots, replays]

const Policy = staticRead("../players/base.bas")

proc fixture(): tuple[game: Game, hall: int32] =
  ## Leaves a real Hall and no workers, army, or immediately spendable funds.
  let world = trafficFixture(0, "open").world
  result.game = newGame(world.map, world.maximumTicks)
  result.game.world = world
  world.players[0].gold = 0
  world.players[0].wood = 0
  world.players[0].foodUsed = 0
  for structure in world.buildings:
    if structure.owner == 0 and structure.kind == TownHallBuilding:
      result.hall = structure.id

proc decide(game: Game, tick: int32) =
  ## Runs a real BASIC decision while advancing only the policy clock.
  game.world.tick = tick
  game.runBotDecisions()
  for brain in game.brains:
    if brain != nil:
      doAssert not brain.failed, brain.lastError

proc enemyArmy(world: World, origin: Tile2, count = 8) =
  ## Adds ordinary hostile fighters without granting extra vision.
  for index in 0 ..< count:
    discard world.spawnUnit(1, SoldierUnit,
      tile2(origin.x.int32 + (index mod 4).int32,
        origin.y.int32 + (index div 4).int32))
  world.rebuildVision()

proc construction(world: World, kind: BuildingKind,
    complete: bool): int32 =
  ## Leaves a registered structure after its builder and bank are gone.
  world.players[0].gold = 20000
  world.players[0].wood = 20000
  let builder = world.spawnUnit(0, PeonUnit, tile2(20, 20))
  doAssert world.applyBuild(0, builder, kind.ord.int32, 22, 20)
  result = world.awaitFoundation(0, kind, 22, 20)
  if complete:
    world.buildings[^1].state = BuildingComplete
    world.buildings[^1].hp = world.buildings[^1].maxHp
  world.damageEntity(builder, world.units[world.unitIndex(builder)].hp)
  world.players[0].gold = 0
  world.players[0].wood = 0

echo "Testing surrender distinguishes exhausted bases from recoverable ones"
block recovery:
  let
    (game, hall) = fixture()
    world = game.world
  doAssert world.shouldSurrender(0)
  doAssert not world.shouldSurrender(-1)
  doAssert not world.shouldSurrender(2)
  world.players[0].gold = unitOf(0, PeonUnit).gold
  doAssert not world.shouldSurrender(0)
  # Research temporarily blocks training without eliminating recovery.
  world.buildings[world.buildingIndex(hall)].researchTicks = TickRate
  doAssert not world.canTrain(hall, PeonUnit)
  doAssert not world.shouldSurrender(0)
  world.buildings[world.buildingIndex(hall)].researchTicks = 0
  doAssert world.applyTrain(0, hall, PeonUnit.ord.int32)
  doAssert world.players[0].gold == 0
  doAssert not world.shouldSurrender(0)

block workerInsideMine:
  let
    (game, _) = fixture()
    world = game.world
    worker = world.spawnUnit(0, PeonUnit, tile2(20, 20))
  world.units[world.unitIndex(worker)].state = UnitInMine
  doAssert not world.unitVisible(0, world.unitIndex(worker))
  doAssert not world.shouldSurrender(0)

block refundableSite:
  let
    (game, hall) = fixture()
    world = game.world
    site = world.construction(BarracksBuilding, false)
  doAssert not world.canTrain(hall, PeonUnit)
  doAssert not world.shouldSurrender(0)
  doAssert world.applyCancel(0, site)
  doAssert world.canTrain(hall, PeonUnit)

block queuedArmy:
  let
    (game, _) = fixture()
    world = game.world
    barracks = world.construction(BarracksBuilding, true)
  world.players[0].gold = unitOf(0, SoldierUnit).gold
  doAssert world.applyTrain(0, barracks, SoldierUnit.ord.int32)
  doAssert world.players[0].gold == 0
  doAssert not world.shouldSurrender(0)

block usefulTower:
  let
    (game, _) = fixture()
    world = game.world
    tower = world.construction(TowerBuilding, true)
    index = world.buildingIndex(tower)
  doAssert world.shouldSurrender(0)
  world.buildings[index].towerUpgrade = GuardTowerUpgrade
  doAssert not world.shouldSurrender(0)
  world.buildings[index].towerUpgrade = NoTowerUpgrade
  world.buildings[index].towerUpgradeTicks = TickRate
  doAssert not world.shouldSurrender(0)

echo "Testing capable allies and peace prevent concession"
block allies:
  for negotiated in [false, true]:
    let
      game = newGame(generateMap(42, 4), 100000,
        DiplomacySettings(enabled: negotiated, teams: @[0'i32, 1, 0, 1]))
      world = game.world
    if negotiated:
      let pair = world.diplomacy.pairIndex(0, 2)
      world.diplomacy.pairs[pair].state = Allied
    for unit in world.units:
      if unit.owner == 0:
        world.damageEntity(unit.id, unit.hp)
    world.players[0].gold = 0
    world.players[0].wood = 0
    doAssert not world.shouldSurrender(0)
    for unit in world.units:
      if unit.owner == 2:
        world.damageEntity(unit.id, unit.hp)
    world.players[2].gold = 0
    world.players[2].wood = 0
    doAssert world.shouldSurrender(0)
    discard world.spawnUnit(2, SoldierUnit, tile2(40, 40))
    doAssert not world.shouldSurrender(0)

block peace:
  let (game, _) = fixture()
  game.world.diplomacy.pairs[0].state = Neutral
  doAssert not game.world.shouldSurrender(0)

echo "Testing overwhelming armies require visible evidence"
block fogAndForce:
  for visible in [false, true]:
    let
      (game, _) = fixture()
      world = game.world
    discard world.spawnUnit(0, SoldierUnit, tile2(20, 20))
    world.enemyArmy(if visible: tile2(18, 22) else: tile2(60, 20))
    doAssert world.shouldSurrender(0) == visible
    # The bot does not concede a useful remaining army based on unit counts.
    discard world.spawnUnit(0, SoldierUnit, tile2(20, 19))
    discard world.spawnUnit(0, SoldierUnit, tile2(21, 19))
    doAssert not world.shouldSurrender(0)

block smallDisadvantage:
  let (game, _) = fixture()
  discard game.world.spawnUnit(0, SoldierUnit, tile2(20, 20))
  game.world.enemyArmy(tile2(18, 22), 7)
  doAssert not game.world.shouldSurrender(0)

echo "Testing reference BASIC resets its timer and records its own surrender"
block persistentPolicy:
  let
    (game, _) = fixture()
    world = game.world
  var setup = Setup(mapSeed: world.map.seed, tickRate: TickRate.uint16,
    gridTiles: world.map.side.uint16, decisionTicks: DecisionTicks.uint16,
    maximumTicks: world.maximumTicks.uint32, mapHash: 1,
    contentHash: contentHash())
  for player, origin in world.map.hallOrigin:
    setup.players.add ReplayPlayerSetup(id: player.int32,
      startX: origin.x.int32, startY: origin.y.int32)
  game.recorder = initReplayRecorder(setup)
  game.loadBots([Policy, ""])
  game.decide(1)
  game.decide(20 * TickRate)
  doAssert not world.players[0].defeated
  # Any recovery clears the whole timer, rather than pausing it.
  let worker = world.spawnUnit(0, PeonUnit, tile2(20, 20))
  game.decide(21 * TickRate)
  world.damageEntity(worker, world.units[world.unitIndex(worker)].hp)
  game.decide(22 * TickRate)
  game.decide(46 * TickRate)
  doAssert not world.players[0].defeated
  game.decide(47 * TickRate)
  doAssert not world.players[0].surrendered
  game.decide(47 * TickRate + BotCommandDelayTicks)
  doAssert world.players[0].surrendered
  doAssert world.players[0].defeated
  doAssert not world.players[1].defeated
  var concessions = 0
  for action in game.recorder.data.actions:
    if action.kind == ActionSurrender:
      inc concessions
      doAssert action.playerId == 0
      doAssert action.tick == (47 * TickRate + BotCommandDelayTicks).uint32
  doAssert concessions == 1
  doAssert game.recorder.data.actions[^1].kind == ActionSurrender
  let decisions = game.brains[0].decisions
  game.decide(48 * TickRate)
  doAssert game.brains[0].decisions == decisions

block customPolicy:
  let (game, _) = fixture()
  game.loadBots(["seen = shouldSurrender()", ""])
  game.decide(1)
  game.decide(60 * TickRate)
  doAssert not game.world.players[0].defeated

doAssert readFile("coworld/lvd/players/base.bas") == Policy
echo "Bot surrender tests passed"
