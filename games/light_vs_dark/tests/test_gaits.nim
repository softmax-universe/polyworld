## Exercise the production animation sampler without opening a window.
include ../graphics
import gltf, trafficfixture

proc close(actual, expected: float32) =
  ## Allows fixed-point movement quantization, not a visible footfall error.
  doAssert abs(actual - expected) < 0.0001'f, $actual & " != " & $expected

let model = CharacterModel(file: GltfFile(root: Node(
  animations: @[AnimationClip(duration: 0.8'f)])))
run = Game(world: trafficFixture(0, "open").world)
let id = run.world.spawnUnit(0, PeonUnit, tile2(35, 35))
let worker = run.world.units[run.world.unitIndex(id)]
unitRunStrides = newSeq[array[UnitKind, float32]](run.world.players.len)
unitRunStrides[0][PeonUnit] = 1
interpolateVisuals = true
worker.animation = RunAnimation

proc step(delta: FixedVec2): float32 =
  ## Changes only displacement so the old fixed animation clock cannot pass.
  captureUnitPoses()
  worker.body.pos += delta
  let before = run.stateHash()
  advanceUnitGaits()
  doAssert run.stateHash() == before, "Gait tracking changed simulation state"
  frameAlpha = 0
  let start = renderUnitTime(worker, model, 0)
  frameAlpha = 1
  let finish = renderUnitTime(worker, model, 0)
  for alpha in [0.0'f, 0.25'f, 0.5'f, 0.75'f, 1.0'f]:
    frameAlpha = alpha
    close(renderUnitTime(worker, model, 0), start + (finish - start) * alpha)
    close(renderUnitTime(worker, model, 0), renderUnitTime(worker, model, 0))
  interpolateVisuals = false
  frameAlpha = 0
  close(renderUnitTime(worker, model, 0), finish)
  interpolateVisuals = true
  result = finish - start

let fast = step(fixedVec2(0.125'fx, FixedZero))
let slow = step(fixedVec2(0.03125'fx, FixedZero))
close(fast, 0.1'f)
close(slow, fast / 4)
close(step(fixedVec2(0.03'fx, 0.04'fx)), 0.05'f * 0.8'f)
worker.animationTicks += 100
close(step(FixedVec2Zero), 0)
echo "PASS actual speed, diagonal travel, blocked legs, interpolation and repeated sampling"

# Interior transitions and obstacle recovery must not spin through many steps.
worker.state = UnitInMine
close(step(FixedVec2Zero), 0)
captureUnitPoses()
worker.state = UnitToDropGold
worker.body.pos += fixedVec2(3'fx, 0'fx)
advanceUnitGaits()
frameAlpha = 0
let exitTime = renderUnitTime(worker, model, 0)
frameAlpha = 1
close(renderUnitTime(worker, model, 0), exitTime)
close(step(fixedVec2(4'fx, 0'fx)), 0)
close(step(fixedVec2(0.125'fx, 0'fx)), fast)
echo "PASS mine emergence and obstacle recovery ignore teleport distance"

worker.animation = AttackAnimation
worker.animationTicks = TickRate
frameAlpha = 0.5'f
close(renderUnitTime(worker, model, 0), (TickRate.float32 + 0.5'f) / TickRate.float32)
worker.animation = DeathAnimation
close(renderUnitTime(worker, model, 0), 0.8'f)
worker.animation = RunAnimation
unitGaits.clear()
previousUnitPositions.clear()
close(renderUnitTime(worker, model, 0), 0)
echo "PASS action clocks, one-shot poses and cleared replay history"

# A real laden worker covers less ground and must take fewer strides.
run = Game(world: trafficFixture(0, "open").world)
var workers: array[2, Unit]
for index in 0 ..< workers.len:
  let id = run.world.spawnUnit(0, PeonUnit, tile2(35, int32(32 + index * 4)))
  workers[index] = run.world.units[run.world.unitIndex(id)]
  if index == 1:
    workers[index].carryGold = 100
  doAssert run.world.applyMove(0, id, 60, int32(32 + index * 4))
var travel, clipTravel: array[2, float32]
for tick in 0 ..< 30:
  captureUnitPoses()
  run.world.tickWorld(nil)
  advanceUnitGaits()
  for index, unit in workers:
    if unit.animation != RunAnimation:
      continue
    let delta = unitWorldPoint(unit) - previousUnitPositions[unit.id]
    travel[index] += length(vec2(delta.x, delta.z))
    frameAlpha = 0
    let start = renderUnitTime(unit, model, 0)
    frameAlpha = 1
    clipTravel[index] += renderUnitTime(unit, model, 0) - start
doAssert travel[0] > travel[1] and travel[1] > 0
for index in 0 ..< workers.len:
  close(clipTravel[index], travel[index] * 0.8'f)
echo "PASS loaded workers slow their legs in proportion to actual ground speed"
