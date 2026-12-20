## Play both asset-free examples through the native VM and their normal controls.
import std/[strutils, unittest]
from windy/common import Button
from vmath import ivec2
import polyworld/niftyvm

proc frame(vm: NiftyVm, dt = 50, pressed: set[Button] = {}, down: set[Button] = {}) =
  vm.step(FrameInput(dtMilli: dt.int64, pressed: pressed, down: down))

proc boxes(vm: NiftyVm, w, h, d: float32): seq[DrawCommand] =
  for c in vm.scene.commands:
    if c.kind == DrawBoxCmd and abs(c.boxSx - w) < 0.001 and
        abs(c.boxSy - h) < 0.001 and abs(c.boxSz - d) < 0.001:
      result.add(c)

proc cubes(vm: NiftyVm, friendly: bool): seq[DrawCommand] =
  for c in vm.boxes(0.8, 0.8, 0.8):
    if (c.boxR == 239) == friendly: result.add(c)

proc placed(vm: NiftyVm): seq[DrawCommand] = vm.boxes(0.998, 0.998, 0.998)

type
  HudLine = tuple[label: string, x, y: int]
  Field = ref object
    vm: NiftyVm
    labels: seq[HudLine]
    point: GroundHit
    picks: int

proc step(f: Field, dt = 0, keys: set[Button] = {}) =
  f.labels.setLen(0)
  f.vm.frame(dt, pressed = keys)

proc openField(): Field =
  let f = Field(vm: initNiftyVm("examples/nifty_rts/game", requireNative = true))
  f.vm.graphics.viewport = ivec2(1028, 720)
  f.vm.graph.overlayText = proc(font, label: string, x, y: int) = f.labels.add((label, x, y))
  f.vm.graph.pickGround = proc(): GroundHit =
    inc f.picks
    f.point
  f.step()
  f

proc close(f: Field) =
  f.vm.graph.pickGround = nil
  f.vm.graph.overlayText = nil
  f.vm.close()

proc line(f: Field, label: string): HudLine =
  for l in f.labels:
    if l.label == label: return l
  raise newException(ValueError, "Missing HUD text: " & label)

proc numberAt(f: Field, x, y: int): int =
  for l in f.labels:
    if l.x == x and l.y == y: return parseInt(l.label)
  raise newException(ValueError, "Missing HUD number")

proc credits(f: Field): int = f.numberAt(854, 44)
proc rate(f: Field): int = f.numberAt(933, 46)
proc queued(f: Field): int = f.numberAt(297, 595)

proc clickHud(f: Field, label: string) =
  let btn = f.line(label)
  f.vm.graph.pointerX = btn.x + 2
  f.vm.graph.pointerY = btn.y + 2
  let picks = f.picks
  f.step(keys = {MouseLeft})
  check f.picks == picks
  f.step()

proc clickWorld(f: Field, x, z: int64, button: Button) =
  f.vm.graph.pointerX = 500
  f.vm.graph.pointerY = 320
  f.point = (true, x, z)
  f.step(keys = {button})
  f.step()

proc ticks(f: Field, count: int) =
  for i in 0 ..< count: f.step(50)
  f.step()

const
  QueueButton = "Queue unit   [Q]     15 credits"
  BuildButton = "Build farm   [F]     20 credits"

suite "Nifty single-player examples":
  test "HQ charges once per click, trains serially and rallies completed cubes":
    let f = openField()
    defer: f.close()
    check f.vm.scene.commands[0].kind == DrawGroundCmd
    check f.vm.boxes(2.2, 2.2, 2.2).len == 2
    check f.vm.cubes(true).len == 3
    check f.vm.cubes(false).len == 3
    check f.credits == 65
    f.clickWorld(-5800, -3000, MouseRight) # HQ rally point
    f.clickHud(QueueButton)
    f.clickHud(QueueButton)
    check f.credits == 35
    check f.queued == 2
    f.clickWorld(-4550, 2400, MouseLeft)
    discard f.line("Unit")
    f.ticks(79)
    check f.vm.cubes(true).len == 3
    f.ticks(1)
    require f.vm.cubes(true).len == 4
    let spawn = f.vm.cubes(true)[3]
    f.ticks(25)
    check f.vm.cubes(true)[3].boxZ < spawn.boxZ - 1
    f.ticks(55)
    check f.vm.cubes(true).len == 5
    # Hit the HQ's upper face, whose ray meets the ground beyond its footprint.
    f.clickWorld(-9000, -600, MouseLeft)
    discard f.line("Headquarters")
    check f.queued == 0
    f.ticks(1400)
    let bank = f.credits
    for k in 0 ..< 7: f.step(keys = {KeyQ})
    f.step()
    check f.queued == 6
    check f.credits == bank - 6 * 15

  test "unit moves, reserves a farm, completes it, then HQ spends its income":
    let f = openField()
    defer: f.close()
    f.clickWorld(-4550, 2400, MouseLeft)
    f.clickWorld(-2000, 3500, MouseRight)
    f.ticks(20)
    check f.vm.cubes(true)[0].boxX == -2
    f.clickHud(BuildButton)
    f.clickWorld(-6800, 1800, MouseLeft) # HQ footprint
    check f.credits == 66
    check f.vm.boxes(1.4, 1.4, 1.4).len == 0
    f.clickWorld(-3000, -3000, MouseLeft)
    check f.credits == 46
    check f.rate == 1
    require f.vm.boxes(1.4, 1.4, 1.4).len == 1
    check f.vm.boxes(1.4, 1.4, 1.4)[0].boxY < 0
    f.clickWorld(-2600, 3500, MouseRight) # Cancel construction and refund.
    check f.credits == 66
    f.clickHud(BuildButton)
    f.clickWorld(-3000, -3000, MouseLeft)
    f.ticks(35)
    check f.vm.boxes(1.4, 1.4, 1.4)[0].boxY > 0
    check f.rate == 4
    let bank = f.credits
    f.ticks(20)
    check f.credits == bank + 4
    f.clickWorld(-3850, -4720, MouseLeft) # Ray through the visible top of the farm.
    discard f.line("Farm")
    f.clickHud("HQ   [H]")
    f.clickHud(QueueButton)
    check f.queued == 1
    check f.credits == bank + 4 - 15

  test "squad can destroy the graphite HQ and reset":
    let f = openField()
    defer: f.close()
    f.step(keys = {KeyA})
    f.clickWorld(6800, -1800, MouseRight)
    f.ticks(450)
    discard f.line("Enemy HQ destroyed")
    check f.vm.boxes(2.2, 2.2, 2.2).len == 1
    require f.vm.reload().ok
    f.step()
    check f.vm.cubes(true).len == 3
    check f.vm.boxes(2.2, 2.2, 2.2).len == 2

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

  test "Ash Yard removes only the nearest cube per right-click and frees its cell":
    let vm = initNiftyVm("examples/nifty_blocks/game", requireNative = true)
    defer: vm.close()
    vm.frame()
    let initial = vm.placed.len
    vm.frame(pressed = {MouseRight}) # Floor at spawn
    check vm.placed.len == initial
    check vm.graph.captureRequest == KeepCapture
    vm.frame(pressed = {MouseLeft})
    let back = vm.placed[^1]
    vm.frame(pressed = {MouseLeft})
    require vm.placed.len == initial + 2
    vm.frame(pressed = {MouseRight})
    require vm.placed.len == initial + 1
    check vm.placed[^1].boxZ == back.boxZ
    vm.frame(down = {MouseRight})
    check vm.placed.len == initial + 1
    vm.frame(pressed = {MouseRight})
    check vm.placed.len == initial
    # A frequently edited cell must keep working beyond the scene node limit.
    for i in 0 ..< MaxSceneNodes + 1:
      vm.frame(pressed = {MouseLeft})
      vm.frame(pressed = {MouseRight})
    vm.frame(pressed = {MouseLeft})
    require vm.placed.len == initial + 1
    check vm.placed[^1].boxX == back.boxX
    vm.frame(pressed = {MouseRight})
    for i in 0 ..< 4: vm.frame(down = {KeyA})
    vm.frame(pressed = {MouseRight}) # One of the two starting blocks
    check vm.placed.len == initial - 1
    for i in 0 ..< 32: vm.frame(down = {KeyW})
    check vm.scene.camera.eyeZ < 13.0
    vm.frame(pressed = {MouseMiddle}, down = {MouseMiddle})
    check vm.graph.captureRequest == StartCapture
    check vm.placed.len == initial - 1
