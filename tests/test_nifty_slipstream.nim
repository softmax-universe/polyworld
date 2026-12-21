## Verify the wake, lighting controls and retained meshes in both Nifty VMs.
import vmath
from windy/common import Key1, Key2, Key3, Key4, KeyC, KeySpace, KeyLeft, KeyUp
import polyworld/[niftyvm, niftypack, niftymaterials]

proc uniform(vm: NiftyVm, draw: int, name: string): MaterialValue =
  let
    lib = vm.bundle.shaders.materials
    m = lib.instances[vm.scene.commands[draw].meshMaterial-1]
  for i, field in lib.definitions[m.definition].fields:
    if field.name == name: return m.values[i]
  raiseAssert "Missing uniform " & name

proc exercise(interpreted: bool) =
  let vm = initNiftyVm("examples/nifty_slipstream/game", interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280, 720)
  vm.step(FrameInput())
  let
    lib = vm.bundle.shaders.materials
    flight = vm.scene.camera
    scout = vm.scene.commands[1].geometryId
    pose = vm.scene.commands[1].matrixWorld
  doAssert lib.textures.len == 1 and lib.geometries.len == 3
  doAssert vm.scene.commands.len == 2 and flight.configured
  doAssert vm.uniform(1, "throttle").numbers[0] == 1
  let previousBurn = vm.uniform(0, "p8")
  doAssert previousBurn.numbers[2] in 0.5'f32 .. 0.7'f32

  # After the burn stops the plume detaches, then dissipates. Each knot
  # stores the throttle when it left the nozzle, independent of frame rate.
  for i in 1..120:
    vm.step(FrameInput(dtMilli: 100))
    if i == 30:
      doAssert vm.scene.commands[1].matrixWorld != pose
      let
        head = vm.uniform(0, "p0").numbers
        tail = vm.uniform(0, "p8").numbers
        nozzle = vm.scene.commands[1].matrixWorld * vec4(0,0,3.36,1)
      doAssert dist(nozzle.xz,vec2(head[0],head[1])) < 0.01
      doAssert abs(head[0]*tail[1]-head[1]*tail[0]) > 1
    if i == 78:
      doAssert vm.uniform(1, "throttle").numbers[0] == 0
      doAssert vm.uniform(0, "p8").numbers[2] > 0.9
    if i == 93: doAssert vm.uniform(0, "p8").numbers[2] == 0
  doAssert vm.scene.commands[1].matrixWorld == pose
  doAssert vm.uniform(0, "p8") == previousBurn
  doAssert vm.uniform(1, "throttle").numbers[0] == 1

  let before = vm.uniform(0, "drift")
  vm.step(FrameInput(dtMilli: 200, pressed: {KeySpace,KeyC}))
  doAssert vm.uniform(0, "drift") == before
  doAssert vm.uniform(0, "clay").integer == 1 and vm.uniform(1, "clay").integer == 1
  doAssert vm.uniform(1, "throttle").numbers[0] == 0
  vm.step(FrameInput(pressed: {Key2,KeyC}))
  doAssert vm.scene.camera != flight and vm.scene.commands.len == 3
  doAssert vm.uniform(2, "heavy").integer == 1 and vm.uniform(2, "clay").integer == 0
  let cruiser = vm.scene.commands[2].geometryId
  doAssert cruiser != scout
  for key in [Key3,Key4]:
    vm.step(FrameInput(pressed: {key}))
    doAssert vm.scene.commands.len == 2
    doAssert vm.scene.commands[1].geometryId == (if key == Key3: scout else: cruiser)
    let initial = vm.scene.camera
    vm.step(FrameInput(dtMilli: 100))
    doAssert vm.scene.camera == initial
    vm.step(FrameInput(dtMilli: 100, down: {KeyLeft,KeyUp}, mouseScrollMilli: 1000))
    doAssert vm.scene.camera != initial
  vm.step(FrameInput(pressed: {Key1,KeySpace}))
  doAssert vm.scene.camera == flight
  vm.step(FrameInput(dtMilli: 100))
  doAssert vm.uniform(0, "drift") != before
  doAssert vm.bundle.shaders.materials == lib and lib.geometries.len == 3

exercise(false)
exercise(true)
echo "Slipstream flight, wake, tactical view and hull inspection passed"
