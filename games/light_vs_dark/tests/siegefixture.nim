## Shared combat setup for the siege and relay suites.
import constructionfixture, trafficfixture
export trafficfixture

proc siegeStructure*(world: World, owner: int32, kind: BuildingKind,
    x, y: int32): int32 =
  ## Registers a real footprint and completes it before combat starts.
  let upgrade = if kind == TowerBuilding: GuardTowerUpgrade else: NoTowerUpgrade
  world.addFixtureBuilding(owner, kind, x, y, upgrade)

proc siegeLane*(world: World): tuple[towers: array[2, int32], catapult: int32] =
  ## Places two Guard Towers in a straight lane with room to fire from afar.
  let center = world.map.side div 2
  for index, offset in [2'i32, 8'i32]:
    result.towers[index] = world.siegeStructure(
      1, TowerBuilding, center + offset, center)
  result.catapult = world.spawnUnit(0, CatapultUnit, tile2(center - 8, center))
