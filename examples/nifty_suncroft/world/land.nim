# Terrain, paths, fields, and the painted meshes everything else adds to.

const
  Game = "examples/nifty_suncroft/game"
  Top = 9'f32                     # Height of the garden on the hilltop.
  Floor = Top + 0.32              # House floor.
  X0 = -15'f32                    # West wall, kitchen edge and east glass.
  XD = -8.6'f32
  X1 = -3'f32
  Z0 = -6'f32
  Z1 = 2'f32
  Eave = Floor + 2.9'f32
  Oak = vec2(7.4, 3.6)             # The old tree, sunward of the feast it shades.
  Feast = vec2(10.4, -3.2)

let sun = normalize(vec3(-0.53, 0.70, 0.49))

randomize(20)

proc hash(x, y: int): float32 =
  var h = (x * 374761393 + y * 668265263) and 0x7fffffff
  h = ((h xor (h shr 13)) * 1274126177) and 0x7fffffff
  ((h xor (h shr 16)) and 0xffff).float32 / 65535

proc noise(x, y: float32): float32 =
  let (i, j) = (floor(x).int, floor(y).int)
  let (u, v) = (ease(0, 1, x - floor(x)), ease(0, 1, y - floor(y)))
  mix(mix(hash(i, j), hash(i + 1, j), u), mix(hash(i, j + 1), hash(i + 1, j + 1), u), v)

proc fbm(x, y: float32): float32 =
  noise(x, y) * 0.6 + noise(x * 2.1 + 7, y * 2.1) * 0.28 + noise(x * 4.3, y * 4.3 + 3) * 0.12

type Trail = seq[Vec2]

proc trail(points: varargs[Vec2]): Trail =
  ## Catmull-Rom through the control points.
  for i in 0 ..< points.len - 1:
    let (a, b, c, d) = (points[max(0, i - 1)], points[i], points[i + 1], points[min(points.len - 1, i + 2)])
    for k in 0 ..< 10:
      let t = k.float32 / 10
      result.add (b * 2 + (c - a) * t + (a * 2 - b * 5 + c * 4 - d) * t * t + (b * 3 - a - c * 3 + d) * t * t * t) * 0.5
  result.add points[^1]

proc gap(line: Trail, p: Vec2): float32 =
  result = 1e9
  for i in 1 ..< line.len:
    let (a, b) = (line[i - 1], line[i])
    let d = b - a
    result = min(result, length(p - a - d * clamp(dot(p - a, d) / max(1e-6, dot(d, d)), 0, 1)))

let
  paths = [
    trail(vec2(-5.7, 2.6), vec2(-4.2, 5.4), vec2(-1.6, 9), vec2(1.2, 14), vec2(4, 21), vec2(8, 30), vec2(9, 42), vec2(19, 56), vec2(34, 70), vec2(60, 96)),
    trail(vec2(-1.6, 9), vec2(1.4, 6.4), vec2(3, 2.4), vec2(4.6, -1.2), vec2(7, -1.6)),
    trail(vec2(-11.2, 2.6), vec2(-9.5, 4.6), vec2(-4.2, 5.4)),
    trail(vec2(9, 42), vec2(-12, 48), vec2(-38, 46), vec2(-70, 60), vec2(-130, 62)),
    trail(vec2(34, 70), vec2(48, 40), vec2(43, 0), vec2(34, -46), vec2(20, -110), vec2(34, -220), vec2(10, -400), vec2(0, -560)),
    trail(vec2(34, -46), vec2(0, -58), vec2(-34, -52), vec2(-80, -80), vec2(-190, -120)),
    trail(vec2(-34, -52), vec2(-38, -26), vec2(-46, -17), vec2(-70, -16), vec2(-100, -18), vec2(-150, -8)),
    trail(vec2(-46, -17), vec2(-41, 4), vec2(-42, 26), vec2(-38, 46))]
  stream = trail(vec2(-420, -40), vec2(-240, -20), vec2(-120, -30), vec2(-66, -92), vec2(-10, -128), vec2(60, -150), vec2(140, -140), vec2(260, -200), vec2(330, -330), vec2(240, -480), vec2(80, -600))

proc pathGap(p: Vec2): float32 =
  result = 1e9
  for line in paths: result = min(result, line.gap(p))

proc land(x, z: float32): float32 =
  let p = vec2(x, z)
  let r = length((p - vec2(-1, 3)) * vec2(1, 1.06)) + (fbm(x / 14, z / 14) - 0.5) * 7
  result = Top * (1 - ease(23, 58, r))
  result += (fbm(x / 60 + 9, z / 60) - 0.5) * 9 * ease(24, 80, r)
  result -= 13 * ease(50, 330, -z)
  let far = length(p)
  # Keep a broad level valley open toward the city.
  let valley = ease(620, 330, abs(x - 40)) * ease(100, 0, z) * ease(1250, 1000, far)
  result += (fbm(x / 260, z / 260 + 5) - 0.32) * 95 * ease(260, 900, far) * (1 - 0.95 * valley)
  result += 170 * ease(1050, 1500, far) * fbm(x / 190 + 3, z / 190)
  result -= 1.6 * ease(9, 3, stream.gap(p))

proc slope(x, z: float32): Vec3 =
  let e = max(0.35'f32, length(vec2(x, z)) * 0.01)
  normalize(vec3(land(x - e, z) - land(x + e, z), 2 * e, land(x, z - e) - land(x, z + e)))

type Field = object
  id: int
  edge: float32

proc field(p: Vec2): Field =
  ## A patchwork of broad, skewed fields separated by hedgerows.
  let q = vec2(p.x * 0.93 + p.y * 0.36, p.y * 0.93 - p.x * 0.36) +
    vec2(fbm(p.x / 80, p.y / 80), fbm(p.x / 80 + 40, p.y / 80)) * 46
  let row = floor(q.y / 76)
  let u = q.x / 124 + row * 0.37
  let (fx, fy) = (abs(u - floor(u) - 0.5) * 2, abs(q.y / 76 - row - 0.5) * 2)
  Field(id: (hash(floor(u).int + 50, row.int + 90) * 997).int, edge: min((1 - fx) * 62, (1 - fy) * 38))

proc inWheat(p: Vec2): bool =
  (p.x in 50'f32 .. 128'f32 and p.y in -66'f32 .. 30'f32 or p.x in -100'f32 .. -50'f32 and p.y in -44'f32 .. -19'f32) and pathGap(p) > 1.6
proc inOrchard(p: Vec2): bool = p.x in -92'f32 .. -44'f32 and p.y in -14'f32 .. 38'f32
proc inHouse(p: Vec2, room = 0'f32): bool =
  p.x in X0 - room .. X1 + room and p.y in Z0 - room .. Z1 + room

proc sheet(name: string, columns, rows: int): Sheet =
  loadSheet(Game & "/" & name & ".png", columns, rows)

let
  brick = newMesh("brick", 1.7)
  plaster = newMesh("plaster", 2.6)
  wood = newMesh("wood", 1.5, grain = true)
  planks = newMesh("planks", 1.5, grain = true)
  boards = newMesh("floor", 2.2)
  roof = newMesh("roof", 2.6)
  solar = newMesh("solar", 2.1)
  stone = newMesh("stone", 1.9)
  bark = newMesh("bark", 2.2)
  soil = newMesh("soil", 1.8)
  runner = newMesh("runner", 0.9)
  rug = newMesh("rug", 0)
  paint = newMesh("paint", cell = 3, step = 0.8)
  glow = newMesh("glow", casts = false)
  ground = newMesh("ground", casts = false)
  hanging = newMesh("hanging", sheet = sheet("hanging", 6, 2))
  indoor = newMesh("indoor", sheet = sheet("indoor", 5, 2))
  leaves = newMesh("leaves", sheet = sheet("foliage", 3, 3))
  meadow = newMesh("meadow", sheet = sheet("meadow", 5, 2), casts = false)
  crops = newMesh("crops", sheet = sheet("crops", 5, 2))
  greens = newMesh("greens", sheet = sheet("greens", 5, 2))
  city = newMesh("city", sheet = sheet("city", 4, 2), casts = false)

type
  Swatch = enum
    Pumpkin, Tomato, Bread, Cream, Teal, Copper, Melon, Lemon,
    Leaf, Aubergine, Peach, Chocolate, Steel, Coral, Indigo, Linen
  Light = enum
    Algae, Hologram, Lamp, Fire
  Solid = object
    center, half: Vec2
    yaw: float32

proc hue(s: Swatch): Mesh =
  paint.cell = s.int
  paint

proc lit(l: Light): Mesh =
  ## The glow shader reads its colour from the texture coordinate.
  glow.cell = l.int
  glow

var solids: seq[Solid]
proc solid(x, z, w, d: float32, yaw = 0'f32) =
  ## Block walking through an oriented footprint in the current pose.
  let p = pose * vec3(x, 0, z)
  solids.add Solid(center: vec2(p.x, p.z), half: vec2(w, d) / 2, yaw: yaw)

proc level(x, z: float32): float32 =
  ## Ground height under a point of the current pose.
  let p = pose * vec3(x, 0, z)
  land(p.x, p.z)
