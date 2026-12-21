## Exercise all three runs and their retained materials on both backends.
from windy/common import Button, KeyUp, KeyDown, KeyLeft, KeyRight, KeyW,
  KeySpace, KeyLeftShift, KeyRightShift, KeyC, KeyH, KeyZ, KeyX,
  Key1, Key2, Key3, KeyS, KeyF, KeyEscape, KeyEnter, MouseLeft
import paddy/common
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

proc rider(vm: NiftyVm, level: int): DrawCommand =
  var count = 0
  for cmd in vm.scene.commands:
    if cmd.kind != DrawCharacterCmd: continue
    inc count
    let asset = vm.assets[cmd.charAssetId]
    doAssert asset.packRef == ["water.glb", "snow.glb", "sand.glb"][level]
    doAssert cmd.charMaterial != 0
    doAssert asset.file.root.animations[cmd.charFromClip].name == "Carve"
    doAssert asset.file.root.animations[cmd.charClip].name == "Tuck"
    doAssert cmd.charAnimTime == cmd.charFromTime and cmd.charAnimTime < 2
    result = cmd
  doAssert count == 1

proc checkLevel(vm: NiftyVm, level: int) =
  doAssert vm.rider(level).charFromWeight == 1
  for shader in ["tide", "sky", "spindrift"]:
    doAssert vm.uniform(shader, "level").integer == level
  doAssert vm.air == 0 and vm.award == 0
  doAssert vm.water("time") == 0 and vm.water("contact") == 1
  for field in ["w0", "w11", "w12", "w23"]:
    doAssert vm.uniform("tide", field).numbers[2] == 0

proc newRide(interpreted = false): NiftyVm =
  result = initNiftyVm(Game, interpreted = interpreted)
  result.graphics.viewport = ivec2(960, 540)
  result.tick(pressed = {KeyEnter}, dt = 0)

proc controls(interpreted: bool) =
  let vm = newRide(interpreted)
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
  let vm = newRide()
  defer: vm.close()
  for i in 0 ..< 800 div dt: vm.tick(held, dt = dt)
  return vm.speed

proc launch(interpreted: bool) =
  let vm = newRide(interpreted)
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
  let vm = newRide(interpreted)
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
  let vm = newRide(interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(960, 540)
  vm.tick(pressed = {KeySpace})
  doAssert vm.air > 0
  let lib = vm.bundle.shaders.materials
  let materials = lib.instances.len
  doAssert vm.assets.len == 3
  let blend = vm.rider(0).charFromWeight
  doAssert blend > 0 and blend < 1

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
  doAssert vm.rider(1).charFromWeight == 0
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
  doAssert vm.rider(2).charFromWeight == 0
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
  let vm = newRide(interpreted)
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

func mask(key: GamepadButton): uint64 = 1'u64 shl key.ord

proc padTick(vm: NiftyVm, pressed = 0'u64, held = 0'u64,
             x = 0'f, y = 0'f, gas = 0'f, brake = 0'f, dt = 50) =
  # Use a nonzero controller slot. Paddy exposes up as positive on macOS.
  var pad = Gamepad(id: 5, buttons: held or pressed, pressed: pressed)
  pad.axes[GamepadLStickX.ord] = x
  pad.axes[GamepadLStickY.ord] = (when defined(macosx): -y else: y)
  pad.axes[GamepadLTrigger.ord] = brake
  pad.pressures[GamepadR2.ord] = gas
  vm.step(FrameInput(dtMilli: dt, gamepads: @[pad]))

proc menuVisible(vm: NiftyVm): bool =
  let lib = vm.bundle.shaders.materials
  let m = lib.instance(vm.scene.commands[^1].meshMaterial)
  lib.definitions[m.definition].name == "lobby"

proc previewMotion(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(960, 540)
  var play = false
  vm.graph.overlayText = proc(font, label: string, x, y: int) =
    if label == "Play": play = true
  for level in [Key1, Key2, Key3]:
    play = false
    vm.tick(pressed = {level}, dt = 0)
    doAssert play and vm.menuVisible
    let start = vm.water("time")
    let eye = vm.scene.camera
    var last = start
    var x = vm.water("origin")
    # The old ocean clock reversed after 4.7 s. Run through the turn
    # using uneven frame durations, including frames shorter than 7 ms.
    for i in 0..<150:
      let dt = [4, 16, 80][i mod 3]
      vm.tick(dt = dt)
      let t = vm.water("time")
      doAssert t >= last and t - last < 0.013
      for shader in ["spindrift", "precipitation", "sky"]:
        doAssert vm.uniform(shader, "time").numbers[0] == t
      if level == Key2: doAssert vm.uniform("firs", "time").numbers[0] == t
      if level == Key1:
        let here = vm.water("origin")
        doAssert here >= x and here - x < 0.18
        x = here
      last = t
    doAssert vm.scene.camera != eye
    doAssert abs(last - start - 0.714) < 0.0011
    let scroll = vm.uniform("tide", "scroll").numbers
    if level == Key1: doAssert scroll[1] == 0
    else:
      doAssert scroll[1] < -5.9
      doAssert vm.uniform("spindrift", "phase").numbers[0] == 0
      doAssert vm.uniform("spindrift", "w0").numbers[2] == 1
    vm.tick(pressed = {KeyF}, dt = 0)
    doAssert vm.water("time") == last
  # Playing immediately restores the simulation clock and world coordinates.
  vm.tick(pressed = {KeyEnter}, dt = 0)
  doAssert vm.water("time") == 0
  vm.tick(dt = 100)
  doAssert abs(vm.water("time") - 0.1) < 0.001
  for i in 0..1: doAssert vm.uniform("tide", "scroll").numbers[i] == 0

proc menuControls(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(960, 540)
  doAssert vm.bundle.manifest.handlesEscape
  vm.padTick()
  doAssert vm.menuVisible and vm.uniform("lobby", "hasPad").integer == 1
  doAssert vm.uniform("lobby", "level").integer == 0
  # A held stick must not scroll through all three choices.
  for i in 0..<10: vm.padTick(x = 0.85)
  doAssert vm.uniform("lobby", "level").integer == 1
  vm.padTick()
  vm.padTick(y = 0.9)
  doAssert vm.uniform("lobby", "focus").integer == 1
  for period in [3, 0, 1, 2, 3]:
    vm.padTick(mask(GamepadRight))
    for shader in ["sky", "firs", "tide", "spindrift"]:
      doAssert vm.uniform(shader, "period").integer == period
  vm.padTick(mask(GamepadDown))
  vm.padTick(mask(GamepadRight))
  doAssert vm.uniform("sky", "climate").numbers[1] == 1
  vm.padTick(mask(GamepadA))
  vm.checkLevel(1)
  doAssert not vm.menuVisible and vm.uniform("tide", "period").integer == 3
  vm.padTick(held = mask(GamepadA))
  doAssert vm.air == 0
  vm.padTick(mask(GamepadA))
  doAssert vm.air > 0

  # Previewing another biome and backing out restores simulation, camera
  # and material settings, even during a flight.
  let before = vm.scene.hudNumbers
  let camera = vm.scene.camera
  let clock = vm.water("time")
  vm.padTick(mask(GamepadStart))
  vm.padTick(mask(GamepadRight))
  doAssert vm.menuVisible and vm.uniform("lobby", "level").integer == 2
  for i in 0..<10: vm.padTick()
  vm.padTick(mask(GamepadB))
  doAssert not vm.menuVisible and vm.scene.hudNumbers == before
  doAssert vm.scene.camera == camera and vm.water("time") == clock
  doAssert vm.uniform("tide", "period").integer == 3

  vm.tick(pressed = {KeyEscape})
  vm.tick(pressed = {KeyDown})
  vm.tick(pressed = {KeyRight})
  vm.tick(pressed = {KeyEnter})
  doAssert vm.uniform("tide", "period").integer == 0
  doAssert vm.scene.hudNumbers == before and vm.water("time") == clock
  vm.tick(pressed = {KeyEscape})
  vm.tick(pressed = {KeyEscape})
  doAssert not vm.menuVisible
  vm.padTick(mask(GamepadStart))
  vm.padTick(mask(GamepadLeft))
  vm.padTick(mask(GamepadStart))
  vm.checkLevel(0)
  vm.tick(pressed = {Key2}, dt = 0)
  doAssert vm.uniform("sky", "period").integer == 0
  doAssert vm.uniform("sky", "climate").numbers[1] == 1

  # Click the HUD menu shortcut and the compact form's previous arrow.
  vm.graph.pointerX = 689
  vm.graph.pointerY = 87
  vm.tick(pressed = {MouseLeft})
  doAssert vm.menuVisible
  vm.graphics.viewport = ivec2(640, 360)
  vm.graph.pointerX = 169
  vm.graph.pointerY = 114
  vm.tick(pressed = {MouseLeft})
  doAssert vm.uniform("lobby", "level").integer == 0
  vm.graph.pointerY = 240
  vm.tick(pressed = {MouseLeft})
  vm.checkLevel(0)
  doAssert not vm.menuVisible
  vm.padTick(mask(GamepadStart))
  vm.padTick(mask(GamepadUp))
  vm.padTick(mask(GamepadA))
  doAssert not vm.graph.closeRequested
  vm.padTick(mask(GamepadB))
  doAssert vm.menuVisible and not vm.graph.closeRequested
  vm.padTick(mask(GamepadA))
  doAssert not vm.graph.closeRequested
  vm.padTick(mask(GamepadA))
  doAssert vm.graph.closeRequested

proc padRide(interpreted: bool) =
  let vm = newRide(interpreted)
  defer: vm.close()
  let initial = vm.yaw
  for i in 0..<5: vm.padTick(x = 0.09, y = 0.1)
  doAssert vm.yaw == initial
  for i in 0..<5: vm.padTick(x = -0.59, gas = 0.8)
  let edge = vm.uniform("spindrift", "steer").numbers[0]
  doAssert edge > 0.4 and edge < 0.6 and vm.yaw > initial
  let top = vm.speed
  for i in 0..<5: vm.padTick(held = mask(GamepadRight), brake = 0.97)
  doAssert vm.speed < top and vm.uniform("spindrift", "steer").numbers[0] < -0.95
  for i in 0..<4: vm.tick()
  doAssert vm.uniform("spindrift", "steer").numbers[0] == 0
  vm.padTick(mask(GamepadY) or mask(GamepadX))
  doAssert vm.uniform("dash", "forecast").integer == 2
  let count = vm.scene.commands.len
  vm.padTick(mask(GamepadSelect))
  doAssert vm.scene.commands.len == count - 1
  vm.padTick(mask(GamepadStart))
  doAssert vm.menuVisible

  let jumper = newRide(interpreted)
  defer: jumper.close()
  jumper.padTick(mask(GamepadA), dt = 4)
  jumper.padTick(dt = 6)
  doAssert jumper.air > 0
  for i in 0..<10: jumper.padTick(held = mask(GamepadL1), x = -0.88, y = 0.8)
  for i in 0..<46:
    jumper.padTick()
    if jumper.air == 0: break
  doAssert jumper.score >= 300
  for index in 4..6: doAssert jumper.scene.hudNumbers[index] == 6283

let coast = drive({}, 50)
let paddle = drive({KeyUp}, 50)
let boost = drive({KeyW, KeyLeftShift}, 50)
doAssert drive({KeyDown}, 50) < coast and coast < paddle and paddle < boost
doAssert drive({KeyLeftShift}, 50) == coast
doAssert drive({KeyUp, KeyRightShift}, 16) == boost
for interpreted in [false, true]:
  previewMotion(interpreted)
  menuControls(interpreted)
  padRide(interpreted)
  weatherAndTracks(interpreted)
  levels(interpreted)
  controls(interpreted)
  launch(interpreted)
  trick(interpreted, {KeyDown})
  trick(interpreted, {KeyUp, KeyLeft})
  trick(interpreted, {KeyRight, KeyX})
  trick(interpreted, {KeyZ})
  trick(interpreted, {}, fail = true)
echo "Breakline menus, controllers, times, weather, tracks, levels, steering, tricks and landings passed"
