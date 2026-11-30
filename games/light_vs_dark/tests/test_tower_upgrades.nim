## Per-building defensive paths through authoritative actions and replay.
import trafficfixture, ../[multiplayer, replays]

type TowerFixture = object
  world: World
  tower, mill, smith, church: int32

proc run(world: World, ticks: int32) =
  ## Advances the authoritative simulation without bots or rendering.
  for tick in 0 ..< ticks:
    world.tickWorld(nil)

proc addUnit(world: World, player: int32, kind: UnitKind,
    at: Tile2): Unit =
  ## Keeps test targets stationary and accounts for their normal food use.
  let id = world.spawnUnit(player, kind, at)
  result = world.units[world.unitIndex(id)]
  result.holdPosition = true
  world.players[player].foodUsed += unitOf(player, kind).food

proc complete(world: World, worker: Unit, kind: BuildingKind,
    x, y: int32): int32 =
  ## Registers a real building while skipping unrelated construction time.
  doAssert world.applyBuild(worker.owner, worker.id, kind.ord.int32, x, y)
  result = world.buildings[^1].id
  world.buildings[^1].state = BuildingComplete
  world.buildings[^1].hp = world.buildings[^1].maxHp
  world.buildings[^1].buildTicks = 0
  doAssert world.applyCancel(worker.owner, worker.id)

proc fixture(): TowerFixture =
  ## Isolates the tower on open ground with registered technology buildings.
  result.world = trafficFixture(0, "open").world
  let world = result.world
  world.maximumTicks = TickRate * 600
  for player in world.players.mitems:
    player.gold = 20000
    player.wood = 20000
    player.foodUsed = 0
  let worker = world.addUnit(0, PeonUnit, tile2(18, 18))
  discard world.complete(worker, BarracksBuilding, 24, 20)
  result.mill = world.complete(worker, LumberMillBuilding, 20, 20)
  result.smith = world.complete(worker, BlacksmithBuilding, 28, 20)
  result.church = world.complete(worker, ChurchBuilding, 24, 24)
  result.tower = world.complete(worker, TowerBuilding, 30, 30)

proc hash(world: World): uint64 =
  ## Uses the same deterministic digest as network simulation and replays.
  Game(world: world).stateHash()

proc waitForShot(world: World, target: Unit) =
  ## Stops on the first hit, allowing the normal staggered targeting schedule.
  let before = target.hp
  for tick in 0 .. TowerStagger:
    world.tickWorld(nil)
    if target.hp != before: return
  doAssert false, "An armed ready tower must fire within its targeting stagger"

block baseTowerIsUnarmedAndChurchOwnsMagic:
  let
    arena = fixture()
    world = arena.world
    enemy = world.addUnit(1, KnightUnit, tile2(34, 30))
    health = enemy.hp
  world.run(TickRate * 3)
  doAssert enemy.hp == health
  for kind in [ClericUnit, MageUnit]:
    doAssert not world.applyTrain(0, arena.tower, kind.ord.int32)
    doAssert world.canTrain(arena.church, kind)
  for spell in SpellKind:
    let research = spellResearch(spell)
    doAssert not world.canResearch(0, arena.tower, research)
    doAssert world.canResearch(0, arena.church, research)

block upgradesRequireOwnershipResourcesTechnologyAndAnIdleCompletedBase:
  let
    arena = fixture()
    world = arena.world
    index = world.buildingIndex(arena.tower)
    before = world.hash()
  for invalid in [-1'i32, NoTowerUpgrade.ord.int32, TowerUpgrade.high.ord.int32 + 1]:
    doAssert not world.applyUpgradeTower(0, arena.tower, invalid)
  doAssert not world.applyUpgradeTower(1, arena.tower, GuardTowerUpgrade.ord.int32)
  doAssert not world.applyUpgradeTower(0, arena.church, GuardTowerUpgrade.ord.int32)
  doAssert not world.applyUpgradeTower(0, NoEntity, GuardTowerUpgrade.ord.int32)
  doAssert world.hash() == before
  world.buildings[index].state = BuildingUnderConstruction
  doAssert not world.canUpgradeTower(0, arena.tower, GuardTowerUpgrade.ord.int32)
  world.buildings[index].state = BuildingComplete
  world.buildings[index].queueLength = 1
  doAssert not world.canUpgradeTower(0, arena.tower, GuardTowerUpgrade.ord.int32)
  world.buildings[index].queueLength = 0
  world.buildings[index].researchTicks = 1
  doAssert not world.canUpgradeTower(0, arena.tower, GuardTowerUpgrade.ord.int32)
  world.buildings[index].researchTicks = 0
  for kind in [GuardTowerUpgrade, CannonTowerUpgrade]:
    let
      stats = towerUpgradeStats(kind)
      prerequisite = world.buildingIndex(
        if kind == GuardTowerUpgrade: arena.mill else: arena.smith)
    world.buildings[prerequisite].state = BuildingDying
    doAssert not world.canUpgradeTower(0, arena.tower, kind.ord.int32)
    world.buildings[prerequisite].state = BuildingComplete
    world.players[0].gold = stats.gold - 1
    world.players[0].wood = stats.wood
    doAssert not world.applyUpgradeTower(0, arena.tower, kind.ord.int32)
    world.players[0].gold = stats.gold
    world.players[0].wood = stats.wood - 1
    doAssert not world.applyUpgradeTower(0, arena.tower, kind.ord.int32)
    world.players[0].wood = stats.wood
    doAssert world.canUpgradeTower(0, arena.tower, kind.ord.int32)

block upgradePaysOnceRemainsSilentAndCompletesOnTheExactTick:
  for kind in [GuardTowerUpgrade, CannonTowerUpgrade]:
    let
      arena = fixture()
      world = arena.world
      index = world.buildingIndex(arena.tower)
      stats = towerUpgradeStats(kind)
      gold = world.players[0].gold
      wood = world.players[0].wood
      enemy = world.addUnit(1, KnightUnit, tile2(34, 30))
      health = enemy.hp
    doAssert world.applyUpgradeTower(0, arena.tower, kind.ord.int32)
    doAssert world.players[0].gold == gold - stats.gold
    doAssert world.players[0].wood == wood - stats.wood
    doAssert world.buildings[index].towerUpgrade == NoTowerUpgrade
    doAssert world.buildings[index].towerUpgradeTarget == kind
    doAssert world.buildings[index].towerUpgradeTicks == stats.ticks
    doAssert world.buildings[index].towerUpgradeTotal == stats.ticks
    let paid = world.hash()
    doAssert not world.applyUpgradeTower(0, arena.tower, kind.ord.int32)
    doAssert not world.applyTrain(0, arena.tower, MageUnit.ord.int32)
    doAssert not world.applyResearch(0, arena.tower, DaemonResearch.ord.int32)
    doAssert world.hash() == paid
    world.run(stats.ticks - 1)
    doAssert world.buildings[index].towerUpgrade == NoTowerUpgrade
    doAssert world.buildings[index].towerUpgradeTicks == 1
    doAssert enemy.hp == health
    world.run(1)
    doAssert world.buildings[index].towerUpgrade == kind
    doAssert world.buildings[index].towerUpgradeTarget == NoTowerUpgrade
    doAssert world.buildings[index].towerUpgradeTicks == 0
    doAssert world.buildings[index].towerUpgradeTotal == 0
    for next in [GuardTowerUpgrade, CannonTowerUpgrade]:
      doAssert not world.applyUpgradeTower(0, arena.tower, next.ord.int32)
    if enemy.hp == health: world.waitForShot(enemy)
    doAssert enemy.hp == health - stats.damage

block cancellationAndDestructionAbandonThePaidUpgrade:
  for destroy in [false, true]:
    let
      arena = fixture()
      world = arena.world
      index = world.buildingIndex(arena.tower)
    doAssert world.applyUpgradeTower(0, arena.tower, CannonTowerUpgrade.ord.int32)
    world.run(TickRate)
    let
      gold = world.players[0].gold
      wood = world.players[0].wood
    if destroy:
      world.damageEntity(arena.tower, world.buildings[index].hp)
    else:
      doAssert world.applyCancel(0, arena.tower)
    doAssert world.players[0].gold == gold and world.players[0].wood == wood
    doAssert world.buildings[index].towerUpgrade == NoTowerUpgrade
    doAssert world.buildings[index].towerUpgradeTarget == NoTowerUpgrade
    doAssert world.buildings[index].towerUpgradeTicks == 0
    doAssert world.buildings[index].towerUpgradeTotal == 0
    if not destroy:
      let enemy = world.addUnit(1, KnightUnit, tile2(34, 30))
      let health = enemy.hp
      world.run(TickRate * 2)
      doAssert enemy.hp == health
      doAssert world.applyUpgradeTower(0, arena.tower, GuardTowerUpgrade.ord.int32)

block guardRangeAndCooldownAreAppliedPerTower:
  let
    arena = fixture()
    world = arena.world
    index = world.buildingIndex(arena.tower)
    enemy = world.addUnit(1, KnightUnit, tile2(37, 30))
    distant = world.addUnit(1, KnightUnit, tile2(38, 31))
    health = enemy.hp
    distantHealth = distant.hp
    stats = towerUpgradeStats(GuardTowerUpgrade)
  world.buildings[index].towerUpgrade = GuardTowerUpgrade
  world.waitForShot(enemy)
  doAssert enemy.hp == health - stats.damage
  world.run(stats.cooldownTicks - 1)
  doAssert enemy.hp == health - stats.damage
  world.run(TowerStagger + 2)
  doAssert enemy.hp == health - 2 * stats.damage
  doAssert distant.hp == distantHealth
  world.damageEntity(enemy.id, enemy.hp)
  world.buildings[index].cooldown = 0
  world.run(TowerStagger + 1)
  doAssert distant.hp == distantHealth

block cannonHasMinimumRangeAndHostileOnlySplash:
  let
    arena = fixture()
    world = arena.world
    index = world.buildingIndex(arena.tower)
    primary = world.addUnit(1, KnightUnit, tile2(34, 30))
    neighbor = world.addUnit(1, KnightUnit, tile2(34, 31))
    friend = world.addUnit(0, PeonUnit, tile2(35, 30))
    close = world.addUnit(1, KnightUnit, tile2(32, 30))
    distant = world.addUnit(1, KnightUnit, tile2(39, 30))
    health = primary.hp
    neighborHealth = neighbor.hp
    friendHealth = friend.hp
    closeHealth = close.hp
    distantHealth = distant.hp
    stats = towerUpgradeStats(CannonTowerUpgrade)
  world.buildings[index].towerUpgrade = CannonTowerUpgrade
  world.waitForShot(primary)
  doAssert primary.hp == health - stats.damage
  doAssert neighbor.hp == neighborHealth - stats.splash
  doAssert friend.hp == friendHealth
  doAssert close.hp == closeHealth and distant.hp == distantHealth
  world.run(stats.cooldownTicks - 1)
  doAssert primary.hp == health - stats.damage
  world.damageEntity(primary.id, primary.hp)
  world.damageEntity(neighbor.id, neighbor.hp)
  world.buildings[index].cooldown = 0
  world.run(TowerStagger + 1)
  doAssert close.hp == closeHealth and distant.hp == distantHealth
  world.place(distant, tile2(38, 30))
  world.waitForShot(distant)
  doAssert distant.hp == distantHealth - stats.damage

block armedTowersCanTargetHostileBuildings:
  for kind in [GuardTowerUpgrade, CannonTowerUpgrade]:
    let
      arena = fixture()
      world = arena.world
      index = world.buildingIndex(arena.tower)
      worker = world.addUnit(1, PeonUnit, tile2(45, 45))
      target = world.complete(worker, FarmBuilding, 35, 30)
      targetIndex = world.buildingIndex(target)
      health = world.buildings[targetIndex].hp
    world.buildings[index].towerUpgrade = kind
    world.run(TowerStagger + 1)
    doAssert world.buildings[targetIndex].hp == health - towerUpgradeStats(kind).damage

block upgradeFieldsParticipateInHashingAndCloning:
  let
    arena = fixture()
    world = arena.world
    index = world.buildingIndex(arena.tower)
    baseline = world.hash()
  for field in 0 .. 3:
    let changed = world.clone()
    case field
    of 0: changed.buildings[index].towerUpgrade = GuardTowerUpgrade
    of 1: changed.buildings[index].towerUpgradeTarget = CannonTowerUpgrade
    of 2: changed.buildings[index].towerUpgradeTicks = 1
    else: changed.buildings[index].towerUpgradeTotal = 1
    doAssert changed.hash() != baseline
    doAssert world.hash() == baseline
  doAssert world.applyUpgradeTower(0, arena.tower, GuardTowerUpgrade.ord.int32)
  world.run(7)
  let cloned = world.clone()
  doAssert cloned.hash() == world.hash()
  for tick in 0 ..< towerUpgradeStats(GuardTowerUpgrade).ticks:
    world.run(1)
    cloned.run(1)
    doAssert cloned.hash() == world.hash()

block upgradeSurvivesNetworkAndReplayCodecs:
  for kind in [GuardTowerUpgrade, CannonTowerUpgrade]:
    let
      arena = fixture()
      world = arena.world
      game = Game(world: world)
    var setup = Setup(mapSeed: world.map.seed, tickRate: TickRate.uint16,
      gridTiles: world.map.side.uint16, decisionTicks: DecisionTicks.uint16,
      maximumTicks: world.maximumTicks.uint32, mapHash: world.hash(),
      contentHash: contentHash(), mapSettings: world.map.settings)
    for player, origin in world.map.hallOrigin:
      setup.players.add ReplayPlayerSetup(id: player.int32,
        startX: origin.x.int32, startY: origin.y.int32)
    game.recorder = initReplayRecorder(setup)
    var action = ReplayAction(kind: ActionUpgradeTower,
      tick: DecisionTicks.uint32, playerId: 0,
      entityId: arena.tower, first: kind.ord.int32)
    let wire = decodeSubmission(encodeSubmission(action))
    doAssert wire.kind == ActionUpgradeTower and wire.playerId == action.playerId
    doAssert wire.entityId == action.entityId and wire.first == action.first
    action.validateAction(setup)
    game.recorder.record(action)
    let cloned = world.clone()
    let before = world.hash()
    action.append = true
    doAssert not world.applyReplayAction(action)
    action.append = false
    action.second = 1
    doAssert not world.applyReplayAction(action)
    action.second = 0
    doAssert world.hash() == before
    doAssert world.applyReplayAction(wire)
    doAssert cloned.applyReplayAction(action)
    for tick in 1 .. DecisionTicks:
      world.run(1)
      cloned.run(1)
      doAssert world.hash() == cloned.hash()
      game.recorder.recordHash(game.stateHash())
    let decoded = decodeReplay(encodeReplay(game.recorder.data))
    doAssert decoded.actions.len == 1
    doAssert decoded.actions[0].kind == ActionUpgradeTower
    doAssert decoded.actions[0].first == kind.ord.int32

echo "Tower upgrade lifecycle, weapons, determinism and replay tests passed"
