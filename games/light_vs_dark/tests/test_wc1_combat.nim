## Exercises Orc projectiles and completed building shields through real hits.
import trafficfixture

proc run(world: World, ticks: int32) =
  ## Advances the authoritative simulation without bots or rendering.
  for tick in 0 ..< ticks:
    world.tickWorld(nil)

proc fixture(players = 2): World =
  ## Retains registered halls and mines around an open combat area.
  result = trafficFixture(0, "open").world
  if players > 2:
    var map = result.map
    map.hallOrigin.add tile2(3, 72)
    if players > 3:
      map.hallOrigin.add tile2(72, 3)
    result = newWorld(map, TickRate * 120)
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
    neighbour = world.addUnit(1, KnightUnit, tile2(26, 21))
    before = neighbour.hp
  world.players[1].researchLevels[RunedPlating] = 2
  doAssert world.hit(catapult, farm) == 251
  doAssert neighbour.hp == before - 63

block manualCatapultSplashHitsOwnedAndAlliedUnits:
  for friendlyOwner in [0'i32, 2'i32]:
    let
      world = fixture(3)
      catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
      enemy = world.addUnit(1, KnightUnit, tile2(26, 20))
      friendly = world.addUnit(friendlyOwner, KnightUnit, tile2(26, 21))
    world.diplomacy.pairs[world.diplomacy.pairIndex(0, 2)].state = Allied
    world.players[friendlyOwner].researchLevels[RunedPlating] = 2
    enemy.hp = 1000
    friendly.hp = 1000
    discard world.hit(catapult, enemy.id)
    doAssert friendly.hp == 937,
      "An explicitly ordered stone must splash owned and allied units"

block automaticCatapultFireWaitsForOwnedAndAlliedUnitsToClear:
  for friendlyOwner in [0'i32, 2'i32]:
    let
      world = fixture(3)
      catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
      enemy = world.addUnit(1, KnightUnit, tile2(26, 20))
      friendly = world.addUnit(friendlyOwner, KnightUnit, tile2(26, 21))
    world.diplomacy.pairs[world.diplomacy.pairIndex(0, 2)].state = Allied
    enemy.hp = 1000
    friendly.hp = 1000
    catapult.holdPosition = false
    world.rebuildVision()
    world.run(TickRate * 3)
    doAssert world.projectiles.len == 0 and enemy.hp == 1000
    doAssert friendly.hp == 1000
    world.place(friendly, tile2(30, 24))
    world.rebuildVision()
    world.run(TickRate * 3)
    doAssert enemy.hp < 1000,
      "Automatic fire must resume once the splash zone is clear"
    doAssert friendly.hp == 1000

block automaticWindupRechecksButAirborneStonesKeepTheirDamage:
  for airborne in [false, true]:
    let
      world = fixture()
      catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
      enemy = world.addUnit(1, KnightUnit, tile2(26, 20))
      friendly = world.addUnit(0, KnightUnit, tile2(30, 24))
    enemy.hp = 1000
    friendly.hp = 1000
    catapult.holdPosition = false
    world.rebuildVision()
    for tick in 0 ..< TickRate * 3:
      world.tickWorld(nil)
      if world.projectiles.len > 0 and
          (not airborne or world.projectiles[0].impactTick > 0):
        break
    doAssert world.projectiles.len == 1
    doAssert (world.projectiles[0].impactTick > 0) == airborne
    world.place(friendly, tile2(26, 21))
    world.run(TickRate * 3)
    if airborne:
      doAssert enemy.hp < 1000 and friendly.hp == 937,
        "Friendlies entering after launch still receive splash damage"
    else:
      doAssert enemy.hp == 1000 and friendly.hp == 1000,
        "Unsafe automatic windups must be cancelled before release"

block catapultsHaveAFourTileMinimumRange:
  for gap in [3'i32, 4'i32]:
    let
      world = fixture()
      catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
      enemy = world.addUnit(1, KnightUnit, tile2(20 + gap, 20))
    enemy.hp = 1000
    world.rebuildVision()
    doAssert world.applyAttack(0, catapult.id, enemy.id)
    world.tickWorld(nil)
    if gap < 4:
      doAssert catapult.cooldown == 0 and world.projectiles.len == 0
      doAssert length(catapult.body.pos - enemy.body.pos) >= fixed(gap),
        "A catapult must not chase closer to a target inside its minimum range"
    else:
      for tick in 0 ..< TickRate * 3:
        if world.projectiles.len > 0: break
        world.tickWorld(nil)
      doAssert world.projectiles.len == 1,
        "A target exactly four tiles away must be in firing range"

block targetsEnteringMinimumRangeCancelUnreleasedStones:
  let
    world = fixture()
    catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
    enemy = world.addUnit(1, KnightUnit, tile2(26, 20))
  enemy.hp = 1000
  world.rebuildVision()
  doAssert world.applyAttack(0, catapult.id, enemy.id)
  for tick in 0 ..< TickRate * 3:
    world.tickWorld(nil)
    if world.projectiles.len > 0: break
  doAssert world.projectiles.len == 1
  doAssert world.projectiles[0].impactTick == 0
  world.place(enemy, tile2(23, 20))
  world.run(CatapultWindupTicks)
  doAssert world.projectiles.len == 0 and enemy.hp == 1000,
    "Minimum range must be rechecked when a winding catapult releases"

block distantGroundOrdersWalkIntoRangeBeforeFiring:
  let
    world = fixture()
    catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
    start = catapult.body.pos
    aim = fixedVec2(33.5'fx, 20.5'fx)
  doAssert world.applyHoldFire(0, catapult.id, true)
  doAssert world.applyAttackGround(0, catapult.id, 33, 20)
  for tick in 0 ..< TickRate * 30:
    world.tickWorld(nil)
    if world.projectiles.len > 0 and world.projectiles[0].impactTick > 0:
      break
  doAssert world.projectiles.len == 1,
    "An unobstructed distant ground order must walk into range and fire"
  let shot = world.projectiles[0]
  doAssert shot.targetId == NoEntity and shot.destination == aim
  doAssert catapult.body.pos != start
  doAssert length(shot.destination - shot.origin) >= 4'fx
  doAssert length(shot.destination - shot.origin) <= 8.5'fx

block groundImpactsRevealOnlyToHostileVictims:
  for building in [false, true]:
    let
      world = fixture(4)
      catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
      owned = world.addUnit(0, PeonUnit, tile2(27, 22))
      allied = world.addUnit(2, PeonUnit, tile2(25, 22))
    world.diplomacy.pairs[world.diplomacy.pairIndex(0, 2)].state = Allied
    owned.hp = 1000
    allied.hp = 1000
    discard world.addUnit(3, PeonUnit, tile2(32, 25))
    let victim =
      if building:
        let worker = world.addUnit(1, PeonUnit, tile2(35, 35))
        world.complete(worker, FarmBuilding, 25, 20)
      else:
        let enemy = world.addUnit(1, PeonUnit, tile2(26, 21))
        enemy.hp = 1000
        enemy.id
    let health = world.health(victim)
    world.rebuildVision()
    doAssert not world.visible(1, catapult.tile)
    doAssert not world.visible(3, catapult.tile)
    doAssert world.applyAttackGround(0, catapult.id, 26, 21)
    for tick in 0 ..< TickRate * 3:
      world.tickWorld(nil)
      if world.projectiles.len > 0 and world.projectiles[0].impactTick > 0:
        break
    doAssert world.projectiles.len == 1
    let shot = world.projectiles[0]
    doAssert shot.targetId == NoEntity
    doAssert world.rangedReveals.len == 0
    world.run(shot.impactTick - world.tick - 1)
    doAssert world.rangedReveals.len == 0
    doAssert not world.visible(1, catapult.tile)
    world.tickWorld(nil)
    doAssert world.health(victim) < health
    doAssert owned.hp == 937 and allied.hp == 937
    doAssert world.rangedReveals.len == 1
    let reveal = world.rangedReveals[0]
    doAssert reveal.sourceId == catapult.id and reveal.recipient == 1
    doAssert reveal.expiresTick == world.tick + RangedRevealTicks
    doAssert world.visible(1, catapult.tile)
    doAssert not world.visible(3, catapult.tile),
      "An uninvolved player must not receive a ground-shot reveal"

echo "WC1 combat and catapult friendly fire, shot safety and minimum range passed"
