## Play both asset-free examples through the native VM and their normal controls.
import std/[math, strutils, unittest]
from windy/common import Button
import vmath
from polyworld/rtscameras import pickGroundPoint
import polyworld/[niftyvm, niftyeffects, particleshaders]
from polyworld/pathing import surfaceHeight, layerHeight, pickSurfacePoint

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
    effects: seq[EffectRequest]

proc step(f: Field, dt = 0, keys: set[Button] = {}, held: set[Button] = {}, wheel = 0) =
  f.labels.setLen(0)
  f.vm.step(FrameInput(dtMilli: dt.int64, pressed: keys, down: held, mouseScrollMilli: wheel.int64))

  f.effects.add f.vm.effects.requests

proc openField(): Field =
  let f = Field(vm: initNiftyVm("examples/nifty_rts/game"))
  f.vm.graphics.viewport = ivec2(1028, 720)
  f.vm.graph.overlayText = proc(font, label: string, x, y: int) = f.labels.add((label, x, y))
  f.vm.graph.projectPoint = proc(x, y, z: int64): ProjectedPoint =
    (true, 500 + x div 50, 300 + z div 25)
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

proc drag(f: Field, x0, y0, x1, y1: int) =
  f.vm.graph.pointerX = x0
  f.vm.graph.pointerY = y0
  f.step(keys = {MouseLeft}, held = {MouseLeft})
  f.vm.graph.pointerX = x1
  f.vm.graph.pointerY = y1
  f.step(held = {MouseLeft})
  f.step()
  f.step()

proc ticks(f: Field, count: int) =
  for i in 0 ..< count: f.step(50)
  f.step()

proc fundFromFarm(f: Field, target: int) =
  f.step(keys = {Key1})
  f.step(keys = {KeyF})
  f.clickWorld(-4000, 5000, MouseLeft)
  f.ticks(40)
  require f.rate == 1
  f.ticks(max(0, target - f.credits) * 20)
  f.step(keys = {KeyH})

proc viewProjection(f: Field): Mat4 =
  let c = f.vm.scene.camera
  let size = f.vm.graphics.viewport
  perspective(55'f32, size.x.float32 / size.y.float32, 0.1'f32, 250'f32) *
    lookAt(vec3(c.eyeX, c.eyeY, c.eyeZ), vec3(c.targetX, c.targetY, c.targetZ), vec3(0, 1, 0))

proc pointAt(f: Field, world: Vec3) =
  let clip = f.viewProjection * vec4(world.x, world.y, world.z, 1)
  let size = f.vm.graphics.viewport.vec2
  f.vm.graph.pointerX = round((1 + clip.x / clip.w) * size.x / 2).int
  f.vm.graph.pointerY = round((1 - clip.y / clip.w) * size.y / 2).int

const
  QueueButton = "Q"
  BuildButton = "F"

suite "Nifty single-player examples":
  test "middle drag and wheel hold the ground under the cursor; clicks use the new camera":
    let f = openField()
    defer: f.close()
    let vm = f.vm
    proc beneathCursor(): Vec3 =
      pickGroundPoint(vec2(vm.graph.pointerX.float32, vm.graph.pointerY.float32),
        vm.graphics.viewport.vec2, f.viewProjection)
    vm.graph.pickGround = proc(): GroundHit =
      let p = beneathCursor()
      (true, round(p.x * 1000).int64, round(p.z * 1000).int64)

    f.pointAt(vec3(-5, 0, 2))
    let anchor = beneathCursor()
    let initial = vm.scene.camera
    f.step(keys = {MouseMiddle}, held = {MouseMiddle})
    check vm.scene.camera == initial
    vm.graph.pointerX += 160
    vm.graph.pointerY -= 60
    f.step(held = {MouseMiddle})
    check abs(vm.scene.camera.targetX - initial.targetX) > 1
    check abs(vm.scene.camera.targetZ - initial.targetZ) > 1
    check dist(beneathCursor(), anchor) < 0.006
    f.step(held = {MouseMiddle}, wheel = 250)
    check vm.scene.camera.eyeY < initial.eyeY
    check dist(beneathCursor(), anchor) < 0.006
    f.step()
    let released = vm.scene.camera
    vm.graph.pointerX -= 100
    f.step()
    check vm.scene.camera == released

    let zoomAnchor = beneathCursor()
    f.step(wheel = 3000)
    check vm.scene.camera.eyeY < released.eyeY
    check dist(beneathCursor(), zoomAnchor) < 0.006
    f.step(wheel = -3000)
    check abs(vm.scene.camera.eyeY - released.eyeY) < 0.001
    check dist(beneathCursor(), zoomAnchor) < 0.006
    f.step(wheel = 1_000_000)
    let closest = vm.scene.camera.eyeY
    f.step(wheel = 3000)
    check vm.scene.camera.eyeY == closest

    f.pointAt(vec3(-4.55, 0.8, 2.4)) # Top of the first white cube.
    f.step(keys = {MouseLeft})
    f.step()
    discard f.line("Unit")
    f.step(keys = {KeyF})
    f.pointAt(vec3(-3, 0, 3))
    f.step(keys = {MouseLeft})
    f.step()
    let farms = vm.boxes(1.4, 0.18, 1.4)
    require farms.len == 1
    check farms[0].boxX == -3 and farms[0].boxZ == 3
    f.pointAt(vec3(-6.8, 2.2, 1.8))
    f.step(keys = {MouseLeft})
    f.step()
    discard f.line("Headquarters")

    f.step(wheel = -1_000_000)
    let farthest = vm.scene.camera.eyeY
    check farthest > initial.eyeY
    f.step(wheel = -3000)
    check vm.scene.camera.eyeY == farthest

  test "pan can reverse immediately at the map edge and an invalid ground hit releases its anchor":
    let f = openField()
    defer: f.close()
    f.point = (true, 0'i64, 0'i64)
    f.step(held = {MouseMiddle})
    f.point = (true, -80000'i64, 80000'i64)
    f.step(held = {MouseMiddle})
    let edge = f.vm.scene.camera
    check edge.targetX == 29.5 and edge.targetZ == -29.5
    # Include the clamped camera translation and a one-metre reverse drag.
    f.point = (true, -49500'i64, 49500'i64)
    f.step(held = {MouseMiddle})
    check f.vm.scene.camera.targetX == 28.5 and f.vm.scene.camera.targetZ == -28.5
    f.point.valid = false
    f.step(held = {MouseMiddle})
    let before = f.vm.scene.camera
    f.point = (true, 0'i64, 0'i64)
    f.step(held = {MouseMiddle})
    check f.vm.scene.camera == before

    f.step(keys = {Key1})
    f.clickWorld(-29500, 2400, MouseRight)
    f.ticks(150)
    let unit = f.vm.cubes(true)[0]
    require unit.boxX == -29.5
    # Pan to the unit, then click its top where the ray meets ground off the grid.
    f.point = (true, 0'i64, 0'i64)
    f.step(held = {MouseMiddle})
    f.point = (true, 58000'i64, -30900'i64)
    f.step(held = {MouseMiddle})
    f.step(keys = {KeyH})
    let cam = f.vm.scene.camera
    let t = cam.eyeY / (cam.eyeY - 0.8)
    let gx = round((cam.eyeX + (unit.boxX - cam.eyeX) * t) * 1000).int64
    let gz = round((cam.eyeZ + (unit.boxZ - cam.eyeZ) * t) * 1000).int64
    require gx < -29500
    f.clickWorld(gx, gz, MouseLeft)
    discard f.line("Unit")

  test "HQ charges once per click, trains serially and rallies completed cubes":
    let f = openField()
    defer: f.close()
    check f.vm.scene.commands[0].kind == DrawTerrainCmd
    check f.vm.boxes(2.2, 2.2, 2.2).len == 2
    check f.vm.cubes(true).len == 3
    check f.vm.cubes(false).len == 3
    check f.vm.boxes(0.3, 0.018, 0.075).len == 0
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
    f.fundFromFarm(7 * 15)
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
    check f.credits == 65
    check f.rate == 0
    f.clickHud(BuildButton)
    f.clickWorld(-6800, 1800, MouseLeft) # HQ footprint
    check f.credits == 65
    check f.vm.boxes(1.4, 0.18, 1.4).len == 0
    f.clickWorld(-3000, -3000, MouseLeft)
    f.ticks(20)
    check f.credits == 45
    check f.rate == 0
    require f.vm.boxes(1.4, 0.18, 1.4).len == 1
    let siteHeight = surfaceHeight(-3, -3)
    check f.vm.boxes(1.4, 0.18, 1.4)[0].boxY < siteHeight
    f.clickWorld(-2600, 3500, MouseRight) # Cancel construction and refund.
    check f.credits == 65
    f.clickHud(BuildButton)
    f.clickWorld(-3000, -3000, MouseLeft)
    f.ticks(35)
    check f.vm.boxes(1.4, 0.18, 1.4)[0].boxY > siteHeight
    check f.vm.boxes(0.135, 0.044, 1.18).len == 0
    check f.rate == 1
    let bank = f.credits
    f.ticks(20)
    check f.credits == bank + 1
    f.clickWorld(-3580, -3630, MouseLeft) # Ray through the visible top of the farm.
    discard f.line("Farm")
    f.clickHud("HQ   [H]")
    f.clickHud(QueueButton)
    check f.queued == 1
    check f.credits == bank + 1 - 15

  test "box selects friendly unit centers in either direction and orders just those cubes":
    let f = openField()
    defer: f.close()
    let initial = f.vm.cubes(true)
    f.drag(450, 415, 391, 321) # Units zero and one, dragged up and left.
    discard f.line("Units selected")
    check f.numberAt(171, 594) == 2
    f.clickWorld(-1500, 2300, MouseRight)
    f.ticks(8)
    let moved = f.vm.cubes(true)
    check moved[0].boxX > initial[0].boxX
    check moved[1].boxX > initial[1].boxX
    check moved[2].boxX == initial[2].boxX and moved[2].boxZ == initial[2].boxZ
    f.ticks(45)
    let settled = f.vm.cubes(true)
    check abs(settled[0].boxX + 1.5) < 0.001
    check abs(settled[1].boxX + 1.5) < 0.001
    check abs(abs(settled[0].boxZ - settled[1].boxZ) - 1.25) < 0.001
    f.drag(395, 260, 425, 288)
    discard f.line("Unit")
    f.clickHud(BuildButton)
    discard f.line("Place farm")
    f.step(keys = {MouseRight})
    f.drag(560, 200, 650, 395) # Enemy troops only.
    discard f.line("Drag to select units")
    f.drag(425, 260, 300, 680) # A world drag can finish over the HUD.
    discard f.line("Unit")

  test "unit turns smoothly between ticks and takes the short arc through a half turn":
    let f = openField()
    defer: f.close()
    f.step(keys = {Key3})
    f.clickWorld(-4350, -8000, MouseRight)
    f.step(50)
    let start = f.vm.cubes(true)[2]
    for frame in 1 .. 4:
      f.step(10)
      let unit = f.vm.cubes(true)[2]
      check unit.boxX == start.boxX and unit.boxZ == start.boxZ
      check abs(unit.worldYaw - start.worldYaw - 0.07 * frame.float) < 0.002
      f.step()
      check f.vm.cubes(true)[2].worldYaw == unit.worldYaw
    f.step(10)
    f.ticks(16)
    let moving = f.vm.cubes(true)[2]
    require moving.worldYaw > 3.0
    let x = round(moving.boxX * 1000).int64
    let z = round(moving.boxZ * 1000).int64
    f.clickWorld(x - 200, z - 5000, MouseRight)
    var previous = moving.worldYaw
    for frame in 0 ..< 30:
      f.step(10)
      let yaw = f.vm.cubes(true)[2].worldYaw
      let turn = arctan2(sin(yaw - previous), cos(yaw - previous))
      check turn >= -0.002 and turn < 0.02
      previous = yaw
    check previous < -3.0

  test "frame timing does not change a moving unit's facing or position":
    let slow = openField()
    defer: slow.close()
    let fast = openField()
    defer: fast.close()
    for f in [slow, fast]:
      f.step(keys = {Key1})
      f.clickWorld(-1500, 2400, MouseRight)
      f.step(73)
    for i in 0 ..< 6:
      slow.step(100)
      for dt in [16, 17, 17, 16, 17, 17]: fast.step(dt)
      let a = slow.vm.cubes(true)[0]
      let b = fast.vm.cubes(true)[0]
      check a.worldYaw == b.worldYaw
      check a.boxX == b.boxX and a.boxZ == b.boxZ
      if i == 0:
        for f in [slow, fast]: f.clickWorld(-8000, 6000, MouseRight)

  test "cubes turn gradually around a stationary unit without wobbling or intersecting":
    let f = openField()
    defer: f.close()
    f.step(keys = {Key1})
    f.clickWorld(-4550, -4000, MouseRight)
    var previous = f.vm.cubes(true)[0]
    var sidestepped = false
    var lastHeading = 0.0
    var hasHeading = false
    var lastTurn = 0.0
    for k in 0 ..< 85:
      f.step(50)
      let units = f.vm.cubes(true)
      require units.len == 3
      for i in 0 ..< units.len:
        for j in 0 ..< i:
          check hypot(units[i].boxX - units[j].boxX, units[i].boxZ - units[j].boxZ) >= 1.1319
      let u = units[0]
      let dx = u.boxX - previous.boxX
      let dz = u.boxZ - previous.boxZ
      let visibleTurn = u.worldYaw - previous.worldYaw
      check abs(arctan2(sin(visibleTurn), cos(visibleTurn))) < 0.351
      if abs(dx) + abs(dz) > 0.0001:
        if abs(dx) > 0.05: sidestepped = true
        let heading = arctan2(dx, dz).float
        if hasHeading:
          let turn = arctan2(sin(heading - lastHeading), cos(heading - lastHeading))
          check not (abs(turn) > 0.4 and abs(lastTurn) > 0.4 and turn * lastTurn < 0)
          lastTurn = turn
        lastHeading = heading
        hasHeading = true
      previous = u
    check sidestepped
    check abs(previous.boxX + 4.55) < 0.001
    check abs(previous.boxZ + 4) < 0.001
    check abs(arctan2(sin(previous.worldYaw - lastHeading), cos(previous.worldYaw - lastHeading))) < 0.002
    f.ticks(10)
    check f.vm.cubes(true)[0].worldYaw == previous.worldYaw

  test "units clear both headquarters, build from outside, and pass a row of solid farms":
    let f = openField()
    defer: f.close()
    proc walk(ticks: int) =
      for t in 0 ..< ticks:
        f.step(50)
        let buildings = f.vm.boxes(2.2, 2.2, 2.2) & f.vm.boxes(1.4, 0.18, 1.4)
        for u in f.vm.boxes(0.8, 0.8, 0.8):
          for b in buildings:
            let gap = max(abs(u.boxX - b.boxX), abs(u.boxZ - b.boxZ))
            require gap >= b.boxSx / 2 + 0.5659
      f.step()
    f.step(keys = {Key1})
    f.clickWorld(-11000, 2400, MouseRight) # Direct path goes through the white HQ.
    walk(85)
    check abs(f.vm.cubes(true)[0].boxX + 11) < 0.001
    for z in [4000, 6000, 8000]:
      f.step(keys = {KeyF})
      f.clickWorld(-14000, z, MouseLeft)
      walk(80)
    require f.rate == 3
    let bank = f.credits
    walk(20)
    check f.credits == bank + 3
    f.clickWorld(-17500, 6000, MouseRight)
    walk(100)
    require abs(f.vm.cubes(true)[0].boxX + 17.5) < 0.001
    f.clickWorld(-10000, 6000, MouseRight) # The gaps are narrower than a cube.
    walk(130)
    let unit = f.vm.cubes(true)[0]
    check abs(unit.boxX + 10) < 0.001
    check abs(unit.boxZ - 6) < 0.001
    f.clickWorld(-14000, 6000, MouseRight) # A move order directly onto the middle farm.
    walk(80)
    let parked = f.vm.cubes(true)[0]
    check abs(parked.boxX + 12.734) < 0.002
    walk(20)
    check f.vm.cubes(true)[0].boxX == parked.boxX
    check f.vm.cubes(true)[0].worldYaw == parked.worldYaw

  test "cubes route around the river via a deck and follow the native ground heights":
    let f = openField()
    defer: f.close()
    f.step(keys = {Key3})
    f.clickWorld(-5500, 10000, MouseRight)
    f.ticks(70)
    f.step(keys = {KeyF})
    f.clickWorld(2500, 10000, MouseLeft)
    check f.credits == 65
    check f.vm.boxes(1.4, 0.18, 1.4).len == 0
    f.step(keys = {MouseRight})
    let water = pickSurfacePoint(vec3(2.5, 4, 9.5), vec3(0,-1,0))
    require water.hit and water.position.y == -0.5
    f.clickWorld(9500, 10000, MouseRight)
    var crossed = false
    var high = -Inf
    var low = Inf
    for i in 0 ..< 200:
      f.step(50)
      require f.vm.cubes(true).len == 3
      let u = f.vm.cubes(true)[2]
      var height: float32
      if not layerHeight(0,u.boxX,u.boxZ,height):
        require layerHeight(1,u.boxX,u.boxZ,height)
        crossed = true
      check abs(u.boxY - 0.4 - height) < 0.001
      high = max(high,height.float)
      low = min(low,height.float)
      if u.boxX == 9.5 and u.boxZ == 10: break
    let arrived = f.vm.cubes(true)[2]
    check arrived.boxX == 9.5 and arrived.boxZ == 10
    check high - low >= 0.125
    check crossed

  test "a full army can spawn and move together without overlapping":
    let f = openField()
    defer: f.close()
    f.fundFromFarm(21 * 15)
    for i in 0 ..< 21:
      f.clickWorld(-8000 - (i div 6) * 1360, -3500 - (i mod 6) * 1360, MouseRight)
      f.step(keys = {KeyQ})
      f.ticks(80)
    require f.vm.cubes(true).len == 24
    f.step(keys = {KeyA})
    f.clickWorld(-12000, -15000, MouseRight)
    var closest = 100.0
    for step in 0 ..< 300:
      f.step(50)
      let units = f.vm.cubes(true)
      for i, a in units:
        for j in 0 ..< i:
          closest = min(closest, hypot(a.boxX - units[j].boxX, a.boxZ - units[j].boxZ).float64)
    check closest >= 1.1319
    let formation = f.vm.cubes(true)
    for row in 0 ..< 5:
      let columns = if row == 4: 4 else: 5
      for col in 0 ..< columns:
        let x = -12.0 + (2 - row).float * 2.4
        let z = -15.0 + (2 * col + 1 - columns).float * 1.2
        var dist = Inf
        for unit in formation:
          dist = min(dist, hypot(unit.boxX.float - x, unit.boxZ.float - z))
        checkpoint "Formation slot " & $row & ", " & $col
        check dist < 0.01
    f.clickWorld(15000, -18000, MouseRight)
    var allAcross = false
    for tick in 0 ..< 500:
      f.step(100)
      let units = f.vm.cubes(true)
      require units.len == 24
      allAcross = true
      for i, unit in units:
        if unit.boxX < 6: allAcross = false
        for j in 0 ..< i:
          require hypot(unit.boxX - units[j].boxX, unit.boxZ - units[j].boxZ) >= 1.1319
      if allAcross: break
    check allAcross

  test "valid RTS orders use the Light vs Dark mark at the destination":
    let f = openField()
    defer: f.close()
    f.effects.setLen(0)
    f.clickWorld(-12000, 6000, MouseRight)
    require f.effects.len == 1
    check f.effects[0].op == MarkOp and not f.effects[0].attack
    check f.effects[0].origin == vec3(-12, surfaceHeight(-12, 6) + 0.025'f, 6)
    f.effects.setLen(0)
    f.clickWorld(2500, 10000, MouseRight) # Water.
    f.step(keys = {Key1})
    check f.effects.len == 0
    f.clickWorld(6800, -1800, MouseRight)
    require f.effects.len == 1
    check f.effects[0].op == MarkOp and f.effects[0].attack
    check abs(f.effects[0].origin.y - (surfaceHeight(6.8, -1.8) + 2.225)) < 0.002
    f.effects.setLen(0)
    f.step(keys = {KeyF})
    f.clickWorld(-4000, 5000, MouseLeft)
    require f.effects.len == 1
    check f.effects[0].op == MarkOp and not f.effects[0].attack

  test "a melee strike emits one forward particle span at contact":
    let f = openField()
    defer: f.close()
    f.step(keys = {Key1})
    f.clickWorld(4300, 1650, MouseRight)
    var friendly, enemy: bool
    for t in 0 ..< 100:
      f.step(50)
      for event in f.vm.effects.requests:
        if event.op != SpanOp or event.kind != MeleeSweep: continue
        let tip = event.target - event.origin
        check abs(tip.length - 0.855) < 0.003
        for own in [true, false]:
          for u in f.vm.cubes(own):
            if hypot(event.origin.x - u.boxX, event.origin.z - u.boxZ) > 0.002: continue
            check abs(event.origin.y - u.boxY - 0.425) < 0.002
            var inReach = false
            for other in f.vm.cubes(not own):
              let dx = other.boxX - u.boxX
              let dz = other.boxZ - u.boxZ
              let dist = hypot(dx, dz)
              if dist <= 1.344 and (tip.x * dx + tip.z * dz) / dist > 0.81: inReach = true
            check inReach
            if own: friendly = true
            else: enemy = true
      if friendly and enemy: break
    check friendly and enemy
    f.step()
    check f.vm.effects.requests.len == 0

  test "squad can destroy the graphite HQ in melee, finish the last swing and reset":
    let f = openField()
    defer: f.close()
    let initialUnits = f.vm.boxes(0.8, 0.8, 0.8)
    let initialCamera = f.vm.scene.camera
    f.fundFromFarm(0)
    f.clickHud(QueueButton)
    f.step(wheel = 500)
    f.step(keys = {KeyA})
    f.clickWorld(6800, -1800, MouseRight)
    for t in 0 ..< 450:
      f.step(50)
      if f.vm.boxes(2.2, 2.2, 2.2).len == 1: break
    var closeToHq = false
    for u in f.vm.cubes(true):
      let dx = max(0.0, abs(u.boxX - 6.8) - 1.1)
      let dz = max(0.0, abs(u.boxZ + 1.8) - 1.1)
      if hypot(dx, dz) <= 0.901: closeToHq = true
    check closeToHq
    var hqBursts, unitBursts: int
    for event in f.effects:
      if event.op != SpanOp or event.kind != DebrisBurst: continue
      if abs(event.origin.x - 6.8) < 0.001 and abs(event.origin.z + 1.8) < 0.001:
        check abs(dist(event.origin, event.target) - 2.2) < 0.001
        inc hqBursts
      elif abs(dist(event.origin, event.target) - 0.8) < 0.001: inc unitBursts
    check hqBursts == 1
    # One cube finished training during the attack.
    check unitBursts == initialUnits.len + 1 - f.vm.boxes(0.8, 0.8, 0.8).len
    check unitBursts > 0
    f.ticks(4)
    check f.vm.effects.requests.len == 0
    discard f.line("White wins!")
    discard f.line("Graphite HQ destroyed.")
    check f.vm.boxes(2.2, 2.2, 2.2).len == 1
    let endCamera = f.vm.scene.camera
    let picks = f.picks
    f.clickWorld(-4550, 2400, MouseRight)
    f.step(keys = {KeyQ, KeyA}, held = {MouseMiddle}, wheel = 1000)
    check f.vm.scene.camera == endCamera
    check f.picks == picks
    f.effects.setLen(0)
    f.clickHud("Restart")
    require f.effects.len == 1
    check f.effects[0].op == ClearOp
    discard f.line("Headquarters")
    let units = f.vm.boxes(0.8, 0.8, 0.8)
    require units.len == initialUnits.len
    for i, u in units:
      let start = initialUnits[i]
      check (u.boxX, u.boxZ, u.worldYaw, u.boxR) == (start.boxX, start.boxZ, start.worldYaw, start.boxR)
    check f.vm.boxes(2.2, 2.2, 2.2).len == 2
    check f.vm.boxes(1.4, 0.18, 1.4).len == 0
    check f.vm.scene.camera == initialCamera
    check f.credits == 65 and f.rate == 0 and f.queued == 0
    f.clickHud(QueueButton)
    check f.queued == 1

  test "losing the white HQ names Graphite as winner and the restart button works after resize":
    let f = openField()
    defer: f.close()
    f.step(keys = {KeyA})
    # Keep the squad on move orders while the defenders attack.
    for i in 0 ..< 250:
      f.clickWorld(1000, 1000, MouseRight)
      f.step(50)
      if f.vm.cubes(true).len == 0: break
    require f.vm.cubes(true).len == 0
    # Allow for the return trip through a bridge and a single attacker at the HQ.
    for tick in 0 ..< 350:
      f.step(50)
      if f.vm.boxes(2.2, 2.2, 2.2).len == 1: break
    f.ticks(4)
    discard f.line("Graphite wins!")
    discard f.line("White HQ destroyed.")
    let button = f.line("Restart")
    f.vm.graphics.viewport = ivec2(800, 600)
    f.step()
    let resized = f.line("Restart")
    check resized.x == button.x - 114 and resized.y == button.y - 60
    f.clickHud("Restart")
    discard f.line("Headquarters")
    check f.vm.cubes(true).len == 3 and f.vm.cubes(false).len == 3
    check f.vm.boxes(2.2, 2.2, 2.2).len == 2

  test "voxel places one gray cube per click, against the floor, a side and a top":
    let vm = initNiftyVm("examples/nifty_blocks/game")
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
    let live = vm.reload()
    require live.ok and live.reusedRuntime
    vm.frame()
    check vm.placed.len == initial + 3
    require vm.reload(preserveState = false).ok
    vm.frame()
    check vm.placed.len == initial
    for i in 0 ..< 25: vm.frame(down = {KeyDown})
    vm.frame(pressed = {MouseLeft})
    check vm.placed.len == initial # The target would intersect the builder.
    for i in 0 ..< 35: vm.frame(down = {KeyUp})
    vm.frame(pressed = {MouseLeft})
    check vm.placed.len == initial # A ray into the sky has no support.

  test "voxel removes only the nearest cube per right-click and frees its cell":
    let vm = initNiftyVm("examples/nifty_blocks/game")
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
