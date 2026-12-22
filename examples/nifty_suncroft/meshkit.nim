## A small modelling kit for Suncroft: boxes, lathes, tubes and painted cards,
## then ray-traced ambient light and a packed sun shadow map for the result.
import std/[math, algorithm]
import pixie, vmath, chroma, gltf

type
  Sprite* = object
    ## One painting on a sheet, trimmed to its opaque pixels.
    lo*, hi*: Vec2
    aspect*: float32
  Sheet* = ref object
    image*: Image
    sprites*: seq[Sprite]
  Mesh* = ref object
    name*: string
    tile*: float32          ## Metres covered by one repeat of the texture.
    grain*: bool            ## Run the texture along the longest side of a box.
    cell*: int              ## Swatch in the 4 x 4 paint chart, or -1 for a tile.
    sheet*: Sheet
    moving*: bool           ## Built around its own origin. Skips the bake.
    casts*: bool
    step*: float32
    points*, normals*: seq[Vec3]
    uvs*, light*: seq[Vec2] ## Sky visibility, then wind on cards or a piece number.
    indices*: seq[uint32]
  Tri = object
    a, e, f: Vec3
  Box = object
    lo, hi: Vec3
    first, count, right: int32
  Tracer* = object
    tris: seq[Tri]
    nodes: seq[Box]

var
  piece = 0                 ## Ink lines fall where neighbouring pieces differ.
  pose* = mat4()
  meshes*: seq[Mesh]

proc newMesh*(name: string, tile = 1'f32, grain = false, cell = -1, sheet: Sheet = nil,
    moving = false, casts = true, step = 0.55'f32): Mesh =
  result = Mesh(name: name, tile: tile, grain: grain, cell: cell, sheet: sheet,
    moving: moving, casts: casts, step: step)
  meshes.add result

proc mat3(m: Mat4): Mat3 =
  mat3(m[0, 0], m[0, 1], m[0, 2], m[1, 0], m[1, 1], m[1, 2], m[2, 0], m[2, 1], m[2, 2])

proc ease*(a, b, x: float32): float32 =
  ## Smoothstep that also runs downhill when a > b.
  let t = clamp((x - a) / (b - a), 0, 1)
  t * t * (3 - 2 * t)

template at*(transform: Mat4, body: untyped) =
  let saved = pose
  pose = pose * transform
  body
  pose = saved

proc place*(x, y, z: float32, yaw = 0'f32): Mat4 = translate(vec3(x, y, z)) * rotateY(yaw)

proc loadSheet*(path: string, columns, rows: int): Sheet =
  result = Sheet(image: readImage(path))
  let (w, h) = (result.image.width div columns, result.image.height div rows)
  for row in 0 ..< rows:
    for col in 0 ..< columns:
      var (x0, y0, x1, y1) = (w, h, 0, 0)
      for y in 0 ..< h:
        for x in 0 ..< w:
          if result.image[col * w + x, row * h + y].a > 100:
            x0 = min(x0, x); y0 = min(y0, y); x1 = max(x1, x + 1); y1 = max(y1, y + 1)
      let size = vec2(result.image.width.float32, result.image.height.float32)
      result.sprites.add Sprite(
        lo: vec2((col * w + x0).float32, (row * h + y0).float32) / size,
        hi: vec2((col * w + x1).float32, (row * h + y1).float32) / size,
        aspect: (x1 - x0) / (y1 - y0))

proc vertex*(m: Mesh, p, n: Vec3, uv: Vec2, sway = 0'f32): uint32 =
  m.points.add pose * p
  m.normals.add normalize(mat3(pose) * n)
  var st = uv
  if m.cell >= 0:
    # Stay clear of the neighbouring swatches when filtering.
    let q = vec2(clamp(uv.x, 0, 1), clamp(uv.y, 0, 1)) * 0.76 + vec2(0.12)
    st = (vec2((m.cell mod 4).float32, (m.cell div 4).float32) + q) / 4
  m.uvs.add st
  m.light.add vec2(1, if m.sheet == nil: 0.14 + 0.84 * (piece.float32 * 0.61803 mod 1'f32) else: sway)
  (m.points.len - 1).uint32

proc face*(m: Mesh, a, b, c: uint32) = m.indices.add [a, b, c]

proc patch*(m: Mesh, nu, nv: int, flip: bool, f: proc(u, v: float32): tuple[p, n: Vec3, uv: Vec2]) =
  ## Sample a surface on a grid. Set flip when u cross v points away from n.
  inc piece
  let base = m.points.len.uint32
  for j in 0 .. nv:
    for i in 0 .. nu:
      let s = f(i.float32 / nu.float32, j.float32 / nv.float32)
      discard m.vertex(s.p, s.n, s.uv)
  for j in 0 ..< nv:
    for i in 0 ..< nu:
      let a = base + (j * (nu + 1) + i).uint32
      let (b, d) = (a + 1, a + nu.uint32 + 1)
      if flip:
        m.face(a, d, b); m.face(b, d, d + 1)
      else:
        m.face(a, b, d); m.face(b, d + 1, d)

proc quad*(m: Mesh, a, b, c, d: Vec3) =
  ## Corners run counterclockwise from the lower left as seen from the front.
  let (w, h) = (length(b - a), length(d - a))
  let n = normalize(cross(b - a, d - a))
  let tile = m.tile
  let swatch = m.cell >= 0
  m.patch(max(1, ceil(w / m.step).int), max(1, ceil(h / m.step).int), false,
    proc(u, v: float32): auto =
      let p = mix(mix(a, b, u), mix(d, c, u), v)
      (p: p, n: n, uv: if swatch or tile == 0: vec2(u, 1 - v) else: vec2(u * w, -v * h) / tile))

proc box*(m: Mesh, center, size: Vec3) =
  let h = size / 2
  let long = if size.x >= size.y and size.x >= size.z: 0 elif size.y >= size.z: 1 else: 2
  for axis in 0 .. 2:
    var t = if axis == 1: 2 else: 1
    if m.grain and long != axis: t = long
    let s = 3 - axis - t
    for sign in [-1'f32, 1]:
      var n, du, dv: Vec3
      n[axis] = sign
      dv[t] = 1
      du = cross(dv, n)
      let (w, tall) = (size[s], size[t])
      let origin = center + n * h[axis]
      let tile = m.tile
      let swatch = m.cell >= 0
      m.patch(max(1, ceil(w / m.step).int), max(1, ceil(tall / m.step).int), false,
        proc(u, v: float32): auto =
          let p = origin + du * ((u - 0.5) * w) + dv * ((v - 0.5) * tall)
          (p: p, n: n, uv: if swatch: vec2(u, 1 - v) else: vec2(dot(p, du), -p[t]) / tile))

proc beam*(m: Mesh, a, b: Vec3, width: float32, height = 0'f32) =
  ## A square timber between two points.
  let d = b - a
  let up = if abs(normalize(d).y) > 0.95: vec3(1, 0, 0) else: vec3(0, 1, 0)
  let z = normalize(d)
  let x = normalize(cross(up, z))
  let y = cross(z, x)
  let c = (a + b) / 2
  at(mat4(x.x, x.y, x.z, 0, y.x, y.y, y.z, 0, z.x, z.y, z.z, 0, c.x, c.y, c.z, 1)):
    m.box(vec3(0), vec3(width, if height > 0: height else: width, length(d)))

proc lathe*(m: Mesh, profile: openArray[Vec2], sides = 16, ribs = 0, depth = 0'f32) =
  ## Spin (radius, height) pairs, listed from bottom to top on the outside.
  let line = @profile
  let tile = m.tile
  let swatch = m.cell >= 0
  var run = @[0'f32]
  for i in 1 ..< line.len: run.add run[^1] + length(line[i] - line[i - 1])
  let total = run[^1]
  var widest = 0'f32
  for p in line: widest = max(widest, p.x)
  m.patch(sides, line.len - 1, true, proc(u, v: float32): auto =
    let i = (v * (line.len - 1).float32).round.int
    let a = u * TAU.float32
    let lobe = if ribs > 0: 1 - depth * pow(abs(sin(a * ribs.float32 / 2 + 0.4)).float32 * -1 + 1, 2) else: 1'f32
    let r = line[i].x * lobe
    let slope = line[min(i + 1, line.len - 1)] - line[max(i - 1, 0)]
    let tilt = if slope.length > 0: normalize(vec2(slope.y, -slope.x)) else: vec2(1, 0)
    var n = vec3(cos(a) * tilt.x, tilt.y, sin(a) * tilt.x)
    if ribs > 0:
      let turn = cos(a * ribs.float32 / 2 + 0.4) * sin(a * ribs.float32 / 2 + 0.4)
      n = normalize(n + vec3(-sin(a), 0, cos(a)) * turn * depth * 4 * tilt.x)
    let wrap = 1 - abs(u * 2 - 1)
    (p: vec3(cos(a) * r, line[i].y, sin(a) * r), n: n,
      uv: if swatch: vec2(wrap, 1 - v)
        elif abs(tilt.y) > 0.9: vec2(cos(a), sin(a)) * r / tile # Flat ends keep straight grain.
        else: vec2(u * max(1, round(TAU * widest / tile)), -run[i] / tile * (if total > 0: 1 else: 0))))

proc ball*(m: Mesh, center, radii: Vec3, sides = 14, ribs = 0, depth = 0'f32) =
  var line: seq[Vec2]
  let rows = max(4, sides div 2)
  for i in 0 .. rows:
    let a = PI.float32 * i.float32 / rows.float32 - PI.float32 / 2
    line.add vec2(max(0.0001'f32, cos(a)), sin(a))
  at(translate(center) * scale(radii)):
    let first = m.points.len
    m.lathe(line, sides, ribs, depth)
    # Correct the normals for the uneven scale.
    let inv = mat3(pose).inverse.transpose
    let back = mat3(pose).inverse
    for i in first ..< m.points.len: m.normals[i] = normalize(inv * (back * m.normals[i]))

proc tube*(m: Mesh, path: openArray[Vec3], radii: openArray[float32], sides = 8) =
  let line = @path
  let size = @radii
  var frames: seq[array[2, Vec3]]
  var side = vec3(0)
  var run = @[0'f32]
  for i in 0 ..< line.len:
    let d = normalize(line[min(i + 1, line.len - 1)] - line[max(i - 1, 0)])
    if i == 0: side = if abs(d.y) > 0.9: vec3(1, 0, 0) else: vec3(0, 1, 0)
    side = normalize(side - d * dot(side, d))
    frames.add [side, cross(d, side)]
    if i > 0: run.add run[^1] + length(line[i] - line[i - 1])
  let tile = m.tile
  let swatch = m.cell >= 0
  let around = max(1'f32, round(TAU * size[0] / tile))
  m.patch(sides, line.len - 1, false, proc(u, v: float32): auto =
    let i = (v * (line.len - 1).float32).round.int
    let a = u * TAU.float32
    let n = frames[i][0] * cos(a) + frames[i][1] * sin(a)
    (p: line[i] + n * size[min(i, size.len - 1)], n: n,
      uv: if swatch: vec2(1 - abs(u * 2 - 1), v) else: vec2(u * around, -run[i] / tile)))

proc tube*(m: Mesh, path: openArray[Vec3], radii: openArray[float], sides = 8) =
  var size: seq[float32]
  for r in radii: size.add r.float32
  m.tube(path, size, sides)

proc card*(m: Mesh, sprite: int, foot: Vec3, height, yaw: float32, normal = vec3(0, 1, 0),
    sway = 0'f32, hang = false, lean = 0'f32, stretch = 1'f32) =
  ## Stand a painting up on both sides of a plane. Hanging cards start at the top.
  let s = m.sheet.sprites[sprite]
  let w = height * s.aspect * stretch / 2
  let across = vec3(cos(yaw), 0, -sin(yaw))
  let up = normalize(vec3(sin(yaw) * lean, 1, cos(yaw) * lean))
  let low = if hang: foot - up * height else: foot
  let high = low + up * height
  let corners = [low - across * w, low + across * w, high + across * w, high - across * w]
  let uv = [vec2(s.lo.x, s.hi.y), s.hi, vec2(s.hi.x, s.lo.y), s.lo]
  let base = m.points.len.uint32
  for i in 0 .. 3:
    discard m.vertex(corners[i], normal, uv[i], if (i >= 2) != hang: sway else: 0)
  # Both windings share the corners, so either side can be seen.
  m.face(base, base + 1, base + 2); m.face(base, base + 2, base + 3)
  m.face(base, base + 2, base + 1); m.face(base, base + 3, base + 2)

proc plant*(m: Mesh, sprite: int, foot: Vec3, height, yaw: float32, planes = 2,
    normal = vec3(0, 1, 0), sway = 0'f32, hang = false) =
  ## Cross a few cards through a common axis so there is no thin side.
  for i in 0 ..< planes:
    m.card(sprite, foot, height, yaw + PI.float32 * i.float32 / planes.float32, normal, sway, hang)

# Ambient light

proc build(t: var Tracer, first, count: int): int32 =
  result = t.nodes.len.int32
  var (lo, hi) = (vec3(1e9), vec3(-1e9))
  for i in first ..< first + count:
    let tri = t.tris[i]
    for p in [tri.a, tri.a + tri.e, tri.a + tri.f]:
      lo = min(lo, p); hi = max(hi, p)
  t.nodes.add Box(lo: lo, hi: hi, first: first.int32, count: count.int32)
  if count > 6:
    let size = hi - lo
    let axis = if size.x > size.y and size.x > size.z: 0 elif size.y > size.z: 1 else: 2
    var part = t.tris[first ..< first + count]
    part.sort(proc(p, q: Tri): int =
      cmp(p.a[axis] * 3 + p.e[axis] + p.f[axis], q.a[axis] * 3 + q.e[axis] + q.f[axis]))
    for i, tri in part: t.tris[first + i] = tri
    let half = count div 2
    discard t.build(first, half)
    let right = t.build(first + half, count - half)
    t.nodes[result].right = right
    t.nodes[result].count = 0

proc newTracer*(): Tracer =
  for m in meshes:
    if m.moving or not m.casts or m.sheet != nil: continue
    for i in countup(0, m.indices.len - 3, 3):
      let a = m.points[m.indices[i]]
      result.tris.add Tri(a: a, e: m.points[m.indices[i + 1]] - a, f: m.points[m.indices[i + 2]] - a)
  discard result.build(0, result.tris.len)

proc distance(t: Tracer, origin, dir: Vec3, limit: float32): float32 =
  ## Distance to the nearest hit, or the limit.
  result = limit
  let inv = vec3(1 / dir.x, 1 / dir.y, 1 / dir.z)
  var stack: array[64, int32]
  var top = 1
  while top > 0:
    dec top
    let i = stack[top]
    let n = t.nodes[i]
    let (p, q) = ((n.lo - origin) * inv, (n.hi - origin) * inv)
    let enter = max(max(min(p.x, q.x), min(p.y, q.y)), max(min(p.z, q.z), 0))
    let leave = min(min(max(p.x, q.x), max(p.y, q.y)), min(max(p.z, q.z), result))
    if enter > leave: continue
    if n.count == 0:
      stack[top] = i + 1; stack[top + 1] = n.right
      top += 2
      continue
    for k in n.first ..< n.first + n.count:
      let tri = t.tris[k]
      let h = cross(dir, tri.f)
      let det = dot(tri.e, h)
      if abs(det) < 1e-9: continue
      let s = origin - tri.a
      let u = dot(s, h) / det
      if u < 0 or u > 1: continue
      let w = cross(s, tri.e)
      let v = dot(dir, w) / det
      if v < 0 or u + v > 1: continue
      let d = dot(tri.f, w) / det
      if d > 0.004 and d < result: result = d

proc bakeAmbient*(t: Tracer, rays = 48, reach = 7'f32) =
  var dirs: seq[Vec3]
  for i in 0 ..< rays:
    let z = sqrt(1 - (i.float32 + 0.5) / rays.float32)
    let a = i.float32 * 2.399963
    dirs.add vec3(cos(a) * sqrt(1 - z * z), sin(a) * sqrt(1 - z * z), z)
  for m in meshes:
    if m.moving: continue
    for i, p in m.points:
      # Distant trees and fields see nothing but sky.
      if vec2(p.x, p.z).length > 150: continue
      let n = m.normals[i]
      let x = normalize(cross(n, if abs(n.y) > 0.9: vec3(1, 0, 0) else: vec3(0, 1, 0)))
      let y = cross(n, x)
      var open = 0'f32
      for d in dirs:
        let dir = x * d.x + y * d.y + n * d.z
        let hit = t.distance(p + n * 0.012, dir, reach)
        open += ease(0, 1, hit / reach)
      m.light[i].x = open / rays.float32

# Sun shadows

type Shadow* = object
  size*: int
  center*: Vec3
  half*, depth*: float32
  heights*: seq[float32]

proc sunAxes*(sun: Vec3): tuple[x, y: Vec3] =
  let x = normalize(cross(vec3(0, 1, 0), sun))
  (x, cross(sun, x))

proc castShadow*(sun, center: Vec3, half, depth: float32, size: int): Shadow =
  ## For each texel keep the caster closest to the sun, measured along the ray.
  result = Shadow(size: size, center: center, half: half, depth: depth, heights: newSeq[float32](size * size))
  for h in result.heights.mitems: h = -depth
  let (ax, ay) = sunAxes(sun)
  for m in meshes:
    if m.moving or not m.casts: continue
    for i in countup(0, m.indices.len - 3, 3):
      var p: array[3, Vec3]
      var uv: array[3, Vec2]
      for k in 0 .. 2:
        let d = m.points[m.indices[i + k]] - center
        p[k] = vec3((dot(d, ax) / half * 0.5 + 0.5) * size.float32,
          (dot(d, ay) / half * 0.5 + 0.5) * size.float32, dot(d, sun))
        uv[k] = m.uvs[m.indices[i + k]]
      let area = (p[1].x - p[0].x) * (p[2].y - p[0].y) - (p[2].x - p[0].x) * (p[1].y - p[0].y)
      if abs(area) < 1e-6: continue
      let x0 = max(0, floor(min(p[0].x, min(p[1].x, p[2].x))).int)
      let x1 = min(size - 1, ceil(max(p[0].x, max(p[1].x, p[2].x))).int)
      let y0 = max(0, floor(min(p[0].y, min(p[1].y, p[2].y))).int)
      let y1 = min(size - 1, ceil(max(p[0].y, max(p[1].y, p[2].y))).int)
      for y in y0 .. y1:
        for x in x0 .. x1:
          let q = vec2(x.float32 + 0.5, y.float32 + 0.5)
          let u = ((q.x - p[0].x) * (p[2].y - p[0].y) - (p[2].x - p[0].x) * (q.y - p[0].y)) / area
          let v = ((p[1].x - p[0].x) * (q.y - p[0].y) - (q.x - p[0].x) * (p[1].y - p[0].y)) / area
          if u < 0 or v < 0 or u + v > 1: continue
          if m.sheet != nil:
            let st = uv[0] + (uv[1] - uv[0]) * u + (uv[2] - uv[0]) * v
            let img = m.sheet.image
            if img[(st.x * img.width.float32).int, (st.y * img.height.float32).int].a < 128: continue
          let h = p[0].z + (p[1].z - p[0].z) * u + (p[2].z - p[0].z) * v
          let slot = addr result.heights[y * size + x]
          slot[] = max(slot[], h)

proc packed*(s: Shadow, i: int, keep: int): array[2, uint8] =
  let v = ((s.heights[i] / s.depth * 0.5 + 0.5).clamp(0, 1) * 65535).int and not (keep - 1)
  [(v shr 8).uint8, (v and 255).uint8]

proc writeWorld*(path: string) =
  let root = Node(name: "suncroft", visible: true, scale: vec3(1), rot: quat(0, 0, 0, 1), mat: mat4())
  var total = 0
  for m in meshes:
    if m.points.len == 0: continue
    total += m.points.len
    root.nodes.add Node(name: m.name, visible: true, scale: vec3(1), rot: quat(0, 0, 0, 1), mat: mat4(),
      mesh: gltf.Mesh(name: m.name, primitives: @[Primitive(points: m.points, normals: m.normals,
        uvs: m.uvs, uvs1: m.light, indices32: m.indices, mode: TrianglesMode,
        material: Material(name: m.name, baseColorFactor: color(1, 1, 1, 1), roughnessFactor: 0.9))]))
    echo m.name, " ", m.points.len, " vertices, ", m.indices.len div 3, " triangles"
  root.writeGLB(path)
  echo "total ", total, " vertices"
