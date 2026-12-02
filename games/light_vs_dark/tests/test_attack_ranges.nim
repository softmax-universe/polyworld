## Coverage dots follow weapon reach and stay off internal seams.
import vmath, trafficfixture
import ../attackranges

proc placeTower(world: World, worker, x, y: int32): int32 =
  doAssert world.applyBuild(0, worker, TowerBuilding.ord.int32, x, y)
  doAssert world.applyCancel(0, worker)
  world.buildings.high.int32

let
  world = trafficFixture(0, "open").world
  worker = world.spawnUnit(0, PeonUnit, tile2(29, 30))
  catapult = world.spawnUnit(0, CatapultUnit, tile2(38, 34))
  archer = world.spawnUnit(0, ArcherUnit, tile2(39, 35))
world.players[0].gold = 10000
world.players[0].wood = 10000
let
  index = world.placeTower(worker, 30, 30)
  tower = world.buildings[index].id
  center = vec2(31)
  guardRadius = 7'f32

doAssert world.selectedAttackRangeDots([worker, tower], 1).len == 0
world.buildings[index].state = BuildingComplete
doAssert world.selectedAttackRangeDots([tower], 1).len == 0
for (upgrade, radius) in [(GuardTowerUpgrade, 7'f32), (CannonTowerUpgrade, 8'f32)]:
  world.buildings[index].towerUpgrade = upgrade
  let dots = world.selectedAttackRangeDots([tower], 1)
  doAssert dots.len == AttackRangeDotCount
  for dot in dots:
    doAssert abs(length(dot - center) - radius) < 0.001
world.buildings[index].towerUpgrade = GuardTowerUpgrade

let
  catapultCenter = vec2(38.5, 34.5)
  mixed = world.selectedAttackRangeDots([tower, catapult], 1)
doAssert mixed.len == AttackRangeDotCount
var towerDots, catapultDots = 0
for dot in mixed:
  let
    a = length(dot - center)
    b = length(dot - catapultCenter)
  doAssert a >= guardRadius - 0.001 and b >= 8.5 - 0.001
  if abs(a - guardRadius) < 0.001: inc towerDots
  else:
    doAssert abs(b - 8.5) < 0.001
    inc catapultDots
doAssert towerDots > 0 and catapultDots > 0
doAssert world.selectedAttackRangeDots([catapult, archer], 1) ==
  world.selectedAttackRangeDots([catapult], 1)

let
  otherIndex = world.placeTower(worker, 36, 29)
  otherTower = world.buildings[otherIndex].id
  otherCenter = vec2(37, 30)
world.buildings[otherIndex].state = BuildingComplete
world.buildings[otherIndex].towerUpgrade = CannonTowerUpgrade
let overlapping = world.selectedAttackRangeDots([tower, otherTower], 1)
doAssert overlapping.len == AttackRangeDotCount
for dot in overlapping:
  let a = length(dot - center)
  let b = length(dot - otherCenter)
  doAssert a >= guardRadius - 0.001 and b >= 8 - 0.001
  doAssert abs(a - guardRadius) < 0.001 or abs(b - 8) < 0.001

let duplicate = world.spawnUnit(0, CatapultUnit, tile2(38, 34))
doAssert world.selectedAttackRangeDots([catapult], 1) ==
  world.selectedAttackRangeDots([catapult, duplicate], 1)
doAssert world.selectedAttackRangeDots([catapult, tower], 2).len == 0
doAssert world.selectedAttackRangeDots([], 1).len == 0

let diagonal = world.spawnUnit(1, SoldierUnit, tile2(37, 37))
world.rebuildVision()
doAssert world.visible(0, tile2(37, 37))
doAssert world.towerTarget(world.buildings[index]) == NoEntity
let straight = world.spawnUnit(1, SoldierUnit, tile2(37, 30))
world.rebuildVision()
doAssert world.towerTarget(world.buildings[index]) == straight
world.buildings[index].towerUpgrade = CannonTowerUpgrade
let close = world.spawnUnit(1, SoldierUnit, tile2(32, 30))
world.rebuildVision()
doAssert world.towerTarget(world.buildings[index]) == straight
doAssert world.towerTarget(world.buildings[index]) != close
doAssert world.towerTarget(world.buildings[index]) != diagonal

for kind in [ArcherUnit, CatapultUnit, MageUnit, ClericUnit]:
  let
    arena = trafficFixture(0, "open").world
    rangeTiles = unitOf(0, kind).rangeTiles
    shooter = arena.spawnUnit(0, kind, tile2(30, 30))
    unit = arena.units[arena.unitIndex(shooter)]
    diagonal = arena.spawnUnit(1, SoldierUnit, tile2(30 + rangeTiles, 30 + rangeTiles))
    weak = arena.units[arena.unitIndex(diagonal)]
    spotter = arena.spawnUnit(0, KnightUnit, tile2(30 + rangeTiles, 32 + rangeTiles))
  arena.units[arena.unitIndex(spotter)].holdPosition = true
  weak.hp = 1
  weak.holdPosition = true
  arena.rebuildVision()
  doAssert arena.visible(0, weak.tile)
  doAssert arena.applyAttack(0, shooter, diagonal)
  arena.tickWorld(nil)
  doAssert unit.state == UnitChasing and unit.cooldown == 0

  let straight = arena.spawnUnit(1, KnightUnit, tile2(30 + rangeTiles, 30))
  arena.units[arena.unitIndex(straight)].holdPosition = true
  arena.rebuildVision()
  doAssert arena.applyAttackMove(0, shooter, 40, 30)
  for tick in 0 ..< AcquireStagger:
    arena.tickWorld(nil)
  doAssert unit.targetId == straight and unit.cooldown > 0
  let dots = arena.selectedAttackRangeDots([shooter], 1)
  doAssert dots.len == AttackRangeDotCount
  let at = vec2(unit.body.pos.x.toFloat32, unit.body.pos.y.toFloat32)
  for dot in dots:
    doAssert abs(length(dot - at) - (rangeTiles.float32 + 0.5)) < 0.001

echo "Ranged fire and 64-dot merged outlines use circular reach"
