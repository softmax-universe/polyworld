import std/unittest
import vmath
import polyworld/[niftyvm, oceans]
from windy/common import Button

suite "Nifty ocean":
  test "Silky controls change the sea, foam, scattering and sun in the same frame":
    let vm = initNiftyVm("examples/nifty_poseidon/game", [], requireNative = true)
    defer: vm.close()
    var edits = 0
    vm.graph.scrub = proc(label: string, current, low, high: int): int =
      inc edits
      case label
      of "Wind (0.1 m/s)": 158
      of "Wake (0.1 s)": 60
      of "Subsurface %": 152
      of "Sun intensity %": 175
      else: current
    vm.step(FrameInput(dtMilli: 40, pressed: {KeyH}))
    check edits == 18
    require vm.scene.commands.len == 1
    check vm.scene.commands.worldPass == OceanPass
    check vm.scene.camera.near == 0.5 and vm.scene.camera.far == 60000
    check vm.ocean.wind.x == 15.8'f32
    check vm.ocean.foam.z == 6
    check vm.ocean.scatter == 1.52'f32
    check vm.ocean.sun.z == 1.75'f32
    vm.step(FrameInput(dtMilli: 40, pressed: {KeyH}))
    check edits == 18
    vm.graph.scrub = nil

  test "fly, pause, change sky and preserve state on reload":
    let vm = initNiftyVm("examples/nifty_poseidon/game", [], requireNative = true)
    defer: vm.close()
    let o = vm.ocean
    check o.golden and o.palette == 1
    check o.sun == vec3(122.8,11.2,1.15)
    vm.step(FrameInput(dtMilli: 40, pressed: {MouseRight,KeyP,KeyT,KeyEqual}))
    check not o.golden and o.palette == 0
    check o.sun == vec3(122.6,51.5,1.45)
    check o.chop == 2.3'f32
    check vm.graph.captureRequest == StartCapture
    let start = o.eye
    let angle = o.yaw
    vm.step(FrameInput(dtMilli: 40, pressed: {KeySpace}, keyUp: 1, down: {MouseRight},
      captured: true, mouseDeltaXMilli: 32000, mouseScrollMilli: 1000))
    check o.dt == 0 and o.speed > 25
    check o.yaw < angle and o.eye.z < start.z
    vm.step(FrameInput(dtMilli: 40, pressed: {Key4}, captured: true))
    check vm.graph.captureRequest == EndCapture
    check o.eye == vec3(0,-4,0)
    check vm.scene.camera.eyeY == -4
    check vm.scene.camera.fov == 90
    check vm.scene.camera.direction == o.forward
    check vm.reload().ok
    vm.step(FrameInput(dtMilli: 40))
    check vm.ocean.eye == o.eye
    check not vm.ocean.golden and vm.ocean.dt == 0
    vm.step(FrameInput(pressed: {Key5,KeySpace}, dtMilli: 40))
    check vm.ocean.dt > 0
    check vm.ocean.forward.x > 0.8
    check vm.reload(preserveState = false).ok
    vm.step(FrameInput(dtMilli: 40))
    check vm.ocean.eye == start
    check vm.ocean.golden and vm.ocean.palette == 1
    check vm.ocean.sun == vec3(122.8,11.2,1.15)
