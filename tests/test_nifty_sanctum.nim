## Check retained scenery, animated uniforms and camera controls without a window.
from windy/common import KeySpace, Key1, Key2, Key3, KeyUp, KeyRight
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

exercise(false)
exercise(true)
echo "Cinderwake Sanctum scene, animation and cameras passed"
