## A curved, bevelled blade in grip space. The long axis is +Y.
import std/math, chroma, gltf, vmath

func bladeCenter*(t: float32): Vec3 =
  let tip = max(0'f, (t - 0.91) / 0.09)
  vec3(-0.037 * t*t - 0.012 * tip*tip, 0.121 + t*0.812, 0)

proc katana*(): Node =
  let mesh = Mesh(name: "Katana")
  proc surface(name: string, tint: Color, lit = true): Primitive =
    result = Primitive(mode: TrianglesMode, material: Material(
      name: name, baseColorFactor: tint, unlit: not lit, doubleSided: true))
    mesh.primitives.add result

  let
    edge = surface("Edge", color(1, 0.99, 0.9, 1), false)
    steel = surface("Steel", color(0.56, 0.79, 0.93, 1))
    spine = surface("Spine", color(0.12, 0.17, 0.26, 1))
    gold = surface("Brass", color(1, 0.66, 0.19, 1))
    ink = surface("Lacquer", color(0.115, 0.06, 0.10, 1))
    silk = surface("Braid", color(0.85, 0.14, 0.045, 1))

  proc quad(p: Primitive, a, b, c, d: Vec3) =
    let
      i = p.points.len.uint16
      n = normalize(cross(b - a, c - a))
    p.points.add [a, b, c, d]
    p.normals.add [n, n, n, n]
    p.indices16.add [i, i+1, i+2, i, i+2, i+3]

  proc section(t: float32, side: int): array[4, Vec3] =
    let
      tip = max(0'f, (t - 0.91) / 0.09)
      center = bladeCenter(t)
      w = 0.020'f * (1 - 0.22*t) * max(0.01'f, 1 - tip*tip)
      z = side.float32 * w
    [center + vec3(-w, 0, z*0.16), center + vec3(-w*0.56, 0, z*0.31),
     center + vec3(w*0.34, 0, z*0.23), center + vec3(w, 0, 0)]

  for i in 0 ..< 36:
    let t = i.float32/36
    for side in [-1, 1]:
      let
        a = section(t, side)
        b = section((i+1).float32/36, side)
      for j, p in [spine, steel, edge]:
        p.quad(a[j], a[j+1], b[j+1], b[j])
      if side == 1:
        spine.quad(a[0], b[0], section((i+1).float32/36, -1)[0], section(t, -1)[0])

  proc ring(p: Primitive, y, height, r: float32, twist = 0'f) =
    proc vertex(i: int, h, radius: float32): Vec3 =
      let angle = i.float32 * PI.float32 / 8
      vec3(cos(angle)*radius, y+h+twist*cos(angle*2), sin(angle)*radius)
    for i in 0 ..< 16:
      let
        a = vertex(i, 0, r)
        b = vertex(i+1, 0, r)
        c = vertex(i+1, height, r)
        d = vertex(i, height, r)
      p.quad(a, d, c, b)
      if twist == 0:
        p.quad(a, b, vertex(i+1, 0, 0.001), vertex(i, 0, 0.001))
        p.quad(d, vertex(i, height, 0.001), vertex(i+1, height, 0.001), c)

  ring(ink, -0.192, 0.287, 0.016)
  for i in 0 ..< 12:
    ring(if i mod 3 == 0: gold else: silk, -0.18 + i.float32*0.022, 0.011, 0.017, 0.005)
  ring(gold, -0.2, 0.018, 0.019)
  ring(gold, 0.076, 0.012, 0.02)
  ring(gold, 0.088, 0.009, 0.059)
  ring(ink, 0.086, 0.013, 0.052)
  ring(gold, 0.099, 0.032, 0.022)
  Node(name: "Katana", mesh: mesh, visible: true, scale: vec3(1),
    rot: quat(0, 0, 0, 1))
