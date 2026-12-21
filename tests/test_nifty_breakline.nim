## Exercise all three runs and their retained materials on both backends.
from windy/common import Button, KeyUp, KeyDown, KeyLeft, KeyRight, KeyW,
  KeySpace, KeyLeftShift, KeyRightShift, KeyC, KeyH, KeyZ, KeyX,
  Key1, Key2, Key3, KeyS, KeyF, MouseLeft
import polyworld/[niftyvm, niftypack, niftymaterials]
import vmath

const Game = "examples/nifty_breakline/game"
type ButtonsHeld = set[Button]

proc tick(vm: NiftyVm, held: ButtonsHeld = {}, pressed: ButtonsHeld = {}, dt = 50) =
  vm.step(FrameInput(dtMilli: dt, down: held, pressed: pressed))

proc speed(vm: NiftyVm): int64 = vm.scene.hudNumbers[0]
proc air(vm: NiftyVm): int64 = vm.scene.hudNumbers[1]
proc score(vm: NiftyVm): int64 = vm.scene.hudNumbers[2]
proc award(vm: NiftyVm): int64 = vm.scene.hudNumbers[3]
proc yaw(vm: NiftyVm): int64 = vm.scene.hudNumbers[7]

proc uniform(vm: NiftyVm, shader, field: string): MaterialValue =
  let lib = vm.bundle.shaders.materials
  for m in lib.instances:
    let definition = lib.definitions[m.definition]
    if definition.name == shader:
      for i, u in definition.fields:
        if u.name == field: return m.values[i]
  raiseAssert "Missing uniform " & shader & "." & field

proc water(vm: NiftyVm, field: string): float32 =
  vm.uniform("tide", field).numbers[0]

proc checkLevel(vm: NiftyVm, level: int) =
  for shader in ["tide", "sky", "spindrift"]:
    doAssert vm.uniform(shader, "level").integer == level
  doAssert vm.air == 0 and vm.award == 0
  doAssert vm.water("time") == 0 and vm.water("contact") == 1
  for field in ["w0", "w11", "w12", "w23"]:
    doAssert vm.uniform("tide", field).numbers[2] == 0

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

proc drive(held: ButtonsHeld, dt: int): int64 =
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

proc trick(interpreted: bool, keys: ButtonsHeld, fail = false) =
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

proc levels(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(960, 540)
  vm.tick(pressed = {KeySpace})
  doAssert vm.air > 0
  let lib = vm.bundle.shaders.materials
  let materials = lib.instances.len

  # Click the Snow tab while airborne. A second selection of Snow is a no-op.
  vm.graph.pointerX = 788
  vm.graph.pointerY = 43
  vm.tick(pressed = {MouseLeft}, dt = 0)
  vm.checkLevel(1)
  let forestCount = vm.scene.commands.len
  vm.tick({KeyW, KeyLeftShift})
  vm.tick(pressed = {Key2}, dt = 0)
  doAssert vm.water("time") > 0
  for i in 0..<26:
    vm.tick({KeyW, KeyLeftShift})
    if vm.air > 0: break
  doAssert vm.uniform("tide", "origin").numbers[1] < -10
  doAssert vm.air > 0 and vm.water("contact") == 0
  for i in 0..<10: vm.tick({KeyDown, KeyLeft})
  doAssert vm.water("height") > 1
  for i in 0..<40:
    vm.tick()
    if vm.air == 0: break
  let snowScore = vm.score
  doAssert vm.air == 0 and snowScore >= 250 and snowScore == vm.award

  vm.tick(pressed = {Key3}, dt = 0)
  vm.checkLevel(2)
  doAssert vm.score == 0 and vm.scene.commands.len < forestCount
  vm.tick(pressed = {KeySpace})
  for i in 0..<10: vm.tick({KeyX})
  for i in 0..<40:
    vm.tick()
    if vm.air == 0: break
  let sandScore = vm.score
  doAssert vm.air == 0 and sandScore >= 100 and sandScore == vm.award

  # A hidden HUD has no mouse targets, but all hotkeys still work.
  vm.tick(pressed = {KeyH})
  vm.tick(pressed = {MouseLeft})
  doAssert vm.uniform("tide", "level").integer == 2
  vm.tick(pressed = {Key2}, dt = 0)
  vm.checkLevel(1)
  doAssert vm.score == snowScore
  vm.tick(pressed = {Key1, KeyH}, dt = 0)
  vm.checkLevel(0)
  doAssert vm.score == 0

  # On a narrow window the selector moves under the speed display.
  vm.graphics.viewport = ivec2(480, 360)
  vm.graph.pointerX = 272
  vm.graph.pointerY = 113
  vm.tick(pressed = {MouseLeft}, dt = 0)
  vm.checkLevel(2)
  doAssert vm.score == sandScore
  for i in 0..<100:
    vm.tick({KeyW, KeyLeftShift})
    if vm.air > 0: break
  doAssert vm.air > 0, "Expected a launch off a dune without pressing Space"
  doAssert vm.bundle.shaders.materials == lib and lib.instances.len == materials

proc weatherAndTracks(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(960, 540)

  proc checkClimate(flakes, wind: float32) =
    for shader in ["sky", "tide", "precipitation"]:
      let climate = vm.uniform(shader, "climate").numbers
      doAssert abs(climate[0] - flakes) < 0.001 and abs(climate[1] - wind) < 0.001

  vm.tick(pressed = {Key2}, dt = 0)
  checkClimate(1, 0)
  let lib = vm.bundle.shaders.materials
  let materials = lib.instances.len
  let snowfallDraws = vm.scene.commands.len

  # A contact point stays put in world space while the rider moves on.
  vm.tick({KeyRight}, dt = 10)
  let mark = vm.uniform("tide", "origin").numbers
  vm.tick({KeyRight}, dt = 60)
  let origin = vm.uniform("tide", "origin").numbers
  let cut = vm.uniform("tide", "w0").numbers
  doAssert cut[2] == 1 and cut[1] > 0.1
  for i in 0..1: doAssert abs(mark[i] - origin[i] - cut[i]) < 0.001
  doAssert vm.uniform("spindrift", "w0").numbers == cut
  doAssert vm.uniform("spindrift", "steer").numbers[0] < 0

  # The storm fades in during a jump without resetting flight or the track.
  vm.tick(pressed = {KeySpace}, dt = 10)
  doAssert vm.air > 0 and vm.water("contact") == 0
  doAssert vm.uniform("tide", "w0").numbers[2] == 0
  doAssert vm.uniform("tide", "w1").numbers[2] == 1
  let takeoff = vm.air
  vm.graph.pointerX = 850
  vm.graph.pointerY = 88
  vm.tick({KeyZ}, {MouseLeft}, dt = 100)
  checkClimate(0.9, 0.1)
  doAssert vm.air == takeoff + 100
  doAssert vm.uniform("dash", "forecast").integer == 2
  for i in 0..<4: vm.tick({KeyZ}, dt = 100)
  checkClimate(0.5, 0.5)
  doAssert vm.uniform("spindrift", "w5").numbers[2] == 0
  for i in 0..<60:
    vm.tick(dt = 50)
    if vm.air == 0: break
  doAssert vm.air == 0 and vm.score >= 100
  doAssert vm.uniform("spindrift", "impact").numbers[0] > 0.8
  doAssert vm.uniform("tide", "w0").numbers[2] == 1
  let points = vm.score
  for i in 0..<6: vm.tick()
  checkClimate(0, 1)
  doAssert vm.scene.commands.len > snowfallDraws

  vm.tick(pressed = {Key3}, dt = 0)
  vm.checkLevel(2)
  checkClimate(0, 0)
  # Even a slow ride leaves a trail longer than the first twelve samples.
  vm.tick({KeyS}, {KeyF})
  for i in 0..<21: vm.tick({KeyS}, dt = 100)
  checkClimate(0, 1)
  doAssert vm.uniform("tide", "w15").numbers[2] == 1
  vm.tick(pressed = {Key2}, dt = 0)
  checkClimate(0, 1)
  doAssert vm.score == points

  # Hide the HUD. The former weather button is inert but F still cycles.
  vm.tick(pressed = {KeyH, MouseLeft})
  for i in 0..<10: vm.tick(dt = 100)
  checkClimate(0, 1)
  vm.tick(pressed = {KeyF})
  for i in 0..<10: vm.tick(dt = 100)
  checkClimate(0, 0)
  vm.tick(pressed = {KeyH, KeyF})
  doAssert vm.uniform("dash", "forecast").integer == 1
  vm.tick(pressed = {Key1}, dt = 0)
  checkClimate(0, 0)
  vm.graphics.viewport = ivec2(480, 360)
  vm.graph.pointerX = 280
  vm.graph.pointerY = 158
  vm.tick(pressed = {MouseLeft})
  for i in 0..<10: vm.tick(dt = 100)
  checkClimate(0, 1)
  vm.tick(pressed = {Key2}, dt = 0)
  checkClimate(1, 0)
  doAssert vm.score == points and lib.instances.len == materials

let coast = drive({}, 50)
let paddle = drive({KeyUp}, 50)
let boost = drive({KeyW, KeyLeftShift}, 50)
doAssert drive({KeyDown}, 50) < coast and coast < paddle and paddle < boost
doAssert drive({KeyLeftShift}, 50) == coast
doAssert drive({KeyUp, KeyRightShift}, 16) == boost
for interpreted in [false, true]:
  weatherAndTracks(interpreted)
  levels(interpreted)
  controls(interpreted)
  launch(interpreted)
  trick(interpreted, {KeyDown})
  trick(interpreted, {KeyUp, KeyLeft})
  trick(interpreted, {KeyRight, KeyX})
  trick(interpreted, {KeyZ})
  trick(interpreted, {}, fail = true)
echo "Breakline weather, tracks, levels, steering, takeoff, combos and landings passed"
