## Body recovery is independent of diplomacy, ownership, or defeat status.
import trafficfixture

proc advanceTogether(world, peer: World, ticks: int) =
  ## Checks deterministic simulation while contact pressure resolves overlaps.
  for tick in 0 ..< ticks:
    world.tickWorld(nil)
    peer.tickWorld(nil)
    doAssert Game(world: world).stateHash() == Game(world: peer).stateHash(),
      "Contact recovery diverged at tick " & $world.tick

proc overlappingPair(relation: RelationState): World =
  ## Starts foreign owners at one exact point without autonomous combat.
  result = trafficFixture(0, "open").world
  let pair = result.diplomacy.pairIndex(0, 1)
  result.diplomacy.pairs[pair].state = relation
  for owner in 0'i32 .. 1'i32:
    let id = result.spawnUnit(owner, PeonUnit, tile2(40, 40))
    result.units[result.unitIndex(id)].holdPosition = true

for relation in [Neutral, Allied, AtWar]:
  block foreignBodiesSeparate:
    let
      world = overlappingPair(relation)
      peer = world.clone()
    world.advanceTogether(peer, 120)
    let first = world.units[0]
    let second = world.units[1]
    doAssert length(first.body.pos - second.body.pos) >=
      first.body.radius + second.body.radius - 0.002'fx,
      "Coincident foreign units remained stuck in relation " & $relation
    doAssert first.state == UnitIdle and second.state == UnitIdle
    doAssert first.hp > 0 and second.hp > 0
echo "PASS coincident enemies, allies and neutrals separate deterministically"

block denseMixedOwnersSeparate:
  let world = trafficFixture(0, "open").world
  world.diplomacy.pairs[world.diplomacy.pairIndex(0, 1)].state = Neutral
  let center = fixedVec2(40.5'fx, 40.5'fx)
  for i in 0 ..< 40:
    let id = world.spawnUnit(i.int32 mod 2, PeonUnit, tile2(40, 40))
    world.units[world.unitIndex(id)].holdPosition = true
  let peer = world.clone()
  # A body can move away and later settle back near the center of the group.
  var moved = newSeq[bool](world.units.len)
  for tick in 0 ..< 600:
    world.advanceTogether(peer, 1)
    for i, unit in world.units:
      if length(unit.body.pos - center) > 0.2'fx:
        moved[i] = true
  for i, unit in world.units:
    doAssert moved[i],
      "Mixed bucket overflow left a unit fixed at its original point"
    doAssert unit.state == UnitIdle and not unit.hasGoal
  var deepestOverlap = FixedZero
  for i in 0 ..< world.units.len:
    for j in i + 1 ..< world.units.len:
      let
        first = world.units[i]
        second = world.units[j]
        overlap = first.body.radius + second.body.radius -
          length(first.body.pos - second.body.pos)
      deepestOverlap = max(deepestOverlap, overlap)
  doAssert deepestOverlap <= 0.01'fx,
    "Dense recovery left body penetration of " & $deepestOverlap
  echo "PASS dense mixed-owner recovery; maximum overlap: ", deepestOverlap

for settings in [DiplomacySettings(enabled: true),
    DiplomacySettings(teams: @[0'i32, 1, 1])]:
  var map = trafficFixture(0, "open").world.map
  map.hallOrigin.add tile2(3, 72)
  let world = newWorld(map, 10000, settings)
  world.units.setLen(0)
  for slot in world.unitSlot.mitems:
    slot = -1
  for tile in world.occupancy.mitems:
    tile = 0
  let
    attacker = world.spawnUnit(0, SoldierUnit, tile2(40, 40))
    defender = world.spawnUnit(1, SoldierUnit, tile2(40, 40))
    worker = world.spawnUnit(1, PeonUnit, tile2(45, 40))
  world.units[world.unitIndex(defender)].holdPosition = true
  world.players[1].gold = 10000
  world.players[1].wood = 10000
  doAssert world.applyBuild(1, worker, FarmBuilding.ord.int32, 43, 40)
  let farm = world.buildings[^1].id
  doAssert world.applyCancel(1, worker)
  world.rebuildVision()
  doAssert world.applyAttack(0, attacker, defender)
  if settings.enabled:
    doAssert world.applyDiplomacy(1, 0, OfferPeace)
  var hall = NoEntity
  for building in world.buildings:
    if building.owner == 1 and building.kind == TownHallBuilding:
      hall = building.id
  doAssert hall != NoEntity
  world.damageEntity(hall, world.buildings[world.buildingIndex(hall)].hp)
  # Grace duration is covered separately; exercise its exact expiry here.
  world.players[1].hallLossDeadline = world.tick + 1
  let peer = world.clone()
  world.advanceTogether(peer, 1)
  doAssert world.players[1].defeated
  doAssert world.atWar(0, 1)
  doAssert world.diplomacy.relation(0, 1).offer == NoOffer
  doAssert not world.applyDiplomacy(0, 1, OfferPeace)
  if not settings.enabled:
    doAssert not world.atWar(2, 1), "A defeated teammate must remain protected"
  doAssert not world.over, "The third player keeps simulation running"
  let
    first = world.units[world.unitIndex(attacker)]
    second = world.units[world.unitIndex(defender)]
    defenderHp = second.hp
  world.advanceTogether(peer, 120)
  doAssert first.hp > 0 and second.hp < defenderHp,
    "An ongoing attack must still damage a defeated player's unit"
  doAssert world.entityAlive(farm)
  doAssert world.applyAttack(0, attacker, farm)
  doAssert peer.applyAttack(0, attacker, farm)
  for tick in 0 ..< 240:
    if not world.entityAlive(farm): break
    world.advanceTogether(peer, 1)
  doAssert not world.entityAlive(farm),
    "A new attack order must be able to destroy a defeated player's building"
  echo "PASS attacks on remaining units and buildings after hall defeat"

block opposingForeignBodiesPassWithoutPhasing:
  let
    fixture = trafficFixture(2, "opposing")
    world = fixture.world
  world.units[1].owner = 1
  for unit in world.units:
    unit.kind = PeonUnit
  let peer = world.clone()
  var closest = 10'fx
  for tick in 0 ..< 240:
    world.advanceTogether(peer, 1)
    let separation = length(world.units[0].body.pos - world.units[1].body.pos)
    closest = min(closest, separation)
    doAssert separation >=
      world.units[0].body.radius + world.units[1].body.radius - 0.002'fx,
      "Foreign movers crossed through each other's bodies"
  for i, unit in world.units:
    doAssert length(unit.body.pos - fixture.goals[i]) <= 0.4'fx,
      "Foreign movers must finish by walking around each other"
  echo "PASS opposing foreign movement; closest separation: ", closest
