## Check the landing warning against a real, sub-tile catapult ground shot.
import vmath, trafficfixture, ../siegewarnings

proc placeTarget(world: World, point: FixedVec2): int32 =
  let
    x = whole(point.x)
    y = whole(point.y)
    offset = point - fixedVec2(fixed(x) + FixedHalf, fixed(y) + FixedHalf)
  result = world.spawnUnit(1, SoldierUnit, tile2(x, y))
  doAssert world.applySelfPreservation(1, result, false)
  doAssert world.applyMove(1, result, x, y, offset)
  world.units[world.unitIndex(result)].hp = 500

let
  world = trafficFixture(0, "open").world
  catapult = world.spawnUnit(1, CatapultUnit, tile2(20, 20))
  aimPoint = fixedVec2(28.75'fx, 20.375'fx)
  aim = vec2(aimPoint.x.toFloat32, aimPoint.y.toFloat32)
  flightPoint = vec2(24.5'f, 20.5'f)
  inside = world.placeTarget(aimPoint + fixedVec2(CatapultSplashRadius - 0.02'fx, FixedZero))
  diagonal = normalize(fixedVec2(-FixedOne, FixedOne))
  outside = world.placeTarget(aimPoint + diagonal * (CatapultSplashRadius + 0.01'fx))
for _ in 0 ..< TickRate: world.tickWorld(nil)
doAssert world.units[world.unitIndex(inside)].state == UnitIdle
doAssert world.units[world.unitIndex(outside)].state == UnitIdle
doAssert world.applyAttackGround(1, catapult, 28, 20,
  offset = fixedVec2(0.25'fx, -0.125'fx))

var
  sawWindup, sawRelease: bool
  stone: Projectile
for _ in 0 ..< 5 * TickRate:
  world.tickWorld(nil)
  for shot in world.projectiles:
    if shot.sourceId != catapult: continue
    if shot.impactTick == 0:
      sawWindup = true
      doAssert not world.catapultWarningVisible(0, shot, flightPoint, 0.99'f)
    else:
      doAssert world.tick == shot.launchTick
      doAssert vec2(shot.destination.x.toFloat32, shot.destination.y.toFloat32) == aim
      doAssert world.catapultWarningVisible(0, shot, flightPoint, 0'f)
      sawRelease = true
      stone = shot
  if sawRelease: break
doAssert sawWindup and sawRelease

# The shooter and the observer know the aim. An opponent must see both the
# moving stone and its destination, even if the destination was explored.
for player in 0 .. 1:
  for stamp in world.visibleStamp[player].mitems: stamp = 0
let
  flightTile = world.map.tileIndex(24, 20)
  targetTile = world.map.tileIndex(28, 20)
world.explored[0][targetTile] = 1
doAssert world.catapultWarningVisible(2, stone, flightPoint, 0.5'f)
doAssert world.catapultWarningVisible(0, stone, flightPoint, 0.5'f)
doAssert not world.catapultWarningVisible(1, stone, flightPoint, 0.5'f)
world.visibleStamp[0][flightTile] = world.visionGeneration[0]
doAssert not world.catapultWarningVisible(1, stone, flightPoint, 0.5'f)
world.visibleStamp[0][targetTile] = world.visionGeneration[0]
doAssert world.catapultWarningVisible(1, stone, flightPoint, 0.5'f)
world.visibleStamp[0][flightTile] = 0
doAssert not world.catapultWarningVisible(1, stone, flightPoint, 0.5'f)
var arrow = stone
arrow.kind = UnitArrow
doAssert not world.catapultWarningVisible(0, arrow, flightPoint, 0.5'f)

while world.tick < stone.impactTick - 1: world.tickWorld(nil)
doAssert world.catapultWarningVisible(0, stone, aim, 0.99'f)
doAssert not world.catapultWarningVisible(0, stone, aim, 1'f)
world.tickWorld(nil)
doAssert world.projectileImpacts.len == 1
doAssert not world.catapultWarningVisible(0, world.projectileImpacts[0], aim, 0'f)
let
  insideDistance = length(world.units[world.unitIndex(inside)].body.pos - stone.destination)
  outsideDistance = length(world.units[world.unitIndex(outside)].body.pos - stone.destination)
doAssert insideDistance > CatapultSplashRadius - 0.03'fx and insideDistance < CatapultSplashRadius
doAssert outsideDistance > CatapultSplashRadius and outsideDistance < CatapultSplashRadius + 0.02'fx
doAssert world.units[world.unitIndex(inside)].hp == 500 - unitOf(1, CatapultUnit).splash
doAssert world.units[world.unitIndex(outside)].hp == 500

echo "Catapult landing warning timing, circular damage and sight passed"
