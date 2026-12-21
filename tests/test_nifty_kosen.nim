## Fly the same sortie using the native and interpreted scene hosts.
import vmath
import paddy/common
from windy/common import KeyA, KeyD, KeyW, KeyS, KeyLeftShift, KeyZ, KeySpace,
  KeyX, KeyP, KeyT, KeyC, KeyG, KeyH, Key1, Key2, Key3, MouseLeft, MouseRight,
  MouseMiddle, KeyQ, KeyE, KeyF, KeyM, KeyF6, KeyEscape, KeyLeft, KeyRight, KeyUp, KeyDown, KeyEnter
import polyworld/[niftyvm, niftypack, niftymaterials]
from polyworld/niftygraph import StartCapture
when defined(windows):
  import polyworld/niftysteampads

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
proc menuRow(vm: NiftyVm): int = vm.field("menuState").numbers[0].int
proc mission(vm: NiftyVm): int = vm.field("mission").integer.int

proc beginFlight(vm: NiftyVm) =
  vm.step(FrameInput(dtMilli: 16, pressed: {KeyEnter}))
  doAssert vm.field("menuState").numbers[0] == -1

proc checkFlight(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  vm.beginFlight()
  vm.step(FrameInput(dtMilli: 20))
  let
    lib = vm.bundle.shaders.materials
    meshes = lib.geometries.len
    initial = vm.scene.camera
  doAssert vm.scene.postDivisor == 2 and vm.field("hud").integer == 1
  doAssert vm.weapons[0] == 4 and vm.stats[2] == 10
  doAssert vm.field("hostile1").numbers[3] == 3
  vm.step(FrameInput(dtMilli: 400, down: {KeyD, KeyW}))
  let cruise = vm.stats[0]
  doAssert vm.scene.camera.direction.x > initial.direction.x and cruise > 290
  doAssert vm.stats[1] == 112 and vm.scene.camera != initial
  vm.step(FrameInput(dtMilli: 600, down: {KeyLeftShift}))
  doAssert vm.stats[0] > 430 and vm.stats[1] == 112
  vm.step(FrameInput(dtMilli: 600))
  doAssert vm.stats[0] == cruise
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
  vm.step(FrameInput(pressed: {KeyP,KeyG,KeyC,Key1}, dtMilli: 700, down: {KeyA,KeyS}))
  doAssert vm.stats[0] < 210 and vm.stats[1] == 112
  doAssert vm.scene.camera.direction.x < -0.2
  vm.step(FrameInput(dtMilli: 400, down: {KeyZ, KeyRight, KeyUp}))
  doAssert vm.stats[0] < 140 and vm.stats[1] > 115, $vm.stats
  vm.step(FrameInput(dtMilli: 400, down: {KeyLeft, KeyDown}))
  doAssert vm.scene.postDivisor == 2 and vm.field("hud").integer == 1
  doAssert vm.field("palette", true).integer == 0
  vm.step(FrameInput(pressed: {KeyT}, dtMilli: 10))
  doAssert vm.field("demo").integer == 1
  vm.step(FrameInput(down: {KeyD}, dtMilli: 10))
  doAssert vm.field("demo").integer == 0
  doAssert vm.bundle.shaders.materials == lib and lib.geometries.len == meshes

proc stickVm(interpreted: bool): NiftyVm =
  result = initNiftyVm(Game, interpreted = interpreted)
  result.graphics.viewport = ivec2(1280,720)
  result.graph.pointerX = 640
  result.graph.pointerY = 287
  result.beginFlight()
  result.step(FrameInput(dtMilli: 10))

proc checkMouse(interpreted: bool) =
  let vm = stickVm(interpreted)
  defer: vm.close()
  # Fine cursor movements adjust convergence without yawing the nose.
  vm.graph.pointerX = 664
  vm.step(FrameInput(dtMilli: 250))
  doAssert vm.field("gun").numbers[0] > 6 and vm.field("bore").numbers[0] == 0
  # Aim at a contact to the right, outside the old gun cone.
  vm.graph.pointerX = 791
  vm.graph.pointerY = 255
  vm.step(FrameInput(dtMilli: 10, pressed: {MouseLeft}))
  doAssert vm.field("hostile2").numbers[3] == 3
  doAssert vm.field("gun").numbers[0] > 40
  vm.step(FrameInput(dtMilli: 200, captured: true, down: {MouseLeft}))
  doAssert vm.scene.camera.direction.x > 0.1
  vm.step(FrameInput(dtMilli: 10, captured: true, mouseDeltaXMilli: -210000))
  doAssert vm.field("gun").numbers[0] < vm.field("bore").numbers[0]
  vm.step(FrameInput(dtMilli: 500, captured: true, pressed: {KeyF}))
  doAssert vm.field("gun") == vm.field("bore")
  doAssert vm.stats[3] > 0
  vm.step(FrameInput(dtMilli: 10, captured: true, mouseDeltaYMilli: -160000))
  doAssert vm.field("gun").numbers[1] > vm.field("bore").numbers[1]+35
  vm.step(FrameInput(dtMilli: 10))
  doAssert vm.field("gun") == vm.field("bore")
  vm.graphics.viewport = ivec2(960,540)
  vm.step(FrameInput(dtMilli: 20))
  doAssert vm.field("gun") == vm.field("bore")

proc checkLoop(interpreted: bool) =
  let vm = stickVm(interpreted)
  defer: vm.close()
  vm.graph.pointerY = 50
  for step in 1..349:
    let before = vm.scene.camera
    vm.step(FrameInput(dtMilli: 10))
    let cam = vm.scene.camera
    doAssert dot(before.direction, cam.direction) > 0.998
    doAssert dot(before.up, cam.up) > 0.998
    if step == 87:
      # Centre at vertical and keep climbing well past the old ceiling.
      vm.graph.pointerY = 287
      for i in 0..<2:
        vm.step(FrameInput(dtMilli: 1000, down: {KeyLeftShift}))
      doAssert vm.field("bore").numbers[1] > vm.stats[1]+174
      doAssert vm.stats[1] > 340
      vm.graph.pointerY = 50
    if step == 175: doAssert cam.up.y < -0.98 and cam.direction.z > 0.98
    if step == 262: doAssert cam.direction.y < -0.98
  doAssert vm.scene.camera.up.y > 0.98 and vm.scene.camera.direction.z < -0.98

proc checkRoll(interpreted: bool) =
  let vm = stickVm(interpreted)
  defer: vm.close()
  for key in [MouseMiddle,KeyQ,KeyE]:
    vm.step(FrameInput(dtMilli: 4, pressed: {key}))
    vm.step(FrameInput(dtMilli: 236, down: {key}))
    let tilt = vm.field("engineR").numbers[1]-vm.field("engineL").numbers[1]
    if key == KeyQ: doAssert tilt > 3
    else: doAssert tilt < -3
    vm.step(FrameInput(dtMilli: 200, down: {key}))
    doAssert vm.field("engineR").numbers[0] < -1.9
    doAssert abs(vm.field("drift",true).numbers[0]) > 11.9
    doAssert vm.scene.camera.up.y > 0.98
    vm.step(FrameInput(dtMilli: 440, down: {key}))
    doAssert vm.field("engineR").numbers[0] > 1.9
    doAssert vm.field("drift",true).numbers[0] == 0 and vm.stats[1] == 112

  # A leftward mouse roll works while flying straight up. Releasing the
  # stick preserves the heading, and yaw still works at the top of a loop.
  vm.graph.pointerY = 50
  vm.step(FrameInput(dtMilli: 870))
  let atVertical = vm.stats[1]
  vm.graph.pointerY = 287
  vm.graph.pointerX = 620
  vm.step(FrameInput(dtMilli: 440, pressed: {MouseMiddle}))
  doAssert vm.field("drift",true).numbers[0] < -11.9
  doAssert vm.scene.camera.direction.y > 0.98
  vm.step(FrameInput(dtMilli: 440))
  doAssert vm.field("drift",true).numbers[0] == 0
  # A vertical 0.88 s roll at 67 m/s should gain 58.96 m.
  doAssert abs(vm.stats[1]-atVertical-58.96) < 0.2, $vm.stats
  vm.graph.pointerX = 880
  vm.step(FrameInput(dtMilli: 250))
  doAssert vm.field("bore").numbers[0] > 60

func mask(key: GamepadButton): uint64 =
  1'u64 shl key.ord

proc checkPadRelease(interpreted: bool) =
  let vm = stickVm(interpreted)
  defer: vm.close()
  var pad = Gamepad(id: 0)
  const up = when defined(windows) or defined(macosx): 1'f else: -1'f
  vm.step(FrameInput(dtMilli: 10, pressed: {KeyF6}))
  doAssert vm.field("inputMode").integer == 3
  # The first hardware report may arrive one frame after the scan.
  vm.step(FrameInput(dtMilli: 10, gamepads: @[pad]))
  doAssert vm.field("inputMode").integer == 1
  # The OS cursor can move on the same frame that the left stick springs
  # to center. A late pointer event must not become a new turn command.
  pad.axes[GamepadLStickX.ord] = -1
  vm.step(FrameInput(dtMilli: 320, gamepads: @[pad]))
  let left = vm.field("bore").numbers[0]
  doAssert left < -80
  pad.axes[GamepadLStickX.ord] = 0
  vm.graph.pointerX = 200
  vm.graph.pointerY = 60
  vm.step(FrameInput(dtMilli: 4, gamepads: @[pad]))
  doAssert vm.field("gun") == vm.field("bore"), "pointer event took over on stick release"
  vm.step(FrameInput(dtMilli: 500, gamepads: @[pad]))
  doAssert vm.field("bore").numbers[0] == left
  # Captured relative input must not leak into an upward pad release either.
  pad.axes[GamepadLStickY.ord] = up
  vm.step(FrameInput(dtMilli: 300, gamepads: @[pad], captured: true))
  let pitched = vm.field("bore").numbers[1]-vm.stats[1]
  doAssert pitched > 80
  pad.axes[GamepadLStickY.ord] = 0
  for i in 0..<30:
    vm.step(FrameInput(dtMilli: 20, gamepads: @[pad], captured: true,
      mouseDeltaXMilli: -8000, mouseDeltaYMilli: -16000))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert vm.field("inputMode").integer == 1
  doAssert abs(vm.field("bore").numbers[1]-vm.stats[1]) < 0.01
  doAssert abs(vm.field("bore").numbers[0]-left) < 0.3
  # A full left turn must also ignore drift on the released Y axis.
  pad.axes[GamepadLStickX.ord] = -1
  pad.axes[GamepadLStickY.ord] = up*0.13
  let altitude = vm.stats[1]
  vm.step(FrameInput(dtMilli: 250, gamepads: @[pad]))
  doAssert vm.stats[1] == altitude
  pad.axes[GamepadLStickX.ord] = 0
  vm.step(FrameInput(dtMilli: 10, gamepads: @[pad]))
  doAssert vm.field("gun") == vm.field("bore")

proc checkMixedSteering(interpreted: bool) =
  let vm = stickVm(interpreted)
  defer: vm.close()
  # Pointer emulation alone leaves the virtual mouse stick displaced.
  vm.graph.pointerX = 850
  vm.step(FrameInput(dtMilli: 100))
  let right = vm.field("bore").numbers[0]
  vm.step(FrameInput(dtMilli: 100))
  doAssert right > 0 and vm.field("bore").numbers[0] > right
  # Deliver opposing mouse and stick motion together, without pressing F6.
  # The pad must take over and discard the prior mouse aim.
  var pad = Gamepad(id: 0)
  pad.axes[GamepadLStickX.ord] = -1
  vm.graph.pointerX = 910
  vm.step(FrameInput(dtMilli: 320, gamepads: @[pad]))
  let left = vm.field("bore").numbers[0]
  doAssert vm.field("inputMode").integer == 1 and left < 0
  pad.axes[GamepadLStickX.ord] = 0
  for i in 1..10:
    vm.graph.pointerX = 910 + i * 8
    vm.step(FrameInput(dtMilli: 50, gamepads: @[pad]))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert vm.field("bore").numbers[0] == left
  # An isolated warp, a click and slow drift must not take over. A burst
  # of deliberate movement should work with the controller still connected.
  vm.graph.pointerX = 400
  vm.step(FrameInput(dtMilli: 20, gamepads: @[pad], pressed: {MouseLeft, MouseRight},
                     down: {MouseLeft, MouseRight}))
  doAssert vm.weapons[2] == 0 and vm.weapons[0] == 4
  for i in 1..12:
    vm.graph.pointerX = 400 + i * 5
    vm.step(FrameInput(dtMilli: 60, gamepads: @[pad]))
    doAssert vm.field("inputMode").integer == 1
    doAssert vm.field("gun") == vm.field("bore")
  vm.step(FrameInput(dtMilli: 400, gamepads: @[pad]))
  # At high frame rates even a quick wiggle can be only a few pixels per frame.
  for i in 1..24:
    vm.graph.pointerX = 460 + min(i,24-i)*8
    vm.step(FrameInput(dtMilli: 10, gamepads: @[pad]))
  doAssert vm.field("inputMode").integer == 2
  doAssert vm.field("gun") != vm.field("bore")
  pad.axes[GamepadLStickX.ord] = 1
  vm.step(FrameInput(dtMilli: 250, gamepads: @[pad]))
  doAssert vm.field("inputMode").integer == 1
  # A simultaneous disconnect and pointer event used to latch a turn.
  let heading = vm.field("bore").numbers[0]
  for i in 0..<16:
    vm.graph.pointerX = if i mod 2 == 0: 810 else: 390
    vm.step(FrameInput(dtMilli: 30, down: {KeyRight}))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert vm.field("bore").numbers[0] == heading

proc checkController(interpreted: bool) =
  let vm = stickVm(interpreted)
  defer: vm.close()
  # Exercise a sparse DirectInput slot as well as an XInput-style pad.
  var pad = Gamepad(id: 5)
  const up = when defined(macosx): 1'f else: -1'f
  template tick(ms: int) =
    vm.step(FrameInput(dtMilli: ms.int64, gamepads: @[pad]))
  pad.axes[GamepadLStickX.ord] = 0.06
  pad.axes[GamepadLStickY.ord] = 0.07
  pad.axes[GamepadRStickY.ord] = 0.1
  vm.graph.pointerX = 663
  tick(220)
  doAssert vm.field("gun").numbers[0] > 5 and vm.stats[0] == 241.2'f
  doAssert vm.field("hasPad").integer == 1
  # Outside the hardware dead zone even a small deflection commands a
  # small turn. It does not pass through the mouse's aim-only zone.
  pad.axes[GamepadLStickX.ord] = -0.23
  pad.axes[GamepadLStickY.ord] = 0
  tick(150)
  doAssert vm.field("gun").numbers[0] < -5 and vm.field("bore").numbers[0] < -2
  pad.axes[GamepadLStickX.ord] = 1
  tick(320)
  doAssert vm.field("bore").numbers[0] > 85
  pad.axes[GamepadLStickX.ord] = 0
  tick(10)
  doAssert vm.field("gun") == vm.field("bore")
  let heading = vm.field("bore").numbers[0]
  tick(220)
  doAssert vm.field("bore").numbers[0] == heading
  doAssert abs(vm.field("engineR").numbers[1]-vm.field("engineL").numbers[1]) < 0.01
  pad.axes[GamepadLStickY.ord] = up
  tick(350)
  doAssert vm.stats[1] > 118 and vm.field("bore").numbers[1] > vm.stats[1]+100
  # Spring back from a climb despite slight drift in the released stick.
  pad.axes[GamepadLStickY.ord] = 0.135
  tick(100)
  let rising = vm.field("bore").numbers[1]-vm.stats[1]
  doAssert vm.field("gun") == vm.field("bore") and rising > 40 and rising < 100
  tick(500)
  let altitude = vm.stats[1]
  doAssert abs(vm.field("bore").numbers[1]-altitude) < 0.01
  doAssert abs(vm.field("bore").numbers[0]-heading) < 0.3
  tick(200)
  doAssert vm.stats[1] == altitude
  # Disconnect mid-dive, then retake control with the mouse.
  pad.axes[GamepadLStickY.ord] = -up
  tick(200)
  doAssert vm.field("bore").numbers[1] < vm.stats[1]-40
  vm.step(FrameInput(dtMilli: 500))
  doAssert vm.field("gun") == vm.field("bore")
  doAssert abs(vm.field("bore").numbers[1]-vm.stats[1]) < 0.01
  doAssert vm.field("hasPad").integer == 0
  vm.graph.pointerX = 610
  vm.step(FrameInput(dtMilli: 10))
  doAssert vm.field("gun") == vm.field("bore")
  for x in [700, 610, 700, 610]:
    vm.graph.pointerX = x
    vm.step(FrameInput(dtMilli: 20))
  doAssert vm.field("gun").numbers[0] < heading-5

  # The right stick provides proportional rudder and throttle.
  pad = Gamepad(id: 5)
  pad.axes[GamepadRStickX.ord] = -0.6
  pad.axes[GamepadRStickY.ord] = up*0.56
  tick(400)
  doAssert vm.field("bore").numbers[0] < heading-15
  doAssert abs(vm.stats[0]-270) < 0.1
  pad = Gamepad(id: 5, buttons: mask(GamepadA))
  tick(700)
  doAssert vm.stats[0] >= 431 and vm.field("boost").integer == 1
  pad.buttons = mask(GamepadB)
  tick(1000)
  doAssert vm.stats[0] < 185 and vm.field("boost").integer == 0
  pad.buttons = mask(GamepadDown)
  tick(400)
  doAssert vm.stats[0] < 220
  pad = Gamepad(id: 5, pressed: mask(GamepadStart))
  let before = vm.stats
  tick(20)
  doAssert vm.field("status").integer == 1
  pad.pressed = 0
  pad.buttons = mask(GamepadStart) or mask(GamepadUp)
  tick(400)
  doAssert vm.stats == before
  pad.pressed = mask(GamepadStart)
  tick(200)
  doAssert vm.field("status").integer == 0 and vm.stats == before
  pad.pressed = 0
  tick(200)
  doAssert vm.stats[0] > before[0]

proc checkEscape(interpreted: bool) =
  let vm = stickVm(interpreted)
  defer: vm.close()
  doAssert vm.bundle.manifest.handlesEscape
  vm.step(FrameInput(dtMilli: 10, pressed: {KeyEscape}))
  doAssert vm.field("status").integer == 1
  vm.step(FrameInput(dtMilli: 10, pressed: {KeyEscape}))
  doAssert vm.field("status").integer == 0
  let brake = Gamepad(id: 0, buttons: mask(GamepadB), pressed: mask(GamepadB))
  vm.step(FrameInput(dtMilli: 150, gamepads: @[brake], pressed: {KeyEscape}))
  doAssert vm.field("status").integer == 0 and vm.stats[0] < 241

when defined(windows):
  proc checkSteamReceiver(interpreted: bool) =
    let vm = stickVm(interpreted)
    defer: vm.close()
    var pad = Gamepad(id: 0)
    var packet: array[54, byte]
    doAssert not pad.decodeSteamReport(packet)
    packet[0] = 0x42
    doAssert not pad.decodeSteamReport(packet.toOpenArray(0, 16))
    packet[11] = 0x70 # right
    doAssert pad.decodeSteamReport(packet)
    vm.step(FrameInput(dtMilli: 300, gamepads: @[pad]))
    let right = vm.field("bore").numbers[0]
    doAssert right > 50 and vm.field("inputMode").integer == 1
    # Residual offsets like those reported by the resting receiver.
    packet[11] = 2
    packet[13] = 3
    packet[15] = 6
    packet[17] = 255
    doAssert pad.decodeSteamReport(packet)
    vm.graph.pointerX = 1030
    vm.step(FrameInput(dtMilli: 400, gamepads: @[pad]))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert vm.field("bore").numbers[0] == right
    packet[0] = 0x47
    packet[13] = 0x70 # up
    doAssert pad.decodeSteamReport(packet)
    vm.step(FrameInput(dtMilli: 300, gamepads: @[pad]))
    doAssert vm.stats[1] > 115
    packet[13] = 3
    doAssert pad.decodeSteamReport(packet)
    vm.step(FrameInput(dtMilli: 500, gamepads: @[pad]))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert abs(vm.field("bore").numbers[1]-vm.stats[1]) < 0.01
    # A short tap between frames survives queue draining.
    packet[2] = 1
    packet[3] = 0x40
    packet[7] = 0x60
    doAssert pad.decodeSteamReport(packet)
    doAssert pad.button(GamepadA) and pad.button(GamepadStart)
    doAssert pad.buttonPressure(GamepadL2) == 0.75
    packet[2] = 0
    doAssert pad.decodeSteamReport(packet)
    doAssert not pad.button(GamepadA) and pad.buttonPressed(GamepadA) and pad.buttonReleased(GamepadA)

proc checkPadRecovery(interpreted: bool) =
  let vm = stickVm(interpreted)
  defer: vm.close()
  var pad = Gamepad(id: 5)
  const up = when defined(macosx): 1'f else: -1'f
  pad.axes[GamepadLStickY.ord] = up
  # Keep full authority while held, even through vertical.
  for i in 0..<2:
    vm.step(FrameInput(dtMilli: 870, gamepads: @[pad]))
  doAssert vm.scene.camera.up.y < -0.98
  pad.axes[GamepadLStickY.ord] = 0
  for i in 0..<50:
    let prev = vm.scene.camera
    vm.step(FrameInput(dtMilli: 20, gamepads: @[pad]))
    doAssert dot(prev.up,vm.scene.camera.up) > 0.99
  doAssert vm.scene.camera.up.y > 0.98 and vm.scene.camera.direction.z > 0.98
  # Explicit handoff enables mouse flight with a neutral pad connected.
  vm.step(FrameInput(dtMilli: 10, gamepads: @[pad], pressed: {KeyM}))
  doAssert vm.field("inputMode").integer == 2
  vm.graph.pointerY = 50
  vm.step(FrameInput(dtMilli: 300, gamepads: @[pad]))
  vm.graph.pointerY = 287
  vm.step(FrameInput(dtMilli: 650, gamepads: @[pad]))
  doAssert vm.field("bore").numbers[1] > vm.stats[1]+80

proc checkPadCombat(interpreted: bool) =
  let vm = stickVm(interpreted)
  defer: vm.close()
  var pad = Gamepad(id: 1)
  pad.pressures[GamepadR2.ord] = 0.8
  pad.axes[GamepadLTrigger.ord] = 0.7
  # Both triggers can be tapped between simulation steps.
  vm.step(FrameInput(dtMilli: 4, gamepads: @[pad]))
  vm.step(FrameInput(dtMilli: 6))
  doAssert vm.weapons[0] == 3 and vm.weapons[2] > 0
  vm.step(FrameInput(dtMilli: 840, gamepads: @[pad]))
  doAssert vm.weapons[0] == 1 and vm.weapons[2] > 0 and vm.kills > 0
  vm.step(FrameInput(dtMilli: 400))
  doAssert vm.weapons[0] == 1 and vm.weapons[2] == 0
  pad = Gamepad(id: 1, buttons: mask(GamepadR2) or mask(GamepadL2))
  vm.step(FrameInput(dtMilli: 10, gamepads: @[pad]))
  doAssert vm.weapons[0] == 0 and vm.weapons[2] > 0
  for side in [GamepadL1,GamepadR1]:
    pad = Gamepad(id: 1, pressed: mask(side), buttons: mask(side))
    vm.step(FrameInput(dtMilli: 440, gamepads: @[pad]))
    let x = vm.field("drift",true).numbers[0]
    if side == GamepadL1: doAssert x < -11.9
    else: doAssert x > 11.9
    pad.pressed = 0
    vm.step(FrameInput(dtMilli: 600, gamepads: @[pad]))
    doAssert vm.field("drift",true).numbers[0] == 0

proc checkWeapons(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.beginFlight()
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

proc checkMission(interpreted, demo, mouseRetry: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  vm.beginFlight()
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
  let resultScreen = vm.field("status").integer
  # Reloading with boost or fire held must not skip the end screen.
  let reload = vm.reload(preserveState = true)
  doAssert reload.ok and reload.reusedRuntime, reload.error
  vm.step(FrameInput(dtMilli: 500, down: {KeyD, KeySpace, MouseLeft},
                     gamepads: @[Gamepad(id: 1, buttons: mask(GamepadA))]))
  doAssert vm.field("status").integer == resultScreen
  doAssert vm.scene.camera == final
  vm.step(FrameInput(dtMilli: 10, pressed: {KeyEscape}))
  doAssert vm.menuRow == 1 and vm.field("menuState").numbers[1] == 0
  vm.step(FrameInput(dtMilli: 10, pressed: {KeyEscape}))
  doAssert vm.menuRow == -1 and vm.field("status").integer == resultScreen
  vm.step(FrameInput(dtMilli: 20, gamepads: @[Gamepad(id: 1)]))
  let meshes = vm.bundle.shaders.materials.geometries.len
  if mouseRetry:
    # Clicking away from the center must not aim, capture or start shooting.
    vm.graph.pointerX = 1130
    vm.graph.pointerY = 580
    vm.step(FrameInput(dtMilli: 20, pressed: {MouseLeft}, down: {MouseLeft}))
    doAssert vm.graph.captureRequest != StartCapture
    doAssert vm.field("inputMode").integer == 0
    doAssert vm.field("gun") == vm.field("bore") and vm.weapons[2] == 0
    vm.step(FrameInput(dtMilli: 200, down: {MouseLeft}))
    doAssert vm.field("gun") == vm.field("bore") and vm.weapons[2] == 0
  else:
    let retry = if demo: GamepadStart else: GamepadA
    vm.step(FrameInput(dtMilli: 20, gamepads: @[Gamepad(id: 1, pressed: mask(retry))]))
    doAssert vm.field("inputMode").integer == 1
  doAssert vm.field("status").integer == 0 and vm.field("demo").integer == 0
  doAssert vm.kills == 0 and vm.field("battle").numbers[0] == 1
  doAssert vm.stats == [241.2'f, 112, 10, 0] and vm.weapons[0] == 4
  doAssert vm.bundle.shaders.materials.geometries.len == meshes
  if mouseRetry:
    vm.step(FrameInput(dtMilli: 10))
    vm.step(FrameInput(dtMilli: 10, pressed: {MouseLeft}, down: {MouseLeft}))
    doAssert vm.graph.captureRequest == StartCapture and vm.weapons[2] > 0

proc checkMenu(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  vm.step(FrameInput(dtMilli: 10))
  doAssert vm.menuRow == 1 and vm.field("menuState").numbers[1] == 0
  let library = vm.bundle.shaders.materials
  let count = library.geometries.len
  let initial = vm.scene.camera
  for i in 0..<10:
    vm.step(FrameInput(dtMilli: 900, down: {KeySpace, KeyX}))
  doAssert vm.menuRow == 1 and vm.field("clock").numbers[0] == 0
  doAssert vm.stats[2] == 10 and vm.weapons[0] == 4 and vm.weapons[2] == 0
  # A click in the scenery does nothing. Hover previews the chosen sky.
  vm.graph.pointerX = 1100
  vm.graph.pointerY = 460
  vm.step(FrameInput(dtMilli: 20, pressed: {MouseLeft}))
  doAssert vm.menuRow == 1
  vm.graph.pointerX = 270
  vm.step(FrameInput(dtMilli: 20))
  doAssert vm.menuRow == 2 and vm.field("palette", true).integer == 1
  vm.step(FrameInput(dtMilli: 20, pressed: {MouseLeft}, down: {MouseLeft}))
  doAssert vm.menuRow == -1 and vm.mission == 2 and vm.stats[1] == 324
  doAssert vm.graph.captureRequest != StartCapture and vm.scene.camera != initial
  vm.step(FrameInput(dtMilli: 70, down: {MouseLeft}))
  doAssert vm.weapons[2] == 0 and vm.field("gun") == vm.field("bore")
  vm.step(FrameInput(dtMilli: 310, down: {KeyW, KeyX}))
  doAssert vm.weapons[0] == 3
  let stats = vm.stats
  let ammo = vm.weapons
  let battle = vm.field("battle")
  let camera = vm.scene.camera
  let clock = vm.field("clock")
  let target = vm.field("hostile2")
  vm.step(FrameInput(dtMilli: 300, pressed: {KeyEscape}, captured: true))
  doAssert vm.menuRow == 0 and vm.field("menuState").numbers[1] == 1
  vm.step(FrameInput(dtMilli: 300, pressed: {KeyUp}))
  doAssert vm.menuRow == 3 and vm.field("palette", true).integer == 2
  vm.step(FrameInput(dtMilli: 300, pressed: {KeyEscape}))
  doAssert vm.menuRow == -1 and vm.mission == 2
  doAssert vm.stats == stats and vm.weapons == ammo and vm.field("battle") == battle
  doAssert vm.field("clock") == clock and vm.field("hostile2") == target
  doAssert vm.scene.camera == camera and vm.field("palette", true).integer == 1
  # Continue previews the current lighting, even after a manual palette change.
  vm.step(FrameInput(dtMilli: 20, pressed: {Key1}))
  vm.step(FrameInput(dtMilli: 20, pressed: {KeyEscape}))
  doAssert vm.menuRow == 0 and vm.field("palette", true).integer == 0
  vm.step(FrameInput(dtMilli: 20, gamepads: @[Gamepad(id: 0, pressed: mask(GamepadB))]))
  doAssert vm.menuRow == -1 and vm.field("palette", true).integer == 0
  var pad = Gamepad(id: 0, pressed: mask(GamepadStart))
  template sendPad() = vm.step(FrameInput(dtMilli: 20, gamepads: @[pad]))
  vm.step(FrameInput(dtMilli: 20, pressed: {KeyP}))
  sendPad()
  doAssert vm.menuRow == -1 and vm.field("status").integer == 0
  # A fresh selection replaces the flight. Stick navigation is edge-triggered.
  sendPad()
  doAssert vm.menuRow == 0
  pad.pressed = 0
  sendPad()
  const down = when defined(windows) or defined(macosx): -1'f else: 1'f
  pad.axes[GamepadLStickY.ord] = down
  for i in 0..<5: sendPad()
  doAssert vm.menuRow == 1
  pad.axes[GamepadLStickY.ord] = 0
  pad.pressed = mask(GamepadDown)
  sendPad()
  doAssert vm.menuRow == 2
  sendPad()
  doAssert vm.menuRow == 3
  pad.pressed = mask(GamepadA)
  pad.buttons = pad.pressed
  sendPad()
  pad.pressed = 0
  sendPad()
  doAssert vm.mission == 3 and vm.menuRow == -1 and vm.field("boost").integer == 0
  doAssert vm.field("inputMode").integer == 1
  for i in 0..<40:
    vm.step(FrameInput(dtMilli: 800, pressed: {KeyT}))
    doAssert vm.field("status").integer == 0 and vm.stats[2] == 10
    doAssert vm.kills == 0 and vm.field("demo").integer == 0
    for enemy in 0..<4: doAssert vm.field("hostile" & $enemy).numbers[3] == 0
  # The narrow layout uses the same hit regions as the scaled shader.
  vm.graphics.viewport = ivec2(640,800)
  vm.step(FrameInput(dtMilli: 30, pressed: {KeyEscape}))
  vm.graph.pointerX = 160
  vm.graph.pointerY = 340
  vm.step(FrameInput(dtMilli: 20, pressed: {MouseLeft}))
  doAssert vm.menuRow == -1 and vm.mission == 3
  vm.step(FrameInput(dtMilli: 30, pressed: {KeyEscape}))
  vm.graph.pointerY = 470
  vm.step(FrameInput(dtMilli: 20, pressed: {MouseLeft}))
  doAssert vm.menuRow == -1 and vm.mission == 2
  vm.step(FrameInput(dtMilli: 100, pressed: {KeyT}))
  for i in 0..<500:
    vm.step(FrameInput(dtMilli: 100))
    if vm.field("status").integer != 0: break
  doAssert vm.field("status").integer == 3 and vm.kills == 4, $(vm.stats,vm.kills)
  vm.step(FrameInput(dtMilli: 20, pressed: {KeyEnter}))
  doAssert vm.mission == 2 and vm.stats[1] == 324 and vm.kills == 0
  doAssert vm.bundle.shaders.materials == library and library.geometries.len == count

for interpreted in [false, true]:
  checkMenu(interpreted)
  checkFlight(interpreted)
  checkMouse(interpreted)
  checkLoop(interpreted)
  checkRoll(interpreted)
  checkPadRelease(interpreted)
  checkMixedSteering(interpreted)
  checkEscape(interpreted)
  when defined(windows): checkSteamReceiver(interpreted)
  checkController(interpreted)
  checkPadRecovery(interpreted)
  checkPadCombat(interpreted)
  checkWeapons(interpreted)
  for mouseRetry in [false, true]:
    checkMission(interpreted, false, mouseRetry)
    checkMission(interpreted, true, mouseRetry)
echo "Kosen Strike menus, mission types, flight controls, tricks, weapons and retries passed"
