## Project the retained Nifty scene onto the paving. Only visibility is
## stored here. The shader evaluates the light levels and wet BRDF live.
import std/[math, os]
import pixie, pixie/fileformats/png, vmath
from windy/common import Key0, KeyEnter
import polyworld/[niftyvm, niftymaterials, niftypack]

const
  Game = "examples/nifty_sanctum/game"
  Output = Game / "shadows.png"
  Climate = Game / "district.png"
  Scale = 20
  Width = 64 * Scale
  Height = 48 * Scale
  # Tokens correspond to the creation order in fittings.nifty, plus one.
  FloorMaterial = 1
  CoveredMaterial = 18
  CoalMaterial = 12
  CarpetMaterial = 13

type
  Light = enum moon, west, east, contact
  Deck = object
    center, lo, hi: Vec2
    outline: seq[Vec2]
    covered: bool
    y: float32
  Projection = object
    kind: Light
    source: Vec3

proc project(p: Vec3, light: Projection): Vec2 =
  var q = p.xz
  case light.kind
  of moon: q += vec2(0.74, 0.86) * p.y
  of west, east:
    let source = light.source
    q = source.xz + (p.xz - source.xz) * (source.y / max(0.05'f32, source.y - p.y))
  of contact: discard
  (q + vec2(32, 32)) * Scale.float32

proc triangle(mask: Image, light: Projection, a, b, c: Vec3) =
  let low = min(a.y, min(b.y, c.y))
  if max(a.y, max(b.y, c.y)) < 0.005: return
  if (light.kind == contact and low > 0.09) or (light.kind in {west, east} and low > 1.55): return
  let
    u = project(a, light)
    v = project(b, light)
    w = project(c, light)
  # Horizontal spans also clip triangles that project past the texture edge.
  for y in max(0, ceil(min(u.y, min(v.y, w.y))).int)..min(Height-1, floor(max(u.y, max(v.y, w.y))).int):
    var x0 = Width.float32
    var x1 = -1'f32
    for (p, q) in [(u,v), (v,w), (w,u)]:
      if (p.y <= y.float32) != (q.y <= y.float32):
        let x = p.x + (q.x - p.x) * (y.float32 - p.y) / (q.y - p.y)
        x0 = min(x0, x)
        x1 = max(x1, x)
    for x in max(0, ceil(x0).int)..min(Width-1, floor(x1).int):
      mask.data[y * Width + x] = rgbx(255, 255, 255, 255)

proc distanceSquared(deck: Deck, p: Vec2): float32 =
  # A ray crossing works for concave transepts as well as the round tower.
  result = Inf.float32
  var inside = false
  var a = deck.outline[^1]
  for b in deck.outline:
    let edge = b-a
    let t = clamp(dot(p-a,edge)/dot(edge,edge), 0'f32, 1'f32)
    let d = p - (a + edge*t)
    result = min(result, dot(d,d))
    if (a.y > p.y) != (b.y > p.y) and p.x < a.x + (p.y-a.y)*edge.x/edge.y:
      inside = not inside
    a = b
  if inside: result = 0

proc nearest(decks: seq[Deck], p: Vec2): Deck =
  result = decks[0]
  for deck in decks:
    if deck.distanceSquared(p) < result.distanceSquared(p): result = deck

proc bake(vm: NiftyVm, decks: seq[Deck], light: Projection): Image =
  result = newImage(Width, Height)
  for cmd in vm.scene.commands:
    let center = cmd.matrixWorld[3].xyz
    # Project in metres above the receiving deck, ignoring buried masonry.
    let offset = vec3(0,decks.nearest(center.xz).y,0)
    if center.y < offset.y - 0.4: continue
    if light.kind in {west, east}:
      let source = light.source
      if length(center.xz - source.xz) > 9: continue
      if length(center.xz - source.xz) < 0.6 and center.y - offset.y > 0.85: continue
    case cmd.kind
    of DrawBoxCmd:
      if cmd.boxMaterial == FloorMaterial or cmd.boxMaterial == CarpetMaterial: continue
      var points: array[8, Vec3]
      for i in 0..7:
        let local = vec3((i and 1).float32 - 0.5, ((i shr 1) and 1).float32 - 0.5,
                         (i shr 2).float32 - 0.5) * vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz)
        points[i] = (cmd.matrixWorld * vec4(local, 1)).xyz - offset
      for (p, q) in [(1, 2), (1, 4), (2, 4)]:
        for i in [0, 7-p-q]:
          result.triangle(light, points[i], points[i+p], points[i+q])
          result.triangle(light, points[i+p+q], points[i+p], points[i+q])
    of DrawBufferGeometryCmd:
      if cmd.meshMaterial in [FloorMaterial,CoveredMaterial]: continue
      let mesh = vm.bundle.shaders.materials.geometries[cmd.geometryId-1]
      template at(i: int): Vec3 =
        (cmd.matrixWorld * vec4(mesh.vertices[mesh.indices[i]].position, 1)).xyz - offset
      for j in countup(0, mesh.indices.len - 3, 3):
        result.triangle(light, at(j), at(j+1), at(j+2))
    else: discard
  if light.kind == contact:
    let broad = result.copy()
    result.blur(2)
    broad.blur(10)
    for i, c in result.data.mpairs:
      c.r = uint8((c.r.int * 3 + broad.data[i].r.int * 2) div 5)
  else:
    result.blur(if light.kind == moon: 1 else: 2)

proc main() =
  # Bootstrap a clean rebuild even when the previous map was removed.
  for path in [Output, Climate]:
    if not fileExists(path): newImage(1, 1).writeFile(path)
  let vm = initNiftyVm(Game)
  defer: vm.close()
  vm.step(FrameInput(pressed: {KeyEnter}))
  vm.step(FrameInput(pressed: {Key0}))
  var decks: seq[Deck]
  for cmd in vm.scene.commands:
    if cmd.kind == DrawBufferGeometryCmd and cmd.meshMaterial in [FloorMaterial,CoveredMaterial]:
      let p = cmd.matrixWorld[3].xyz
      var deck = Deck(center: p.xz, lo: p.xz, hi: p.xz, y: p.y,
                      covered: cmd.meshMaterial == CoveredMaterial)
      # The first upper vertex of each skirt segment follows the perimeter.
      let mesh = vm.bundle.shaders.materials.geometries[cmd.geometryId-1]
      for i in countup(4,mesh.vertices.high,8):
        let q = (cmd.matrixWorld * vec4(mesh.vertices[i].position,1)).xz
        deck.outline.add q
        deck.lo = min(deck.lo,q)
        deck.hi = max(deck.hi,q)
      decks.add deck
  doAssert decks.len > 0
  # Rasterize shelter and elevation from the same outlines as the paving.
  let zones = newImage(256,192)
  zones.fill(rgba(0,0,0,255))
  for deck in decks:
    let pixel = rgbx(if deck.covered: 255'u8 else: 0'u8,
                     round((deck.y+2)/0.03).uint8, round((deck.center.x+32)*4).uint8,255)
    for y in 0..<zones.height:
      for x in 0..<zones.width:
        let p = vec2(x.float32,y.float32)*0.25 - vec2(31.875)
        if deck.distanceSquared(p) == 0: zones.data[y*zones.width+x] = pixel
  zones.writeFile(Climate)
  var pixels = newSeq[array[4, uint8]](Width * Height)
  for light in [moon,contact]:
    let mask = vm.bake(decks, Projection(kind: light))
    for i, c in mask.data: pixels[i][light.ord] = c.r

  # Each deck reuses the green and blue channels for its own pair of
  # lights. Blend same-side occlusion by irradiance in four-fire rooms.
  var sums, weights: array[2, seq[float32]]
  for side in 0..1:
    sums[side] = newSeq[float32](pixels.len)
    weights[side] = newSeq[float32](pixels.len)
  for cmd in vm.scene.commands:
    if cmd.kind != DrawBufferGeometryCmd or cmd.meshMaterial != CoalMaterial: continue
    let p = cmd.matrixWorld[3].xyz
    let deck = decks.nearest(p.xz)
    let light = if p.x < deck.center.x: west else: east
    let side = light.ord - west.ord
    let mask = vm.bake(decks, Projection(kind: light, source: vec3(p.x,1.65,p.z)))
    let lo = (deck.lo + vec2(32)) * Scale.float32
    let hi = (deck.hi + vec2(32)) * Scale.float32
    for y in max(0,lo.y.int-1)..min(Height-1,hi.y.int+1):
      for x in max(0,lo.x.int-1)..min(Width-1,hi.x.int+1):
        let i = y * Width + x
        let d = vec2(x.float32,y.float32)/Scale.float32 - vec2(32) - p.xz
        let weight = 1'f32 / (2.72'f32 + dot(d,d))
        sums[side][i] += mask.data[i].r.float32 * weight
        weights[side][i] += weight
  for side in 0..1:
    for i, w in weights[side]:
      if w > 0: pixels[i][side+1] = round(sums[side][i]/w).uint8
  writeFile(Output, encodePng(Width, Height, 4, pixels[0].addr, pixels.len * 4))

main()
