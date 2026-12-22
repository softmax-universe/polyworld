# The farmhouse: brick and plaster kitchen, glass sunroom, and what fills them.

type Hole = tuple[a, b, lo, hi: float32]

proc wall(m: Mesh, a, b: Vec2, y0, y1, thick: float32, holes: openArray[Hole]) =
  ## A wall with rectangular openings, measured along its length from a.
  let long = length(b - a)
  at(place(a.x, 0, a.y, arctan2(-(b.y - a.y), b.x - a.x))):
    var cuts = @[0'f32, long]
    for h in holes: cuts.add [h.a, h.b]
    cuts.sort()
    for i in 1 ..< cuts.len:
      let (p, q) = (cuts[i - 1], cuts[i])
      if q - p < 0.01: continue
      var spans = @[(y0, y1)]
      for h in holes:
        if h.a <= p + 0.01 and h.b >= q - 0.01: spans = @[(y0, h.lo), (h.hi, y1)]
      for (lo, hi) in spans:
        if hi - lo > 0.01: m.box(vec3((p + q) / 2, (lo + hi) / 2, 0), vec3(q - p, hi - lo, thick))

proc window(a, b: Vec2, h: Hole, panes, rows: int) =
  at(place(a.x, 0, a.y, arctan2(-(b.y - a.y), b.x - a.x))):
    let (w, tall) = (h.b - h.a, h.hi - h.lo)
    let mid = vec3((h.a + h.b) / 2, (h.lo + h.hi) / 2, 0)
    for s in [-1'f32, 1]:
      wood.box(mid + vec3(s * w / 2, 0, 0), vec3(0.12, tall + 0.12, 0.4))
      if s > 0 or rows > 1: wood.box(mid + vec3(0, s * tall / 2, 0), vec3(w + 0.24, 0.12, 0.44))
    for i in 1 ..< panes: wood.box(mid + vec3((i.float32 / panes.float32 - 0.5) * w, 0, 0), vec3(0.05, tall, 0.06))
    for i in 1 ..< rows: wood.box(mid + vec3(0, (i.float32 / rows.float32 - 0.5) * tall, 0), vec3(w, 0.05, 0.06))

proc pitch(m, under: Mesh, x0, x1, z0, z1, y0, y1, sag: float32) =
  ## One slope of a roof, from the eave at z0 up to the ridge at z1.
  let run = length(vec2(z1 - z0, y1 - y0))
  let dir = if z0 > z1: 1'f32 else: -1'f32
  let up = normalize(vec3(0, abs(z1 - z0), dir * (y1 - y0)))
  let wide = abs(x1 - x0)
  proc spot(u, v: float32): Vec3 =
    vec3(mix(x0, x1, u), mix(y0, y1, v) - sag * sin(u * PI.float32) * (0.4 + 0.6 * v) +
      0.05 * sin(u * 17 + v * 5), mix(z0, z1, v))
  let nu = max(2, ceil(wide / 0.5).int)
  let nv = max(2, ceil(run / 0.5).int)
  let tile = m.tile
  m.patch(nu, nv, dir < 0, proc(u, v: float32): auto =
    (p: spot(u, v) + up * 0.12, n: up, uv: vec2(u * wide, -v * run) / tile))
  under.patch(nu, nv, dir > 0, proc(u, v: float32): auto =
    (p: spot(u, v) - up * 0.06, n: up * -1, uv: vec2(v * run, u * wide) / 1.5))
  for (a, b) in [(vec2(0, 0), vec2(1, 0)), (vec2(0, 0), vec2(0, 1)), (vec2(1, 0), vec2(1, 1))]:
    for i in 0 ..< 6:
      let (s, t) = (mix(a, b, i.float32 / 6), mix(a, b, (i.float32 + 1) / 6))
      wood.beam(spot(s.x, s.y) + up * 0.02, spot(t.x, t.y) + up * 0.02, 0.1, 0.24)

proc pane(a, b, c, d: Vec3) =
  ## Three painted glints suggest glass without hiding the view.
  let n = normalize(cross(b - a, d - a))
  for i in 0 .. 2:
    let p = a + (b - a) * (0.16 + 0.17 * i.float32) + (d - a) * (0.12 + 0.1 * i.float32) + n * 0.02
    let q = p + (b - a) * 0.3 + (d - a) * 0.4
    let side = (b - a) * (0.035 / (1 + i.float32))
    let base = hue(Linen).points.len.uint32
    for v in [p, p + side, q + side, q]: discard paint.vertex(v, n, vec2(0.5))
    paint.face(base, base + 1, base + 2); paint.face(base, base + 2, base + 3)
    paint.face(base, base + 2, base + 1); paint.face(base, base + 3, base + 2)

proc house() =
  # Foundation, floors and front steps
  stone.box(vec3((X0 + X1) / 2, Top - 0.35, (Z0 + Z1) / 2), vec3(X1 - X0 + 0.5, 1.3, Z1 - Z0 + 0.5))
  boards.quad(vec3(X0, Floor, Z1), vec3(XD, Floor, Z1), vec3(XD, Floor, Z0), vec3(X0, Floor, Z0))
  brick.quad(vec3(XD, Floor, Z1), vec3(X1, Floor, Z1), vec3(X1, Floor, Z0), vec3(XD, Floor, Z0))
  for (x, w) in [(-5.7'f32, 2.2'f32), (-11.2'f32, 1.7'f32)]:
    stone.box(vec3(x, Top + 0.05, Z1 + 0.65), vec3(w, 0.24, 0.9))
  # Kitchen walls: plaster outside, brick inside
  let
    north: seq[Hole] = @[(1.4'f32, 3.0'f32, Floor + 1.15'f32, Floor + 2.4'f32)]
    west: seq[Hole] = @[(4.6'f32, 6.6'f32, Floor + 1.0'f32, Floor + 2.35'f32)]
    door: Hole = (3.2'f32, 4.4'f32, Floor, Floor + 2.25'f32)
    south: seq[Hole] = @[door, (0.8'f32, 2.4'f32, Floor + 0.95'f32, Floor + 2.3'f32)]
  proc both(a, b, inward: Vec2, holes: seq[Hole]) =
    plaster.wall(a, b, Floor - 0.1, Eave, 0.16, holes)
    brick.wall(a + inward * 0.16, b + inward * 0.16, Floor, Eave, 0.16, holes)
    for h in holes:
      if h.lo > Floor + 0.1: window(a + inward * 0.08, b + inward * 0.08, h, 3, 2)
  both(vec2(X0, Z0), vec2(XD, Z0), vec2(0, 1), north)
  both(vec2(X0, Z0), vec2(X0, Z1), vec2(1, 0), west)
  both(vec2(X0, Z1), vec2(XD, Z1), vec2(0, -1), south)
  solid((X0 + X1) / 2, Z0, X1 - X0 + 0.3, 0.4)
  solid(X0, (Z0 + Z1) / 2, 0.4, Z1 - Z0 + 0.3)
  solid(-13.45, Z1, 3.0, 0.4); solid(-9.6, Z1, 1.8, 0.4)
  # Framing on the plaster
  for x in [X0, -12.4'f32, XD]:
    for z in [Z0 - 0.06'f32, Z1 + 0.06'f32]:
      wood.box(vec3(x, (Floor + Eave) / 2, z), vec3(0.24, Eave - Floor + 0.2, 0.2))
  for z in [Z0, -2'f32, Z1]: wood.box(vec3(X0 - 0.06, (Floor + Eave) / 2, z), vec3(0.2, Eave - Floor + 0.2, 0.24))
  for z in [Z0 - 0.07'f32, Z1 + 0.07'f32]: wood.box(vec3((X0 + XD) / 2, Eave, z), vec3(XD - X0 + 0.3, 0.24, 0.2))
  wood.box(vec3(X0 - 0.07, Eave, -2), vec3(0.2, 0.24, 8.2))
  wood.beam(vec3(X0 - 0.07, Floor + 0.1, -5.8), vec3(X0 - 0.07, Eave, -4.2), 0.14)
  window(vec2(X0, Z1 - 0.08), vec2(XD, Z1 - 0.08), door, 1, 1)
  at(place(-11.8, Floor, Z1 + 0.12, 1.9)):
    hue(Teal).box(vec3(0.58, 1.1, 0), vec3(1.12, 2.16, 0.07))
    hue(Copper).ball(vec3(1.0, 1.05, 0.06), vec3(0.04), 8)
  # Kitchen roof and gables
  const Mid = -2'f32
  const Ridge = Floor + 6.3'f32
  pitch(roof, wood, X0 - 0.7, XD + 0.35, Z1 + 0.95, Mid, Eave - 0.55, Ridge, 0.18)
  pitch(roof, wood, X0 - 0.7, XD + 0.35, Z0 - 0.95, Mid, Eave - 0.55, Ridge, 0.18)
  for (x, side, m) in [(X0, -1'f32, plaster), (X0 + 0.16, 1'f32, brick), (XD, 1'f32, plaster), (XD - 0.16, -1'f32, brick)]:
    let tile = m.tile
    m.patch(8, 10, side > 0, proc(u, v: float32): auto =
      let z = mix(Z0, Z1, u)
      let top = mix(Eave, Ridge - 0.05, 1 - abs(z - Mid) / 4.05)
      let p = vec3(x + side * 0.02, mix(Eave, top, v), z)
      (p: p, n: vec3(side, 0, 0), uv: vec2(z * -side, -p.y) / tile))
  wood.beam(vec3(X0 - 0.7, Ridge + 0.03, Mid), vec3(XD + 0.3, Ridge - 0.02, Mid), 0.26)
  # Solar honeycomb, raised off the sunny slope
  let along = normalize(vec3(0, Ridge - Eave + 0.55, Mid - Z1 - 0.95))
  let lift = normalize(vec3(0, abs(along.z), along.y))
  for (x0, x1) in [(-14.6'f32, -11.7'f32), (-11.4'f32, -9.3'f32)]:
    let a = vec3(x0, Eave + 0.25, Z1 - 0.15) + lift * 0.28
    let b = a + vec3(x1 - x0, 0, 0)
    solar.quad(a, b, b + along * 3.0, a + along * 3.0)
    for (p, q) in [(a, b), (a + along * 3, b + along * 3), (a, a + along * 3), (b, b + along * 3)]: wood.beam(p, q, 0.12)
  # Chimney over the hearth
  brick.box(vec3(-14.2, Floor + 4.4, -4.3), vec3(1.1, 5.4, 1.1))
  stone.box(vec3(-14.2, Floor + 7.15, -4.3), vec3(1.35, 0.2, 1.35))
  for s in [-1'f32, 1]: pot(-14.2 + s * 0.25, Floor + 7.25, -4.3, 0.17, 0.42)
  # Moss, tufts and ivy settle on the roof
  for i in 0 ..< 130:
    let v = rand(1'f32)
    let side = if rand(1.0) < 0.5: 1'f32 else: -1'f32
    let x = rand(X0 - 0.5 .. XD + 0.2)
    if side > 0 and x in -14.8'f32 .. -9.1'f32 and v in 0.15'f32 .. 0.85'f32: continue
    meadow.plant([0, 0, 9, 7, 2][rand(4)], vec3(x, mix(Eave - 0.5, Ridge, v), mix(4.95'f32, 0, v) * side + Mid), rand(0.25'f32 .. 0.55'f32), rand(3'f32), 2, vec3(0, 1, 0), 0.02)
  for i in 0 ..< 34:
    let x = mix(X0 - 0.6'f32, XD + 0.1, i.float32 / 33)
    for z in [Z1 + 1.0'f32, Z0 - 1.0'f32]:
      if rand(1.0) < 0.6 and x notin -12.2'f32 .. -10.2'f32:
        leaves.card(3, vec3(x, Eave - 0.38, z), rand(0.6'f32 .. 1.1'f32), 0, normalize(vec3(0, 0.6, if z > 0: 1 else: -1)), 0.03, true)
  for (x, z, h) in [(-14.9'f32, 2.14'f32, 2.9'f32), (-12.35'f32, 2.2'f32, 2.7'f32), (-8.7'f32, 2.25'f32, 3.1'f32)]:
    leaves.card(8, vec3(x, Floor - 0.2, z), h, 0, vec3(0, 0.4, 0.9), 0.02)
  leaves.card(8, vec3(X0 - 0.2, Floor - 0.2, 1.2), 3.1, PI / 2, vec3(-0.9, 0.4, 0), 0.02)

proc sunroom() =
  ## Timber and glass under a lower glazed roof.
  const Mid = -2'f32
  const Ridge = Floor + 4.9'f32
  const Rails = [(0.08'f32, 0.16'f32), (0.85'f32, 0.06'f32), (2.15'f32, 0.09'f32), (2.9'f32, 0.16'f32)]
  let posts = [XD, -7.1'f32, -6.4'f32, -5.0'f32, -4.3'f32, X1]
  for z in [Z0, Z1]:
    for i, x in posts:
      wood.box(vec3(x, (Floor + Eave) / 2, z), vec3(0.13, Eave - Floor, 0.13))
      if i == 0: continue
      let open = z == Z1 and i == 3
      let p = posts[i - 1]
      for (y, t) in Rails:
        if not open or y > 2: wood.box(vec3((p + x) / 2, Floor + y, z), vec3(x - p, t, 0.1))
      if open: continue
      if x - p > 1: wood.box(vec3((p + x) / 2, (Floor + Eave) / 2, z), vec3(0.05, Eave - Floor, 0.05))
      let (l, r) = if z == Z1: (p, x) else: (x, p)
      pane(vec3(l, Floor + 0.9, z), vec3(r, Floor + 0.9, z), vec3(r, Floor + 2.1, z), vec3(l, Floor + 2.1, z))
  for i in 0 .. 5:
    let z = mix(Z0, Z1, i.float32 / 5)
    let top = mix(Eave, Ridge, 1 - abs(z - Mid) / 4)
    wood.box(vec3(X1, (Floor + top) / 2, z), vec3(0.13, top - Floor, 0.13))
    if i < 5:
      for (y, t) in Rails: wood.box(vec3(X1, Floor + y, z + 0.8), vec3(0.1, t, 1.6))
      pane(vec3(X1, Floor + 0.9, z + 1.6), vec3(X1, Floor + 0.9, z), vec3(X1, Floor + 2.1, z), vec3(X1, Floor + 2.1, z + 1.6))
    let x = mix(XD, X1, i.float32 / 5)
    for s in [-1'f32, 1]: wood.beam(vec3(x, Eave - 0.15, Mid + s * 4.35), vec3(x, Ridge, Mid), 0.09, 0.14)
  for k in 0 .. 3:
    let t = k.float32 / 3
    for s in [-1'f32, 1]:
      let (y, z) = (mix(Eave - 0.13, Ridge, t) + 0.04, Mid + s * mix(4.33'f32, 0, t))
      wood.beam(vec3(XD, y, z), vec3(X1, y, z), 0.07)
  # Doors folded back against the posts
  for (x, yaw) in [(-6.4'f32, -1.95'f32), (-5.0'f32, -1.2'f32)]:
    at(place(x, Floor, Z1 + 0.05, yaw)):
      for y in [0.06'f32, 1.0, 2.08]: wood.beam(vec3(0.04, y, 0), vec3(0.68, y, 0), 0.07)
      for u in [0.04'f32, 0.68]: wood.beam(vec3(u, 0.02, 0), vec3(u, 2.1, 0), 0.07)
  solid(-7.5, Z1, 2.0, 0.3); solid(-3.95, Z1, 1.8, 0.3); solid(X1, -2, 0.3, 8.2)
  # Vines along the glass
  for i in 0 ..< 26:
    let s = if rand(1.0) < 0.6: 1'f32 else: -1'f32
    let t = rand(0.9'f32)
    leaves.card(3, vec3(rand(XD .. X1), mix(Eave - 0.05, Ridge, t), Mid + s * mix(4.2'f32, 0, t)), rand(0.5'f32 .. 1.0'f32), rand(-0.4'f32 .. 0.4'f32), vec3(0, 0.7, s * 0.7), 0.03, true)
  for z in [-5.2'f32, -3.6, -1.9, 0.1, 1.5]:
    leaves.card(3, vec3(X1 + 0.12, Eave + 0.1, z), rand(0.8'f32 .. 1.3'f32), PI / 2, vec3(0.8, 0.6, 0), 0.03, true)
  leaves.card(8, vec3(X1 + 0.1, Floor - 0.2, -5.6), 3.2, PI / 2, vec3(0.9, 0.4, 0), 0.02)
  leaves.card(8, vec3(X1 - 0.3, Floor - 0.2, Z1 + 0.14), 2.9, 0, vec3(0, 0.4, 0.9), 0.02)

proc hydroponics(x, z: float32) =
  ## A tall glass column of lettuces fed by the algae line.
  at(place(x, Floor, z)):
    hue(Copper).lathe([vec2(0.001, 0), vec2(0.42, 0), vec2(0.44, 0.1), vec2(0.38, 0.2), vec2(0.36, 0.24), vec2(0.001, 0.24)], 20)
    hue(Copper).lathe([vec2(0.001, 2.12), vec2(0.36, 2.12), vec2(0.4, 2.17), vec2(0.36, 2.26), vec2(0.2, 2.4), vec2(0.06, 2.46), vec2(0.001, 2.56)], 20)
    for i in 0 .. 5:
      let a = i.float32 * TAU.float32 / 6
      hue(Copper).beam(vec3(cos(a) * 0.36, 0.2, sin(a) * 0.36), vec3(cos(a) * 0.36, 2.14, sin(a) * 0.36), 0.018)
    for i in 0 .. 3:
      let y = 0.3 + i.float32 * 0.46
      at(place(0, y, 0)):
        hue(Cream).lathe([vec2(0.001, -0.03), vec2(0.33, -0.03), vec2(0.34, 0.02), vec2(0.001, 0.02)], 20)
      lit(Algae).ring(vec3(0, y, 0), 0.345, 0.012)
      for k in 0 .. 4:
        let a = k.float32 * 1.256 + i.float32
        greens.plant(0, vec3(cos(a) * 0.2, y + 0.02, sin(a) * 0.2), 0.27, a, 2)
  solid(x, z, 0.8, 0.8)

proc algae(path: openArray[Vec3]) =
  ## Living light in a glass pipe, held by copper collars.
  lit(Algae).tube(path, [0.055'f32], 10)
  for i, p in path:
    let d = normalize(path[min(i + 1, path.len - 1)] - path[max(i - 1, 0)])
    if i mod 2 == 0: hue(Copper).tube([p - d * 0.05, p + d * 0.05], [0.075'f32], 10)

proc kitchen() =
  # Counters along the north and west walls
  for (x, z, w, d) in [(-10.9'f32, -5.4'f32, 3.4'f32, 0.75'f32), (-14.35'f32, -0.4'f32, 0.75'f32, 3.2'f32)]:
    planks.box(vec3(x, Floor + 0.9, z), vec3(w + 0.1, 0.07, d + 0.08))
    hue(Teal).box(vec3(x, Floor + 0.45, z), if w > d: vec3(w, 0.84, d - 0.06) else: vec3(w - 0.06, 0.84, d))
    let drawers = (max(w, d) / 0.8).int
    for i in 0 ..< drawers:
      let s = (i.float32 + 0.5) / drawers.float32 - 0.5
      let front = if w > d: vec3(x + s * w, Floor, z + d / 2 - 0.02) else: vec3(x + w / 2 - 0.02, Floor, z + s * d)
      let size = if w > d: vec3(0.68, 0, 0.03) else: vec3(0.03, 0, 0.68)
      hue(Cream).box(front + vec3(0, 0.72, 0), size + vec3(0, 0.2, 0))
      hue(Cream).box(front + vec3(0, 0.34, 0), size + vec3(0, 0.44, 0))
      hue(Copper).ball(front + (if w > d: vec3(0, 0.72, 0.03) else: vec3(0.03, 0.72, 0)), vec3(0.025), 8)
    solid(x, z, w + 0.1, d + 0.1)
  # Hearth with a stove inside
  brick.box(vec3(-14.15, Floor + 1.0, -4.95), vec3(1.4, 2.0, 0.35))
  brick.box(vec3(-14.15, Floor + 1.0, -3.05), vec3(1.4, 2.0, 0.35))
  brick.box(vec3(-14.15, Floor + 2.25, -4.0), vec3(1.5, 0.7, 2.35))
  wood.box(vec3(-13.45, Floor + 1.93, -4.0), vec3(0.2, 0.16, 2.5))
  hue(Steel).box(vec3(-14.2, Floor + 0.5, -4.0), vec3(1.1, 1.0, 1.4))
  hue(Chocolate).box(vec3(-14.2, Floor + 1.03, -4.0), vec3(1.16, 0.06, 1.46))
  lit(Fire).box(vec3(-13.64, Floor + 0.5, -4.0), vec3(0.02, 0.4, 0.8))
  for i in 0 .. 4: hue(Steel).box(vec3(-13.62, Floor + 0.5, -4.4 + i.float32 * 0.2), vec3(0.03, 0.42, 0.03))
  for (z, r) in [(-4.35'f32, 0.17'f32), (-3.65'f32, 0.13'f32)]:
    for k in 0 .. 1: lit(Hologram).ring(vec3(-14.1, Floor + 1.09 + k.float32 * 0.05, z), r, 0.006)
  at(place(-14.1, Floor + 1.08, -4.35)):
    hue(Coral).lathe([vec2(0.001, 0), vec2(0.15, 0), vec2(0.165, 0.05), vec2(0.12, 0.17), vec2(0.05, 0.2), vec2(0.001, 0.22)], 18)
    hue(Chocolate).tube([vec3(0, 0.17, -0.11), vec3(0, 0.3, -0.08), vec3(0, 0.3, 0.08), vec3(0, 0.17, 0.11)], [0.014'f32], 6)
    hue(Coral).tube([vec3(0.1, 0.08, 0), vec3(0.2, 0.17, 0), vec3(0.23, 0.19, 0)], [0.03'f32, 0.018, 0.02], 8)
  solid(-14.2, -4, 1.7, 2.4)
  # Copper pans on a rail beside the window
  hue(Steel).beam(vec3(-11.9, Floor + 2.05, -5.6), vec3(-9.5, Floor + 2.05, -5.6), 0.025)
  for i in 0 .. 4:
    let r = 0.13 + 0.025 * (i mod 3).float32
    at(translate(vec3(-11.7 + i.float32 * 0.45, Floor + 1.75 - r, -5.6)) * rotateX(PI.float32 / 2)):
      hue(Copper).lathe([vec2(0.001, 0), vec2(r * 0.9, 0), vec2(r, 0.07), vec2(r * 0.95, 0.07), vec2(r * 0.86, 0.015), vec2(0.001, 0.015)], 20)
      hue(Copper).beam(vec3(0, 0.05, -r), vec3(0, 0.05, -r - 0.27), 0.025)
  # Shelves
  let front = vec3(0, 0.6, 0.8)
  planks.box(vec3(-10.9, Floor + 2.5, -5.62), vec3(3.4, 0.05, 0.4))
  for i in 0 .. 5:
    indoor.card([3, 9, 3, 6, 3, 1][i], vec3(-12.3 + i.float32 * 0.56, Floor + 2.525, -5.6), [0.24'f32, 0.36, 0.26, 0.5, 0.25, 0.4][i], 0, front)
  for (s, x, h) in [(0, -9.8'f32, 0.36'f32), (1, -10.7'f32, 0.5'f32), (6, -12.2'f32, 0.7'f32), (3, -11.4'f32, 0.27'f32)]:
    indoor.plant(s, vec3(x, Floor + 0.94, -5.35), h, 0.2, 2, front)
  for (s, z, h) in [(4, 0.9'f32, 0.75'f32), (0, 0.1'f32, 0.36'f32), (3, -0.6'f32, 0.28'f32), (9, -1.5'f32, 0.45'f32)]:
    indoor.plant(s, vec3(-14.4, Floor + 0.94, z), h, PI / 2 + 0.2, 2, vec3(0.6, 0.8, 0))
  hydroponics(-8.75, -5.2)
  algae([vec3(-8.75, Floor + 2.5, -5.2), vec3(-8.75, Floor + 2.95, -5.2), vec3(-8.95, Floor + 3.12, -5.4), vec3(-9.6, Floor + 3.15, -5.55), vec3(-10.6, Floor + 3.15, -5.55), vec3(-11.8, Floor + 3.15, -5.55), vec3(-13.0, Floor + 3.15, -5.5), vec3(-13.3, Floor + 3.0, -5.45), vec3(-13.35, Floor + 2.7, -5.4)])
  algae([vec3(-14.6, Floor + 2.75, -2.7), vec3(-14.6, Floor + 2.75, -1.8), vec3(-14.6, Floor + 2.7, -0.4), vec3(-14.6, Floor + 2.7, 0.8), vec3(-14.6, Floor + 2.5, 1.2), vec3(-14.6, Floor + 1.8, 1.3), vec3(-14.6, Floor + 0.95, 1.3)])
  # Long table, laid with a smaller spread
  at(place(-11.3, Floor, -1.9)):
    table(3.4, 1.15, 0.78)
    at(place(0, 0.784, 0)):
      runner.box(vec3(0, 0.002, 0), vec3(0.62, 0.006, 1.2))
      for s in [-1'f32, 1]: runner.box(vec3(0, -0.15, s * 0.6), vec3(0.62, 0.3, 0.012))
      indoor.plant(2, vec3(0, 0, -0.1), 0.62, 0.2, 3)
      bowl(-0.62, 0.05, 0.2, Teal); heap(-0.62, 0.05, 0.16, 0.055, 0.06, [Peach, Lemon, Tomato])
      bowl(0.55, -0.2, 0.17, Cream); heap(0.55, -0.2, 0.13, 0.05, 0.05, [Lemon, Leaf])
      loaf(0.75, 0.25, 0.4, 0.42); pumpkin(-1.2, -0.25, 0.17); pumpkin(-1.05, 0.2, 0.11)
      bottle(-0.33, 0.3, Linen); glass(0.35, 0.3, 0.042, 0.12, Pumpkin); glass(1.2, -0.05, 0.042, 0.12, Lemon)
      salad(3, 1.35, -0.3, 0.32); plate(1.25, 0.32, 0.15); wedge(1.2, 0.32, 0.5, 0.14, 0.08, Chocolate, Linen)
  solid(-11.3, -1.9, 3.5, 1.2)
  for (x, yaw) in [(-12.3'f32, 0'f32), (-11.3'f32, 0.2'f32), (-10.3'f32, -0.1'f32)]: chair(x, -2.85, Floor, yaw)
  at(place(-11.3, Floor, -0.95)): bench(2.6)
  solid(-11.3, -0.95, 2.6, 0.4)

proc parlour() =
  # Seed library: an arched cabinet of labelled jars
  at(place(-6.9, Floor, -5.62)):
    wood.box(vec3(0, 1.1, -0.17), vec3(1.7, 2.2, 0.05))
    for s in [-1'f32, 1]: wood.box(vec3(s * 0.85, 1.1, 0), vec3(0.07, 2.2, 0.4))
    for i in 0 .. 5: wood.box(vec3(0, 0.08 + i.float32 * 0.42, 0), vec3(1.7, 0.05, 0.4))
    var arch: seq[Vec3]
    for i in 0 .. 12:
      let a = i.float32 / 12 * PI.float32
      arch.add vec3(-cos(a) * 0.86, 2.2 + sin(a) * 0.4, 0.05)
    hue(Copper).tube(arch, [0.03'f32], 6)
    for row in 0 .. 4:
      for k in 0 .. 7:
        at(place((k.float32 - 3.5) * 0.2, 0.105 + row.float32 * 0.42, 0.02)):
          hue([Lemon, Leaf, Chocolate, Pumpkin, Bread, Aubergine, Tomato, Cream][(k * 3 + row * 5) mod 8]).lathe([vec2(0.001, 0), vec2(0.065, 0), vec2(0.068, 0.17), vec2(0.045, 0.2)], 10)
          hue(Copper).lathe([vec2(0.05, 0.2), vec2(0.05, 0.24), vec2(0.001, 0.245)], 10)
  solid(-6.9, -5.6, 1.9, 0.6)
  rug.quad(vec3(-7.4, Floor + 0.015, 0.9), vec3(-4.4, Floor + 0.015, 0.9), vec3(-4.4, Floor + 0.015, -1.9), vec3(-7.4, Floor + 0.015, -1.9))
  at(place(-4.5, Floor, -3.5)):
    hue(Cream).lathe([vec2(0.001, 0.72), vec2(0.6, 0.72), vec2(0.63, 0.74), vec2(0.6, 0.765), vec2(0.001, 0.765)], 28)
    hue(Steel).lathe([vec2(0.26, 0), vec2(0.05, 0.05), vec2(0.03, 0.36), vec2(0.05, 0.7), vec2(0.2, 0.72)], 12)
    at(place(0, 0.766, 0)):
      indoor.plant(2, vec3(0), 0.6, 0.4, 3)
      plate(0.3, 0.22, 0.13, Teal); wedge(0.28, 0.2, 1, 0.12, 0.07, Bread, Coral); glass(-0.3, 0.2, 0.04, 0.11, Lemon)
  solid(-4.5, -3.5, 1.2, 1.2)
  chair(-5.5, -3.4, Floor, PI / 2 - 0.2); chair(-4.4, -2.5, Floor, PI - 0.1)
  for (s, x, z, h) in [(5, -3.6'f32, 1.3'f32, 1.7'f32), (4, -3.6'f32, 0.3'f32, 1.0'f32), (8, -3.6'f32, -0.9'f32, 1.4'f32), (4, -3.55'f32, -5.3'f32, 1.3'f32), (5, -5.2'f32, -5.4'f32, 1.9'f32),
      (4, -7.45'f32, 1.5'f32, 1.1'f32), (8, -8.2'f32, 1.5'f32, 1.5'f32), (7, -8.3'f32, -3.7'f32, 0.55'f32), (6, -6.85'f32, 1.55'f32, 0.6'f32), (4, -13.9'f32, 1.4'f32, 1.1'f32)]:
    indoor.plant(s, vec3(x, Floor, z), h, rand(3'f32), 3, vec3(0, 1, 0), 0.01)
    solid(x, z, 0.5, 0.5)
  # Beams, crowded with things drying
  var rails: seq[tuple[a, b: Vec3]]
  for x in [-13.9'f32, -12.3, -10.6, XD]:
    wood.beam(vec3(x, Eave - 0.02, Z0), vec3(x, Eave - 0.02, Z1), 0.2, 0.24)
    rails.add (vec3(x, Eave - 0.12, Z0 + 0.6), vec3(x, Eave - 0.12, Z1 - 0.4))
  for z in [-4.4'f32, 0.4'f32]:
    wood.beam(vec3(X0, Eave + 0.16, z), vec3(XD, Eave + 0.16, z), 0.14)
    rails.add (vec3(X0 + 0.6, Eave + 0.1, z), vec3(XD - 0.3, Eave + 0.1, z))
  for x in [-6.9'f32, -4.6'f32]:
    wood.beam(vec3(x, Eave + 0.04, Z0), vec3(x, Eave + 0.04, Z1), 0.12, 0.16)
    rails.add (vec3(x, Eave, Z0 + 0.5), vec3(x, Eave, Z1 - 0.5))
  wood.beam(vec3(XD, Floor, -2), vec3(XD, Eave, -2), 0.24)
  solid(XD, -2, 0.3, 0.3)
  for r in rails:
    let count = (length(r.b - r.a) / 0.36).int
    for i in 0 ..< count:
      let p = mix(r.a, r.b, (i.float32 + rand(0.7'f32)) / count.float32)
      hanging.plant(rand(11), p, rand(0.5'f32 .. 0.88'f32), rand(3'f32), 2, normalize(vec3(0.1, 0.8, 0.5)), 0.012, true)
