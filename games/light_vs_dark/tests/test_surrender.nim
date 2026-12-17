## Concessions transfer living assets through deterministic game commands.
import trafficfixture, constructionfixture

proc hall(world: World, owner: int32): int32 =
  ## Finds the owner's living Town Hall.
  for building in world.buildings:
    if building.owner == owner and building.kind == TownHallBuilding and
        building.state != BuildingDying:
      return building.id
  NoEntity

proc teamWorld(): World =
  ## Creates two teams of three on an open map.
  var map = openTrafficMap(4)
  map.hallOrigin.add tile2(40, 3)
  map.hallOrigin.add tile2(40, 72)
  newWorld(map, 10000, DiplomacySettings(teams: @[0'i32, 0, 1, 1, 1, 0]))

block transferAndVictory:
  let world = teamWorld()
  let
    home = world.hall(0)
    worker = world.units[0].id
    mover = world.units[1].id
    mine = world.buildingIndex(FirstMineId)
    workerIndex = world.unitIndex(worker)
    site = world.addFixtureBuilding(0, FarmBuilding, 18, 18,
      state = BuildingUnderConstruction)
    tower = world.addFixtureBuilding(0, TowerBuilding, 24, 24,
      upgrade = GuardTowerUpgrade)
    recipient = 5'i32
  # The strongest ally inherits, even when an enemy has a higher score.
  world.players[4].goldGathered = 1000000
  world.players[recipient].goldGathered = 10000
  doAssert world.units[workerIndex].owner == 0
  world.units[workerIndex].state = UnitInMine
  world.units[workerIndex].sourceId = FirstMineId
  world.occupancy[world.map.tileIndex(world.units[workerIndex].tile)] = 0
  world.buildings[mine].minersInside = 1
  dec world.units[world.unitIndex(mover)].hp
  dec world.buildings[world.buildingIndex(home)].hp
  doAssert world.applyMove(0, mover, 42, 40)
  doAssert world.applyMove(0, mover, 43, 40, append = true)
  doAssert world.applyBuild(0, mover, BarracksBuilding.ord.int32, 30, 30,
    append = true)
  let blueprint = world.units[world.unitIndex(mover)].orderQueue[^1].buildId
  doAssert blueprint != NoEntity
  doAssert world.applyTrain(0, blueprint, SoldierUnit.ord.int32, deferred = true)
  doAssert world.pathQueues[0].len > 0
  doAssert world.applyTrain(0, home, PeonUnit.ord.int32)
  for owner in [0'i32, recipient]:
    world.projectiles.add Projectile(owner: owner)
    world.spellEffects.add SpellEffect(owner: owner, kind: DarkVisionSpell,
      expiresTick: 1000, origin: tile2(40, 40))
  world.projectiles.add Projectile(owner: recipient, kind: UnitArrow,
    targetId: mover, impactTick: 1)
  let
    initial = world.clone()
    peer = world.clone()
  doAssert world.applySurrender(0)
  doAssert peer.applySurrender(0)
  doAssert world.players[0].surrendered and world.players[0].defeated
  doAssert world.players[0].hallLossDeadline == 0
  doAssert world.players[0].foodUsed == 0
  doAssert world.players[0].foodCap == 0
  doAssert world.players[0].unitsLost == initial.players[0].unitsLost
  doAssert world.players[0].buildingsLost == initial.players[0].buildingsLost
  doAssert world.players[recipient].foodUsed ==
    initial.players[recipient].foodUsed + initial.players[0].foodUsed
  doAssert world.players[recipient].foodCap ==
    initial.players[recipient].foodCap + initial.players[0].foodCap
  doAssert world.players[recipient].gold == initial.players[recipient].gold
  doAssert world.players[recipient].wood == initial.players[recipient].wood
  doAssert world.entityAlive(FirstMineId)
  doAssert world.ghostProducer(blueprint).id == NoEntity
  for old in initial.units:
    let unit = world.units[world.unitIndex(old.id)]
    doAssert unit.hp == old.hp and unit.state != UnitDying
    if old.owner == 0:
      doAssert unit.owner == recipient
      doAssert not unit.hasGoal and unit.orderQueue.len == 0
    else:
      doAssert unit.owner == old.owner
  for old in initial.buildings:
    let building = world.buildings[world.buildingIndex(old.id)]
    doAssert building.hp == old.hp and building.state == old.state
    if old.owner == 0:
      doAssert building.owner == recipient
      doAssert building.queueLength == 0
      for y in 0 ..< building.footprint.depth:
        for x in 0 ..< building.footprint.width:
          doAssert world.blocker[world.map.tileIndex(
            building.origin.x.int32 + x, building.origin.y.int32 + y)] == old.id
    else:
      doAssert building.owner == old.owner
  doAssert world.buildings[world.buildingIndex(site)].buildTicks ==
    initial.buildings[initial.buildingIndex(site)].buildTicks
  doAssert world.buildings[world.buildingIndex(tower)].towerUpgrade ==
    GuardTowerUpgrade
  doAssert world.pathQueues[0].len == 0
  doAssert world.projectiles.len == 2
  for shot in world.projectiles:
    doAssert shot.owner == recipient
  doAssert world.spellEffects.len == 1 and world.spellEffects[0].owner == recipient
  doAssert not world.applyMove(0, mover, 40, 40)
  doAssert not world.applyTrain(0, home, PeonUnit.ord.int32)
  let baseline = Game(world: world).stateHash()
  doAssert not world.applySurrender(0)
  doAssert not world.applySurrender(-1)
  doAssert not world.applySurrender(6)
  doAssert baseline == Game(world: world).stateHash()
  doAssert baseline == Game(world: peer).stateHash()
  doAssert world.applyMove(recipient, mover, 40, 40)
  doAssert peer.applyMove(recipient, mover, 40, 40)
  world.tickWorld(nil)
  peer.tickWorld(nil)
  doAssert Game(world: world).stateHash() == Game(world: peer).stateHash()
  doAssert world.units[world.unitIndex(mover)].hp ==
    initial.units[initial.unitIndex(mover)].hp
  doAssert world.units[world.unitIndex(worker)].state != UnitInMine
  doAssert world.buildings[mine].minersInside == 0
  doAssert not world.over, "A surrendered teammate must not end the match"
  doAssert world.applySurrender(1)
  doAssert world.applySurrender(5)
  world.tickWorld(nil)
  doAssert world.over and world.winner == 2
  doAssert world.buildingOwner(home) == recipient
  doAssert not world.applySurrender(2), "Finished matches reject concessions"
echo "PASS surrender transfers living assets to the strongest ally in a 3v3"

block tiedAllies:
  let
    world = teamWorld()
    home = world.hall(0)
  doAssert world.score(1) == world.score(5)
  doAssert world.applySurrender(0)
  doAssert world.buildingOwner(home) == 1
echo "PASS equally scored allies are ordered by player slot"

block lastMemberOfThreeTeams:
  let
    world = newWorld(openTrafficMap(4), 10000,
      DiplomacySettings(teams: @[0'i32, 0, 1, 2]))
    home = world.hall(0)
    worker = world.units[0].id
  doAssert world.applySurrender(0)
  doAssert world.buildingOwner(home) == 1 and world.unitOwner(worker) == 1
  doAssert world.applyMove(1, worker, 40, 40)
  doAssert world.applyMove(1, worker, 42, 40, append = true)
  doAssert world.applyTrain(1, home, PeonUnit.ord.int32)
  doAssert world.applySetRally(1, home, 40, 40)
  doAssert world.applySurrender(1)
  let
    abandoned = world.units[world.unitIndex(worker)]
    building = world.buildings[world.buildingIndex(home)]
  doAssert abandoned.owner == 1 and abandoned.state == UnitIdle
  doAssert abandoned.orderQueue.len == 0 and not abandoned.hasGoal
  doAssert building.owner == 1 and not building.hasRally
  doAssert building.queueLength == 0
  doAssert world.players[1].surrendered and world.players[1].defeated
  for player in 0'i32 .. 3'i32:
    doAssert not world.applyMove(player, worker, 40, 40)
    doAssert not world.applyTrain(player, home, PeonUnit.ord.int32)
    doAssert not world.applySetRally(player, home, 40, 40)
    doAssert not world.applyCancel(player, home)
  for enemy in [2'i32, 3'i32]:
    doAssert world.atWar(1, enemy) and world.atWar(enemy, 1)
  world.tickWorld(nil)
  doAssert not world.over
  doAssert world.applySurrender(3)
  world.tickWorld(nil)
  doAssert world.over and world.winner == 2
echo "PASS abandoned armies cannot prevent victory"

block commonHostileTeam:
  let
    world = newWorld(openTrafficMap(4), 10000)
    tower = world.addFixtureBuilding(0, TowerBuilding, 20, 20,
      upgrade = GuardTowerUpgrade)
    towerHp = world.buildings[world.buildingIndex(tower)].hp
    home = world.hall(0)
    guard = world.spawnUnit(1, SoldierUnit, tile2(24, 20))
    soldier = world.units[world.unitIndex(guard)]
    before = soldier.hp
  doAssert world.applyHoldFire(1, guard, true)
  doAssert world.applySurrender(0)
  # The tower starts out hostile to the still-controlled soldier.
  for tick in 0 ..< TickRate:
    world.tickWorld(nil)
    if world.projectiles.len > 0: break
  doAssert world.projectiles.len > 0
  doAssert world.projectiles[0].targetId == guard
  doAssert world.applySurrender(1)
  doAssert world.diplomacy.relation(0, 1).state == Allied
  doAssert world.towerTarget(world.buildings[world.buildingIndex(tower)]) == NoEntity
  for player in 0'i32 .. 3'i32:
    doAssert not world.applyMove(player, guard, 40, 40)
    doAssert not world.applyTrain(player, home, PeonUnit.ord.int32)
  for owner in [0'i32, 1'i32]:
    for enemy in [2'i32, 3'i32]:
      doAssert world.atWar(owner, enemy) and world.atWar(enemy, owner)
  # Only the tower can reach the first target. Only the guard can reach the second.
  let
    left = world.spawnUnit(2, SoldierUnit, tile2(17, 20))
    right = world.spawnUnit(3, SoldierUnit, tile2(28, 20))
    first = world.units[world.unitIndex(left)]
    second = world.units[world.unitIndex(right)]
  for target in [first, second]:
    doAssert world.applyHoldFire(target.owner, target.id, true)
    doAssert world.applyHoldPosition(target.owner, target.id, true)
  for tick in 0 ..< TickRate * 6:
    world.tickWorld(nil)
    if first.hp < before and second.hp < before: break
  doAssert soldier.hp == before, "An arrow in flight must spare a new teammate"
  doAssert world.buildings[world.buildingIndex(tower)].hp == towerHp
  doAssert first.hp < before and second.hp < before
  doAssert not world.over
  doAssert world.applySurrender(2)
  world.tickWorld(nil)
  doAssert world.over and world.winner == 3
echo "PASS abandoned armies share an uncontrolled team and only attack active players"

block abandonedStoneInFlight:
  let
    world = newWorld(openTrafficMap(4), 10000)
    siege = world.spawnUnit(0, CatapultUnit, tile2(20, 20))
    target = world.spawnUnit(1, CatapultUnit, tile2(26, 20))
  doAssert world.applyHoldFire(1, target, true)
  doAssert world.applySurrender(0)
  for tick in 0 ..< TickRate * 4:
    world.tickWorld(nil)
    if world.projectiles.len > 0 and world.projectiles[0].impactTick > 0: break
  doAssert world.projectiles.len == 1
  let shot = world.projectiles[0]
  doAssert shot.kind == SiegeStone and shot.sourceId == siege and shot.targetId == target
  doAssert shot.impactTick > world.tick
  # All three catapults stay inside the blast. Only the active player takes damage.
  let
    neighbor = world.spawnUnit(1, CatapultUnit, tile2(26, 21))
    enemy = world.spawnUnit(2, CatapultUnit, tile2(26, 19))
    before = world.units[world.unitIndex(target)].hp
  doAssert world.applyHoldFire(2, enemy, true)
  doAssert world.applySurrender(1)
  for tick in world.tick ..< shot.impactTick:
    world.tickWorld(nil)
  for id in [target, neighbor]:
    let unit = world.units[world.unitIndex(id)]
    doAssert catapultSplashContains(shot.destination, unit.body.pos)
    doAssert unit.hp == before
  doAssert world.units[world.unitIndex(enemy)].hp == before - unitOf(0, CatapultUnit).splash
echo "PASS airborne hostile siege stones spare new teammates on impact"

block abandonedDefensesFightFormerNeutrals:
  let
    world = newWorld(openTrafficMap(3), 10000,
      DiplomacySettings(enabled: true, neutralStart: true))
    tower = world.addFixtureBuilding(0, TowerBuilding, 20, 20,
      upgrade = GuardTowerUpgrade)
    guard = world.spawnUnit(0, SoldierUnit, tile2(40, 30))
    nearTower = world.spawnUnit(1, SoldierUnit, tile2(24, 20))
    nearGuard = world.spawnUnit(2, SoldierUnit, tile2(44, 30))
    first = world.units[world.unitIndex(nearTower)]
    second = world.units[world.unitIndex(nearGuard)]
    beforeTower = first.hp
    beforeGuard = second.hp
  doAssert world.applyHoldFire(0, guard, true)
  doAssert world.applyHoldPosition(0, guard, true)
  for target in [first, second]:
    doAssert world.applyHoldFire(target.owner, target.id, true)
    doAssert world.applyHoldPosition(target.owner, target.id, true)
  doAssert world.applyDiplomacy(0, 1, OfferAlliance)
  doAssert world.applyDiplomacy(1, 0, OfferAlliance)
  doAssert world.applyDiplomacy(1, 0, EndAlliance)
  doAssert world.diplomacy.relation(0, 1).state == AllianceEnding
  doAssert world.diplomacy.relation(0, 2).state == Neutral
  doAssert world.applySurrender(0)
  doAssert world.unitOwner(guard) == 0 and world.buildingOwner(tower) == 0
  doAssert not world.applyHoldFire(0, guard, true)
  for enemy in [1'i32, 2'i32]:
    doAssert world.atWar(0, enemy) and world.atWar(enemy, 0)
    doAssert not world.diplomacy.sharesVision(0, enemy)
  doAssert not world.atWar(1, 2)
  for tick in 0 ..< TickRate * 6:
    world.tickWorld(nil)
    if first.hp < beforeTower and second.hp < beforeGuard: break
  doAssert not world.over
  doAssert first.hp < beforeTower, "An abandoned Guard Tower must still fire"
  doAssert second.hp < beforeGuard, "An abandoned soldier must pursue and attack"
echo "PASS abandoned defenders attack without a controller"

block negotiatedAlliance:
  let
    world = newWorld(openTrafficMap(3), 10000,
      DiplomacySettings(enabled: true, neutralStart: true))
    home = world.hall(0)
  doAssert world.applyDiplomacy(0, 2, OfferAlliance)
  doAssert world.applyDiplomacy(2, 0, OfferAlliance)
  doAssert world.applySurrender(0)
  doAssert world.buildingOwner(home) == 2
  doAssert world.applyTrain(2, home, PeonUnit.ord.int32)
echo "PASS negotiated allies can inherit a surrendered base"

block simultaneousConcessions:
  let world = trafficFixture(0, "open").world
  doAssert world.applySurrender(0)
  doAssert world.applySurrender(1)
  doAssert not world.over, "Resolve victory after the whole command batch"
  world.tickWorld(nil)
  doAssert world.over and world.winner == -1
echo "PASS simultaneous concessions produce a draw"

block oneAgainstOne:
  let
    world = newWorld(openTrafficMap(), 10000)
    home = world.hall(1)
    worker = world.units[^1].id
  doAssert world.applySurrender(1)
  world.tickWorld(nil)
  doAssert world.over and world.winner == 0
  doAssert world.buildingOwner(home) == 1 and world.unitOwner(worker) == 1
echo "PASS a single opponent's concession awards victory without a transfer"

block snapshotAndHash:
  let
    world = trafficFixture(0, "open").world
    peer = world.clone()
    baseline = Game(world: world).stateHash()
  peer.players[0].surrendered = true
  doAssert Game(world: peer).stateHash() != baseline
  peer.restore(world)
  doAssert Game(world: peer).stateHash() == baseline
  doAssert world.applySurrender(0)
  peer.restore(world)
  doAssert peer.players[0].surrendered
  doAssert Game(world: peer).stateHash() == Game(world: world).stateHash()
echo "PASS surrender status survives snapshots and changes the state hash"
