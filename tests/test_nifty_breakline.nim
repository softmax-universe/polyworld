## Exercise the actual surfing controls and retained materials on both backends.
from windy/common import Button, KeyUp, KeyDown, KeyLeft, KeyRight, KeyW,
  KeySpace, KeyLeftShift, KeyRightShift, KeyC, KeyH, KeyZ, KeyX
import polyworld/[niftyvm, niftypack, niftymaterials]
import vmath

const Game = "examples/nifty_breakline/game"
type Keys = set[Button]

proc tick(vm: NiftyVm, held: Keys = {}, pressed: Keys = {}, dt = 50) =
  vm.step(FrameInput(dtMilli: dt, down: held, pressed: pressed))

proc speed(vm: NiftyVm): int64 = vm.scene.hudNumbers[0]
proc air(vm: NiftyVm): int64 = vm.scene.hudNumbers[1]
proc score(vm: NiftyVm): int64 = vm.scene.hudNumbers[2]
proc award(vm: NiftyVm): int64 = vm.scene.hudNumbers[3]
proc yaw(vm: NiftyVm): int64 = vm.scene.hudNumbers[7]

proc water(vm: NiftyVm, field: string): float32 =
  let lib = vm.bundle.shaders.materials
  for m in lib.instances:
    let definition = lib.definitions[m.definition]
    if definition.name == "tide":
      for i, u in definition.fields:
        if u.name == field: return m.values[i].numbers[0]
  raiseAssert "Missing tide uniform " & field

proc controls(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(960, 540)
  vm.tick()
  let count = vm.scene.commands.len
  let lib = vm.bundle.shaders.materials
  let start = vm.scene.camera
  doAssert start.configured and count > 0 and vm.water("contact") == 1
  for i in 0..<13: vm.tick()
  doAssert vm.speed > 0 and vm.air == 0
  doAssert vm.scene.camera.targetY > start.targetY + 2
  doAssert abs(vm.water("time") - 0.7) < 0.001
  let initial = vm.yaw
  for i in 0..<6: vm.tick({KeyLeft})
  doAssert vm.yaw > initial
  for i in 0..<17: vm.tick({KeyRight})
  doAssert vm.yaw < initial
  let chase = vm.scene.camera
  vm.tick(pressed = {KeyC, KeyH})
  for i in 0..<17: vm.tick()
  doAssert vm.scene.commands.len == count - 1
  doAssert vm.scene.camera.eyeX > chase.eyeX + 3
  vm.tick(pressed = {KeyH})
  doAssert vm.scene.commands.len == count and vm.bundle.shaders.materials == lib

proc drive(held: Keys, dt: int): int64 =
  let vm = initNiftyVm(Game)
  defer: vm.close()
  for i in 0 ..< 800 div dt: vm.tick(held, dt = dt)
  return vm.speed

proc launch(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  # Steering across a fast rising lip should launch without a Space press.
  for i in 0..<16:
    vm.tick({KeyUp, KeyLeft, KeyLeftShift})
    if vm.air > 0: break
  doAssert vm.air > 0
  vm.tick({KeyUp, KeyLeft, KeyLeftShift})
  doAssert vm.scene.hudNumbers[4] == 0 and vm.scene.hudNumbers[5] == 0
  for i in 0..<45:
    vm.tick()
    if vm.air == 0: break
  doAssert vm.air == 0 and vm.award == 0

proc trick(interpreted: bool, keys: Keys, fail = false) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  # A brief press spanning two rendered frames still triggers one launch.
  vm.tick(pressed = {KeySpace}, dt = 4)
  doAssert vm.air == 0
  vm.tick(dt = 6)
  doAssert vm.air > 0 and vm.water("contact") == 0
  for i in 0..<10: vm.tick(keys)
  doAssert vm.water("height") > 0.5 and vm.score == 0
  let before = vm.air
  vm.tick(pressed = {KeySpace})
  doAssert vm.air == before + 50
  for i in 0..<46:
    if fail and vm.air >= 2000: vm.tick({KeyUp})
    else: vm.tick()
    if vm.air == 0: break
  doAssert vm.air == 0 and vm.water("contact") == 1
  if fail:
    doAssert vm.award == -1 and vm.score == 0 and vm.speed < 8000, $vm.scene.hudNumbers
  else:
    let hud = vm.scene.hudNumbers
    if KeyDown in keys: doAssert hud[4] == 6283
    if KeyUp in keys: doAssert hud[4] == -6283
    if KeyLeft in keys: doAssert hud[5] == 6283
    if KeyRight in keys: doAssert hud[5] == -6283
    if KeyZ in keys: doAssert hud[6] == 6283
    if KeyX in keys: doAssert hud[6] == -6283
    doAssert vm.score == vm.award and vm.score >= keys.card * 100
    let landed = vm.score
    for i in 0..<8: vm.tick()
    doAssert vm.score == landed

let coast = drive({}, 50)
let paddle = drive({KeyUp}, 50)
let boost = drive({KeyW, KeyLeftShift}, 50)
doAssert drive({KeyDown}, 50) < coast and coast < paddle and paddle < boost
doAssert drive({KeyLeftShift}, 50) == coast
doAssert drive({KeyUp, KeyRightShift}, 16) == boost
for interpreted in [false, true]:
  controls(interpreted)
  launch(interpreted)
  trick(interpreted, {KeyDown})
  trick(interpreted, {KeyUp, KeyLeft})
  trick(interpreted, {KeyRight, KeyX})
  trick(interpreted, {KeyZ})
  trick(interpreted, {}, fail = true)
echo "Breakline steering, waves, automatic and manual takeoff, combos and landings passed"
