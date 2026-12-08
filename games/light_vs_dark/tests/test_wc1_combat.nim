## Exercises Orc projectiles and completed building shields through real hits.
import polyworld/rngs
import constructionfixture
import trafficfixture

const ExpectedSplashRadius = 1.20'fx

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
  result.selfPreservation = false
  world.players[owner].foodUsed += unitOf(owner, kind).food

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

proc placeAt(world: World, unit: Unit, point: FixedVec2) =
  world.place(unit, tile2(whole(point.x), whole(point.y)))
  unit.body.pos = point

proc groundImpact(world: World, catapult: Unit, point: FixedVec2) =
  let
    at = tile2(whole(point.x), whole(point.y))
    center = fixedVec2(fixed(at.x.int32) + FixedHalf, fixed(at.y.int32) + FixedHalf)
  world.rebuildVision()
  doAssert world.applyAttackGround(catapult.owner, catapult.id, at.x, at.y,
    offset = point - center)
  for _ in 0 ..< TickRate * 5:
    world.tickWorld(nil)
    for shot in world.projectileImpacts:
      if shot.sourceId == catapult.id:
        doAssert shot.destination == point
        return
  doAssert false, "The ground shot never landed"

block bothAppearancesUseSpearmanShots:
  for owner in 0'i32 .. 1'i32:
    let
      world = fixture()
      archer = world.addUnit(owner, ArcherUnit, tile2(20, 20))
      enemy = world.addUnit(1 - owner, KnightUnit, tile2(24, 20))
    world.players[1 - owner].researchLevels[RunedPlating] = 2
    doAssert unitOf(owner, ArcherUnit).rangeTiles == 4
    var damages: set[uint8]
    for _ in 0 ..< 12:
      enemy.hp = 1000
      var expected = world.rng
      while expected.chance(AttackMissPercent): discard
      let
        damage = world.hit(archer, enemy.id)
        rounded = if expected.below(CombatStatScale) < 5: 5 else: 4
      doAssert world.rng.state == expected.state
      doAssert damage == rounded,
        "A successful Archer shot must deal 4.5 piercing damage on average"
      damages.incl damage.uint8
    doAssert damages == {4'u8, 5'u8}

block ridersDealTenPercentMoreDamage:
  for owner in 0'i32 .. 1'i32:
    let
      world = fixture()
      rider = world.addUnit(owner, KnightUnit, tile2(20, 20))
      enemy = world.addUnit(1 - owner, PeonUnit, tile2(21, 20))
    enemy.standGround = true
    enemy.holdFire = true
    var damages: set[uint8]
    for _ in 0 ..< 12:
      enemy.hp = 1000
      var expected = world.rng
      while expected.chance(AttackMissPercent): discard
      let
        damage = world.hit(rider, enemy.id)
        rounded = if expected.below(CombatStatScale) < 4: 16 else: 15
      doAssert world.rng.state == expected.state and damage == rounded
      damages.incl damage.uint8
    doAssert damages == {15'u8, 16'u8}

block catapultDirectHitsRespectMobileArmor:
  for owner in 0'i32 .. 1'i32:
    for level in 0'i32 .. 2'i32:
      let
        world = fixture()
        catapult = world.addUnit(owner, CatapultUnit, tile2(20, 20))
        enemy = world.addUnit(1 - owner, KnightUnit, tile2(24, 20))
      enemy.hp = 1000
      world.players[1 - owner].researchLevels[RunedPlating] = level
      var expected = world.rng
      let rounded = 249 - 2 * level + int32(expected.below(CombatStatScale) < 5)
      doAssert world.hit(catapult, enemy.id) == rounded
      doAssert world.rng.state == expected.state

block completedShieldsProtectExistingAndNewBuildings:
  let
    world = fixture()
    worker = world.addUnit(1, PeonUnit, tile2(45, 45))
    farm = world.addFixtureBuilding(worker.owner, FarmBuilding, 24, 20)
  discard world.addFixtureBuilding(worker.owner, BarracksBuilding, 50, 50)
  let
    smith = world.addFixtureBuilding(worker.owner, BlacksmithBuilding, 54, 50)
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
    let future = world.addFixtureBuilding(worker.owner, FarmBuilding, 30 + level * 4, 30)
    doAssert world.buildingArmor(
      world.buildings[world.buildingIndex(future)]) == 2 * level
  world.players[1].researchLevels[RunedPlating] = 3
  doAssert world.buildingArmor(world.buildings[farmIndex]) == 4

block offCenterGroundShotHitsACircleAcrossTileBoundaries:
  let aim = fixedVec2(26.875'fx, 20.25'fx)
  # Each shot has one subject so body separation cannot change the sample.
  for owner in [0'i32, 1'i32, 2'i32]:
    for (offset, damage) in [
        (FixedVec2Zero, 245),
        (fixedVec2(ExpectedSplashRadius, 0'fx), 63),
        (fixedVec2(ExpectedSplashRadius + Fixed(1), 0'fx), 0),
        (fixedVec2(0.84'fx, 0.84'fx), 63),
        (fixedVec2(-0.86'fx, 0.86'fx), 0)]:
      let
        world = fixture(3)
        catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
        subject = world.addUnit(owner, KnightUnit, tile2(26, 20))
      world.diplomacy.pairs[world.diplomacy.pairIndex(0, 2)].state = Allied
      world.players[owner].researchLevels[RunedPlating] = 2
      world.placeAt(subject, aim + offset)
      subject.hp = 1000
      var expected = world.rng
      let dealt = if offset == FixedVec2Zero:
        damage + int32(expected.below(CombatStatScale) < 5)
        else: damage
      world.groundImpact(catapult, aim)
      doAssert subject.body.pos == aim + offset
      doAssert subject.hp == 1000 - dealt,
        "Direct hits respect armor; circular splash is piercing for any owner"

block blastIntersectsTheNearestEdgeOrCornerOfABuilding:
  let corner = fixedVec2(26'fx, 20'fx)
  for (offset, damage) in [
      (fixedVec2(0.5'fx, 0.5'fx), 255),
      (fixedVec2(-ExpectedSplashRadius, 1.5'fx), 63),
      (fixedVec2(-ExpectedSplashRadius - Fixed(1), 1.5'fx), 0),
      (fixedVec2(-0.84'fx, -0.84'fx), 63),
      (fixedVec2(-0.86'fx, -0.86'fx), 0)]:
    let
      world = fixture()
      catapult = world.addUnit(0, CatapultUnit, tile2(20, 20))
      farm = world.addFixtureBuilding(1, FarmBuilding, 26, 20)
      before = world.health(farm)
    world.groundImpact(catapult, corner + offset)
    doAssert world.health(farm) == before - damage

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
    world.rebuildVision()
    while (world.tick + 1 + catapult.id) mod AcquireStagger != 0:
      world.tickWorld(nil)
    # The friendly can be clear of the target's body and still inside its blast.
    catapult.holdPosition = false
    world.placeAt(friendly, enemy.body.pos + fixedVec2(1.10'fx, 0'fx))
    world.tickWorld(nil)
    doAssert catapult.targetId == NoEntity and catapult.cooldown == 0
    doAssert world.projectiles.len == 0
    world.place(enemy, tile2(26, 20))
    world.placeAt(friendly, enemy.body.pos + fixedVec2(0.90'fx, 0.90'fx))
    doAssert tileDistance(friendly.tile, enemy.tile) == 1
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
    let shot = world.projectiles[0]
    if airborne:
      world.place(enemy, tile2(28, 22))
      world.placeAt(friendly, shot.destination + fixedVec2(1.10'fx, 0'fx))
      world.run(shot.impactTick - world.tick)
      doAssert enemy.hp == 1000 and friendly.hp == 937,
        "Friendlies entering after launch still receive splash damage"
    else:
      world.run(shot.launchTick - world.tick - 1)
      world.placeAt(friendly, enemy.body.pos)
      world.tickWorld(nil)
      doAssert world.projectiles.len == 0 and catapult.cooldown == 0,
        "Unsafe automatic windups must be cancelled before release"
      doAssert enemy.hp == 1000 and friendly.hp == 1000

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
      # Outside the worker's seven-tile sight, within bombardment range.
      catapult = world.addUnit(0, CatapultUnit, tile2(19, 20))
      owned = world.addUnit(0, PeonUnit, tile2(27, 22))
      allied = world.addUnit(2, PeonUnit, tile2(25, 22))
    world.diplomacy.pairs[world.diplomacy.pairIndex(0, 2)].state = Allied
    owned.hp = 1000
    allied.hp = 1000
    discard world.addUnit(3, PeonUnit, tile2(32, 25))
    let victim =
      if building:
        let worker = world.addUnit(1, PeonUnit, tile2(35, 35))
        world.addFixtureBuilding(worker.owner, FarmBuilding, 25, 20)
      else:
        let enemy = world.addUnit(1, PeonUnit, tile2(26, 22))
        world.placeAt(enemy, fixedVec2(26.5'fx, 22.53'fx))
        enemy.hp = 1000
        enemy.id
    let
      health = world.health(victim)
      friendlyY = if building: 22.25'fx else: 22.11'fx
    world.placeAt(owned, fixedVec2(26.25'fx, friendlyY))
    world.placeAt(allied, fixedVec2(26.75'fx, friendlyY))
    world.rebuildVision()
    doAssert not world.visible(1, catapult.tile)
    doAssert not world.visible(3, catapult.tile)
    doAssert world.applyAttackGround(0, catapult.id, 26, 22,
      offset = fixedVec2(0'fx, -0.25'fx))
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
