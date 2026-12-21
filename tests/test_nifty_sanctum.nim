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
  doAssert abs(edge.targetX + 30.6) < 0.001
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
  vm.graph.pointerX = 365
  vm.graph.pointerY = 765
  vm.step(FrameInput(down: {MouseMiddle}))
  let tower = vm.scene.camera
  doAssert tower.targetZ < -12 and abs(tower.targetY - 5.65) < 0.003

proc checkDistrict(vm: NiftyVm) =
  vm.step(FrameInput(pressed: {Key0}))
  let overview = vm.scene.camera
  doAssert overview.eyeY > 70
  type Deck = object
    outline: seq[Vec3]
    height: float32
  var decks: seq[Deck]
  var spans: seq[BufferGeometry]
  var fires = 0
  for cmd in vm.scene.commands:
    if cmd.kind != DrawBufferGeometryCmd: continue
    let mesh = vm.bundle.shaders.materials.geometries[cmd.geometryId-1]
    if cmd.meshMaterial in [1,18]:
      let center = cmd.matrixWorld[3].xyz
      var deck = Deck(height: center.y)
      for i in countup(4,mesh.vertices.high,8):
        deck.outline.add (cmd.matrixWorld * vec4(mesh.vertices[i].position,1)).xyz
      doAssert deck.outline.len >= 8
      doAssert abs(center.y - [0.0, 2.34, -1.44, 0.72, 2.8, 4.35][decks.len]) < 0.002
      decks.add deck
    if cmd.meshMaterial == 12: inc fires
    if cmd.meshMaterial == 19: spans.add mesh
  doAssert decks.len == 6 and spans.len == 7 and fires == 18

  proc touches(deck: Deck, p: Vec3): bool =
    var a = deck.outline[^1]
    for b in deck.outline:
      let edge = b.xz-a.xz
      let t = clamp(dot(p.xz-a.xz,edge)/dot(edge,edge),0'f32,1'f32)
      if dist(p.xz,a.xz+t*edge) < 0.009: return true
      a = b
    return false

  # Check both corners of every threshold, including the offset gate.
  let routes = [(0,1),(2,0),(2,3),(3,1),(0,4),(1,5),(4,5)]
  for i, span in spans:
    let (start, finish) = routes[i]
    let v = span.vertices
    let last = v.len-8
    for side in 0..1:
      doAssert decks[start].touches(v[side].position)
      doAssert decks[finish].touches(v[last+2+side].position)
    let base = if i == 0: 0.881'f32 else: decks[start].height
    doAssert abs(v[last].position.y - decks[finish].height) < 0.002
    var previous = base
    var narrowest = Inf.float32
    var widest = 0'f32
    for j in countup(0,last,8):
      let
        a = v[j].position
        b = v[j+1].position
        c = v[j+2].position
        d = v[j+3].position
        normal = normalize(cross(vec3(0,1,0),b-a))
      doAssert a.y >= previous and a.y-previous < 0.19
      previous = a.y
      if j < last:
        doAssert dist(c.xz,v[j+9].position.xz) < 0.002
        doAssert dist(d.xz,v[j+8].position.xz) < 0.002
      # Tangent advance on each side catches folded or pinched wedges.
      narrowest = min(narrowest,min(dot(c-b,normal),dot(d-a,normal)))
      widest = max(widest,max(dot(c-b,normal),dot(d-a,normal)))
    doAssert narrowest >= 0.18 and widest <= 1.05
    let acrossStart = normalize(v[1].position - v[0].position)
    let acrossEnd = normalize(v[last+2].position - v[last+3].position)
    # Each stair turns. The observatory stair sweeps more than 90 degrees.
    doAssert dot(acrossStart,acrossEnd) < 0.99
    if i == 4: doAssert dot(acrossStart,acrossEnd) < 0
  vm.step(FrameInput(pressed: {Key7}))
  doAssert vm.scene.camera.targetX > 10 and vm.scene.camera.targetX < 17
  doAssert vm.scene.camera.targetZ > 6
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
echo "Cinderwake Sanctum room outlines, curved stairs, animation and cameras passed"
