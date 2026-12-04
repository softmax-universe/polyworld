## Concessions eliminate only their owner through deterministic game commands.
import trafficfixture

proc hall(world: World, owner: int32): int32 =
  ## Finds the owner's living Town Hall.
  for building in world.buildings:
    if building.owner == owner and building.kind == TownHallBuilding and
        building.state != BuildingDying:
      return building.id
  NoEntity

proc teamWorld(): World =
  ## Creates two teammates against a third player on the fixed open map.
  var map = trafficFixture(0, "open").world.map
  map.hallOrigin.add tile2(3, 72)
  newWorld(map, 10000, DiplomacySettings(teams: @[0'i32, 0, 1]))

block cleanupAndVictory:
  let world = teamWorld()
  let
    home = world.hall(0)
    worker = world.units[0].id
    mine = world.buildingIndex(FirstMineId)
    workerIndex = world.unitIndex(worker)
  doAssert world.units[workerIndex].owner == 0
  world.units[workerIndex].state = UnitInMine
  world.units[workerIndex].sourceId = FirstMineId
  world.occupancy[world.map.tileIndex(world.units[workerIndex].tile)] = 0
  world.buildings[mine].minersInside = 1
  doAssert world.applyTrain(0, home, PeonUnit.ord.int32)
  for owner in 0'i32 .. 2'i32:
    world.projectiles.add Projectile(owner: owner)
    world.spellEffects.add SpellEffect(owner: owner, kind: DarkVisionSpell,
      expiresTick: 1000, origin: tile2(40, 40))
  let peer = world.clone()
  doAssert world.applySurrender(0)
  doAssert peer.applySurrender(0)
  doAssert world.players[0].surrendered and world.players[0].defeated
  doAssert world.players[0].hallLossDeadline == 0
  doAssert world.players[0].foodUsed == 0
  doAssert world.players[0].foodCap == 0
  doAssert world.buildings[mine].minersInside == 0
  doAssert world.entityAlive(FirstMineId)
  for unit in world.units:
    if unit.owner == 0:
      doAssert unit.state == UnitDying and unit.hp == 0
      doAssert not unit.hasGoal and unit.orderQueue.len == 0
    else:
      doAssert unit.state != UnitDying and unit.hp > 0
  for building in world.buildings:
    if building.owner == 0:
      doAssert building.state == BuildingDying and building.hp == 0
      doAssert building.queueLength == 0
      for y in 0 ..< building.footprint.depth:
        for x in 0 ..< building.footprint.width:
          doAssert world.blocker[world.map.tileIndex(
            building.origin.x.int32 + x, building.origin.y.int32 + y)] == 0
  doAssert world.projectiles.len == 2 and world.spellEffects.len == 2
  for projectile in world.projectiles:
    doAssert projectile.owner != 0
  for effect in world.spellEffects:
    doAssert effect.owner != 0
  doAssert not world.applyMove(0, worker, 40, 40)
  doAssert not world.applyTrain(0, home, PeonUnit.ord.int32)
  let baseline = Game(world: world).stateHash()
  doAssert not world.applySurrender(0)
  doAssert not world.applySurrender(-1)
  doAssert not world.applySurrender(3)
  doAssert baseline == Game(world: world).stateHash()
  doAssert baseline == Game(world: peer).stateHash()
  world.tickWorld(nil)
  peer.tickWorld(nil)
  doAssert Game(world: world).stateHash() == Game(world: peer).stateHash()
  doAssert not world.over, "A surrendered teammate must not end the match"
  doAssert world.applySurrender(2)
  world.tickWorld(nil)
  doAssert world.over and world.winner == 1
  doAssert not world.applySurrender(1), "Finished matches reject concessions"
echo "PASS surrender clears forces, production and effects; teammates continue"

block simultaneousConcessions:
  let world = trafficFixture(0, "open").world
  doAssert world.applySurrender(0)
  doAssert world.applySurrender(1)
  doAssert not world.over, "Resolve victory after the whole command batch"
  world.tickWorld(nil)
  doAssert world.over and world.winner == -1
echo "PASS simultaneous concessions produce a draw"

block oneAgainstOne:
  let world = trafficFixture(0, "open").world
  doAssert world.applySurrender(1)
  world.tickWorld(nil)
  doAssert world.over and world.winner == 0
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
