## Per-building defensive paths through authoritative actions and replay.
import constructionfixture
import fixxy, polyworld/[bodies, rngs], trafficfixture, ../[multiplayer, replays]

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
  result.selfPreservation = false
  world.players[player].foodUsed += unitOf(player, kind).food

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
  discard world.addFixtureBuilding(worker.owner, BarracksBuilding, 24, 20)
  result.mill = world.addFixtureBuilding(worker.owner, LumberMillBuilding, 20, 20)
  result.smith = world.addFixtureBuilding(worker.owner, BlacksmithBuilding, 28, 20)
  result.church = world.addFixtureBuilding(worker.owner, ChurchBuilding, 24, 24)
  result.tower = world.addFixtureBuilding(worker.owner, TowerBuilding, 30, 30)

proc hash(world: World): uint64 =
  ## Uses the same deterministic digest as network simulation and replays.
  Game(world: world).stateHash()

proc waitForShot(world: World, target: Unit) =
  ## Stops at the impact tick and verifies that launch alone does no damage.
  let before = target.hp
  for tick in 0 .. TowerStagger:
    world.tickWorld(nil)
    doAssert target.hp == before
    for shot in world.projectiles:
      if shot.targetId == target.id and shot.kind in {TowerArrow, CannonShell}:
        doAssert shot.impactTick > world.tick
        world.run(shot.impactTick - world.tick - 1)
        doAssert target.hp == before
        world.tickWorld(nil)
        doAssert target.hp < before
        return
  doAssert false, "An armed ready tower must fire within its targeting stagger"

proc assertRolledDamage(damage, maximumTenths: int32) =
  ## Checks the inclusive WC2 damage envelope after armor has been deducted.
  let
    roundedDown = maximumTenths div CombatStatScale
    roundedUp = (maximumTenths + CombatStatScale - 1) div CombatStatScale
  doAssert damage >= (roundedDown + 1) div 2 and damage <= roundedUp

proc weaponMaximumTenths(world: World, kind: TowerUpgrade, target: Unit): int32 =
  ## Derives the target-specific ceiling, including the piercing armor floor.
  let stats = towerUpgradeStats(kind)
  stats.piercing * CombatStatScale + max(0'i32,
    stats.basic * CombatStatScale - world.unitStats(target.owner, target.kind).armorTenths)

block watchTowerCanBeBuiltWithItsExactPriceAndNoTechnology:
  let world = trafficFixture(0, "open").world
  world.players[0].gold = 550
  world.players[0].wood = 200
  let worker = world.addUnit(0, PeonUnit, tile2(20, 20))
  doAssert world.applyBuild(0, worker.id, TowerBuilding.ord.int32, 22, 20)
  doAssert world.players[0].gold == 0 and world.players[0].wood == 0
  discard world.awaitFoundation(0, TowerBuilding, 22, 20)
  doAssert world.players[0].gold == 0 and world.players[0].wood == 0
  doAssert world.buildings[^1].buildTotal == 15 * TickRate
  doAssert world.buildings[^1].maxHp == 200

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
    world.players[0].gold = researchStats(research, 1).gold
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
    assertRolledDamage(health - enemy.hp, world.weaponMaximumTenths(kind, enemy))

block completedUpgradesPreserveDamageAndRepairsReachTheirNewMaximum:
  for (kind, upgradedHp) in [(GuardTowerUpgrade, 286'i32), (CannonTowerUpgrade, 387'i32)]:
    let
      arena = fixture()
      world = arena.world
      index = world.buildingIndex(arena.tower)
      stats = towerUpgradeStats(kind)
      baseHp = BuildingTable[TowerBuilding].hp
    doAssert world.buildings[index].hp == baseHp
    world.damageEntity(arena.tower, 37)
    doAssert world.applyUpgradeTower(0, arena.tower, kind.ord.int32)
    world.run(stats.ticks - 1)
    doAssert world.buildings[index].hp == baseHp - 37
    doAssert world.buildings[index].maxHp == baseHp
    world.run(1)
    doAssert world.buildings[index].maxHp == upgradedHp
    doAssert world.buildings[index].hp == upgradedHp - 37
    let
      worker = world.addUnit(0, PeonUnit, tile2(29, 30))
      gold = world.players[0].gold
      wood = world.players[0].wood
    doAssert world.canRepair(0, worker.id, arena.tower)
    doAssert world.applyRepair(0, worker.id, arena.tower)
    world.run(5 * WorkerRepairTicks + 2)
    doAssert world.buildings[index].hp == upgradedHp
    doAssert world.players[0].gold == gold - 5 * WorkerRepairGold
    doAssert world.players[0].wood == wood - 5 * WorkerRepairWood
    doAssert not world.canRepair(0, worker.id, arena.tower)

block everyTowerAddsItsBaseArmorToBothShieldTiers:
  let
    arena = fixture()
    world = arena.world
    index = world.buildingIndex(arena.tower)
    churchIndex = world.buildingIndex(arena.church)
  for kind in TowerUpgrade:
    world.buildings[index].towerUpgrade = kind
    for level in 0'i32 .. 2'i32:
      world.players[0].researchLevels[RunedPlating] = level
      doAssert world.buildingArmor(world.buildings[index]) == 20 + level * 2
      doAssert world.buildingArmor(world.buildings[churchIndex]) == level * 2

block cancellationAndDestructionAbandonThePaidUpgrade:
  for destroy in [false, true]:
    let
      arena = fixture()
      world = arena.world
      index = world.buildingIndex(arena.tower)
    world.damageEntity(arena.tower, 37)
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
      let baseHp = BuildingTable[TowerBuilding].hp
      doAssert world.buildings[index].hp == baseHp - 37
      doAssert world.buildings[index].maxHp == baseHp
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
  assertRolledDamage(health - enemy.hp,
    world.weaponMaximumTenths(GuardTowerUpgrade, enemy))
  let firstHitHealth = enemy.hp
  world.run(stats.cooldownTicks - 1)
  doAssert enemy.hp == firstHitHealth
  world.run(TowerStagger + 2)
  assertRolledDamage(firstHitHealth - enemy.hp,
    world.weaponMaximumTenths(GuardTowerUpgrade, enemy))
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
  assertRolledDamage(health - primary.hp,
    world.weaponMaximumTenths(CannonTowerUpgrade, primary))
  let
    maximumTenths = world.weaponMaximumTenths(CannonTowerUpgrade, neighbor)
    roundedDown = maximumTenths div CombatStatScale
    roundedUp = (maximumTenths + CombatStatScale - 1) div CombatStatScale
    firstHitHealth = primary.hp
  doAssert neighborHealth - neighbor.hp in
    ((roundedDown + 1) div 2 div 3) .. (roundedUp div 3)
  doAssert friend.hp == friendHealth
  doAssert close.hp == closeHealth and distant.hp == distantHealth
  world.run(stats.cooldownTicks - 1)
  doAssert primary.hp == firstHitHealth
  world.damageEntity(primary.id, primary.hp)
  world.damageEntity(neighbor.id, neighbor.hp)
  world.buildings[index].cooldown = 0
  world.run(TowerStagger + 1)
  doAssert close.hp == closeHealth and distant.hp == distantHealth
  world.place(distant, tile2(38, 30))
  world.waitForShot(distant)
  assertRolledDamage(distantHealth - distant.hp,
    world.weaponMaximumTenths(CannonTowerUpgrade, distant))

block armedTowersCanTargetHostileBuildings:
  for kind in [GuardTowerUpgrade, CannonTowerUpgrade]:
    let
      arena = fixture()
      world = arena.world
      index = world.buildingIndex(arena.tower)
      worker = world.addUnit(1, PeonUnit, tile2(45, 45))
      target = world.addFixtureBuilding(worker.owner, FarmBuilding, 35, 30)
      targetIndex = world.buildingIndex(target)
      health = world.buildings[targetIndex].hp
    world.buildings[index].towerUpgrade = kind
    world.run(TowerStagger + TickRate)
    assertRolledDamage(health - world.buildings[targetIndex].hp,
      towerUpgradeStats(kind).damage * CombatStatScale)

block guardRollsVaryAndPiercingSurvivesArmor:
  for armorLevel in [0'i32, 2'i32]:
    let
      arena = fixture()
      world = arena.world
      index = world.buildingIndex(arena.tower)
      target = world.addUnit(1, KnightUnit, tile2(34, 30))
    world.buildings[index].towerUpgrade = GuardTowerUpgrade
    world.players[1].researchLevels[RunedPlating] = armorLevel
    target.hp = 1000
    let identical = world.clone()
    var
      lowest = int32.high
      highest = 0'i32
    for shot in 0 ..< 16:
      let health = target.hp
      world.buildings[index].cooldown = 0
      identical.buildings[index].cooldown = 0
      world.waitForShot(target)
      identical.run(world.tick - identical.tick)
      let damage = health - target.hp
      doAssert damage in 6'i32 .. 12'i32,
        "Knight armor removes all four basic points, preserving 12 piercing"
      lowest = min(lowest, damage)
      highest = max(highest, damage)
      doAssert world.hash() == identical.hash()
    doAssert lowest < highest, "Damage must roll rather than always use its ceiling"

block cannonRollsEachVictimAfterArmorThenDividesAdjacentDamage:
  let
    arena = fixture()
    world = arena.world
    index = world.buildingIndex(arena.tower)
    target = world.addUnit(1, KnightUnit, tile2(34, 30))
    unarmored = world.addUnit(1, MageUnit, tile2(34, 31))
    armored = world.addUnit(1, KnightUnit, tile2(35, 30))
    friendly = world.addUnit(0, KnightUnit, tile2(33, 29))
    worker = world.addUnit(1, PeonUnit, tile2(45, 45))
    adjacent = world.addFixtureBuilding(worker.owner, TowerBuilding, 35, 31)
    adjacentIndex = world.buildingIndex(adjacent)
    targetHp = target.hp
    unarmoredHp = unarmored.hp
    armoredHp = armored.hp
    friendHp = friendly.hp
    buildingHp = world.buildings[adjacentIndex].hp
  world.buildings[index].towerUpgrade = CannonTowerUpgrade
  proc rollAgainstRider(rng: var Rng): int32 =
    # The unshielded Rider's 5.5 armor leaves a maximum of 44.5 damage.
    let maximum = 44 + int32(rng.below(CombatStatScale) < 5)
    rng.between((maximum + 1) div 2, maximum)
  var expected = world.rng
  let
    direct = expected.rollAgainstRider()
    unarmoredSplash = expected.between(25, 50) div 3
    armoredSplash = expected.rollAgainstRider() div 3
    buildingSplash = expected.between(15, 30) div 3
  world.waitForShot(target)
  doAssert target.hp == targetHp - direct
  doAssert unarmored.hp == unarmoredHp - unarmoredSplash
  doAssert armored.hp == armoredHp - armoredSplash
  doAssert friendly.hp == friendHp
  doAssert world.buildings[adjacentIndex].hp == buildingHp - buildingSplash
  doAssert world.rng.state == expected.state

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

block deferredTowerUpgradeQueuesAndFunds:
  let arena = fixture()
  let world = arena.world
  let stats = towerUpgradeStats(GuardTowerUpgrade)
  world.players[0].gold = 0
  world.players[0].wood = 0
  doAssert not world.canUpgradeTower(0, arena.tower, GuardTowerUpgrade.ord.int32)
  doAssert world.canUpgradeTower(0, arena.tower, GuardTowerUpgrade.ord.int32, deferred = true)
  doAssert world.applyUpgradeTower(0, arena.tower, GuardTowerUpgrade.ord.int32, deferred = true)
  let tower = addr world.buildings[world.buildingIndex(arena.tower)]
  doAssert tower.towerUpgradeTarget == GuardTowerUpgrade
  doAssert tower.towerUpgradeTicks == 0
  # Stays queued without resources.
  world.run(5)
  doAssert tower.towerUpgradeTicks == 0
  # Cancelling a queued unpaid upgrade clears it cleanly.
  doAssert world.applyCancel(0, arena.tower)
  doAssert tower.towerUpgradeTarget == NoTowerUpgrade
  # Re-queue deferred, then grant resources -> auto-funds and finishes.
  doAssert world.applyUpgradeTower(0, arena.tower, GuardTowerUpgrade.ord.int32, deferred = true)
  world.players[0].gold = stats.gold
  world.players[0].wood = stats.wood
  world.run(1)
  doAssert world.players[0].gold == 0 and world.players[0].wood == 0
  doAssert tower.towerUpgradeTicks > 0
  world.run(stats.ticks)
  doAssert tower.towerUpgrade == GuardTowerUpgrade

block catapultTurnsBeforeMovingAndDoesNotSnapOnRepath:
  let
    world = fixture().world
    catapult = world.addUnit(0, CatapultUnit, tile2(48, 55))
    start = catapult.body.pos
  doAssert world.applyMove(0, catapult.id, 48, 51)
  for tick in 1 .. 240:
    let heading = catapult.body.facing
    world.tickWorld(nil)
    doAssert abs(shortestTurn(heading, catapult.body.facing)) <= 0.10'fx
    if tick == 1:
      doAssert catapult.body.pos == start
      doAssert catapult.body.facing != heading
    if catapult.state == UnitIdle:
      break
  doAssert catapult.tile == tile2(48, 51) and catapult.state == UnitIdle

block unitsStartOnRouteFromTheirActualPositions:
  for kind in [PeonUnit, ArcherUnit, KnightUnit, CatapultUnit]:
    for obstructed in [false, true]:
      let
        world = fixture().world
        unit = world.addUnit(0, kind, tile2(48, 55))
        offset = fixedVec2(0.41'fx, 0.15'fx)
        obstacle = tile2(48, 57)
      doAssert world.applyMove(0, unit.id, 48, 55, offset)
      world.run(50)
      doAssert unit.state == UnitIdle
      let start = unit.body.pos
      doAssert start.x > 48.85'fx
      if obstructed:
        world.blocker[world.map.tileIndex(obstacle)] = TreeBlocker
      doAssert world.applyMove(0, unit.id, 48, 59, offset)
      var moved = false
      for _ in 0 ..< 360:
        world.tickWorld(nil)
        if unit.body.pos != start and not moved:
          moved = true
          if not obstructed:
            let step = unit.body.pos - start
            doAssert step.y > FixedZero
            if kind == KnightUnit:
              # The rider still faces the previous offset as it turns onto the route.
              doAssert step.x > FixedZero
              doAssert length(step) <= world.unitMoveSpeed(unit.owner, kind)
            else:
              doAssert step.x == FixedZero,
                "The first step must follow the clear route instead of recentering"
        doAssert unit.tile != obstacle or not obstructed
        if unit.state == UnitIdle:
          break
      doAssert moved and unit.state == UnitIdle
      doAssert unit.body.pos == start + fixedVec2(FixedZero, 4'fx)

block catapultFlightDelaysTheHitAndSurvivesShooterDeath:
  let
    world = fixture().world
    catapult = world.addUnit(0, CatapultUnit, tile2(48, 55))
    enemy = world.addUnit(1, KnightUnit, tile2(53, 55))
    neighbor = world.addUnit(1, KnightUnit, tile2(53, 56))
    neighborHealth = neighbor.hp
  enemy.hp = 1
  world.rebuildVision()
  doAssert world.applyAttack(0, catapult.id, enemy.id)
  world.tickWorld(nil)
  doAssert world.projectiles.len == 0, "A catapult must aim before firing"
  while world.projectiles.len == 0 and world.tick < TickRate * 2:
    world.tickWorld(nil)
  doAssert world.projectiles.len == 1
  let planned = world.projectiles[0]
  doAssert planned.kind == SiegeStone and planned.impactTick == 0
  doAssert planned.launchTick - world.tick == CatapultWindupTicks
  let cancelled = world.clone()
  cancelled.damageEntity(catapult.id, catapult.hp)
  cancelled.run(CatapultWindupTicks + 2 * TickRate)
  doAssert cancelled.units[cancelled.unitIndex(enemy.id)].hp == 1
  doAssert cancelled.projectiles.len == 0

  world.run(CatapultWindupTicks - 1)
  doAssert enemy.hp == 1 and world.projectiles[0].impactTick == 0
  world.tickWorld(nil)
  let impact = world.projectiles[0].impactTick
  doAssert impact > world.tick and enemy.hp == 1 and neighbor.hp == neighborHealth
  world.damageEntity(catapult.id, catapult.hp)
  let identical = world.clone()
  let noFlight = world.clone()
  noFlight.projectiles.setLen(0)
  doAssert world.hash() != noFlight.hash()
  world.run(impact - world.tick - 1)
  doAssert enemy.hp == 1 and neighbor.hp == neighborHealth
  world.tickWorld(nil)
  identical.run(impact - identical.tick)
  doAssert world.hash() == identical.hash()
  doAssert enemy.state == UnitDying
  doAssert neighbor.hp == neighborHealth - unitOf(0, CatapultUnit).splash
  doAssert world.projectileImpacts.len == 1 and world.projectiles.len == 0

block stoneLandsAtLaunchPointAndMovingTargetCanEscape:
  let
    world = fixture().world
    catapult = world.addUnit(0, CatapultUnit, tile2(48, 49))
    enemy = world.addUnit(1, ArcherUnit, tile2(48, 57))
    neighbor = world.addUnit(1, KnightUnit, tile2(47, 57))
    launchTarget = enemy.tile
    enemyHealth = enemy.hp
    neighborHealth = neighbor.hp
  world.rebuildVision()
  doAssert world.applyAttack(0, catapult.id, enemy.id)
  while world.projectiles.len == 0 or world.projectiles[0].impactTick == 0:
    doAssert world.tick < TickRate * 3
    world.tickWorld(nil)
  let shot = world.projectiles[0]
  doAssert shot.destination == enemy.body.pos
  doAssert world.applyMove(1, enemy.id, 48, 64)
  world.run(shot.impactTick - world.tick - 1)
  doAssert length(enemy.body.pos - shot.destination) > CatapultSplashRadius
  doAssert world.projectiles[0].destination == shot.destination
  doAssert enemy.hp == enemyHealth and neighbor.hp == neighborHealth
  # The replacement takes the direct hit while the stationary neighbor one
  # tile from the locked point takes the wider piercing splash.
  let replacement = world.addUnit(1, KnightUnit, launchTarget)
  replacement.body.pos.x += 0.18'fx
  world.tickWorld(nil)
  doAssert world.projectileImpacts[0].destination == shot.destination
  doAssert enemy.hp == enemyHealth
  doAssert replacement.state == UnitDying
  doAssert neighbor.hp == neighborHealth - unitOf(0, CatapultUnit).splash

block arrowsAndMagicTrackMovingTargetsUntilArrival:
  for (kind, shotKind, distance) in
      [(ArcherUnit, UnitArrow, 4'i32), (MageUnit, MagicShot, 2'i32)]:
    let
      world = fixture().world
      attacker = world.addUnit(0, kind, tile2(48, 55))
      x = 48 + distance
      enemy = world.addUnit(1, KnightUnit, tile2(x, 55))
    enemy.hp = 1
    world.rebuildVision()
    doAssert world.applyAttack(0, attacker.id, enemy.id)
    for attempt in 0'i32 ..< 8:
      while world.projectiles.len == 0:
        doAssert world.tick < TickRate * 50
        world.tickWorld(nil)
      let shot = world.projectiles[0]
      doAssert shot.kind == shotKind and shot.impactTick > world.tick
      world.place(enemy, tile2(x, 56 - attempt mod 2))
      world.run(shot.impactTick - world.tick - 1)
      doAssert enemy.hp == 1
      world.tickWorld(nil)
      doAssert world.projectileImpacts[0].destination == enemy.body.pos
      if enemy.state == UnitDying: break
    doAssert enemy.state == UnitDying

echo "Tower and catapult timing, weapon, determinism and replay tests passed"
