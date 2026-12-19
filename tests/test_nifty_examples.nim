## Play both asset-free examples through the native VM and their normal controls.
import std/unittest
from windy/common import Button
import polyworld/niftyvm

proc frame(vm: NiftyVm, dt = 50, pressed: set[Button] = {}, down: set[Button] = {}) =
  vm.step(FrameInput(dtMilli: dt.int64, pressed: pressed, down: down))

proc boxes(vm: NiftyVm, w, h, d: float32): seq[DrawCommand] =
  for c in vm.scene.commands:
    if c.kind == DrawBoxCmd and abs(c.boxSx - w) < 0.001 and
        abs(c.boxSy - h) < 0.001 and abs(c.boxSz - d) < 0.001:
      result.add(c)

proc vehicles(vm: NiftyVm, friendly: bool): seq[DrawCommand] =
  for c in vm.boxes(0.76, 0.28, 1.02):
    if (c.boxR == 232) == friendly: result.add(c)

proc placed(vm: NiftyVm): seq[DrawCommand] = vm.boxes(0.998, 0.998, 0.998)

proc victory(labels: seq[string]): bool =
  "Relay disabled.   F5 to play again." in labels

suite "Nifty single-player examples":
  test "Relay Field selects one unit, then attack-moves the squad to victory":
    let vm = initNiftyVm("examples/nifty_rts/game", requireNative = true)
    defer: vm.close()
    var labels: seq[string]
    vm.graph.overlayText = proc(font, label: string, x, y: int) = labels.add(label)
    var cursor: GroundHit = (true, -5500'i64, 700'i64)
    vm.graph.pickGround = proc(): GroundHit = cursor
    vm.frame()
    require vm.vehicles(true).len == 3
    check vm.vehicles(false).len == 3
    vm.frame(pressed = {MouseLeft})
    check "02    Bulwark" in labels
    cursor = (true, -4000'i64, 700'i64)
    vm.frame(pressed = {MouseRight})
    let team = vm.vehicles(true)
    check team[0].boxX == -5.5 and team[2].boxX == -5.5
    check team[1].boxX > -5.5
    cursor = (true, 7800'i64, -2400'i64)
    vm.frame(pressed = {KeyA, MouseRight})
    for tick in 0 ..< 450:
      labels.setLen(0)
      vm.frame()
      if labels.victory: break
    check vm.vehicles(false).len == 0
    check vm.vehicles(true).len > 0
    check labels.victory
    require vm.reload().ok
    vm.frame()
    check vm.vehicles(true).len == 3
    check vm.vehicles(false).len == 3
    check vm.boxes(1.9, 0.7, 1.7).len == 2

  test "Ash Yard places one gray cube per click, against the floor, a side and a top":
    let vm = initNiftyVm("examples/nifty_blocks/game", requireNative = true)
    defer: vm.close()
    vm.frame()
    let initial = vm.placed.len
    vm.frame(pressed = {MouseLeft})
    require vm.placed.len == initial + 1
    let floorBlock = vm.placed[^1]
    check floorBlock.boxY == 0.5
    check floorBlock.boxR == 168 and floorBlock.boxG == 168 and floorBlock.boxB == 168
    vm.frame(down = {MouseLeft})
    check vm.placed.len == initial + 1
    vm.frame(pressed = {MouseLeft})
    require vm.placed.len == initial + 2
    let sideBlock = vm.placed[^1]
    check sideBlock.boxZ == floorBlock.boxZ + 1 and sideBlock.boxY == 0.5
    for i in 0 ..< 2: vm.frame(42, down = {KeyUp})
    vm.frame(pressed = {MouseLeft})
    require vm.placed.len == initial + 3
    let topBlock = vm.placed[^1]
    check topBlock.boxY == 1.5
    check topBlock.boxX == floorBlock.boxX and topBlock.boxZ == floorBlock.boxZ
    for i in 0 ..< 40: vm.frame(down = {KeyW})
    check vm.scene.camera.eyeZ > sideBlock.boxZ + 0.73
    check vm.scene.camera.eyeZ < sideBlock.boxZ + 0.97
    let floorEye = vm.scene.camera.eyeY
    vm.frame(pressed = {KeySpace})
    check vm.scene.camera.eyeY > floorEye
    for i in 0 ..< 35: vm.frame()
    check abs(vm.scene.camera.eyeY - floorEye) < 0.001
    require vm.reload().ok
    vm.frame()
    check vm.placed.len == initial
    for i in 0 ..< 25: vm.frame(down = {KeyDown})
    vm.frame(pressed = {MouseLeft})
    check vm.placed.len == initial # The target would intersect the builder.
    for i in 0 ..< 35: vm.frame(down = {KeyUp})
    vm.frame(pressed = {MouseLeft})
    check vm.placed.len == initial # A ray into the sky has no support.
