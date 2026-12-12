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
    recipient = 4'i32
  # The richest player is an ally. Only the strongest hostile inherits.
  world.players[1].goldGathered = 1000000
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
  doAssert not world.applySurrender(recipient), "Finished matches reject concessions"
echo "PASS surrender transfers living assets to the strongest enemy in a 3v3"

block tiedFfaRecipients:
  let
    world = newWorld(openTrafficMap(4), 10000)
    home = world.hall(3)
  doAssert world.score(0) == world.score(1)
  doAssert world.score(1) == world.score(2)
  doAssert world.applySurrender(3)
  doAssert world.buildingOwner(home) == 0
  doAssert not world.over
  world.tickWorld(nil)
  doAssert not world.over
echo "PASS equally scored FFA opponents are ordered by player slot"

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
  doAssert world.buildingOwner(home) == 0 and world.unitOwner(worker) == 0
echo "PASS a single opponent's concession awards victory"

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
