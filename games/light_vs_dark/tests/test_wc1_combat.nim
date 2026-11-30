## Exercises Orc projectiles and completed building shields through real hits.
import trafficfixture

proc run(world: World, ticks: int32) =
  ## Advances the authoritative simulation without bots or rendering.
  for tick in 0 ..< ticks:
    world.tickWorld(nil)

proc fixture(): World =
  ## Retains registered halls and mines around an open combat area.
  result = trafficFixture(0, "open").world
  for player in result.players.mitems:
    player.gold = 20000
    player.wood = 20000
    player.foodUsed = 0

proc addUnit(world: World, owner: int32, kind: UnitKind, at: Tile2): Unit =
  ## Registers a stationary test subject with normal food accounting.
  let id = world.spawnUnit(owner, kind, at)
  result = world.units[world.unitIndex(id)]
  result.holdPosition = true
  world.players[owner].foodUsed += unitOf(owner, kind).food

proc complete(world: World, worker: Unit, kind: BuildingKind,
    x, y: int32): int32 =
  ## Registers a paid structure without waiting through construction.
  doAssert world.applyBuild(worker.owner, worker.id, kind.ord.int32, x, y)
  result = world.buildings[^1].id
  world.buildings[^1].state = BuildingComplete
  world.buildings[^1].hp = world.buildings[^1].maxHp
  world.buildings[^1].buildTicks = 0
  doAssert world.applyCancel(worker.owner, worker.id)

proc health(world: World, id: int32): int32 =
  ## Reads a registered target's remaining health after a real hit.
  if id.isUnitId:
    world.units[world.unitIndex(id)].hp
  else:
    world.buildings[world.buildingIndex(id)].hp

proc hit(world: World, attacker: Unit, target: int32): int32 =
  ## Resolves the first successful hit while preserving normal miss behavior.
  let before = world.health(target)
  attacker.cooldown = 0
  world.rebuildVision()
  doAssert world.applyAttack(attacker.owner, attacker.id, target)
  for tick in 0 ..< unitOf(attacker.owner, attacker.kind).cooldownTicks * 8:
    world.tickWorld(nil)
    if world.health(target) < before:
      result = before - world.health(target)
      doAssert world.applyCancel(attacker.owner, attacker.id)
      attacker.holdPosition = true
      return
  doAssert false, "The unobstructed target was never hit"

block bothAppearancesUseSpearmanShots:
  for owner in 0'i32 .. 1'i32:
    let
      world = fixture()
      archer = world.addUnit(owner, ArcherUnit, tile2(20, 20))
      enemy = world.addUnit(1 - owner, KnightUnit, tile2(24, 20))
    world.players[1 - owner].researchLevels[RunedPlating] = 2
    doAssert unitOf(owner, ArcherUnit).rangeTiles == 4
    doAssert world.hit(archer, enemy.id) == 5,
      "Orc ranged damage must pierce the target's armor for either appearance"

block catapultDirectHitsRespectMobileArmor:
  for owner in 0'i32 .. 1'i32:
    for level in 0'i32 .. 2'i32:
      let
        world = fixture()
        catapult = world.addUnit(owner, CatapultUnit, tile2(20, 20))
        enemy = world.addUnit(1 - owner, KnightUnit, tile2(24, 20))
      enemy.hp = 1000
      world.players[1 - owner].researchLevels[RunedPlating] = level
      doAssert world.hit(catapult, enemy.id) == 255 - (5 + 2 * level)

block completedShieldsProtectExistingAndNewBuildings:
  let
    world = fixture()
    worker = world.addUnit(1, PeonUnit, tile2(45, 45))
    farm = world.complete(worker, FarmBuilding, 24, 20)
  discard world.complete(worker, BarracksBuilding, 50, 50)
  let
    smith = world.complete(worker, BlacksmithBuilding, 54, 50)
    catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
    farmIndex = world.buildingIndex(farm)
    mineIndex = world.buildingIndex(FirstMineId)
  doAssert world.hit(catapult, farm) == 255
  for level in 1'i32 .. 2'i32:
    world.buildings[farmIndex].hp = world.buildings[farmIndex].maxHp
    let cost = researchStats(RunedPlating, level)
    doAssert world.applyResearch(1, smith, RunedPlating.ord.int32)
    world.run(cost.ticks - 1)
    doAssert world.buildingArmor(world.buildings[farmIndex]) == 2 * (level - 1)
    world.run(1)
    doAssert world.buildingArmor(world.buildings[farmIndex]) == 2 * level
    doAssert world.hit(catapult, farm) == 255 - 2 * level
    doAssert world.buildingArmor(world.buildings[mineIndex]) == 0
    let future = world.complete(worker, FarmBuilding, 30 + level * 4, 30)
    doAssert world.buildingArmor(
      world.buildings[world.buildingIndex(future)]) == 2 * level
  world.players[1].researchLevels[RunedPlating] = 3
  doAssert world.buildingArmor(world.buildings[farmIndex]) == 4

block splashRemainsPiercing:
  let
    world = fixture()
    worker = world.addUnit(1, PeonUnit, tile2(30, 30))
    farm = world.complete(worker, FarmBuilding, 24, 20)
    catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
    neighbour = world.addUnit(1, KnightUnit, tile2(24, 19))
    before = neighbour.hp
  world.players[1].researchLevels[RunedPlating] = 2
  doAssert world.hit(catapult, farm) == 251
  doAssert neighbour.hp == before - 63

echo "WC1 combat: Spearman shots, catapult armor and building shields passed"
