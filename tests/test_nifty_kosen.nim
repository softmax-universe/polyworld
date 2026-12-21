## Fly the same sortie using the native and interpreted scene hosts.
import vmath
from windy/common import KeyA, KeyD, KeyW, KeyS, KeyLeftShift, KeyZ, KeySpace,
  KeyX, KeyP, KeyT, KeyC, KeyG, KeyH, Key1, Key2, Key3, MouseLeft, MouseRight
import polyworld/[niftyvm, niftypack, niftymaterials]

const Game = "examples/nifty_kosen/game"

proc field(vm: NiftyVm, name: string, sky = false): MaterialValue =
  let
    lib = vm.bundle.shaders.materials
    token = if sky: vm.scene.commands[0].meshMaterial else: vm.scene.postMaterial
    m = lib.instance(token)
  for i, f in lib.definitions[m.definition].fields:
    if f.name == name: return m.values[i]
  raiseAssert "Missing uniform " & name

proc stats(vm: NiftyVm): array[4, float32] = vm.field("stats").numbers
proc weapons(vm: NiftyVm): array[4, float32] = vm.field("weapon").numbers
proc kills(vm: NiftyVm): int = vm.field("battle").numbers[1].int

proc checkFlight(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  vm.step(FrameInput(dtMilli: 20))
  let
    lib = vm.bundle.shaders.materials
    meshes = lib.geometries.len
    initial = vm.scene.camera
  doAssert vm.scene.postDivisor == 2 and vm.field("hud").integer == 1
  doAssert vm.weapons[0] == 4 and vm.stats[2] == 10
  doAssert vm.field("hostile1").numbers[3] == 3
  vm.step(FrameInput(dtMilli: 400, down: {KeyD, KeyW, KeyLeftShift}))
  doAssert vm.scene.camera.direction.x > initial.direction.x and vm.stats[0] > 300, $(vm.scene.camera, vm.stats)
  doAssert vm.stats[1] > 115 and vm.scene.camera != initial
  let
    before = vm.scene.camera
    drift = vm.field("drift", true)
  vm.step(FrameInput(dtMilli: 500, pressed: {KeyP,KeyG,KeyH,Key2}, down: {KeySpace,KeyX}))
  doAssert vm.scene.camera == before and vm.field("drift", true) == drift
  doAssert vm.field("palette", true).integer == 1 and vm.scene.postDivisor == 3
  doAssert vm.field("hud").integer == 0 and vm.field("status").integer == 1
  doAssert vm.weapons[0] == 4 and vm.weapons[2] == 0
  vm.step(FrameInput(pressed: {KeyG,Key3,KeyC,KeyH}))
  doAssert vm.scene.camera != before and vm.scene.postDivisor == 1
  doAssert vm.field("palette", true).integer == 2
  vm.step(FrameInput(pressed: {KeyP,KeyG,KeyC,Key1}, dtMilli: 700, down: {KeyA,KeyS,KeyZ}))
  # The initial half-turn from full climb to full dive takes 710 ms.
  vm.step(FrameInput(dtMilli: 920, down: {KeyA,KeyS,KeyZ}))
  doAssert vm.stats[0] < 140 and vm.stats[1] < 116, $vm.stats
  doAssert vm.scene.postDivisor == 2 and vm.field("hud").integer == 1
  doAssert vm.field("palette", true).integer == 0
  vm.step(FrameInput(pressed: {KeyT}, dtMilli: 10))
  doAssert vm.field("demo").integer == 1
  vm.step(FrameInput(down: {KeyD}, dtMilli: 10))
  doAssert vm.field("demo").integer == 0
  doAssert vm.bundle.shaders.materials == lib and lib.geometries.len == meshes

proc checkWeapons(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  # A short tap can begin and end between two 10 ms physics steps.
  vm.step(FrameInput(dtMilli: 4, pressed: {MouseRight}))
  doAssert vm.weapons[0] == 4
  vm.step(FrameInput(dtMilli: 6))
  doAssert vm.weapons[0] == 3 and vm.weapons[1] == 0
  vm.step(FrameInput(dtMilli: 360, down: {KeyX}))
  doAssert vm.weapons[0] == 3
  vm.step(FrameInput(dtMilli: 840, down: {KeyX}))
  doAssert vm.weapons[0] == 0 and vm.kills > 0 and vm.stats[3] >= 500, $(vm.weapons,vm.stats)
  # Holding the Gatling trigger works through a completely empty rack.
  vm.step(FrameInput(dtMilli: 400, down: {MouseLeft}))
  doAssert vm.weapons[0] == 0 and vm.weapons[2] > 0
  let muzzle = vm.field("muzzle")
  vm.step(FrameInput(dtMilli: 60, down: {KeySpace}))
  doAssert vm.field("muzzle").numbers[0] * muzzle.numbers[0] < 0
  for i in 0..<17: vm.step(FrameInput(dtMilli: 100, down: {KeySpace}))
  vm.step(FrameInput(dtMilli: 30))
  doAssert vm.weapons[0] == 0 and vm.weapons[1] > 0.99
  vm.step(FrameInput(dtMilli: 10))
  doAssert vm.weapons[0] == 1 and vm.weapons[1] == 0

proc checkMission(interpreted, demo: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  var stages: set[1..3]
  for i in 0..<500:
    var input = FrameInput(dtMilli: 100)
    if demo and i == 0: input.pressed = {KeyT}
    vm.step(input)
    let stage = vm.field("battle").numbers[0].int
    stages.incl stage
    doAssert vm.field("palette", true).integer == stage-1
    if vm.field("status").integer != 0: break
  if demo:
    doAssert stages == {1..3} and vm.kills == 12 and vm.stats[3] >= 12000, $(vm.kills,vm.stats)
    doAssert vm.field("status").integer == 3
  else:
    doAssert vm.stats[2] == 0 and vm.field("status").integer == 2
  let final = vm.scene.camera
  vm.step(FrameInput(dtMilli: 500, down: {KeyD, KeySpace}))
  doAssert vm.scene.camera == final

for interpreted in [false, true]:
  checkFlight(interpreted)
  checkWeapons(interpreted)
  checkMission(interpreted, false)
  checkMission(interpreted, true)
echo "Kosen Strike flight, post-processing, weapons, damage and three waves passed"
