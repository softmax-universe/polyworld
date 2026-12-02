## Coverage dots follow weapon reach and stay off internal seams.
import vmath, trafficfixture
import ../attackranges

let
  world = trafficFixture(0, "open").world
  worker = world.spawnUnit(0, PeonUnit, tile2(29, 30))
  bomber = world.spawnUnit(0, CatapultUnit, tile2(38, 34))
world.players[0].gold = 10000
world.players[0].wood = 10000
doAssert world.applyBuild(0, worker, TowerBuilding.ord.int32, 30, 30)
let
  index = world.buildings.high
  tower = world.buildings[index].id

doAssert world.selectedAttackRangeDots([worker, tower], 1).len == 0
world.buildings[index].state = BuildingComplete
doAssert world.selectedAttackRangeDots([tower], 1).len == 0
world.buildings[index].towerUpgrade = GuardTowerUpgrade
let guard = world.selectedAttackRangeDots([tower], 1)
doAssert guard.len == AttackRangeDotCount
for dot in guard:
  doAssert dot.x in 24'f32 .. 38'f32 and dot.y in 24'f32 .. 38'f32
  doAssert dot.x in [24'f32, 38'f32] or dot.y in [24'f32, 38'f32]
world.buildings[index].towerUpgrade = CannonTowerUpgrade
let cannon = world.selectedAttackRangeDots([tower], 1)
doAssert cannon.len == AttackRangeDotCount
for dot in cannon:
  doAssert dot.x in [23'f32, 39'f32] or dot.y in [23'f32, 39'f32]
world.buildings[index].towerUpgrade = GuardTowerUpgrade

proc checkUnion(bomberLeft, bomberRight: float32) =
  let dots = world.selectedAttackRangeDots([tower, bomber], 1)
  doAssert dots.len == AttackRangeDotCount
  var guardDots, bomberDots = 0
  for dot in dots:
    doAssert not (dot.x > 24 and dot.x < 38 and dot.y > 24 and dot.y < 38)
    doAssert not (dot.x > bomberLeft and dot.x < bomberRight and
      dot.y > 26 and dot.y < 43)
    doAssert not (dot.x == 38 and dot.x == bomberLeft and dot.y > 26 and dot.y < 38)
    if dot.x < bomberLeft: inc guardDots
    if dot.x > 38: inc bomberDots
  doAssert guardDots > 0 and bomberDots > 0

checkUnion(30, 47)
world.units[world.unitIndex(bomber)].tile = tile2(46, 34)
checkUnion(38, 55)
let duplicate = world.spawnUnit(0, CatapultUnit, tile2(46, 34))
doAssert world.selectedAttackRangeDots([bomber], 1) ==
  world.selectedAttackRangeDots([bomber, duplicate], 1)
doAssert world.selectedAttackRangeDots([bomber, tower], 2).len == 0
doAssert world.selectedAttackRangeDots([], 1).len == 0
echo "Attack coverage uses 64 dots across selected weapon boundaries"
