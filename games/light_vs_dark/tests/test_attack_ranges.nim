## Coverage outlines follow weapon reach and stay off internal seams.
import vmath, trafficfixture
import ../attackranges

proc placeTower(world: World, worker, x, y: int32): int32 =
  doAssert world.applyBuild(0, worker, TowerBuilding.ord.int32, x, y)
  doAssert world.applyCancel(0, worker)
  world.buildings.high.int32

proc outlines(world: World, ids: openArray[int32], viewMode = 1'i32,
    minimum = false): seq[seq[Vec2]] =
  ## Separates outer coverage from minimum-range rings for geometric checks.
  var circles: seq[AttackRangeCircle]
  for circle in world.selectedAttackRangeCircles(ids, viewMode):
    if circle.minimum == minimum:
      circles.add circle
  circles.attackRangeOutlines(
    vec2(0), vec2(world.map.side.float32))

proc checkCircle(arcs: openArray[seq[Vec2]], center: Vec2, radius: float32) =
  doAssert arcs.len == 1 and arcs[0][0] == arcs[0][^1]
  for point in arcs[0]:
    doAssert abs(length(point - center) - radius) < 0.001

proc checkClosed(arcs: openArray[seq[Vec2]]) =
  for arc in arcs:
    var joins = 0
    for next in arcs:
      if arc[^1] == next[0]:
        inc joins
    doAssert joins == 1, "Each endpoint must meet the exact next start point"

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

doAssert world.outlines([worker, tower], 1).len == 0
world.buildings[index].state = BuildingComplete
doAssert world.outlines([tower], 1).len == 0
for (upgrade, radius) in [(GuardTowerUpgrade, 7'f32), (CannonTowerUpgrade, 8'f32)]:
  world.buildings[index].towerUpgrade = upgrade
  checkCircle(world.outlines([tower]), center, radius)
world.buildings[index].towerUpgrade = GuardTowerUpgrade

let
  catapultCenter = vec2(38.5, 34.5)
  mixed = world.outlines([tower, catapult], 1)
checkCircle(world.outlines([catapult], minimum = true), catapultCenter, 4'f32)
doAssert world.outlines([tower, catapult, archer], minimum = true) ==
  world.outlines([catapult], minimum = true)
doAssert world.selectedAttackRangeCircles([catapult], 1).attackRangeOutlines(
  vec2(0), vec2(world.map.side.float32)).len == 2
checkClosed(mixed)
var towerArcs, catapultArcs = 0
for arc in mixed:
  if abs(length(arc[arc.len div 2] - center) - guardRadius) < 0.001:
    inc towerArcs
  else:
    inc catapultArcs
  for point in arc:
    let
      a = length(point - center)
      b = length(point - catapultCenter)
    doAssert a >= guardRadius - 0.001 and b >= 8.5 - 0.001
    doAssert abs(a - guardRadius) < 0.001 or abs(b - 8.5) < 0.001
doAssert towerArcs > 0 and catapultArcs > 0
doAssert world.outlines([catapult, archer], 1) ==
  world.outlines([catapult], 1)

let
  otherIndex = world.placeTower(worker, 36, 29)
  otherTower = world.buildings[otherIndex].id
  otherCenter = vec2(37, 30)
world.buildings[otherIndex].state = BuildingComplete
world.buildings[otherIndex].towerUpgrade = CannonTowerUpgrade
let overlapping = world.outlines([tower, otherTower, catapult])
checkClosed(overlapping)
for arc in overlapping:
  for point in arc:
    let
      a = length(point - center)
      b = length(point - otherCenter)
      c = length(point - catapultCenter)
    doAssert a >= guardRadius - 0.001 and b >= 8 - 0.001 and c >= 8.5 - 0.001
    doAssert abs(a - guardRadius) < 0.001 or abs(b - 8) < 0.001 or
      abs(c - 8.5) < 0.001

let farArcher = world.spawnUnit(0, ArcherUnit, tile2(60, 55))
let
  farOutline = world.outlines([farArcher])
  siegeOutline = world.outlines([catapult])
doAssert world.outlines([farArcher, catapult]) == farOutline & siegeOutline

let edge = world.spawnUnit(0, ArcherUnit, tile2(0, 20))
let clipped = world.outlines([edge])
doAssert clipped.len == 2
doAssert clipped[0][^1].x == 0 and clipped[1][0].x == 0
for arc in clipped:
  for point in arc:
    doAssert point.x >= 0

let duplicate = world.spawnUnit(0, CatapultUnit, tile2(38, 34))
doAssert world.outlines([catapult], 1) ==
  world.outlines([catapult, duplicate], 1)
doAssert world.outlines([catapult], minimum = true) ==
  world.outlines([catapult, duplicate], minimum = true)
doAssert world.outlines([catapult, tower], 2).len == 0
doAssert world.outlines([], 1).len == 0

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
  doAssert unit.targetId == straight
  # Catapults acquire the target before turning to fire.
  for _ in 0 ..< TickRate * 2:
    if unit.cooldown > 0: break
    arena.tickWorld(nil)
  doAssert unit.targetId == straight and unit.cooldown > 0
  let at = vec2(unit.body.pos.x.toFloat32, unit.body.pos.y.toFloat32)
  checkCircle(arena.outlines([shooter]), at, rangeTiles.float32 + 0.5)
  if kind == CatapultUnit:
    checkCircle(arena.outlines([shooter], minimum = true), at, 4'f32)

echo "Ranged fire and joined range outlines use circular reach"
