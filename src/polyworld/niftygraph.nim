## Mutable, per-game scene tree and the scalar bridge used by native Nifty.
import std/[math, strutils, tables]
import nifty/[lexer, scripting]
import vmath
from windy/common import Button

const
  MaxSceneNodes* = 4096
  SceneModule = staticRead("nifty_scene.nifty")
  SilkyModule = staticRead("nifty_silky.nifty")

type
  PanelControl* = enum PanelCheckBox, PanelRadio, PanelButton, PanelSeparator
  CameraState* = object
    eyeX*, eyeY*, eyeZ*, targetX*, targetY*, targetZ*: float32
    up*, direction*: Vec3
    fov*, near*, far*: float32
    configured*: bool

  NodeKind = enum SceneNodeKind, GroupNode, CameraNode, MeshNode

  WorldPass* = enum StandardPass, StationPass, OceanPass
  TerrainRole* = enum IgnoreTerrain, TerrainFloor, TerrainObstacle

  DrawCommandKind* = enum
    DrawGroundCmd
    DrawTerrainCmd
    DrawBoxCmd
    DrawBufferGeometryCmd
    DrawCharacterCmd
    DrawModelCmd
    DrawBatchCmd
    DrawOceanCmd

  DrawCommand* = object
    matrixWorld*: Mat4
    worldYaw*: float32
    terrainRole*: TerrainRole
    case kind*: DrawCommandKind
    of DrawBatchCmd:
      layer*, batch*: int
    of DrawTerrainCmd, DrawOceanCmd: discard
    of DrawGroundCmd:
      groundX*, groundY*, groundZ*: float32
      halfSize*: float32
      tileSize*: float32
      r1*, g1*, b1*: uint8
      r2*, g2*, b2*: uint8
    of DrawBufferGeometryCmd:
      geometryId*, meshMaterial*: int
    of DrawBoxCmd:
      boxMaterial*: int  ## Zero selects MeshToonMaterial.
      boxX*, boxY*, boxZ*: float32
      boxSx*, boxSy*, boxSz*: float32
      boxR*, boxG*, boxB*: uint8
    of DrawCharacterCmd:
      charAssetId*, charMaterial*: int
      charX*, charY*, charZ*: float32
      charYaw*: float32
      charClip*: int
      charAnimTime*: float32
      charFromClip*: int
      charFromTime*, charFromWeight*: float32
    of DrawModelCmd:
      modelAssetId*: int
      modelX*, modelY*, modelZ*: float32
      modelYaw*: float32
      modelScale*: float32

  Milli3 = array[3, int64]
  SceneNode = ref object
    kind: NodeKind
    parent: int
    children: seq[int]
    visible: bool
    # A component edit must preserve the other two integers exactly.
    positionMilli, rotationMilli, scaleMilli: Milli3
    position: Vec3 # Also retains the sub-millimetre eye of native controllers.
    # A camera looks down local -Z. Preserve the target distance for picking.
    focus, cameraUp: Vec3
    fov, near, far: float32
    local: Mat4
    dirty: bool
    primitive: DrawCommand

  MouseCaptureRequest* = enum
    KeepCapture, StartCapture, EndCapture

  Visit = tuple[id: int, world: Mat4, yaw: float32]
  GroundHit* = tuple[valid: bool, x, z: int64]
  ProjectedPoint* = tuple[visible: bool, x, y: int64]

  HudVector* = object
    name*, svg*: string
    size*: Vec2

  HudDesign* = object
    normal*, narrow*: Vec2
    aspectMilli*: int
    vectors*: seq[HudVector]
    mesh*, material*: int ## Composite pass. Mesh zero is a flat screen.

  SceneGraph* = ref object
    hud*: HudDesign
    overlayImage*: proc(name: string, x, y: int)
    overlayLabel*: proc(font, label: string, x, y: int, r, g, b: uint8)
    pointerX*, pointerY*: int
    pickGround*: proc(): GroundHit
    projectPoint*: proc(x, y, z: int64): ProjectedPoint
    projected: ProjectedPoint
    hit: GroundHit
    overlayText*: proc(font, label: string, x, y: int)
    overlayRect*: proc(x, y, w, h, shade: int)
    pending: seq[Visit]
    nodes: seq[SceneNode]
    texts: seq[string]
    byText: Table[string, int]
    buttons*, pressed*: set[Button]
    overUi*, captured*: bool
    captureRequest*: MouseCaptureRequest
    closeRequested*: bool
    panel*: proc(title: string, x, y, w, h: int): int
    control*: proc(kind: PanelControl, label: string, current: bool): bool
    scrub*: proc(label: string, current, low, high: int): int
    showNumber*: proc(label: string, number: int64)
    endPanel*: proc()
    panelActive*: bool
    uiCalls*: int

proc cameraMatrices*(cam: CameraState, size: IVec2): tuple[eye: Vec3, view, projection: Mat4] =
  let aspect = max(0.1'f32, size.x.float32 / max(1, size.y).float32)
  result.eye = if cam.configured: vec3(cam.eyeX, cam.eyeY, cam.eyeZ) else: vec3(0, 5, -9)
  let target = if cam.configured: vec3(cam.targetX, cam.targetY, cam.targetZ) else: vec3(0, 1.2, 0)
  let up = if cam.fov > 0: cam.up else: vec3(0, 1, 0)
  result.view = lookAt(result.eye, target, up)
  result.projection = if cam.fov > 0: perspective(cam.fov, aspect, cam.near, cam.far)
                      else: perspective(55.0'f32, aspect, 0.1'f32, 250.0'f32)

proc worldPass*(commands: openArray[DrawCommand]): WorldPass =
  ## Custom passes own the entire depth/color target. Never silently drop a mesh.
  for i, cmd in commands:
    let required = case cmd.kind
      of DrawBatchCmd: StationPass
      of DrawOceanCmd: OceanPass
      else: StandardPass
    if i > 0 and required != result:
      raise newException(ValueError, "Incompatible world passes in one scene")
    result = required

proc compileTextConstants*(g: SceneGraph, source: string): string =
  ## Only explicit top-level staticText declarations become scalar constants.
  var lines = source.splitLines()
  for line in lines.mitems:
    if line.startsWith("const ") and "staticText(" in line:
      let t = tokenize(line)
      if t.len == 9 and t[1].kind == IdentToken and t[2].text == "=" and
          t[3].text == "staticText" and t[4].text == "(" and t[5].kind == StrToken and t[6].text == ")":
        let literal = t[5].text
        if literal notin g.byText:
          g.byText[literal] = g.texts.len
          g.texts.add(literal)
        line = "const " & t[1].text & " = " & $g.byText[literal]
  lines.join("\n")

proc sameTextConstants*(a, b: SceneGraph): bool =
  ## A changed string can still be assigned the same integer by the preprocessor.
  a.texts == b.texts

proc literal*(g: SceneGraph, id: int64): string =
  if id < 0 or id >= g.texts.len: raise newException(ValueError, "Unknown text constant")
  g.texts[id]

proc node(g: SceneGraph, id: int64): SceneNode =
  if id <= 0 or id > g.nodes.len: raise newException(ValueError, "Invalid scene node")
  g.nodes[id - 1]

proc makeNode(g: SceneGraph, kind: NodeKind): int64 =
  if g.nodes.len >= MaxSceneNodes: raise newException(ValueError, "Scene node limit reached")
  g.nodes.add SceneNode(kind: kind, visible: true,
    scaleMilli: [1000'i64, 1000, 1000], local: mat4())
  g.nodes.len.int64

proc primitive*(g: SceneGraph, cmd: DrawCommand): int64 =
  result = g.makeNode(MeshNode)
  let n = g.node(result)
  n.primitive = cmd

proc detach(g: SceneGraph, child: int) =
  let n = g.node(child)
  if n.parent == 0: return
  let old = g.node(n.parent)
  old.children.delete(old.children.find(child))
  n.parent = 0

proc attach(g: SceneGraph, parent, child: int, charge: proc(work: int64)) =
  let p = g.node(parent)
  let n = g.node(child)
  if n.kind == SceneNodeKind: raise newException(ValueError, "A scene must remain a root")
  if n.parent == parent: return
  if parent == child: raise newException(ValueError, "Scene graph cycle")
  # A leaf cannot contain the parent. Charge only for actual ancestor work.
  if n.children.len > 0:
    var ancestor = parent
    while ancestor != 0:
      charge(1)
      if ancestor == child: raise newException(ValueError, "Scene graph cycle")
      ancestor = g.node(ancestor).parent
  if n.parent != 0:
    charge(g.node(n.parent).children.len.int64)
    g.detach(child)
  n.parent = parent
  p.children.add(child)

proc batchGroup*(g: SceneGraph, layer, count: int): int64 =
  ## Each child references a GPU batch, including all its hardware instances.
  result = g.makeNode(GroupNode)
  let group = g.node(result)
  group.children = newSeqOfCap[int](count)
  for index in 0..<count:
    let id = g.primitive(DrawCommand(kind: DrawBatchCmd, layer: layer, batch: index))
    g.node(id).parent = result.int
    group.children.add(id.int)

proc milli(n: int64): float32 = n.float32 / 1000

proc vector(v: Milli3): Vec3 =
  vec3(milli(v[0]), milli(v[1]), milli(v[2]))

proc milliVector(v: Vec3): Milli3 =
  [round(v.x.float64 * 1000).int64, round(v.y.float64 * 1000).int64,
    round(v.z.float64 * 1000).int64]

proc axis(i: int64): int =
  if i notin 0'i64..2: raise newException(ValueError, "Invalid scene vector axis")
  i.int

proc localMatrix(n: SceneNode): Mat4 =
  if n.dirty:
    if n.kind == CameraNode and n.focus != vec3(0):
      n.local = translate(n.position) * transpose(lookAt(vec3(0), n.focus, n.cameraUp))
    else:
      let r = n.rotationMilli.vector
      n.local = translate(n.position) * rotateX(r.x) * rotateY(r.y) * rotateZ(r.z) * scale(n.scaleMilli.vector)
    n.dirty = false
  n.local

proc localRotation(n: SceneNode): Milli3 =
  if n.kind != CameraNode or n.focus == vec3(0): return n.rotationMilli
  # lookAt and flight controllers supply an orientation instead of Euler angles.
  # Decompose the local X * Y * Z rotation only when the script reads it.
  let m = n.localMatrix
  let y = arcsin(clamp(m[2, 0], -1'f32, 1'f32))
  if abs(m[2, 0]) > 0.9999999'f32:
    return milliVector(vec3(arctan2(m[1, 2], m[1, 1]), y, 0))
  milliVector(vec3(arctan2(-m[2, 1], m[2, 2]), y, arctan2(-m[1, 0], m[0, 0])))

proc parentMatrix(g: SceneGraph, n: SceneNode): Mat4 =
  result = mat4()
  var id = n.parent
  while id != 0:
    let p = g.node(id)
    result = p.localMatrix * result
    id = p.parent

proc cameraNode(g: SceneGraph, id: int64): SceneNode =
  result = g.node(id)
  if result.kind != CameraNode: raise newException(ValueError, "Expected a PerspectiveCamera")

proc poseCamera*(g: SceneGraph, id: int64, eye, direction, up: Vec3, fov: float32) =
  ## Controllers write a local pose. Parent motion is applied at submission.
  let n = g.cameraNode(id)
  n.position = eye
  n.positionMilli = milliVector(eye)
  n.focus = direction
  n.cameraUp = up
  n.fov = fov
  n.dirty = true

proc cameraState*(g: SceneGraph, id: int64): CameraState =
  let
    n = g.cameraNode(id)
    parent = g.parentMatrix(n)
    world = parent * n.localMatrix
    eye = world * vec3(0)
    target = if n.focus == vec3(0): world * vec3(0, 0, -1) else: parent * (n.position + n.focus)
    up = if n.focus == vec3(0): vec3(world[1, 0], world[1, 1], world[1, 2])
         else: (parent * vec4(n.cameraUp, 0)).xyz
    direction = if n.focus == vec3(0): (world * vec4(0, 0, -1, 0)).xyz
                else: (parent * vec4(n.focus, 0)).xyz
  CameraState(configured: true, eyeX: eye.x, eyeY: eye.y, eyeZ: eye.z,
    targetX: target.x, targetY: target.y, targetZ: target.z, up: up,
    direction: direction, fov: n.fov, near: n.near, far: n.far)

proc checkScene*(g: SceneGraph, id: int64) =
  if g.node(id).kind != SceneNodeKind: raise newException(ValueError, "Expected a Scene")

proc setTerrainRole*(g: SceneGraph, id: int64, role: TerrainRole) =
  let n = g.node(id)
  if n.kind != MeshNode or n.primitive.kind notin {DrawBoxCmd, DrawBufferGeometryCmd}:
    raise newException(ValueError, "Terrain projection needs a box or buffer mesh")
  n.primitive.terrainRole = role

proc submit*(g: SceneGraph, root: int64, commands: var seq[DrawCommand]) =
  g.pending.setLen(0)
  g.pending.add((root.int, mat4(), 0'f32))
  commands.setLen(0)
  while g.pending.len > 0:
    let p = g.pending.pop()
    let n = g.node(p.id)
    if not n.visible: continue
    let
      world = p.world * n.localMatrix
      x = world[3, 0]
      y = world[3, 1]
      z = world[3, 2]
      yaw = p.yaw + milli(n.rotationMilli[1])
    if n.kind == MeshNode:
      var cmd = n.primitive
      cmd.matrixWorld = world
      cmd.worldYaw = yaw
      case cmd.kind
      of DrawBatchCmd, DrawOceanCmd, DrawBufferGeometryCmd: discard
      of DrawTerrainCmd:
        if world != mat4():
          raise newException(ValueError, "Layered terrain uses world coordinates")
      of DrawCharacterCmd:
        cmd.charX = x
        cmd.charY = y
        cmd.charZ = z
        cmd.charYaw = yaw
      of DrawModelCmd:
        cmd.modelX = x
        cmd.modelY = y
        cmd.modelZ = z
        cmd.modelYaw = yaw
      of DrawBoxCmd:
        cmd.boxX = x
        cmd.boxY = y
        cmd.boxZ = z
      of DrawGroundCmd:
        cmd.groundX = x
        cmd.groundY = y
        cmd.groundZ = z
      commands.add(cmd)
    for i in countdown(n.children.high, 0):
      g.pending.add((n.children[i], world, yaw))

proc rgb(n: int64): uint8 = clamp(n, 0, 255).uint8

proc chargeUi(g: SceneGraph) =
  inc g.uiCalls
  if g.uiCalls > 128: raise newException(ValueError, "UI call limit reached")

proc fitScale*(design: HudDesign, size: IVec2, zoom = 1'f32): float32 =
  ## Window size is already in framebuffer pixels, including monitor DPI.
  ## Fit before beginUi so the atlas, viewport and pointer share one scale.
  if design.normal.x == 0: return 1
  let
    narrow = size.x.int64 * 1000 < size.y.int64 * design.aspectMilli
    target = if narrow: design.narrow else: design.normal
    ratio = size.vec2 / target
  clamp(min(ratio.x, ratio.y) * zoom, 0.25'f, 4'f)

proc installGraph*(g: SceneGraph, host: var Host, charge: proc(work: int64)) =
  host.addModule("polyworld_scene", SceneModule)
  host.addModule("silky", SilkyModule)
  host.addQuery("textLength", 1, proc(a: openArray[int64]): int64 =
    g.literal(a[0]).len)
  host.addQuery("textByte", 2, proc(a: openArray[int64]): int64 =
    let text = g.literal(a[0])
    if a[1] < 0 or a[1] >= text.len:
      raise newException(ValueError, "Index outside static text")
    text[a[1].int].ord)
  host.addFunction("sceneProject", 3, proc(a: openArray[int64]): int64 =
    if g.projectPoint != nil: g.projected = g.projectPoint(a[0], a[1], a[2])
    g.projected.visible.int64)
  host.addQuery("projectedX", 0, proc(a: openArray[int64]): int64 = g.projected.x)
  host.addQuery("projectedY", 0, proc(a: openArray[int64]): int64 = g.projected.y)
  host.addQuery("hudPointerX", 0, proc(a: openArray[int64]): int64 = g.pointerX)
  host.addQuery("hudPointerY", 0, proc(a: openArray[int64]): int64 = g.pointerY)
  host.addFunction("silkyDrawSvg", 3, proc(a: openArray[int64]): int64 =
    g.chargeUi()
    if a[0] < 1 or a[0] > g.hud.vectors.len:
      raise newException(ValueError, "Invalid HUD image")
    if g.overlayImage != nil:
      g.overlayImage(g.hud.vectors[a[0]-1].name, a[1].int, a[2].int)
    0)
  host.addFunction("silkyDrawLabel", 7, proc(a: openArray[int64]): int64 =
    g.chargeUi()
    if g.overlayLabel != nil:
      g.overlayLabel(g.literal(a[0]), g.literal(a[1]), a[2].int, a[3].int,
        rgb(a[4]), rgb(a[5]), rgb(a[6]))
    0)
  host.addFunction("silkyDrawNumber", 4, proc(a: openArray[int64]): int64 =
    g.chargeUi()
    if g.overlayText != nil: g.overlayText(g.literal(a[0]), $a[1], a[2].int, a[3].int)
    0)
  host.addFunction("pickGround", 0, proc(a: openArray[int64]): int64 =
    if g.pickGround != nil: g.hit = g.pickGround()
    g.hit.valid.int64)
  host.addQuery("pickedX", 0, proc(a: openArray[int64]): int64 = g.hit.x)
  host.addQuery("pickedZ", 0, proc(a: openArray[int64]): int64 = g.hit.z)
  host.addFunction("silkyDrawText", 4, proc(a: openArray[int64]): int64 =
    g.chargeUi()
    if g.overlayText != nil:
      g.overlayText(g.literal(a[0]), g.literal(a[1]), a[2].int, a[3].int)
    0)
  host.addFunction("silkyDrawRect", 5, proc(a: openArray[int64]): int64 =
    g.chargeUi()
    if g.overlayRect != nil: g.overlayRect(a[0].int, a[1].int, a[2].int, a[3].int, rgb(a[4]).int)
    0)
  var keys = "import host\n"
  for key in Button:
    keys.add("const " & $key & " = " & $ord(key) & "\n")
  keys.add("""
func buttonDown(button: int): bool =
  return windyButtonDown(button) != 0
func buttonPressed(button: int): bool =
  return windyButtonPressed(button) != 0
""")
  host.addModule("windy", keys)
  host.addQuery("windyButtonDown", 1, proc(a: openArray[int64]): int64 =
    int64(a[0] in 0'i64 .. ord(high(Button)).int64 and Button(a[0]) in g.buttons))
  host.addQuery("windyButtonPressed", 1, proc(a: openArray[int64]): int64 =
    int64(a[0] in 0'i64 .. ord(high(Button)).int64 and Button(a[0]) in g.pressed))
  host.addQuery("mouseCaptured", 0, proc(a: openArray[int64]): int64 = int64(g.captured))
  host.addQuery("pointerOverUi", 0, proc(a: openArray[int64]): int64 = int64(g.overUi))
  host.addFunction("requestWindowClose", 0, proc(a: openArray[int64]): int64 =
    g.closeRequested = true
    0)
  host.addFunction("captureMouse", 0, proc(a: openArray[int64]): int64 =
    g.captureRequest = StartCapture
    0)
  host.addFunction("releaseMouse", 0, proc(a: openArray[int64]): int64 =
    g.captureRequest = EndCapture
    0)
  host.addFunction("sceneNew", 0, proc(a: openArray[int64]): int64 = g.makeNode(SceneNodeKind))
  host.addFunction("sceneGroup", 0, proc(a: openArray[int64]): int64 = g.makeNode(GroupNode))
  host.addFunction("scenePerspective", 3, proc(a: openArray[int64]): int64 =
    if a[0] notin 1'i64..179 or a[1] < 1 or milli(a[2]) <= milli(a[1]):
      raise newException(ValueError, "Invalid perspective frustum")
    let id = g.makeNode(CameraNode)
    let n = g.node(id)
    n.focus = vec3(0, 0, -1)
    n.cameraUp = vec3(0, 1, 0)
    n.fov = a[0].float32
    n.near = milli(a[1])
    n.far = milli(a[2])
    id)
  host.addFunction("sceneLookAt", 4, proc(a: openArray[int64]): int64 =
    let n = g.cameraNode(a[0])
    let target = vec3(milli(a[1]), milli(a[2]), milli(a[3]))
    let v = inverse(g.parentMatrix(n)) * target - n.position
    if length(v) < 0.000001: raise newException(ValueError, "Camera target coincides with eye")
    n.focus = v
    n.cameraUp = if v.x == 0 and v.z == 0: vec3(0, 0, -1) else: vec3(0, 1, 0)
    n.dirty = true
    0, workUnits = MaxSceneNodes)
  host.addFunction("sceneAdd", 2, proc(a: openArray[int64]): int64 =
    g.attach(a[0].int, a[1].int, charge)
    0)
  host.addFunction("sceneRemove", 2, proc(a: openArray[int64]): int64 =
    discard g.node(a[0])
    if g.node(a[1]).parent == a[0]: g.detach(a[1].int)
    0, workUnits = MaxSceneNodes)
  host.addQuery("sceneValid", 1, proc(a: openArray[int64]): int64 =
    int64(a[0] > 0 and a[0] <= g.nodes.len))
  host.addQuery("sceneParent", 1, proc(a: openArray[int64]): int64 = g.node(a[0]).parent)
  host.addQuery("sceneChildCount", 1, proc(a: openArray[int64]): int64 = g.node(a[0]).children.len)
  host.addQuery("sceneChild", 2, proc(a: openArray[int64]): int64 =
    let n = g.node(a[0])
    if a[1] < 0 or a[1] >= n.children.len: return 0
    n.children[a[1]])
  host.addQuery("scenePositionAt", 2, proc(a: openArray[int64]): int64 =
    g.node(a[0]).positionMilli[axis(a[1])])
  host.addQuery("sceneRotationAt", 2, proc(a: openArray[int64]): int64 =
    g.node(a[0]).localRotation[axis(a[1])])
  host.addQuery("sceneScaleAt", 2, proc(a: openArray[int64]): int64 =
    g.node(a[0]).scaleMilli[axis(a[1])])
  host.addQuery("sceneIsVisible", 1, proc(a: openArray[int64]): int64 =
    int64(g.node(a[0]).visible))
  host.addFunction("scenePosition", 4, proc(a: openArray[int64]): int64 =
    let n = g.node(a[0])
    n.positionMilli = [a[1], a[2], a[3]]
    n.position = n.positionMilli.vector
    n.dirty = true
    0)
  host.addFunction("sceneRotation", 4, proc(a: openArray[int64]): int64 =
    let n = g.node(a[0])
    n.rotationMilli = [a[1], a[2], a[3]]
    n.focus = vec3(0)
    n.dirty = true
    0)
  host.addFunction("sceneScale", 4, proc(a: openArray[int64]): int64 =
    let n = g.node(a[0])
    if n.kind == CameraNode or a[1] == 0 or a[2] == 0 or a[3] == 0:
      raise newException(ValueError, "Invalid scale")
    n.scaleMilli = [a[1], a[2], a[3]]
    n.dirty = true
    0)
  host.addFunction("sceneYaw", 2, proc(a: openArray[int64]): int64 =
    let n = g.node(a[0])
    n.rotationMilli = n.localRotation
    n.rotationMilli[1] = a[1]
    n.focus = vec3(0)
    n.dirty = true
    0)
  host.addFunction("sceneVisible", 2, proc(a: openArray[int64]): int64 =
    g.node(a[0]).visible = a[1] != 0
    0)
  host.addFunction("sceneBox", 6, proc(a: openArray[int64]): int64 =
    g.primitive(DrawCommand(kind: DrawBoxCmd, boxSx: milli(a[0]), boxSy: milli(a[1]),
      boxSz: milli(a[2]), boxR: rgb(a[3]), boxG: rgb(a[4]), boxB: rgb(a[5]))))
  host.addFunction("sceneGround", 8, proc(a: openArray[int64]): int64 =
    g.primitive(DrawCommand(kind: DrawGroundCmd, halfSize: milli(a[0]), tileSize: milli(a[1]),
      r1: rgb(a[2]), g1: rgb(a[3]), b1: rgb(a[4]), r2: rgb(a[5]), g2: rgb(a[6]), b2: rgb(a[7]))))
  host.addFunction("scenePose", 4, proc(a: openArray[int64]): int64 =
    let n = g.node(a[0])
    if a[1] != a[0]: raise newException(ValueError, "Animation belongs to another node")
    if n.kind == MeshNode and n.primitive.kind == DrawCharacterCmd:
      n.primitive.charClip = max(0, a[2].int)
      n.primitive.charAnimTime = max(0'f32, milli(a[3]))
      n.primitive.charFromWeight = 0
    0)
  host.addFunction("sceneBlendFrom", 5, proc(a: openArray[int64]): int64 =
    let n = g.node(a[0])
    if a[1] != a[0]: raise newException(ValueError, "Animation belongs to another node")
    if n.kind == MeshNode and n.primitive.kind == DrawCharacterCmd:
      n.primitive.charFromClip = max(0, a[2].int)
      n.primitive.charFromTime = max(0'f32, milli(a[3]))
      n.primitive.charFromWeight = 1'f - clamp(milli(a[4]), 0'f, 1'f)
    0)
  host.addFunction("beginPanel", 5, proc(a: openArray[int64]): int64 =
    if g.panelActive: raise newException(ValueError, "Nested panels are unsupported")
    g.chargeUi()
    let title = g.literal(a[0])
    g.panelActive = true
    if g.panel == nil: return 1
    int64(g.panel(title, a[1].int, a[2].int, a[3].int, a[4].int)))
  host.addFunction("silkyControl", [IntValue, IntValue, BoolValue], BoolValue,
    proc(a: openArray[Value]): Value =
      if not g.panelActive: raise newException(ValueError, "Control outside panel")
      g.chargeUi()
      let kind = a[0].asInt
      if kind notin 0'i64..high(PanelControl).ord.int64:
        raise newException(ValueError, "Unknown panel control")
      let label = if kind == PanelSeparator.ord: "" else: g.literal(a[1].asInt)
      if g.control == nil: return value(a[2].asBool)
      value(g.control(PanelControl(kind), label, a[2].asBool)))
  host.addFunction("silkyScrub", 4, proc(a: openArray[int64]): int64 =
    if not g.panelActive: raise newException(ValueError, "Scrubber outside panel")
    g.chargeUi()
    let label = g.literal(a[0])
    let lo = clamp(a[2], low(int32).int64, high(int32).int64).int
    let hi = clamp(a[3], lo.int64, high(int32).int64).int
    let current = clamp(a[1], lo.int64, hi.int64).int
    if g.scrub == nil: return current
    clamp(g.scrub(label, current, lo, hi), lo, hi).int64)
  host.addFunction("silkyNumber", 2, proc(a: openArray[int64]): int64 =
    if not g.panelActive: raise newException(ValueError, "Text outside panel")
    g.chargeUi()
    let label = g.literal(a[0])
    if g.showNumber != nil: g.showNumber(label, a[1])
    0)
  host.addFunction("endPanel", 0, proc(a: openArray[int64]): int64 =
    if not g.panelActive: raise newException(ValueError, "Unmatched endPanel")
    if g.endPanel != nil: g.endPanel()
    g.panelActive = false
    0)

proc assetId*(g: SceneGraph, id: int64): int =
  let n = g.node(id)
  if n.kind == MeshNode and n.primitive.kind == DrawCharacterCmd: return n.primitive.charAssetId
  -1

proc setCharacterMaterial*(g: SceneGraph, id, material: int64) =
  if g.assetId(id) < 0: raise newException(ValueError, "Expected an animated model")
  g.node(id).primitive.charMaterial = material.int
