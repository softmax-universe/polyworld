## Check retained scenery, animated uniforms and camera controls without a window.
import std/math
import vmath
from windy/common import KeySpace, Key0, Key1, Key2, Key3, Key4, Key5,
  Key6, Key7, Key8, Key9, KeyUp, KeyRight, MouseMiddle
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
  proc underCursor(height = 0.0'f32): Vec3 =
    let cam = vm.scene.camera.cameraMatrices(size)
    let pointer = vec2(vm.graph.pointerX.float32, vm.graph.pointerY.float32)
    pickGroundPoint(pointer, size.vec2, cam.projection * cam.view, height)
  var valid = true
  vm.graph.pickGround = proc(): GroundHit =
    let p = underCursor()
    (valid, round(p.x * 1000).int64, round(p.z * 1000).int64)
  defer: vm.graph.pickGround = nil

  for (preset, height) in [(Key4,2.34'f32), (Key5,-1.44'f32), (Key6,0.72'f32),
                           (Key8,2.8'f32), (Key9,4.35'f32), (Key1,0'f32),
                           (Key2,0'f32), (Key3,0'f32)]:
    vm.step(FrameInput(pressed: {preset}))
    let initial = vm.scene.camera
    vm.graph.pointerX = 480
    vm.graph.pointerY = 430
    let anchor = underCursor(height)
    vm.step(FrameInput(pressed: {MouseMiddle}, down: {MouseMiddle}))
    doAssert vm.scene.camera == initial
    vm.graph.pointerX += 124
    vm.graph.pointerY -= 57
    vm.step(FrameInput(down: {MouseMiddle}))
    let moved = vm.scene.camera
    doAssert moved != initial and moved.eyeY == initial.eyeY
    doAssert dist(underCursor(height), anchor) < 0.006
    vm.step(FrameInput(down: {MouseMiddle}, mouseScrollMilli: 1000))
    doAssert vm.scene.camera.eyeY < moved.eyeY
    doAssert dist(underCursor(height), anchor) < 0.006
    let released = vm.scene.camera
    vm.graph.pointerX += 142
    vm.step(FrameInput())
    doAssert vm.scene.camera == released
    let zoomPoint = underCursor(height)
    vm.step(FrameInput(mouseScrollMilli: -1000))
    doAssert dist(underCursor(height), zoomPoint) < 0.006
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
  vm.graph.pointerX += 10000
  vm.step(FrameInput(down: {MouseMiddle}))
  let edge = vm.scene.camera
  doAssert abs(edge.targetX + 27.5) < 0.001
  vm.graph.pointerX -= 30
  vm.step(FrameInput(down: {MouseMiddle}))
  doAssert vm.scene.camera.targetX > edge.targetX

  # Cross both loops in one continuous drag. Look straight down the map
  # axes to move across the southern rooms and then up to the belfry.
  vm.step(FrameInput(pressed: {Key0}))
  vm.graph.pointerX = 640
  vm.graph.pointerY = 550
  vm.step(FrameInput(down: {MouseMiddle}))
  vm.graph.pointerY = 390
  vm.graph.pointerX = 1000
  vm.step(FrameInput(down: {MouseMiddle}))
  let crypt = vm.scene.camera
  doAssert crypt.targetX < -16 and crypt.targetZ > -5
  doAssert abs(crypt.targetY - (1.3 - 1.44)) < 0.003
  vm.graph.pointerX = 270
  vm.step(FrameInput(down: {MouseMiddle}))
  let roof = vm.scene.camera
  doAssert roof.targetX > 18 and abs(roof.targetY - 4.1) < 0.003
  vm.graph.pointerY = 690
  vm.step(FrameInput(down: {MouseMiddle}))
  let tower = vm.scene.camera
  doAssert tower.targetZ < -12 and abs(tower.targetY - 5.65) < 0.003

proc checkDistrict(vm: NiftyVm) =
  vm.step(FrameInput(pressed: {Key0}))
  let overview = vm.scene.camera
  doAssert overview.eyeY > 70
  var decks, landings, fires, gateSteps: int
  var flights: seq[tuple[foot, head: Vec3]]
  var floors: seq[tuple[center: Vec3, half: Vec2]]
  proc joinsFloor(p: Vec3): bool =
    for floor in floors:
      if abs(p.y - floor.center.y) > 0.002: continue
      let delta = abs(p.xz - floor.center.xz) - floor.half
      if abs(max(delta.x,delta.y)) < 0.005: return true
    false
  for cmd in vm.scene.commands:
    if cmd.kind == DrawBoxCmd and cmd.boxMaterial == 1:
      var p = cmd.matrixWorld[3].xyz
      p.y += cmd.boxSy * 0.5'f32
      let half = vec2(cmd.boxSx,cmd.boxSz)*0.5
      let alongX = abs(cmd.matrixWorld[0].x) > 0.5
      floors.add (p, if alongX: half else: half.yx)
      if cmd.boxSx > 10 and cmd.boxSz > 10:
        let y = p.y
        doAssert abs(y - [0.0, 2.34, -1.44, 0.72, 2.8, 4.35][decks]) < 0.001
        inc decks
      else:
        inc landings
    if cmd.kind == DrawBoxCmd and abs(cmd.boxSx - 4.26) < 0.001:
      inc gateSteps
      if gateSteps == 12:
        doAssert abs(cmd.matrixWorld[3].y + cmd.boxSy*0.5 - 2.34) < 0.002
    if cmd.kind == DrawBufferGeometryCmd:
      if cmd.meshMaterial == 12: inc fires
      # Each gallery or bridge uses two copies of the ten-step mesh.
      let mesh = vm.bundle.shaders.materials.geometries[cmd.geometryId-1]
      if cmd.meshMaterial == 3 and mesh.vertices.len == 10*24:
        let foot = (cmd.matrixWorld * vec4(0,0,0.5,1)).xyz
        let head = (cmd.matrixWorld * vec4(0,1,-0.5,1)).xyz
        flights.add (foot, head)
  doAssert decks == 6 and landings == 6 and fires == 16
  doAssert gateSteps == 12 and flights.len == 12
  for flight in flights:
    doAssert flight.foot.y < flight.head.y
    doAssert joinsFloor(flight.foot) and joinsFloor(flight.head)
  vm.step(FrameInput(pressed: {Key7}))
  doAssert vm.scene.camera.targetX > 9 and vm.scene.camera.targetX < 17
  doAssert vm.scene.camera.targetZ < -16
  vm.step(FrameInput(pressed: {Key0}))
  doAssert vm.scene.camera == overview

proc exercise(interpreted: bool) =
  let vm = initNiftyVm("examples/nifty_sanctum/game", interpreted = interpreted)
  defer: vm.close()
  vm.step(FrameInput(dtMilli: 16))
  let
    lib = vm.bundle.shaders.materials
    wide = vm.scene.camera
    count = vm.scene.commands.len
    start = lib.sceneTime()
  doAssert lib.textures.len == 3 and lib.geometries.len > 0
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
  vm.checkDistrict()
  vm.checkNavigation()

exercise(false)
exercise(true)
echo "Cinderwake Sanctum scene, animation and cameras passed"
