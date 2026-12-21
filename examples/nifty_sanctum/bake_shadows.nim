## Project the retained Nifty scene onto the paving. Only visibility is
## stored here. The shader evaluates the light levels and wet BRDF live.
import std/[math, os]
import pixie, pixie/fileformats/png, vmath
import polyworld/[niftyvm, niftymaterials, niftypack]

const
  Game = "examples/nifty_sanctum/game"
  Output = Game / "shadows.png"
  Size = 1024
  Left = vec3(-0.92, 1.65, -1.28)
  Right = vec3(4.22, 1.65, -1.28)

type Light = enum moon, west, east, contact

proc project(p: Vec3, light: Light): Vec2 =
  var q = p.xz
  case light
  of moon: q += vec2(0.74, 0.86) * p.y
  of west, east:
    let source = if light == west: Left else: Right
    q = source.xz + (p.xz - source.xz) * (source.y / max(0.05'f32, source.y - p.y))
  of contact: discard
  (q + vec2(10, 8)) * (Size.float32 / 20)

proc triangle(mask: Image, light: Light, a, b, c: Vec3) =
  let low = min(a.y, min(b.y, c.y))
  if (light == contact and low > 0.09) or (light in {west, east} and low > 1.55): return
  let
    u = project(a, light)
    v = project(b, light)
    w = project(c, light)
  # Horizontal spans also clip triangles that project past the texture edge.
  for y in max(0, ceil(min(u.y, min(v.y, w.y))).int)..min(Size-1, floor(max(u.y, max(v.y, w.y))).int):
    var x0 = Size.float32
    var x1 = -1'f32
    for (p, q) in [(u,v), (v,w), (w,u)]:
      if (p.y <= y.float32) != (q.y <= y.float32):
        let x = p.x + (q.x - p.x) * (y.float32 - p.y) / (q.y - p.y)
        x0 = min(x0, x)
        x1 = max(x1, x)
    for x in max(0, ceil(x0).int)..min(Size-1, floor(x1).int):
      mask.data[y * Size + x] = rgbx(255, 255, 255, 255)

proc bake(vm: NiftyVm, light: Light): Image =
  result = newImage(Size, Size)
  for cmd in vm.scene.commands:
    let center = cmd.matrixWorld[3].xyz
    if light in {west, east}:
      let source = if light == west: Left else: Right
      if length(center.xz - source.xz) < 0.6 and center.y > 0.85: continue
    case cmd.kind
    of DrawBoxCmd:
      if cmd.boxSy > 0 and cmd.boxSx > 50: continue # the receiver itself
      var points: array[8, Vec3]
      for i in 0..7:
        let local = vec3((i and 1).float32 - 0.5, ((i shr 1) and 1).float32 - 0.5,
                         (i shr 2).float32 - 0.5) * vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz)
        points[i] = (cmd.matrixWorld * vec4(local, 1)).xyz
      for (p, q) in [(1, 2), (1, 4), (2, 4)]:
        for i in [0, 7-p-q]:
          result.triangle(light, points[i], points[i+p], points[i+q])
          result.triangle(light, points[i+p+q], points[i+p], points[i+q])
    of DrawBufferGeometryCmd:
      let mesh = vm.bundle.shaders.materials.geometries[cmd.geometryId-1]
      template at(i: int): Vec3 =
        (cmd.matrixWorld * vec4(mesh.vertices[mesh.indices[i]].position, 1)).xyz
      for j in countup(0, mesh.indices.len - 3, 3):
        result.triangle(light, at(j), at(j+1), at(j+2))
    else: discard
  if light == contact:
    let broad = result.copy()
    result.blur(4)
    broad.blur(27)
    for i, c in result.data.mpairs:
      c.r = uint8((c.r.int * 3 + broad.data[i].r.int * 2) div 5)
  else:
    result.blur(if light == moon: 3 else: 5)

proc main() =
  # Bootstrap a clean rebuild even when the previous map was removed.
  if not fileExists(Output): newImage(1, 1).writeFile(Output)
  let vm = initNiftyVm(Game)
  defer: vm.close()
  vm.step(FrameInput())
  var pixels = newSeq[array[4, uint8]](Size * Size)
  for light in Light:
    let mask = vm.bake(light)
    for i, c in mask.data: pixels[i][light.ord] = c.r
  writeFile(Output, encodePng(Size, Size, 4, pixels[0].addr, pixels.len * 4))

main()
