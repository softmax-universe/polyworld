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
  bomber = world.spawnUnit(0, CatapultUnit, tile2(38, 34))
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

let mixed = world.selectedAttackRangeDots([tower, bomber], 1)
doAssert mixed.len == AttackRangeDotCount
var circleDots, boxDots = 0
for dot in mixed:
  doAssert length(dot - center) >= guardRadius - 0.001
  doAssert not (dot.x > 30 and dot.x < 47 and dot.y > 26 and dot.y < 43)
  if abs(length(dot - center) - guardRadius) < 0.001: inc circleDots
  else:
    doAssert dot.x in [30'f32, 47'f32] or dot.y in [26'f32, 43'f32]
    inc boxDots
doAssert circleDots > 0 and boxDots > 0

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

let touching = world.spawnUnit(0, CatapultUnit, tile2(55, 34))
let rectangles = world.selectedAttackRangeDots([bomber, touching], 1)
doAssert rectangles.len == AttackRangeDotCount
for dot in rectangles:
  doAssert not (dot.x == 47 and dot.y > 26 and dot.y < 43)
let duplicate = world.spawnUnit(0, CatapultUnit, tile2(38, 34))
doAssert world.selectedAttackRangeDots([bomber], 1) ==
  world.selectedAttackRangeDots([bomber, duplicate], 1)
doAssert world.selectedAttackRangeDots([bomber, tower], 2).len == 0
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

echo "Tower targeting and 64-dot merged attack outlines use circular reach"
