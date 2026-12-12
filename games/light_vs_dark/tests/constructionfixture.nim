## Sets up existing structures separately from issuing live worker orders.
import ../[content, sim]

proc addFixtureBuilding*(w: World, owner: int32, kind: BuildingKind, x, y: int32,
    upgrade = NoTowerUpgrade, state = BuildingComplete): int32 =
  ## Seeds a standing building without spending resources or advancing the clock.
  doAssert kind <= BuildableHigh and w.canPlace(kind, x, y)
  doAssert state in {BuildingComplete, BuildingUnderConstruction}
  let
    stats = BuildingTable[kind]
    health = if kind == TowerBuilding: towerUpgradeStats(upgrade).hp else: stats.hp
    complete = state == BuildingComplete
  result = w.nextBuildingId
  inc w.nextBuildingId
  w.registerBuilding Building(id: result, owner: owner, kind: kind,
    origin: tile2(x, y), footprint: stats.footprint, state: state,
    hp: (if complete: health else: 1'i32), maxHp: health, towerUpgrade: upgrade,
    buildTicks: (if complete: 0'i32 else: stats.buildTicks),
    buildTotal: stats.buildTicks, builderId: NoEntity, rally: NoTile)
  if complete:
    w.players[owner].foodCap = min(FoodCapMax,
      w.players[owner].foodCap + stats.foodProvided)
  if kind == TownHallBuilding:
    w.players[owner].hallLossDeadline = 0

proc awaitFoundation*(w: World, owner: int32, kind: BuildingKind,
    x, y: int32): int32 =
  ## Runs the issued order until the worker lays this specific foundation.
  let origin = tile2(x, y)
  for _ in 0 ..< 120 * TickRate:
    for building in w.buildings:
      if building.owner == owner and building.kind == kind and
          building.origin == origin and building.state == BuildingUnderConstruction:
        return building.id
    w.tickWorld(nil)
  doAssert false, "Worker did not lay " & $kind & " foundation at " & $origin
