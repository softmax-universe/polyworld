## Check retained scenery, animated uniforms and camera controls without a window.
import std/math
import vmath, paddy/common
import polyworld/[niftyeffects, particleshaders]
from windy/common import Button, KeyEnter, KeyEscape, KeySpace, Key0, Key1, Key2, Key3, Key4, Key5,
  Key6, Key7, Key8, Key9, KeyUp, KeyRight, MouseMiddle, MouseLeft, MouseRight, KeyF1, KeyH, KeyQ
from polyworld/rtscameras import pickGroundPoint, mouseRay
import polyworld/[niftyvm, niftypack, niftymaterials, niftyterrain, pathing]

proc sceneTime(lib: MaterialLibrary): float32 =
  let material = lib.instances[0]
  for i, field in lib.definitions[material.definition].fields:
    if field.name == "time":
      result = material.values[i].numbers[0]
      for m in lib.instances:
        if m.definition == material.definition:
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
    let cam = vm.scene.camera.cameraMatrices(size)
    let (o, ray) = mouseRay(vec2(vm.graph.pointerX.float32, vm.graph.pointerY.float32),
      size.vec2, cam.projection * cam.view)
    let hit = vm.terrain.pickTerrain(o, ray)
    let p = if hit.hit: hit.position else: underCursor()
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

proc checkAgents(vm: NiftyVm) =
  vm.terrain.activate()
  let
    layer = vm.terrain.geometry[0]
    lib = vm.bundle.shaders.materials
    mask = lib.textures[^1]
  const density = 4
  doAssert vm.terrain.cellsPerMeter == density
  doAssert layer.width == 256 and layer.depth == 192
  doAssert mask.width == layer.width and mask.height == layer.depth
  var reachable = 0
  for i, tile in layer.tiles:
    let x = i mod layer.width
    let z = i div layer.width
    let open = isWalkable(0,x,z)
    doAssert (mask.data[i].r > 0) == open
    doAssert (mask.data[i].g > 0) == tile.exists
    if open:
      inc reachable
  proc walkable(x,z: float32): bool =
    isWalkable(0, floor((x+32)*density).int, floor((z+32)*density).int)
  proc elevation(x,z: float32): float32 =
    groundHeight(x*density,z*density)
  doAssert reachable > 660*density*density, $reachable
  doAssert not walkable(-2,1) # well
  doAssert not walkable(-1,-2) # brazier
  doAssert not walkable(-4.25,-1.25) # trunk
  doAssert walkable(-3.125,-1.375) # open beside the trunk in a previously blocked cell
  doAssert not walkable(12,-9) # void
  doAssert walkable(1,-4) and elevation(1.5,-3.5) in 0.7'f32..1.0'f32
  doAssert elevation(1.5,-8.5) > elevation(1.5,-5.5)

  proc uniform(name: string): MaterialValue =
    for i, f in lib.definitions[lib.instances[0].definition].fields:
      if f.name == name: return lib.instances[0].values[i]
    raiseAssert name

  proc actors(): array[4, Vec3] =
    var count = 0
    for c in vm.scene.commands:
      if c.kind == DrawCharacterCmd:
        let p = vec3(c.charX,c.charY,c.charZ)
        doAssert walkable(p.x,p.z), $p
        doAssert abs(p.y-elevation(p.x,p.z)) < 0.002
        doAssert c.charAssetId == (if count == 0: 0 else: 1)
        result[count] = p
        inc count
    doAssert count == 4

  var target: GroundHit = (true,1500,-3500)
  var seen, toggle: bool
  vm.graph.pickGround = proc(): GroundHit = target
  vm.graph.control = proc(kind: PanelControl, label: string, current: bool): bool =
    if label == "Polyworld terrain grid":
      seen = true
      if toggle: return not current
    current
  defer:
    vm.graph.pickGround = nil
    vm.graph.control = nil
  vm.step(FrameInput(pressed: {Key1,KeyF1}))
  doAssert seen and uniform("showGrid").integer == 1
  let initial = actors()
  toggle = true
  vm.step(FrameInput(dtMilli: 50, pressed: {MouseLeft}, overUi: true))
  doAssert uniform("showGrid").integer == 0 and actors()[0] == initial[0]
  toggle = false
  target = (true,-1690,1570)
  vm.step(FrameInput(dtMilli: 50, pressed: {KeyF1, MouseLeft}))
  doAssert actors()[0] == initial[0]
  target = (true,1500,-3500)
  vm.step(FrameInput(dtMilli: 50, pressed: {MouseLeft}, down: {MouseLeft}))
  doAssert actors()[0].z < initial[0].z
  target = (true,3500,1500)
  for tick in 0..3:
    vm.step(FrameInput(dtMilli: 50, down: {MouseLeft}))
  doAssert actors()[0].x > initial[0].x
  vm.step(FrameInput(pressed: {KeyH}))
  doAssert abs(vm.scene.camera.targetX - actors()[0].x) < 0.01

  # Drive both loops with the same agents that are drawn. Bound each leg
  # so that losing the short bridge and going around the map also fails.
  var farthest: array[4, float32]
  var previous = actors()
  for (x,z) in [(-2,-18),(-23,-17),(-18,3),(1,1),(20,4),(18,-21),(-2,-18),(1,1)]:
    target = (true, x*1000+500,z*1000+500)
    let goal = vec2(x.float32+0.5,z.float32+0.5)
    var arrived = false
    for tick in 0..<166:
      var input = FrameInput(dtMilli:50)
      if tick == 0: input.pressed = {MouseLeft}
      vm.step(input)
      let now = actors()
      for i in 0..3:
        farthest[i] = max(farthest[i],dist(now[i],initial[i]))
        doAssert dist(now[i].xz, previous[i].xz) <= 0.235
      for i in 1..3:
        doAssert dist(now[i].xz,now[0].xz) >= 0.503
      previous = now
      if dist(now[0].xz,goal) < 0.01:
        arrived = true
        break
    doAssert arrived, $goal & " stopped at " & $previous[0]
  for travel in farthest: doAssert travel > 9
  # Enter the previously blocked metre at the side of the ash tree.
  target = (true,-3125,-1375)
  vm.step(FrameInput(dtMilli: 50, pressed: {MouseLeft}))
  for tick in 0..<70: vm.step(FrameInput(dtMilli: 50))
  doAssert dist(actors()[0].xz,vec2(-3.125,-1.375)) < 0.01, $actors()[0]
  vm.step(FrameInput(dtMilli: 30))
  doAssert uniform("destination").numbers[1] < -10

proc checkMenu(interpreted: bool) =
  let vm = initNiftyVm("examples/nifty_sanctum/game", interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  vm.graph.pickGround = proc(): GroundHit = (true,1600,-3500)
  proc checkHero(asset, clip: int, menu: bool): Vec2 {.discardable.} =
    var count = 0
    for c in vm.scene.commands:
      if c.kind != DrawCharacterCmd: continue
      if count == 0:
        doAssert c.charAssetId == asset and c.charClip == clip and c.charMaterial > 0
        result = vec2(c.charX,c.charZ)
      else: doAssert c.charAssetId == 1
      inc count
    doAssert (vm.scene.postMaterial > 0) == menu
    doAssert count == (if menu: 1 else: 4)
  proc key(button: Button) =
    vm.step(FrameInput(pressed: {button}))
  proc click(x,y: int) =
    vm.graph.pointerX = x
    vm.graph.pointerY = y
    vm.step(FrameInput(dtMilli: 40, pressed: {MouseLeft}, down: {MouseLeft}))
  proc pad(input: Gamepad) =
    vm.step(FrameInput(dtMilli: 40, gamepads: @[input]))

  vm.step(FrameInput(dtMilli: 50))
  checkHero(0,0,true)
  click(338,632)
  doAssert not vm.graph.closeRequested
  key(KeyEscape)
  checkHero(0,0,true)
  key(KeyUp)
  checkHero(3,0,true)
  click(338,341)
  checkHero(1,0,true)
  var stick = Gamepad(id: 2)
  stick.axes[GamepadLStickX.ord] = 0.9
  for i in 0..3:
    pad(stick)
    checkHero(2,0,true)
  pad(Gamepad(id: 2, pressed: 1'u64 shl GamepadDown.ord))
  checkHero(3,0,true)
  let accept = 1'u64 shl GamepadA.ord
  pad(Gamepad(id: 2, pressed: accept, buttons: accept))
  let spawn = checkHero(3,0,false)
  pad(Gamepad(id: 2, buttons: accept))
  doAssert spawn == checkHero(3,0,false)
  pad(Gamepad(id: 2, pressed: 1'u64 shl GamepadStart.ord))
  checkHero(3,0,true)
  key(Key2)
  checkHero(1,0,true)
  key(KeyEscape)
  doAssert spawn == checkHero(3,0,false)
  key(KeyEscape)
  vm.graphics.viewport = ivec2(500,1190)
  click(250,878)
  checkHero(2,0,true)
  click(250,1043)
  vm.step(FrameInput(dtMilli: 40, down: {MouseLeft}))
  doAssert spawn == checkHero(2,0,false)
  vm.step(FrameInput())

  # Preserve the same player agent across changes. The Briar guard GLB
  # has additional animation clips before its walk and cast.
  var here = spawn
  for id, select in [Key1, Key2, Key3, Key4]:
    key(KeyEscape)
    key(select)
    checkHero(id,0,true)
    key(KeyEnter)
    doAssert checkHero(id,0,false) == here
    stick.axes[GamepadLStickX.ord] = 0.45
    pad(stick)
    checkHero(id,if id == 1: 4 else: 1,false)
    stick.axes[GamepadLStickX.ord] = 1
    pad(stick)
    let moved = checkHero(id,if id == 1: 1 else: 2,false)
    doAssert dist(here,moved) > 0.2
    here = moved
    pad(Gamepad(id: 2, pressed: accept))
    checkHero(id,if id == 1: 5 else: 3,false)
    for i in 0..<24: vm.step(FrameInput(dtMilli: 50))
  key(KeyEscape)
  key(KeyQ)
  doAssert not vm.graph.closeRequested
  key(KeyEnter)
  doAssert vm.graph.closeRequested

proc checkMage(interpreted: bool) =
  let vm = initNiftyVm("examples/nifty_sanctum/game", interpreted = interpreted)
  defer: vm.close()
  vm.step(FrameInput(pressed: {KeyEnter}))
  let lib = vm.bundle.shaders.materials
  proc value(name: string): array[4, float32] =
    for i, field in lib.definitions[lib.instances[0].definition].fields:
      if field.name == name: return lib.instances[0].values[i].numbers
    raiseAssert name
  proc actor(index: int): tuple[pos: Vec2, clip: int] =
    var i = 0
    for cmd in vm.scene.commands:
      if cmd.kind != DrawCharacterCmd: continue
      if index == i: return (vec2(cmd.charX,cmd.charZ),cmd.charClip)
      inc i
    raiseAssert "Missing actor"
  proc tick(pad: Gamepad) =
    vm.step(FrameInput(dtMilli: 40, gamepads: @[pad]))
  proc waitTicks(n: int) =
    for i in 0..<n: vm.step(FrameInput(dtMilli: 40))

  # A nonzero Paddy slot, pressure-only trigger and neutral aim. A moving
  # patrol should take the first frost shot, flinch, then run more slowly.
  var pad = Gamepad(id: 2, pressed: 1'u64 shl GamepadY.ord)
  tick(pad)
  let start = actor(0).pos
  doAssert abs(vm.scene.camera.targetX-start.x) < 0.01
  pad = Gamepad(id: 2)
  pad.pressures[GamepadL2.ord] = 0.85
  tick(pad)
  doAssert actor(0).clip == 3 and value("orb")[3] > 0
  doAssert value("sorcery")[2] > value("sorcery")[0]
  waitTicks(4)
  doAssert vm.effects.requests.len == 1
  let ice = vm.effects.requests[0]
  doAssert ice.op == FlightOp and ice.kind == IceShard
  doAssert dist(ice.target.xz,actor(1).pos) < 0.15
  waitTicks(2)
  doAssert value("orb")[0] > ice.origin.x and value("orb")[0] < ice.target.x
  for i in 0..<16:
    waitTicks(1)
    if vm.effects.requests.len > 0: break
  doAssert vm.effects.requests.len == 2
  let impact = vm.effects.requests[0]
  doAssert impact.op == BurstOp and impact.kind == FrostBurst
  doAssert impact.origin == ice.target and actor(1).clip == 2
  doAssert value("orb")[3] > 5 and value("sorcery")[3] > 0
  waitTicks(15)
  doAssert value("orb")[3] == 0 and actor(0).clip == 0
  let slowed = actor(1).pos
  waitTicks(5)
  doAssert dist(slowed,actor(1).pos) in 0.13'f32..0.2'f32

  # A right click on the inspector is ignored. Shooting through the
  # fountain should stop at the near lip rather than hitting the far side.
  vm.graph.pickGround = proc(): GroundHit = (true,-4100,1500)
  vm.step(FrameInput(dtMilli: 40, pressed: {MouseRight}, overUi: true))
  doAssert actor(0).clip == 0
  vm.step(FrameInput(dtMilli: 40, pressed: {MouseRight}))
  doAssert value("sorcery")[0] > value("sorcery")[2]
  waitTicks(4)
  doAssert vm.effects.requests.len == 1
  let fire = vm.effects.requests[0]
  doAssert fire.op == FlightOp and fire.kind == Fireball
  doAssert fire.target.x > -1 and fire.target.x < start.x
  for i in 0..<15:
    waitTicks(1)
    if vm.effects.requests.len > 0: break
  doAssert vm.effects.requests.len == 2 and vm.effects.requests[0].kind == FireBurst
  waitTicks(15)

  pad = Gamepad(id: 2)
  pad.axes[GamepadLStickX.ord] = 0.1
  tick(pad)
  doAssert actor(0).pos == start
  pad.axes[GamepadLStickX.ord] = 0.45
  tick(pad)
  let walked = actor(0)
  doAssert walked.clip == 1 and dist(start,walked.pos) in 0.05'f32..0.09'f32
  pad.axes[GamepadLStickX.ord] = 1
  tick(pad)
  let ran = actor(0)
  let right = vec2(cos(0.435'f32),-sin(0.435'f32))
  doAssert ran.clip == 2 and dot(ran.pos-walked.pos,right) > 0.18
  waitTicks(2) # disconnected
  doAssert actor(0).pos == ran.pos and actor(0).clip == 0
  pad = Gamepad(id: 2, pressed: 1'u64 shl GamepadA.ord)
  pad.axes[GamepadRStickX.ord] = -1
  tick(pad)
  let aim = value("sight")
  doAssert aim[1] > -10 and aim[0] < ran.pos.x
  waitTicks(4)
  doAssert vm.effects.requests.len == 1
  let aimed = vm.effects.requests[0]
  doAssert aimed.kind == Fireball and dist(aimed.target.xz, vec2(aim[0],aim[2])) < 0.01
  doAssert value("sight")[1] < -10

proc checkGuards(interpreted: bool) =
  let vm = initNiftyVm("examples/nifty_sanctum/game", interpreted = interpreted)
  defer: vm.close()
  vm.step(FrameInput(pressed: {KeyEnter}))
  let lib = vm.bundle.shaders.materials
  proc advance(n: int) =
    for i in 0..<n: vm.step(FrameInput(dtMilli: 50))
  proc visibleBars(): int =
    for c in vm.scene.commands:
      if c.kind == DrawBufferGeometryCmd and
          lib.definitions[lib.instance(c.meshMaterial).definition].name == "vitality":
        inc result
  proc modelAt(p: Vec2, asset: int): int =
    for c in vm.scene.commands:
      if c.kind == DrawCharacterCmd and c.charAssetId == asset and
          dist(p, vec2(c.charX,c.charZ)) < 0.02:
        return c.charClip
    -1
  proc health(): float32 =
    for m in lib.instances:
      let d = lib.definitions[m.definition]
      if d.name == "vitality":
        for i, f in d.fields:
          if f.name == "health": return m.values[i].numbers[0]
    raiseAssert "Missing health material"

  # Stationary sentries let the player walk right through the fallen guard
  # and occupy the spawn for a full respawn interval.
  vm.graph.control = proc(kind: PanelControl, label: string, current: bool): bool =
    if label == "Patrols": return false
    current
  vm.step(FrameInput(pressed: {KeyF1}))
  vm.step(FrameInput(pressed: {KeyF1}))
  let start = vec2(3.46,0.26)
  doAssert visibleBars() == 3 and health() == 1 and modelAt(start,1) == 0
  # A click at shoulder height must hit the guard even if the ground ray
  # missed. Hidden guards cannot intercept a subsequent cast.
  vm.graph.pointerX = 700
  vm.graph.pointerY = 300
  vm.graph.projectPoint = proc(x,y,z: int64): ProjectedPoint =
    (x == 3460 and z == 260, 700'i64, 400-y div 15)
  vm.graph.pickGround = proc(): GroundHit = (false,0,0)
  for remaining in [60,20,0]:
    vm.step(FrameInput(dtMilli: 50, pressed: {MouseRight}))
    advance(4)
    doAssert vm.effects.requests.len == 1 and vm.effects.requests[0].kind == Fireball
    doAssert dist(vm.effects.requests[0].target.xz,start) < 0.01
    advance(6)
    if remaining > 0:
      doAssert abs(health()*100 - remaining.float32) < 0.001
      doAssert visibleBars() == 3 and modelAt(start,1) == 2
      vm.step(FrameInput(pressed: {KeyEscape}))
      advance(50)
      doAssert visibleBars() == 0
      vm.step(FrameInput(pressed: {KeyEscape}))
      doAssert abs(health()*100 - remaining.float32) < 0.001
      doAssert visibleBars() == 3 and modelAt(start,1) == 2
      advance(14)
  doAssert visibleBars() == 2 and modelAt(start,1) == 3
  advance(14)
  vm.step(FrameInput(dtMilli: 50, pressed: {MouseRight}))
  doAssert modelAt(vec2(1.38,1.69),0) == 0
  vm.graph.pickGround = proc(): GroundHit = (true,3460,260)
  vm.step(FrameInput(dtMilli: 50, pressed: {MouseLeft}))
  advance(30)
  doAssert modelAt(start,0) == 0
  advance(130)
  doAssert modelAt(start,1) == -1 and visibleBars() == 2
  vm.step(FrameInput(pressed: {KeyEscape}))
  advance(10)
  vm.step(FrameInput(pressed: {KeyEnter}))
  doAssert modelAt(start,1) == -1 and visibleBars() == 2
  vm.graph.pickGround = proc(): GroundHit = (true,1380,1690)
  vm.step(FrameInput(dtMilli: 50, pressed: {MouseLeft}))
  advance(16)
  doAssert modelAt(start,1) == 0 and visibleBars() == 3 and health() == 1

proc exercise(interpreted: bool) =
  let vm = initNiftyVm("examples/nifty_sanctum/game", interpreted = interpreted)
  defer: vm.close()
  vm.step(FrameInput(pressed: {KeyEnter}))
  vm.step(FrameInput(dtMilli: 16))
  let
    lib = vm.bundle.shaders.materials
    wide = vm.scene.camera
    count = vm.scene.commands.len
    start = lib.sceneTime()
  doAssert lib.textures.len == 5 and lib.geometries.len > 0
  doAssert wide.configured and count > 0 and start > 0
  doAssert vm.uiWindows.len == 0 and vm.uiWidgets.len == 0
  for cmd in vm.scene.commands:
    doAssert cmd.kind in {DrawBoxCmd, DrawBufferGeometryCmd, DrawCharacterCmd}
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
  vm.checkAgents()

for interpreted in [false, true]:
  checkMenu(interpreted)
  checkMage(interpreted)
  checkGuards(interpreted)
  exercise(interpreted)
echo "Cinderwake Sanctum menu, four mages, navigation, spells, Paddy controls, animation and cameras passed"
