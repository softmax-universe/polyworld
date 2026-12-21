## Check retained scenery, animated uniforms and camera controls without a window.
import std/math
import vmath
from windy/common import KeySpace, Key1, Key2, Key3, KeyUp, KeyRight, MouseMiddle
from polyworld/rtscameras import pickGroundPoint
import polyworld/[niftyvm, niftypack, niftymaterials]

proc sceneTime(lib: MaterialLibrary): float32 =
  let material = lib.instances[0]
  for i, field in lib.definitions[material.definition].fields:
    if field.name == "time":
      result = material.values[i].numbers[0]
      for m in lib.instances:
        doAssert m.values[i].numbers[0] == result
      return
  raiseAssert "Missing animation time"

proc checkNavigation(vm: NiftyVm) =
  let size = ivec2(1280, 720)
  proc underCursor(): Vec3 =
    let cam = vm.scene.camera.cameraMatrices(size)
    let pointer = vec2(vm.graph.pointerX.float32, vm.graph.pointerY.float32)
    pickGroundPoint(pointer, size.vec2, cam.projection * cam.view)
  var valid = true
  vm.graph.pickGround = proc(): GroundHit =
    let p = underCursor()
    (valid, round(p.x * 1000).int64, round(p.z * 1000).int64)
  defer: vm.graph.pickGround = nil

  for preset in [Key1, Key2, Key3]:
    vm.step(FrameInput(pressed: {preset}))
    let initial = vm.scene.camera
    vm.graph.pointerX = 480
    vm.graph.pointerY = 430
    let anchor = underCursor()
    vm.step(FrameInput(pressed: {MouseMiddle}, down: {MouseMiddle}))
    doAssert vm.scene.camera == initial
    vm.graph.pointerX += 124
    vm.graph.pointerY -= 57
    vm.step(FrameInput(down: {MouseMiddle}))
    let moved = vm.scene.camera
    doAssert moved != initial and moved.eyeY == initial.eyeY
    doAssert dist(underCursor(), anchor) < 0.006
    vm.step(FrameInput(down: {MouseMiddle}, mouseScrollMilli: 1000))
    doAssert vm.scene.camera.eyeY < moved.eyeY
    doAssert dist(underCursor(), anchor) < 0.006
    let released = vm.scene.camera
    vm.graph.pointerX += 142
    vm.step(FrameInput())
    doAssert vm.scene.camera == released
    let zoomPoint = underCursor()
    vm.step(FrameInput(mouseScrollMilli: -1000))
    doAssert dist(underCursor(), zoomPoint) < 0.006
    vm.step(FrameInput(down: {MouseMiddle}))
    vm.step(FrameInput(down: {MouseMiddle}, pressed: {preset}))
    doAssert vm.scene.camera == initial

  # A missed ground pick drops the old grab even if the button stays down.
  let before = vm.scene.camera
  valid = false
  vm.step(FrameInput(down: {MouseMiddle}))
  vm.graph.pointerX -= 260
  valid = true
  vm.step(FrameInput(down: {MouseMiddle}))
  doAssert vm.scene.camera == before

  # A clamped drag must reverse without travelling back through the overshoot.
  vm.graph.pointerX += 2000
  vm.step(FrameInput(down: {MouseMiddle}))
  let edge = vm.scene.camera
  doAssert abs(edge.targetX + 6.5) < 0.001
  vm.graph.pointerX -= 30
  vm.step(FrameInput(down: {MouseMiddle}))
  doAssert vm.scene.camera.targetX > edge.targetX

proc exercise(interpreted: bool) =
  let vm = initNiftyVm("examples/nifty_sanctum/game", interpreted = interpreted)
  defer: vm.close()
  vm.step(FrameInput(dtMilli: 16))
  let
    lib = vm.bundle.shaders.materials
    wide = vm.scene.camera
    count = vm.scene.commands.len
    start = lib.sceneTime()
  doAssert lib.textures.len == 1 and lib.geometries.len > 0
  doAssert wide.configured and count > 0 and start > 0
  doAssert vm.uiWindows.len == 0 and vm.uiWidgets.len == 0
  for cmd in vm.scene.commands:
    doAssert cmd.kind in {DrawBoxCmd, DrawBufferGeometryCmd}
  vm.step(FrameInput(dtMilli: 16, pressed: {KeySpace, Key2}))
  let overhead = vm.scene.camera
  doAssert lib.sceneTime() == start and overhead != wide
  vm.step(FrameInput(dtMilli: 16, pressed: {Key3}))
  let well = vm.scene.camera
  doAssert lib.sceneTime() == start and well != overhead and well != wide
  vm.step(FrameInput(dtMilli: 16, down: {KeyRight, KeyUp}))
  let orbit = vm.scene.camera
  doAssert orbit != well and orbit.targetX == well.targetX
  vm.step(FrameInput(dtMilli: 16, mouseScrollMilli: 1000))
  doAssert vm.scene.camera.eyeY < orbit.eyeY
  vm.step(FrameInput(dtMilli: 16, pressed: {Key1, KeySpace}))
  doAssert vm.scene.camera == wide and lib.sceneTime() > start
  doAssert vm.scene.commands.len == count and vm.bundle.shaders.materials == lib
  vm.checkNavigation()

exercise(false)
exercise(true)
echo "Cinderwake Sanctum scene, animation and cameras passed"
