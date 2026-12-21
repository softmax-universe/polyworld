## Fly the same sortie using the native and interpreted scene hosts.
import vmath
import paddy/common
from windy/common import KeyA, KeyD, KeyW, KeyS, KeyLeftShift, KeyZ, KeySpace,
  KeyX, KeyP, KeyT, KeyC, KeyG, KeyH, KeyL, Key1, Key2, Key3, MouseLeft, MouseRight,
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
proc instruments(vm: NiftyVm): array[4, float32] = vm.field("flightData").numbers
proc stall(vm: NiftyVm): bool = vm.field("stalled").integer != 0
proc forwardY(vm: NiftyVm): float32 = vm.field("bore").numbers[1]-vm.stats[1]
proc forwardX(vm: NiftyVm): float32 = vm.field("bore").numbers[0]
proc menuRow(vm: NiftyVm): int = vm.field("menuState").numbers[0].int
proc mission(vm: NiftyVm): int = vm.field("mission").integer.int

proc beginFlight(vm: NiftyVm) =
  vm.step(FrameInput(dtMilli: 16, pressed: {KeyEnter}))
  doAssert vm.field("menuState").numbers[0] == -1

proc practice(vm: NiftyVm) =
  vm.step(FrameInput(dtMilli: 10, pressed: {KeyUp}))
  doAssert vm.menuRow == 4
  vm.beginFlight()
  doAssert vm.mission == 4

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
  doAssert vm.scene.camera.direction.x > initial.direction.x and cruise > 241 and cruise < 250
  doAssert vm.instruments[0] == 67
  doAssert vm.stats[1] == 112 and vm.scene.camera != initial
  vm.step(FrameInput(dtMilli: 600, down: {KeyLeftShift}))
  let fast = vm.stats[0]
  doAssert fast > 340 and vm.stats[1] == 112 and vm.field("boost").integer == 1
  vm.step(FrameInput(dtMilli: 600))
  doAssert vm.stats[0] > cruise and vm.stats[0] < fast and vm.instruments[0] == 67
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
  doAssert vm.instruments[0] == 46 and vm.stats[0] < fast and vm.stats[1] == 112
  doAssert vm.scene.camera.direction.x < -0.03
  vm.step(FrameInput(dtMilli: 400, down: {KeyZ, KeyRight, KeyUp}))
  doAssert vm.stats[0] < 230 and vm.stats[1] > 112 and vm.scene.camera.up.x > 0.2, $vm.stats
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
  doAssert vm.forwardX > 0.5 and vm.forwardX < 5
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
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  vm.practice()
  vm.graph.pointerX = 640
  vm.graph.pointerY = 50
  var vertical, inverted, diving, level: bool
  for step in 1..530:
    let before = vm.scene.camera
    vm.step(FrameInput(dtMilli: 20))
    let cam = vm.scene.camera
    doAssert dot(before.direction, cam.direction) > 0.998
    doAssert dot(before.up, cam.up) > 0.998
    if vm.forwardY > 174: vertical = true
    if vertical and cam.up.y < -0.98 and cam.direction.z > 0.98: inverted = true
    if inverted and cam.direction.y < -0.98: diving = true
    if diving and cam.up.y > 0.98 and cam.direction.z < -0.98: level = true
  doAssert level and vm.field("status").integer == 0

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
  for i in 0..<25: vm.step(FrameInput(dtMilli: 100, down: {KeyLeftShift}))
  vm.graph.pointerY = 287
  vm.graph.pointerX = 620
  vm.step(FrameInput(dtMilli: 700))
  let atVertical = vm.stats[1]
  vm.step(FrameInput(dtMilli: 440, pressed: {MouseMiddle}))
  doAssert vm.field("drift",true).numbers[0] < -11.9
  doAssert vm.scene.camera.direction.y > 0.98
  vm.step(FrameInput(dtMilli: 440))
  doAssert vm.field("drift",true).numbers[0] == 0
  doAssert vm.stats[1] > atVertical+65
  vm.step(FrameInput(dtMilli: 450, down: {KeyD}))
  doAssert vm.forwardX > 10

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
  doAssert vm.scene.camera.up.x < -0.15 and abs(vm.forwardX) < 1
  pad.axes[GamepadLStickX.ord] = 0
  vm.graph.pointerX = 200
  vm.graph.pointerY = 60
  vm.step(FrameInput(dtMilli: 4, gamepads: @[pad]))
  doAssert vm.field("gun") == vm.field("bore"), "pointer event took over on stick release"
  vm.step(FrameInput(dtMilli: 500, gamepads: @[pad]))
  doAssert vm.scene.camera.up.x < -0.35 and abs(vm.forwardX) < 8
  # Pull back to climb, then release while the mouse is still captured.
  pad.axes[GamepadLStickY.ord] = -up
  vm.step(FrameInput(dtMilli: 300, gamepads: @[pad], captured: true))
  let pitched = vm.field("bore").numbers[1]-vm.stats[1]
  doAssert pitched > 10 and pitched < 30
  pad.axes[GamepadLStickY.ord] = 0
  for i in 0..<30:
    vm.step(FrameInput(dtMilli: 20, gamepads: @[pad], captured: true,
      mouseDeltaXMilli: -8000, mouseDeltaYMilli: -16000))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert vm.field("inputMode").integer == 1
  doAssert vm.forwardY > pitched and vm.forwardY < pitched+20
  # A full left turn must also ignore drift on the released Y axis.
  pad.axes[GamepadLStickX.ord] = -1
  pad.axes[GamepadLStickY.ord] = up*0.13
  let altitude = vm.stats[1]
  vm.step(FrameInput(dtMilli: 250, gamepads: @[pad]))
  doAssert vm.stats[1] > altitude and vm.forwardY < pitched+20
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
  doAssert vm.field("inputMode").integer == 1 and vm.field("gun") == vm.field("bore")
  pad.axes[GamepadLStickX.ord] = 0
  for i in 1..10:
    vm.graph.pointerX = 910 + i * 8
    vm.step(FrameInput(dtMilli: 50, gamepads: @[pad]))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert vm.field("inputMode").integer == 1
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
  for i in 0..<16:
    vm.graph.pointerX = if i mod 2 == 0: 810 else: 390
    vm.step(FrameInput(dtMilli: 30, down: {KeyRight}))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert vm.field("inputMode").integer == 3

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
  # The right stick yaws without banking, even on a sparse DirectInput slot.
  pad.axes[GamepadRStickX.ord] = -0.6
  pad.axes[GamepadRStickY.ord] = up*0.56
  tick(400)
  doAssert vm.forwardX < -3 and vm.forwardX > -10
  doAssert vm.scene.camera.up.y > 0.98
  doAssert vm.instruments[0] == 61 and vm.stats[0] > 241.2
  pad = Gamepad(id: 5, buttons: mask(GamepadA))
  tick(700)
  doAssert vm.stats[0] > 340 and vm.field("boost").integer == 1
  doAssert vm.instruments[0] == 61
  pad.buttons = mask(GamepadB)
  tick(700)
  doAssert vm.stats[0] < 245 and vm.field("boost").integer == 0
  doAssert vm.instruments[0] == 61
  pad.buttons = mask(GamepadDown)
  tick(400)
  doAssert vm.instruments[0] == 49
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
  doAssert vm.instruments[0] == 55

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
    doAssert vm.scene.camera.up.x > 0.08 and vm.field("inputMode").integer == 1
    # Residual offsets like those reported by the resting receiver.
    packet[11] = 2
    packet[13] = 3
    packet[15] = 6
    packet[17] = 255
    doAssert pad.decodeSteamReport(packet)
    vm.graph.pointerX = 1030
    vm.step(FrameInput(dtMilli: 400, gamepads: @[pad]))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert vm.scene.camera.up.x > 0.2 and abs(vm.forwardX) < 6
    packet[0] = 0x47
    packet[13] = 0x70 # Push forward to lower the nose.
    doAssert pad.decodeSteamReport(packet)
    vm.step(FrameInput(dtMilli: 300, gamepads: @[pad]))
    doAssert vm.forwardY < -8
    packet[13] = 3
    doAssert pad.decodeSteamReport(packet)
    vm.step(FrameInput(dtMilli: 500, gamepads: @[pad]))
    doAssert vm.field("gun") == vm.field("bore")
    doAssert vm.forwardY < -10 and vm.stats[1] < 111
    packet[13] = 0x90 # Pull back out of the dive.
    doAssert pad.decodeSteamReport(packet)
    for i in 0..<8:
      vm.step(FrameInput(dtMilli: 100, gamepads: @[pad]))
    doAssert vm.forwardY > 10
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
  pad.axes[GamepadLStickY.ord] = -up
  # Pull back to raise the nose. Release to hold the new attitude.
  for i in 0..<5:
    vm.step(FrameInput(dtMilli: 100, gamepads: @[pad]))
  doAssert vm.forwardY > 30 and vm.forwardY < 45
  pad.axes[GamepadLStickY.ord] = up*0.135
  vm.step(FrameInput(dtMilli: 650, gamepads: @[pad]))
  let pitch = vm.forwardY
  doAssert pitch > 40 and pitch < 56 and vm.field("gun") == vm.field("bore")
  vm.step(FrameInput(dtMilli: 500, gamepads: @[pad]))
  doAssert abs(vm.forwardY-pitch) < 0.4
  pad.axes[GamepadLStickY.ord] = up
  vm.step(FrameInput(dtMilli: 350, gamepads: @[pad]))
  doAssert vm.forwardY < pitch-15
  vm.step(FrameInput(dtMilli: 600))
  doAssert vm.field("gun") == vm.field("bore") and vm.field("hasPad").integer == 0
  pad.axes[GamepadLStickY.ord] = 0
  # Explicit handoff enables mouse flight with a neutral pad connected.
  vm.step(FrameInput(dtMilli: 10, gamepads: @[pad], pressed: {KeyM}))
  doAssert vm.field("inputMode").integer == 2
  vm.graph.pointerY = 50
  vm.step(FrameInput(dtMilli: 300, gamepads: @[pad]))
  vm.graph.pointerY = 287
  vm.step(FrameInput(dtMilli: 650, gamepads: @[pad]))
  doAssert vm.forwardY > 24 and vm.field("inputMode").integer == 2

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
  doAssert vm.menuRow == 4 and vm.field("palette", true).integer == 1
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
  vm.graph.pointerY = 445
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

template flyFor(vm: NiftyVm, ms: int, buttons: untyped) =
  block:
    var remaining = ms
    while remaining > 0:
      let dt = min(remaining,100)
      vm.step(FrameInput(dtMilli: dt.int64, down: buttons))
      remaining -= dt

proc checkHarbor(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  template landing: untyped = vm.field("landing").numbers
  template nextStart() =
    vm.step(FrameInput(dtMilli: 10, pressed: {KeyEscape}))
    vm.step(FrameInput(dtMilli: 10, pressed: {KeyUp}))
    doAssert vm.menuRow == 4

  # The mouse arrow changes the start without launching the sortie.
  vm.graph.pointerX = 468
  vm.graph.pointerY = 600
  vm.step(FrameInput(dtMilli: 10, pressed: {MouseLeft}))
  doAssert vm.menuRow == 4 and vm.field("menuState").numbers[3] == 1
  vm.beginFlight()
  vm.flyFor(1200, {KeyD})
  vm.flyFor(5000, {})
  doAssert vm.instruments[3] == 2 and vm.stats[2] == 0 # Waterfront buildings
  vm.beginFlight()
  vm.flyFor(80, {KeyUp})
  vm.flyFor(15000, {})
  doAssert vm.instruments[3] == 2 and vm.stats[1] in 64'f..71'f # Bridge deck
  vm.beginFlight()
  vm.flyFor(15000, {})
  doAssert vm.stats[1] == 32 and vm.stats[2] == 10 # Straight down the street and under

  nextStart()
  vm.step(FrameInput(dtMilli: 10, pressed: {KeyRight}))
  vm.beginFlight()
  doAssert landing[2] == 1 and landing[0] == 0
  vm.flyFor(16000, {})
  doAssert vm.instruments[3] == 2 and vm.stats[2] == 0 # Wheels up
  vm.beginFlight()
  vm.step(FrameInput(dtMilli: 100, pressed: {KeyL}))
  doAssert landing[0] > 0 and landing[0] < 1
  vm.flyFor(22000, {})
  doAssert landing[1] == 1 and vm.stats[0] == 0 and abs(vm.stats[1]-8.4) < 0.01
  doAssert vm.instruments[0] == 0 and not vm.stall
  vm.step(FrameInput(dtMilli: 100, pressed: {KeyL}))
  doAssert landing[0] == 1 # Weight on wheels locks the gear
  vm.flyFor(3500, {KeyW, KeyUp})
  doAssert landing[1] == 0 and vm.stats[1] > 10 and vm.stats[2] == 10
  vm.step(FrameInput(dtMilli: 100, pressed: {KeyL}))
  vm.flyFor(900, {})
  doAssert landing[0] == 0

  nextStart()
  var pad = Gamepad(id: 0, pressed: mask(GamepadRight))
  vm.step(FrameInput(dtMilli: 10, gamepads: @[pad]))
  doAssert vm.field("menuState").numbers[3] == 3
  vm.beginFlight()
  doAssert landing[2] == 2
  vm.flyFor(13000, {})
  doAssert vm.instruments[3] == 2 and vm.stats[2] == 0
  vm.beginFlight()
  pad.pressed = mask(GamepadR3)
  vm.step(FrameInput(dtMilli: 100, gamepads: @[pad]))
  pad.pressed = 0
  for i in 0..<130: vm.step(FrameInput(dtMilli: 100, gamepads: @[pad]))
  doAssert landing[1] == 2 and vm.stats[0] == 0 and abs(vm.stats[1]-20.4) < 0.01
  # Launch off the short deck with boost and aft stick.
  const aft = when defined(windows) or defined(macosx): -1'f else: 1'f
  pad.buttons = mask(GamepadA)
  pad.axes[GamepadLStickY.ord] = aft
  for i in 0..<11: vm.step(FrameInput(dtMilli: 100, gamepads: @[pad]))
  doAssert landing[1] == 0 and vm.stats[1] > 21 and vm.stats[0] > 155 and vm.stats[2] == 10

proc checkFreeFlight(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  vm.practice()
  template restart() =
    vm.step(FrameInput(dtMilli: 20, pressed: {KeyEscape}))
    vm.practice()
  for i in 0..<60:
    vm.flyFor(500, {})
    doAssert vm.stats[1] == 340 and vm.stats[2] == 10 and vm.kills == 0
    for enemy in 0..<4: doAssert vm.field("hostile" & $enemy).numbers[3] == 0
  doAssert vm.instruments[0] == 55 and vm.instruments[1] == 100
  # The same low-speed stall can be flown out of, or left to hit the sea.
  vm.flyFor(2850, {KeyS})
  doAssert not vm.stall and vm.instruments[2] < 1.34
  vm.flyFor(750, {KeyS})
  doAssert vm.instruments[0] == 0 and vm.stall and vm.stats[0] < 126
  doAssert vm.stats[1] < 338 and vm.forwardY < -20
  doAssert vm.field("attitude").numbers[3] < -5
  vm.step(FrameInput(dtMilli: 20, pressed: {KeyEscape}))
  let saved = vm.stats
  vm.flyFor(600, {KeyW, KeyLeftShift})
  vm.step(FrameInput(dtMilli: 20, pressed: {KeyEscape}))
  doAssert vm.stats == saved and vm.stall and vm.instruments[0] == 0
  vm.flyFor(850, {KeyW, KeyUp, KeyLeftShift})
  vm.flyFor(2000, {KeyW})
  doAssert not vm.stall and vm.instruments[2] > 1.5 and vm.stats[1] > 270
  doAssert vm.field("status").integer == 0
  restart()
  vm.flyFor(1500, {KeyDown})
  vm.flyFor(6000, {})
  doAssert vm.stats[2] == 0 and vm.instruments[3] == 1 and vm.stats[1] < 10
  vm.beginFlight()
  doAssert vm.mission == 4 and vm.stats[1] == 340 and not vm.stall
  # A shallow glide intersects the island, with water still well below.
  vm.flyFor(620, {KeyDown})
  vm.flyFor(13000, {})
  doAssert vm.stats[2] == 0 and vm.instruments[3] == 2 and vm.stats[1] > 25
  vm.beginFlight()
  doAssert vm.instruments[3] == 0 and vm.stats[2] == 10
  # A sustained vertical climb eventually loses lift even under boost.
  vm.flyFor(2520, {KeyUp,KeyLeftShift})
  var lastAir = vm.instruments[1]
  for i in 0..<1000:
    vm.flyFor(100, {KeyLeftShift})
    doAssert vm.instruments[1] <= lastAir
    lastAir = vm.instruments[1]
    if vm.stall: break
  doAssert vm.stall and lastAir < 15 and vm.stats[1] > 10500 and vm.stats[0] > 300
  doAssert vm.instruments[0] == 55 and vm.field("boost").integer == 1
  let ceiling = vm.stats[1]
  vm.flyFor(11000, {KeyLeftShift})
  doAssert not vm.stall and vm.stats[1] < ceiling and vm.instruments[1] > lastAir

proc checkBank(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  vm.practice()
  var pad = Gamepad(id: 0)
  const up = when defined(windows) or defined(macosx): 1'f else: -1'f
  template tick(ms: int) =
    vm.step(FrameInput(dtMilli: ms.int64, gamepads: @[pad]))
  pad.axes[GamepadLStickX.ord] = 1
  tick(100)
  doAssert abs(vm.scene.camera.up.x) < 0.03
  tick(300)
  doAssert vm.scene.camera.up.x > 0.2 and abs(vm.forwardX) < 2
  pad.axes[GamepadLStickX.ord] = 0
  tick(600)
  doAssert vm.scene.camera.up.x > 0.5 and vm.field("gun") == vm.field("bore")
  doAssert vm.field("attitude").numbers[0] < -0.45
  let banked = vm.scene.camera.up.x
  tick(400)
  doAssert abs(vm.scene.camera.up.x-banked) < 0.03
  let heading = vm.forwardX
  pad.axes[GamepadLStickY.ord] = -up
  tick(500)
  doAssert vm.forwardX > heading+15 and vm.forwardY > 10
  # A partial right-stick input trims power without deflecting the rudder.
  pad.axes[GamepadLStickY.ord] = 0
  pad.axes[GamepadRStickY.ord] = up*0.24
  tick(500)
  doAssert vm.instruments[0] > 56 and vm.instruments[0] < 58

for interpreted in [false, true]:
  checkMenu(interpreted)
  checkHarbor(interpreted)
  checkFreeFlight(interpreted)
  checkBank(interpreted)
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
echo "Kosen Strike menus, harbor, landings, takeoffs, controls, stalls, recovery, impacts, tricks, weapons and retries passed"
