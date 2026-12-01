## Explicit cargo delivery uses the authoritative automatic-trip machinery.
import ../[content, maps, sim]

type Fixture = object
  world: World
  unit: Unit
  hall, mill: int32

proc arena(w: World, x, y: int32): Tile2 =
  ## Addresses an open area in the map centre.
  tile2(w.map.side div 2 + x, w.map.side div 2 + y)

proc fixture(): Fixture =
  ## Creates an owned Town Hall and mill through normal registration.
  let w = newWorld(generateMap(DefaultSeed), TickRate * 120)
  result.world = w
  result.unit = w.units[0]
  for y in -10'i32 .. 10'i32:
    for x in -10'i32 .. 10'i32:
      let tile = w.arena(x, y)
      doAssert w.terrainOpen(tile.x.int32, tile.y.int32)
      w.blocker[w.map.tileIndex(tile)] = 0
      w.treeWood[w.map.tileIndex(tile)] = 0
  for i in 0 ..< w.buildings.len:
    if w.buildings[i].kind == TownHallBuilding and w.buildings[i].owner == 0:
      result.hall = w.buildings[i].id
      for cell in w.blocker.mitems:
        if cell == result.hall: cell = 0
      w.buildings[i].origin = w.arena(-6, 0)
      w.buildings[i].footprint = (1'i32, 1'i32)
      w.blocker[w.map.tileIndex(w.buildings[i].origin)] = result.hall
      break
  doAssert result.hall != NoEntity
  w.place(result.unit, w.arena(0, 0))
  w.players[0].gold = 5000
  w.players[0].wood = 5000
  let site = w.arena(6, 0)
  doAssert w.applyBuild(0, result.unit.id, LumberMillBuilding.ord.int32,
    site.x.int32, site.y.int32)
  for structure in w.buildings.mitems:
    if structure.owner == 0 and structure.kind == LumberMillBuilding:
      result.mill = structure.id
      structure.state = BuildingComplete
      structure.hp = structure.maxHp
  doAssert result.mill != NoEntity
  doAssert w.applyCancel(0, result.unit.id)

proc finishDelivery(f: Fixture) =
  ## Waits through credit on entry and the full interior stay before exit.
  for tick in 0 ..< TickRate * 40:
    f.world.tickWorld(nil)
    if f.unit.carryGold == 0 and f.unit.carryWood == 0 and
        not f.unit.isInsideBuilding: return
  doAssert false, "Cargo delivery did not finish"

proc enterDepot(f: Fixture) =
  ## Stops on the authoritative transition that credits the arriving cargo.
  for tick in 0 ..< TickRate * 40:
    f.world.tickWorld(nil)
    if f.unit.state == UnitInHall: return
  doAssert false, "The worker did not enter the depot"

for wood in [false, true]:
  for mill in [false, true]:
    let f = fixture()
    let target = if mill: f.mill else: f.hall
    if wood: f.unit.carryWood = 37
    else: f.unit.carryGold = 37
    let before = Game(world: f.world).stateHash()
    if mill and not wood:
      doAssert not f.world.canDeposit(0, f.unit.id, target)
      doAssert not f.world.applyDeposit(0, f.unit.id, target)
      doAssert Game(world: f.world).stateHash() == before
      continue
    let gold = f.world.players[0].gold
    let timber = f.world.players[0].wood
    doAssert f.world.canDeposit(0, f.unit.id, target)
    doAssert f.world.applyDeposit(0, f.unit.id, target)
    doAssert f.unit.targetId == target
    f.finishDelivery()
    doAssert f.world.players[0].gold == gold + (if wood: 0 else: 37)
    doAssert f.world.players[0].wood == timber + (if wood: 37 else: 0)
    doAssert f.unit.state == UnitIdle
    let after = (f.world.players[0].gold, f.world.players[0].wood)
    for tick in 0 ..< TickRate: f.world.tickWorld(nil)
    doAssert (f.world.players[0].gold, f.world.players[0].wood) == after

echo "Town halls accept both resources; mills accept wood only"

block closerMillReceivesWood:
  let f = fixture()
  f.world.place(f.unit, f.world.arena(4, 0))
  f.unit.carryWood = 19
  doAssert f.world.nearestDropOff(0, f.unit.tile, true) == f.mill
  doAssert f.world.nearestDropOff(0, f.unit.tile, false) == f.hall
  doAssert f.world.applyDeposit(0, f.unit.id, f.mill)
  doAssert f.unit.targetId == f.mill
  f.finishDelivery()
  let depot = f.world.buildings[f.world.buildingIndex(f.mill)]
  doAssert adjacentToFootprint(depot.origin, depot.footprint,
    f.unit.tile.x.int32, f.unit.tile.y.int32)

echo "The closer mill receives wood while gold still goes to a Town Hall"

block mixedCargo:
  let f = fixture()
  f.unit.carryGold = 17
  f.unit.carryWood = 23
  let gold = f.world.players[0].gold
  let wood = f.world.players[0].wood
  doAssert f.world.applyDeposit(0, f.unit.id, f.mill)
  f.enterDepot()
  doAssert f.world.players[0].gold == gold
  doAssert f.world.players[0].wood == wood + 23
  doAssert f.unit.carryGold == 17 and f.unit.carryWood == 0
  doAssert f.unit.targetId == f.mill
  f.finishDelivery()
  doAssert f.unit.targetId == NoEntity
  doAssert f.world.players[0].gold == gold + 17
  doAssert f.world.players[0].wood == wood + 23

echo "Mixed cargo delivers wood to the mill then gold to a Town Hall"

block invalidOrdersPreserveState:
  for mill in [false, true]:
    for invalid in 0 .. 8:
      let f = fixture()
      let target = if mill: f.mill else: f.hall
      let index = f.world.buildingIndex(target)
      if mill: f.unit.carryWood = 13
      else: f.unit.carryGold = 13
      case invalid
      of 0: f.world.buildings[index].state = BuildingUnderConstruction
      of 1: f.world.buildings[index].state = BuildingDying
      of 2: f.world.buildings[index].owner = 1
      of 3: f.world.buildings[index].hp = 0
      of 4: f.unit.owner = 1
      of 5: f.unit.kind = SoldierUnit
      of 6: f.unit.state = UnitInMine
      of 7: f.unit.state = UnitInHall
      else:
        f.unit.carryGold = 0
        f.unit.carryWood = 0
      let before = Game(world: f.world).stateHash()
      doAssert not f.world.canDeposit(0, f.unit.id, target)
      doAssert not f.world.applyDeposit(0, f.unit.id, target)
      doAssert Game(world: f.world).stateHash() == before

echo "Invalid deliveries preserve orders, cargo and resources"

block depotRevalidation:
  for invalid in 0 .. 2:
    for duringDeposit in [false, true]:
      let f = fixture()
      f.unit.carryWood = 21
      let wood = f.world.players[0].wood
      doAssert f.world.applyDeposit(0, f.unit.id, f.mill)
      if duringDeposit:
        f.enterDepot()
      let index = f.world.buildingIndex(f.mill)
      case invalid
      of 0: f.world.buildings[index].state = BuildingUnderConstruction
      of 1:
        f.world.buildings[index].state = BuildingDying
        f.world.buildings[index].deathTicks = RubbleTicks
      else: f.world.buildings[index].owner = 1
      f.world.tickWorld(nil)
      doAssert f.world.players[0].wood == wood + (if duringDeposit: 21 else: 0)
      doAssert f.unit.carryWood == (if duringDeposit: 0 else: 21)
      doAssert f.world.nearestDropOff(0, f.unit.tile, true) == f.hall
      if duringDeposit:
        doAssert f.unit.state == UnitIdle
      else:
        doAssert f.unit.state == UnitToDropWood
        doAssert f.unit.targetId == f.hall
        f.finishDelivery()
      doAssert f.world.players[0].wood == wood + 21

echo "Invalid depots preserve en-route cargo and release credited visitors"

block hallVisitorsAreHiddenNonblockingAndUntargetableUntilTheExactExitTick:
  let f = fixture()
  f.unit.carryGold = 100
  let gold = f.world.players[0].gold
  doAssert f.world.applyDeposit(0, f.unit.id, f.hall)
  f.enterDepot()
  doAssert f.unit.stateTicks == wc1Ticks(80)
  doAssert f.unit.carryGold == 0
  doAssert f.world.players[0].gold == gold + 100
  doAssert f.world.players[0].goldGathered == 100
  let
    enemyId = f.world.spawnUnit(1, SoldierUnit, f.world.arena(-4, 0))
    enemy = f.world.units[f.world.unitIndex(enemyId)]
  enemy.holdPosition = true
  f.world.rebuildVision()
  doAssert f.world.visible(1, f.unit.tile)
  doAssert not f.world.unitVisible(1, f.unit)
  for occupant in f.world.occupancy:
    doAssert occupant != f.unit.id
  let before = Game(world: f.world).stateHash()
  doAssert not f.world.applyAttack(1, enemyId, f.unit.id)
  doAssert Game(world: f.world).stateHash() == before
  let control = f.world.clone()
  for elapsed in 1 ..< wc1Ticks(80):
    f.world.tickWorld(nil)
    control.tickWorld(nil)
    doAssert f.unit.state == UnitInHall
    doAssert f.unit.stateTicks == wc1Ticks(80) - elapsed
    doAssert f.world.players[0].gold == gold + 100
    doAssert Game(world: f.world).stateHash() == Game(world: control).stateHash()
  f.world.tickWorld(nil)
  control.tickWorld(nil)
  doAssert f.unit.state == UnitIdle
  doAssert f.world.unitVisible(1, f.unit)
  doAssert Game(world: f.world).stateHash() == Game(world: control).stateHash()
  doAssert f.world.players[0].goldGathered == 100

block destroyedHallReleasesItsCreditedVisitor:
  let f = fixture()
  f.unit.carryWood = 100
  let wood = f.world.players[0].wood
  doAssert f.world.applyDeposit(0, f.unit.id, f.hall)
  f.enterDepot()
  let health = f.unit.hp
  f.world.damageEntity(f.hall, 100000)
  f.world.tickWorld(nil)
  doAssert not f.unit.isInsideBuilding
  doAssert f.unit.hp == health
  doAssert f.unit.carryWood == 0
  doAssert f.world.players[0].wood == wood + 100
  doAssert f.world.blocker[f.world.map.tileIndex(f.unit.tile)] == 0
  let destination = f.world.arena(-3, 3)
  doAssert f.world.applyMove(0, f.unit.id,
    destination.x.int32, destination.y.int32)
  for tick in 0 ..< TickRate * 20:
    f.world.tickWorld(nil)
    if f.unit.state == UnitIdle: break
  doAssert f.unit.tile == destination
  doAssert f.world.players[0].woodGathered == 100

block blockedDestroyedHallKeepsItsVisitorMetadataUntilAnExitOpens:
  let
    f = fixture()
    hallIndex = f.world.buildingIndex(f.hall)
    origin = f.world.buildings[hallIndex].origin
  # A two-tile fixture lets a real Farm fill the whole ruined Hall footprint.
  f.world.buildings[hallIndex].footprint = (2'i32, 2'i32)
  for y in 0'i32 .. 1'i32:
    for x in 0'i32 .. 1'i32:
      f.world.blocker[f.world.map.tileIndex(
        origin.x.int32 + x, origin.y.int32 + y)] = f.hall
  f.world.players[0].gold = 10000
  f.world.players[0].wood = 10000
  f.unit.carryWood = 100
  doAssert f.world.applyDeposit(0, f.unit.id, f.hall)
  f.enterDepot()
  let builder = f.world.spawnUnit(0, PeonUnit, f.world.arena(2, 4))

  proc completeFarm(x, y: int32): int32 =
    ## Registers real solid blockers without waiting through unrelated builds.
    doAssert f.world.applyBuild(0, builder, FarmBuilding.ord.int32, x, y)
    result = f.world.buildings[^1].id
    f.world.buildings[^1].state = BuildingComplete
    f.world.buildings[^1].hp = f.world.buildings[^1].maxHp
    doAssert f.world.applyCancel(0, builder)

  var exitFarm = NoEntity
  for delta in [tile2(-2, -2), tile2(0, -2), tile2(2, -2),
      tile2(-2, 0), tile2(2, 0), tile2(-2, 2), tile2(0, 2), tile2(2, 2)]:
    let farm = completeFarm(origin.x.int32 + delta.x.int32,
      origin.y.int32 + delta.y.int32)
    if delta == tile2(2, 0): exitFarm = farm
  for tick in 0 ..< DepositTicks + 2:
    f.world.tickWorld(nil)
    doAssert f.unit.state == UnitInHall
  doAssert f.unit.stateTicks == 0
  f.world.damageEntity(f.hall, 100000)
  discard completeFarm(origin.x.int32, origin.y.int32)
  let creditedWood = f.world.players[0].wood
  for tick in 0 ..< RubbleTicks + 2:
    f.world.tickWorld(nil)
    doAssert f.unit.state == UnitInHall
    doAssert f.unit.targetId == f.hall
    doAssert f.world.buildingIndex(f.hall) >= 0
    doAssert f.world.players[0].wood == creditedWood
    doAssert f.world.players[0].woodGathered == 100
  f.world.damageEntity(exitFarm, 100000)
  f.world.tickWorld(nil)
  doAssert not f.unit.isInsideBuilding
  doAssert f.unit.hp > 0 and f.unit.carryWood == 0
  doAssert f.world.blocker[f.world.map.tileIndex(f.unit.tile)] == 0
  doAssert f.world.buildingIndex(f.hall) < 0
  doAssert f.world.players[0].woodGathered == 100

block preservesHarvestAssignment:
  let f = fixture()
  var mine = NoEntity
  for structure in f.world.buildings:
    if structure.kind == GoldMineBuilding:
      mine = structure.id
      break
  doAssert mine != NoEntity
  f.unit.carryGold = 11
  f.unit.sourceId = mine
  doAssert f.world.applyDeposit(0, f.unit.id, f.hall)
  f.finishDelivery()
  doAssert f.unit.sourceId == mine
  doAssert f.unit.state == UnitToMine

block queuedDeliveryAndSuccessor:
  let f = fixture()
  f.unit.carryWood = 29
  let waypoint = f.world.arena(1, 0)
  let destination = f.world.arena(0, 4)
  doAssert f.world.applyMove(0, f.unit.id, waypoint.x.int32, waypoint.y.int32)
  doAssert f.world.applyDeposit(0, f.unit.id, f.mill, append = true)
  doAssert f.world.applyMove(0, f.unit.id, destination.x.int32,
    destination.y.int32, append = true)
  doAssert f.unit.orderQueue.len == 2
  f.enterDepot()
  doAssert f.unit.orderQueue.len == 1
  for tick in 1 ..< DepositTicks:
    f.world.tickWorld(nil)
    doAssert f.unit.state == UnitInHall
    doAssert f.unit.orderQueue.len == 1
  f.finishDelivery()
  for tick in 0 ..< TickRate * 40:
    f.world.tickWorld(nil)
    if f.unit.state == UnitIdle and f.unit.orderQueue.len == 0: break
  doAssert f.unit.tile == destination
  doAssert f.unit.orderQueue.len == 0

echo "Harvest jobs resume and queued movement follows delivery"
