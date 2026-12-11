import
  bassy, constructionfixture, trafficfixture,
  ../[bots, content, fortifications, maps, sim, tactics]

const Policy = staticRead("../players/base.bas")

proc recruit(world: World, kind: UnitKind, count: int): seq[int32] =
  ## Places units in distinct open tiles near the bot's hall.
  let home = world.map.hallOrigin[0]
  for y in home.y.int32 - 5 .. home.y.int32 + 5:
    for x in home.x.int32 - 5 .. home.x.int32 + 5:
      if world.tileFree(x, y):
        result.add world.spawnUnit(0, kind, tile2(x, y))
        if result.len == count:
          return
  doAssert false, "The staging area has too few free tiles"

echo "Testing mining capacity grows with travel and close mines fill first"
block saturatedMines:
  let
    game = newGame(generateMap(DefaultSeed), 1000)
    world = game.world
    nearMine = world.buildings[world.buildingIndex(FirstMineId)]
    depotId = world.nearestDropOff(0, nearMine.origin, false)
    depot = world.buildings[world.buildingIndex(depotId)]
    nearCost = world.miningRouteCost(depot, nearMine)
    capacity = world.miningCapacity(0, nearCost)
  doAssert nearCost >= 0 and capacity >= 3
  var fartherMine = NoEntity
  var fartherCost = int32.high
  for offset in 1'i32 .. 2'i32:
    let
      expansion = world.buildings[world.buildingIndex(FirstMineId + offset)]
      cost = world.miningRouteCost(depot, expansion)
    if cost >= 0 and cost < fartherCost:
      fartherMine = expansion.id
      fartherCost = cost
  doAssert fartherMine != NoEntity
  doAssert world.miningCapacity(0, fartherCost) > capacity
  discard world.recruit(PeonUnit, capacity - StartingPeons + 4)
  game.loadBots([Policy, ""])
  for step in 0 .. capacity + 5:
    world.tick = step.int32 * 4
    game.runBotDecisions()
  world.tick += BotCommandDelayTicks
  game.flushDelayedBotActions()
  doAssert not game.brains[0].failed, game.brains[0].lastError
  var closeWorkers, farWorkers, woodWorkers: int
  for unit in world.units:
    if unit.owner == 0:
      if unit.sourceId == nearMine.id:
        inc closeWorkers
      elif unit.sourceId == fartherMine:
        inc farWorkers
      elif unit.state == UnitToTree:
        inc woodWorkers
  doAssert closeWorkers == capacity
  doAssert farWorkers == 2 and woodWorkers == 2

echo "Testing that production can use income while a prepaid builder travels"
block distantOpening:
  const FarmOpening = """
farmKind = 1
peonKind = 0
if worldTick = 1 then
  placed = build(obsId(ownBuildings), farmKind, 26, 16)
elseif worldTick = 2 then
  trained = train(obsId(0), peonKind)
end if
"""
  for (policy, opening) in [(Policy, BarracksBuilding), (FarmOpening, FarmBuilding)]:
    let
      world = trafficFixture(0, "open").world
      game = newGame(world.map, 1000)
    game.world = world
    world.players[0].gold = BuildingTable[opening].gold
    world.players[0].wood = BuildingTable[opening].wood
    world.players[0].foodUsed = StartingPeons - 1
    for i in 0 ..< StartingPeons - 1:
      discard world.spawnUnit(0, PeonUnit, tile2(16 + i, 15))
    var laid = false
    game.loadBots([policy, ""])
    for tick in 1 .. 40 * TickRate:
      if tick == 2 + BotCommandDelayTicks:
        # The opening is paid. Its builder is still several tiles from the site.
        world.players[0].gold += unitOf(0, PeonUnit).gold
      world.tickWorld(proc(w: World) = game.runBotDecisions())
      if opening == FarmBuilding and tick in [1 + BotCommandDelayTicks, 2 + BotCommandDelayTicks]:
        doAssert world.players[0].gold == 0 and world.players[0].wood == 0
      if tick == 2 + BotCommandDelayTicks:
        doAssert world.players[0].foodUsed == StartingPeons - 1
        var queuedWorkers = 0
        for building in world.buildings:
          if building.owner == 0 and building.kind == TownHallBuilding:
            queuedWorkers += building.queueLength
        if opening == FarmBuilding:
          doAssert queuedWorkers == 1, "Expected one new training order"
      var planned = 0
      for unit in world.units:
        if unit.owner == 0 and unit.hasBuildPlan:
          inc planned
          doAssert unit.pendingBuildKind == opening
      if world.buildings[^1].state == BuildingUnderConstruction:
        doAssert world.buildings[^1].kind == opening
        laid = true
        break
      if tick >= 1 + BotCommandDelayTicks:
        doAssert planned == 1, "Expected one planned structure at tick " & $tick & ", found " & $planned
    doAssert laid and not game.brains[0].failed

echo "Testing the base bot replaces a lost builder without buying a new site"
block stalledConstruction:
  let
    game = newGame(generateMap(DefaultSeed), 1000)
    world = game.world
  world.players[0].wood = BuildingTable[BarracksBuilding].wood
  game.loadBots([Policy, ""])
  game.runBotDecisions()
  for _ in 0 ..< 60 * TickRate:
    if world.buildings[^1].kind == BarracksBuilding: break
    world.tickWorld(proc(w: World) = game.runBotDecisions())
  let
    site = world.buildings[^1]
    builder = world.activeBuilderFor(site)
    gold = world.players[0].gold
  doAssert site.kind == BarracksBuilding and builder >= 0
  world.damageEntity(world.units[builder].id, world.units[builder].hp)
  game.runBotDecisions()
  world.tick += BotCommandDelayTicks
  game.flushDelayedBotActions()
  doAssert not game.brains[0].failed, game.brains[0].lastError
  let hall = world.buildings[^3]
  doAssert hall.kind == TownHallBuilding and hall.owner == 0
  let paidQueued =
    if hall.queueLength > 0 and hall.queueFunding[0] != TrainingWaiting:
      hall.queueLength
    else: 0
  doAssert world.players[0].gold + paidQueued * unitOf(0, PeonUnit).gold ==
    gold
  doAssert world.buildings[^1].id == site.id
  doAssert world.activeBuilderFor(world.buildings[^1]) >= 0

echo "Testing tower sites protect a narrow crossing and keep the lane open"
block crossing:
  var map = generateMap(DefaultSeed, 2, MapSettings(expansions: 0))
  map.hallOrigin[0] = tile2(18, 39)
  for y in 1'i32 ..< map.side - 1:
    for x in 1'i32 ..< map.side - 1:
      let index = map.tileIndex(x, y)
      map.treeWood[index] = 0
      map.passable[index] = uint8(x notin 30'i32 .. 31'i32 or
        y in 39'i32 .. 42'i32)
  let
    world = newWorld(map, 120 * TickRate)
    builder = world.units[0].id
    site = world.towerSite(0, builder, tile2(65, 40))
  doAssert site >= 0
  let
    x = site mod map.side
    y = site div map.side
    origin = tile2(x, y)
  doAssert chebyshev(origin, tile2(30, 40)) <=
    towerUpgradeStats(GuardTowerUpgrade).rangeTiles
  doAssert world.applyBuild(0, builder, TowerBuilding.ord.int32, x, y)
  discard world.awaitFoundation(0, TowerBuilding, x, y)
  for wallX in 30'i32 .. 31'i32:
    for laneY in 39'i32 .. 42'i32:
      doAssert world.tileOpen(wallX, laneY)

echo "Testing the base bot completes and arms both towers"
block fortifiedOpening:
  const Ticks = 540 * TickRate
  let game = newGame(generateMap(DefaultSeed), Ticks,
    DiplomacySettings(enabled: true, neutralStart: true, warGraceSeconds: 3600))
  game.loadBots([Policy, ""])
  proc decide(w: World) =
    ## Runs the opening against a passive opponent through the tower upgrades.
    game.runBotDecisions()
  var armed: seq[Tile2]
  for _ in 1 .. Ticks:
    game.world.tickWorld(decide)
    armed.setLen(0)
    for tower in game.world.buildings:
      if tower.owner == 0 and tower.kind == TowerBuilding and
          tower.state == BuildingComplete and
          tower.towerUpgrade == GuardTowerUpgrade:
        armed.add tower.origin
    if armed.len == 2:
      break
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert armed.len == 2
  doAssert chebyshev(armed[0], armed[1]) >= 4

echo "Testing the base bot reinforces visible allied offense and defense"
block alliedSupport:
  for defending in [false, true]:
    let
      map = generateMap(42, 4)
      game = newGame(map, 1000, DiplomacySettings(teams: @[0'i32, 1, 0, 1]))
      world = game.world
      center = map.side div 2
      allyTile = tile2(center - 7, center)
      enemyTile = tile2(center - 6, center)
      home = world.units[0].tile
      troops = world.recruit(SoldierUnit, 4)
      ally = world.spawnUnit(2, SoldierUnit, allyTile)
      enemy = world.spawnUnit(1, SoldierUnit, enemyTile)
    doAssert world.tileOpen(allyTile) and world.tileOpen(enemyTile)
    doAssert chebyshev(home, enemyTile) > 7
    world.rebuildVision()
    doAssert world.visible(0, enemyTile)
    if defending:
      # Prefer defending a teammate even while another target is under attack.
      doAssert world.applyAttack(1, enemy, ally)
      let otherTarget = world.spawnUnit(3, SoldierUnit,
        tile2(center - 7, center + 1))
      world.rebuildVision()
      doAssert world.applyAttack(2, ally, otherTarget)
    else:
      doAssert world.applyAttack(2, ally, enemy)
    game.loadBots([Policy, "", "", ""])
    game.runBotDecisions()
    world.tick += BotCommandDelayTicks
    game.flushDelayedBotActions()
    doAssert not game.brains[0].failed, game.brains[0].lastError
    for id in troops:
      let soldier = world.units[world.unitIndex(id)]
      doAssert soldier.attackMove and soldier.attackMoveGoal == enemyTile

echo "Testing attack waves double in firepower and hold back unready squads"
block waveStrength:
  let
    game = newGame(generateMap(DefaultSeed), 1000)
    world = game.world
  game.loadBots([Policy, ""])
  let brain = game.brains[0]
  for size in [4, 8]:
    let waiting = world.recruit(SoldierUnit, size - 1)
    world.tick += 8
    game.runBotDecisions()
    world.tick += BotCommandDelayTicks
    game.flushDelayedBotActions()
    for id in waiting:
      doAssert not world.units[world.unitIndex(id)].attackMove
    let last = world.recruit(SoldierUnit, 1)
    world.tick += 8
    game.runBotDecisions()
    world.tick += BotCommandDelayTicks
    game.flushDelayedBotActions()
    for id in waiting & last:
      doAssert world.units[world.unitIndex(id)].attackMove
    doAssert brain.runtime.getGlobal("sentCount") == size
    doAssert brain.runtime.getGlobal("sentStrength") == size * 100

  # Stage a mixed wave exactly one Rider below its firepower requirement.
  let host = buildOverlordHost(0)
  var firepower = initRuntime(compile(
    "rider = unitFirepower(" & $KnightUnit.ord & ")\n" &
    "archer = unitFirepower(" & $ArcherUnit.ord & ")\n", host), host)
  discard firepower.run()
  let
    target = brain.runtime.getGlobal("waveTarget")
    riderPower = firepower.getGlobal("rider")
    archerPower = firepower.getGlobal("archer")
    riderCount = (target - archerPower - 1) div riderPower
    waiting = world.recruit(KnightUnit, riderCount) & world.recruit(ArcherUnit, 1)
  world.tick += 8
  game.runBotDecisions()
  world.tick += BotCommandDelayTicks
  game.flushDelayedBotActions()
  for id in waiting:
    doAssert not world.units[world.unitIndex(id)].attackMove
  let last = world.recruit(KnightUnit, 1)
  world.tick += 8
  game.runBotDecisions()
  world.tick += BotCommandDelayTicks
  game.flushDelayedBotActions()
  for id in waiting & last:
    doAssert world.units[world.unitIndex(id)].attackMove
  let strength = brain.runtime.getGlobal("sentStrength")
  doAssert not brain.failed, brain.lastError
  doAssert strength >= target and brain.runtime.getGlobal("sentCount") == waiting.len + last.len
  doAssert brain.runtime.getGlobal("waveTarget") == strength * 2

echo "Testing focus skips distant targets and wounded troops use nearby cover"
block localCombat:
  let
    map = generateMap(42, 2)
    game = newGame(map, 1000)
    world = game.world
    center = map.side div 2
    position = tile2(center - 7, center)
    soldierId = world.spawnUnit(0, SoldierUnit, position)
    screen = world.spawnUnit(0, SoldierUnit, tile2(center - 8, center))
    healthy = world.spawnUnit(1, SoldierUnit, tile2(center - 6, center))
    wounded = world.spawnUnit(1, SoldierUnit, tile2(center - 7, center + 1))
    distant = world.spawnUnit(1, SoldierUnit, tile2(center - 10, center))
    soldier = world.units[world.unitIndex(soldierId)]
  world.units[world.unitIndex(healthy)].body.pos.x -= 0.35'fx
  world.units[world.unitIndex(wounded)].body.pos.y -= 0.35'fx
  world.units[world.unitIndex(wounded)].hp = 12
  world.units[world.unitIndex(distant)].hp = 1
  game.loadBots([Policy, ""])
  world.rebuildVision()
  doAssert world.applyAttack(0, soldierId, healthy)
  game.runBotDecisions()
  world.tick += BotCommandDelayTicks
  game.flushDelayedBotActions()
  doAssert soldier.targetId == wounded and soldier.tile == position
  doAssert game.combatMicro(0, soldierId) == 0

  soldier.hp = 20
  soldier.cooldown = 8
  doAssert world.applyAttack(1, healthy, soldierId)
  world.tick = 4
  game.runBotDecisions()
  world.tick += BotCommandDelayTicks
  game.flushDelayedBotActions()
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert soldier.state == UnitMoving
  doAssert chebyshev(soldier.goal, world.entityTile(healthy)) >
    chebyshev(world.entityTile(screen), world.entityTile(healthy))
  doAssert chebyshev(soldier.goal, position) <= 2
  doAssert game.combatMicro(0, soldierId) == 0

echo "LvD bot tactics passed"
