# Furniture, tableware and food. Each piece sits on y = 0 of the current pose.

proc pot(x, y, z, r, h: float32, s = Copper) =
  at(place(x, y, z)):
    hue(s).lathe([vec2(0, 0), vec2(r * 0.7, 0), vec2(r * 0.95, h * 0.8), vec2(r * 1.08, h * 0.82), vec2(r * 1.08, h), vec2(r * 0.9, h), vec2(r * 0.86, h * 0.85), vec2(0, h * 0.85)], 16)

proc stool(x, z, y: float32, yaw = 0'f32) =
  at(place(x, y, z, yaw)):
    wood.lathe([vec2(0, 0.40), vec2(0.22, 0.40), vec2(0.23, 0.44), vec2(0.22, 0.48), vec2(0, 0.48)], 16)
    for i in 0 .. 3:
      let a = i.float32 * PI.float32 / 2 + 0.4
      wood.beam(vec3(cos(a) * 0.21, 0, sin(a) * 0.21), vec3(cos(a) * 0.13, 0.42, sin(a) * 0.13), 0.05)
  solid(x, z, 0.4, 0.4)

proc chair(x, z, y, yaw: float32) =
  ## The backrest is on the local -Z side.
  at(place(x, y, z, yaw)):
    planks.box(vec3(0, 0.45, 0), vec3(0.46, 0.05, 0.44))
    for (sx, sz) in [(-1'f32, -1'f32), (1'f32, -1'f32), (-1'f32, 1'f32), (1'f32, 1'f32)]:
      wood.beam(vec3(sx * 0.21, 0, sz * 0.2), vec3(sx * 0.19, 0.44, sz * 0.17), 0.05)
    for i in 0 .. 4:
      let s = (i.float32 - 2) / 2
      wood.beam(vec3(s * 0.18, 0.46, -0.19), vec3(s * 0.22, 1.02 + 0.06 * (1 - s * s), -0.29), if i in 1 .. 3: 0.025 else: 0.045)
    wood.tube([vec3(-0.24, 1.0, -0.285), vec3(-0.1, 1.07, -0.3), vec3(0.1, 1.07, -0.3), vec3(0.24, 1.0, -0.285)], [0.032'f32], 6)
  solid(x, z, 0.5, 0.5, yaw)

proc globe(s: Swatch, x, z, r: float32, y = 0'f32, squash = 0.92'f32, stem = true) =
  hue(s).ball(vec3(x, y + r * squash, z), vec3(r, r * squash, r), 12)
  if stem: hue(Leaf).beam(vec3(x, y + r * squash * 1.9, z), vec3(x + r * 0.15, y + r * squash * 2.25, z), r * 0.14)

proc pumpkin(x, z, r: float32, y = 0'f32) =
  hue(Pumpkin).ball(vec3(x, y + r * 0.72, z), vec3(r, r * 0.74, r), 40, 10, 0.16)
  hue(Leaf).tube([vec3(x, y + r * 1.32, z), vec3(x + r * 0.05, y + r * 1.6, z), vec3(x + r * 0.22, y + r * 1.78, z + r * 0.08)], [r * 0.13, r * 0.09, r * 0.1], 6)

proc plate(x, z, r: float32, s = Cream) =
  at(place(x, 0, z)):
    hue(s).lathe([vec2(0.001, 0), vec2(r * 0.6, 0), vec2(r, 0.025), vec2(r, 0.032), vec2(r * 0.62, 0.012), vec2(0.001, 0.012)], 24)

proc bowl(x, z, r: float32, s = Cream, deep = 0.55'f32) =
  let h = r * deep
  at(place(x, 0, z)):
    hue(s).lathe([vec2(0.001, 0), vec2(r * 0.42, 0), vec2(r * 0.78, h * 0.35), vec2(r, h), vec2(r * 0.95, h), vec2(r * 0.72, h * 0.42), vec2(0.001, h * 0.3)], 24)

proc pour(x, z, r, level: float32, s: Swatch) =
  at(place(x, level, z)):
    hue(s).lathe([vec2(r, 0), vec2(r * 0.6, 0.004), vec2(0.001, 0.006)], 20)

proc heap(x, z, r, size, y: float32, kinds: openArray[Swatch], layers = 3) =
  for layer in 0 ..< layers:
    let ring = r * (1 - layer.float32 / layers.float32) - size * 0.4
    let count = max(1, (TAU.float32 * max(ring, 0) / (size * 1.95)).int)
    for i in 0 ..< count:
      let a = i.float32 / count.float32 * TAU.float32 + layer.float32
      let d = if count == 1: 0'f32 else: max(ring, 0)
      globe(kinds[rand(kinds.high)], x + cos(a) * d, z + sin(a) * d, size * rand(0.9'f32 .. 1.1'f32), y + layer.float32 * size * 1.25, stem = size > 0.03)

proc glass(x, z, r, h: float32, s: Swatch, level = 0.7'f32) =
  at(place(x, 0, z)):
    hue(s).lathe([vec2(0.001, 0.008), vec2(r * 0.78, 0.008), vec2(r * 0.94, h * level), vec2(0.001, h * level)], 14)
    hue(Linen).lathe([vec2(r * 0.96, h * level), vec2(r, h), vec2(r * 0.94, h), vec2(r * 0.9, h * level)], 14)

proc loaf(x, z, yaw, long: float32) =
  at(place(x, 0, z, yaw)):
    hue(Bread).ball(vec3(0, 0.075, 0), vec3(long / 2, 0.085, 0.1), 18)
    for i in 0 .. 3:
      at(place((i.float32 - 1.5) * long * 0.2, 0.15, 0, 0.7)):
        hue(Linen).ball(vec3(0), vec3(0.07, 0.013, 0.014), 8)

proc wedge(x, z, yaw, r, h: float32, body, cream: Swatch) =
  ## A slice of layered cake or pie.
  at(place(x, 0.014, z, yaw)):
    for layer in 0 .. 2:
      let lo = h * layer.float32 / 3
      let hi = h * (layer.float32 + 0.7) / 3
      for (y0, y1, s) in [(lo, hi, body), (hi, h * (layer.float32 + 1) / 3, cream)]:
        let m = hue(s)
        let a = [vec3(0, y0, 0), vec3(r, y0, -r * 0.3), vec3(r, y0, r * 0.3)]
        let up = vec3(0, y1 - y0, 0)
        m.quad(a[1], a[0], a[0] + up, a[1] + up)
        m.quad(a[0], a[2], a[2] + up, a[0] + up)
        m.quad(a[2], a[1], a[1] + up, a[2] + up)
        m.quad(a[0] + up, a[2] + up, a[1] + up, a[0] + up + vec3(0.001, 0, -0.001))
    globe(Tomato, r * 0.72, 0, 0.018, h)

proc salad(sprite: int, x, z, h: float32, y = 0'f32, planes = 3) =
  greens.plant(sprite, vec3(x, y, z), h, rand(3'f32), planes, normalize(vec3(-0.3, 1, 0.4)))

proc corn(x, z, yaw: float32, y = 0'f32) =
  at(place(x, y + 0.035, z, yaw)):
    hue(Lemon).ball(vec3(0), vec3(0.13, 0.034, 0.034), 12)
    for s in [-1'f32, 1]:
      hue(Leaf).ball(vec3(-0.09, -0.008, s * 0.022), vec3(0.11, 0.02, 0.024), 10)

proc melon(x, z: float32) =
  ## Crescents standing on a long ceramic tray.
  hue(Linen).box(vec3(x, 0.015, z), vec3(0.3, 0.03, 0.56))
  for s in [-1'f32, 1]:
    hue(Linen).box(vec3(x + s * 0.145, 0.03, z), vec3(0.02, 0.045, 0.56))
    hue(Linen).box(vec3(x, 0.03, z + s * 0.27), vec3(0.3, 0.045, 0.02))
  for i in 0 .. 4:
    let dz = (i.float32 - 2) * 0.1
    var line, rind: seq[Vec3]
    var fat, thin: seq[float32]
    for k in 0 .. 8:
      let a = (k.float32 / 8 - 0.5) * 2.1
      line.add vec3(x + sin(a) * 0.12, 0.145 - cos(a) * 0.075, z + dz)
      rind.add vec3(x + sin(a) * 0.128, 0.133 - cos(a) * 0.092, z + dz)
      let taper = cos(a / 2.1 * PI.float32)
      fat.add 0.008 + 0.03 * taper
      thin.add 0.006 + 0.027 * taper
    hue(Melon).tube(line, fat, 8)
    hue(Leaf).tube(rind, thin, 8)

proc ring(m: Mesh, c: Vec3, r, thick: float32) =
  var line: seq[Vec3]
  for k in 0 .. 32:
    let a = k.float32 / 32 * TAU.float32
    line.add c + vec3(cos(a) * r, 0, sin(a) * r)
  m.tube(line, [thick], 5)

proc soupPot(x, z: float32) =
  ## The pot reports its own heat with rings of light and a level gauge.
  at(place(x, 0, z)):
    hue(Steel).lathe([vec2(0.001, 0), vec2(0.235, 0), vec2(0.25, 0.02), vec2(0.25, 0.25), vec2(0.262, 0.262), vec2(0.24, 0.262), vec2(0.236, 0.2), vec2(0.236, 0.19)], 28)
    pour(0, 0, 0.237, 0.205, Pumpkin)
    for s in [-1'f32, 1]:
      hue(Chocolate).tube([vec3(s * 0.25, 0.2, -0.06), vec3(s * 0.31, 0.205, -0.03), vec3(s * 0.31, 0.205, 0.03), vec3(s * 0.25, 0.2, 0.06)], [0.013'f32], 6)
    for i in 0 .. 4:
      let a = i.float32 * 1.3
      hue(Leaf).ball(vec3(cos(a) * 0.12, 0.212, sin(a) * 0.1), vec3(0.02, 0.003, 0.012), 6)
    for i in 0 .. 1: lit(Hologram).ring(vec3(0, 0.035 + 0.035 * i.float32, 0), 0.29 + 0.025 * i.float32, 0.0035)
    for i in 0 .. 6:
      let wide = if i mod 3 == 0: 0.05'f32 else: 0.026'f32
      lit(Hologram).box(vec3(0.1 + wide / 2, 0.06 + i.float32 * 0.026, 0.262), vec3(wide, 0.004, 0.003))
    lit(Hologram).box(vec3(0.1, 0.138, 0.262), vec3(0.004, 0.17, 0.003))

proc carafe(x, z: float32) =
  at(place(x, 0, z)):
    hue(Teal).lathe([vec2(0.001, 0), vec2(0.075, 0), vec2(0.095, 0.045), vec2(0.07, 0.12), vec2(0.03, 0.18), vec2(0.028, 0.23), vec2(0.045, 0.27), vec2(0.04, 0.27), vec2(0.022, 0.23), vec2(0.001, 0.2)], 18)
    lit(Hologram).ring(vec3(0, 0.046, 0), 0.098, 0.003)
    greens.plant(8, vec3(0, 0.2, 0), 0.2, 0.4, 2)

proc bottle(x, z: float32, s: Swatch) =
  at(place(x, 0, z, 0.3)):
    hue(s).box(vec3(0, 0.12, 0), vec3(0.105, 0.24, 0.105))
    hue(Linen).lathe([vec2(0.074, 0.24), vec2(0.03, 0.285), vec2(0.03, 0.315), vec2(0.036, 0.316), vec2(0.036, 0.345), vec2(0.001, 0.347)], 12)

proc cutlery(x, z: float32) =
  glass(x, z, 0.05, 0.13, Linen, 0.9)
  for i in 0 .. 4:
    let a = i.float32 * 1.26
    let tip = vec3(x + cos(a) * 0.055, 0.24, z + sin(a) * 0.055)
    hue(Steel).beam(vec3(x + cos(a) * 0.012, 0.03, z + sin(a) * 0.012), tip, 0.009)
    hue(Steel).ball(tip, vec3(0.019, 0.03, 0.008), 8)

proc table(long, wide, high: float32) =
  for i in 0 ..< 5:
    planks.box(vec3(0, high - 0.03, (i.float32 - 2) * wide / 5), vec3(long + rand(-0.05'f32 .. 0.05'f32), 0.06, wide / 5 - 0.012))
  for sx in [-1'f32, 1]:
    wood.box(vec3(sx * long * 0.38, high - 0.1, 0), vec3(0.12, 0.08, wide * 0.86))
    for sz in [-1'f32, 1]:
      wood.beam(vec3(sx * long * 0.42, 0, sz * wide * 0.42), vec3(sx * long * 0.38, high - 0.06, sz * wide * 0.32), 0.11)
  wood.box(vec3(0, 0.3, 0), vec3(long * 0.78, 0.07, 0.09))

proc bench(long: float32) =
  planks.box(vec3(0, 0.44, 0), vec3(long, 0.06, 0.36))
  for sx in [-1'f32, 1]:
    for sz in [-1'f32, 1]:
      wood.beam(vec3(sx * long * 0.42, 0, sz * 0.17), vec3(sx * long * 0.38, 0.42, sz * 0.11), 0.07)

proc crate(x, z, yaw: float32) =
  at(place(x, 0, z, yaw)):
    planks.box(vec3(0, 0.03, 0), vec3(0.9, 0.05, 0.6))
    for i in 0 .. 1:
      for s in [-1'f32, 1]:
        planks.box(vec3(0, 0.14 + i.float32 * 0.17, s * 0.3), vec3(0.94, 0.14, 0.03))
        planks.box(vec3(s * 0.45, 0.14 + i.float32 * 0.17, 0), vec3(0.03, 0.14, 0.6))
    for i in 0 .. 5:
      for j in 0 .. 3:
        globe([Tomato, Tomato, Pumpkin, Lemon][rand(3)], (i.float32 - 2.5) * 0.14, (j.float32 - 1.5) * 0.14, 0.075, 0.24 + rand(0.06'f32))

proc basket(x, z, r, h: float32) =
  at(place(x, 0, z)):
    hue(Bread).lathe([vec2(0.001, 0), vec2(r * 0.8, 0), vec2(r, h), vec2(r * 1.05, h * 1.04), vec2(r * 0.94, h * 1.02), vec2(r * 0.9, h * 0.75), vec2(0.001, h * 0.7)], 20, 20, 0.06)

proc crowd(first: array[3, int], wide, deep: float32) =
  ## Fill whatever table is still bare. Note the vertices of everything laid
  ## since `first`, then drop in dishes from large to small where they fit.
  var taken: seq[Vec2]
  let back = pose.inverse
  for i, m in [paint, greens, indoor]:
    for k in first[i] ..< m.points.len:
      let p = back * m.points[k]
      if p.y in -0.02'f32 .. 0.3'f32 and abs(p.x) < wide and abs(p.z) < deep: taken.add vec2(p.x, p.z)
  proc free(p: Vec2, r: float32): bool =
    for q in taken:
      if abs(q.x - p.x) < r and abs(q.y - p.y) < r and length(q - p) < r: return false
    abs(p.x) < wide - r * 0.7 and abs(p.y) < deep - r * 0.7
  var index = 0
  for r in [0.17'f32, 0.135, 0.1, 0.07, 0.05]:
    for attempt in 0 ..< 900:
      let p = vec2(rand(-wide .. wide), rand(-deep .. deep))
      if not free(p, r): continue
      for k in 0 .. 40:
        let a = k.float32 * 2.4
        taken.add p + vec2(cos(a), sin(a)) * r * sqrt(k.float32 / 40) * 0.96
      let kind = index mod 6
      inc index
      if r > 0.15:
        case kind
        of 0, 3: bowl(p.x, p.y, r * 0.95, [Teal, Cream, Coral][index mod 3]); heap(p.x, p.y, r * 0.8, 0.045, r * 0.2, [[Tomato, Peach], [Lemon, Leaf], [Peach, Pumpkin]][index mod 3], 3)
        of 1, 4: salad(0, p.x, p.y, r * 1.7, 0, 4)
        of 2: plate(p.x, p.y, r); wedge(p.x - 0.07, p.y, rand(6'f32), 0.15, 0.09, Chocolate, Coral)
        else: globe(Tomato, p.x, p.y, r * 0.62); globe(Tomato, p.x + r * 0.7, p.y + r * 0.6, r * 0.36)
      elif r > 0.12:
        case kind
        of 0, 4: bowl(p.x, p.y, r * 0.92, [Teal, Linen, Copper][index mod 3]); salad([5, 6, 7][index mod 3], p.x, p.y, r * 1.35, 0.03)
        of 1: pumpkin(p.x, p.y, r * 0.9)
        of 2: plate(p.x, p.y, r); heap(p.x, p.y, r * 0.75, 0.034, 0.014, [Pumpkin, Melon, Lemon], 2)
        of 3: salad(1, p.x, p.y, r * 2.2)
        else: heap(p.x, p.y, r * 0.8, 0.052, 0, [Leaf, Tomato, Leaf, Lemon], 2)
      elif r > 0.08:
        case kind
        of 0, 3: bowl(p.x, p.y, r * 0.9, [Teal, Cream, Coral, Indigo][index mod 4]); pour(p.x, p.y, r * 0.76, r * 0.4, [Lemon, Tomato, Linen][index mod 3])
        of 1, 4: glass(p.x, p.y, r * 0.48, 0.13, [Pumpkin, Lemon, Coral][index mod 3])
        else: salad([3, 5, 6][index mod 3], p.x, p.y, r * 1.9)
      else: globe([Tomato, Peach, Lemon, Pumpkin, Tomato, Leaf][kind], p.x, p.y, r * 0.8)

proc feast() =
  ## The garden table, five metres of it, set but with nobody seated yet.
  at(place(Feast.x - 9.4, 0, Feast.y - 2.4)):
    let y = level(9.4, 2.4)
    at(place(9.4, y, 2.4, 0.09)):
      table(5.7, 1.68, 0.8)
      for s in [-1'f32, 1]:
        at(place(-0.55, 0, s * 1.34)): bench(3.4)
      at(place(0, 0.803, 0) * scale(vec3(1.15))):
        let first = [paint.points.len, greens.points.len, indoor.points.len]
        # Cloth over the west end, its hem hanging down.
        runner.box(vec3(-2.0, 0.002, 0), vec3(0.85, 0.006, 1.56))
        for s in [-1'f32, 1]: runner.box(vec3(-2.0, -0.16, s * 0.78), vec3(0.85, 0.33, 0.012))
        # Tall things down the middle leave the edges open for people.
        soupPot(1.05, -0.28)
        carafe(0.42, 0.02)
        bottle(0.75, 0.3, Linen); bottle(-1.12, -0.12, Teal)
        bowl(-0.02, -0.2, 0.27); heap(-0.02, -0.2, 0.22, 0.068, 0.1, [Peach, Peach, Tomato, Pumpkin])
        salad(8, 0.2, -0.05, 0.16, 0.1); salad(8, -0.2, -0.32, 0.16, 0.12)
        pumpkin(1.72, -0.1, 0.23); pumpkin(2.12, -0.38, 0.16); pumpkin(1.55, 0.34, 0.11)
        bowl(-0.62, -0.42, 0.2, Linen); salad(4, -0.62, -0.42, 0.42, 0.06, 4)
        salad(1, 0.4, -0.52, 0.36); salad(3, 1.6, -0.56, 0.32)
        hue(Aubergine).ball(vec3(0.62, 0.09, -0.6), vec3(0.17, 0.09, 0.09), 14)
        hue(Aubergine).ball(vec3(-1.05, 0.085, -0.58), vec3(0.09, 0.085, 0.16), 14)
        melon(0.12, 0.42)
        loaf(-0.72, 0.5, 0.08, 0.5)
        planks.box(vec3(-1.95, 0.02, 0.3), vec3(0.62, 0.03, 0.34))
        at(place(-1.95, 0.035, 0.3, 0.1)): loaf(0, 0, 0, 0.46)
        for i in 0 .. 2: hue(Bread).box(vec3(-1.62 - i.float32 * 0.012, 0.09, 0.3 + i.float32 * 0.04), vec3(0.03, 0.11, 0.13))
        # Greens
        salad(0, -1.35, 0.28, 0.3); salad(0, -1.52, 0.02, 0.26); salad(0, 0.52, 0.6, 0.28)
        salad(2, 2.1, 0.5, 0.2); salad(2, -1.7, -0.5, 0.2, planes = 2)
        corn(-0.28, -0.6, 0.5); corn(-0.2, -0.52, 0.25); corn(-0.24, -0.56, 0.8, 0.05)
        # Small bowls
        bowl(-0.35, 0.18, 0.1, Teal); salad(5, -0.35, 0.18, 0.13, 0.03)
        bowl(-0.58, 0.16, 0.11); salad(6, -0.58, 0.16, 0.14, 0.03)
        bowl(-0.36, 0.62, 0.08, Teal); pour(-0.36, 0.62, 0.068, 0.035, Lemon)
        bowl(-0.12, 0.64, 0.075, Coral); pour(-0.12, 0.64, 0.062, 0.033, Cream)
        bowl(1.42, 0.55, 0.12, Copper); pour(1.42, 0.55, 0.1, 0.05, Cream)
        bowl(1.5, -0.32, 0.14, Coral); pour(1.5, -0.32, 0.12, 0.06, Lemon)
        bowl(-1.38, -0.34, 0.15, Steel); pour(-1.38, -0.34, 0.13, 0.066, Linen)
        bowl(-1.1, 0.6, 0.11, Cream)
        for i in 0 .. 5: hue(Lemon).box(vec3(-1.1 + rand(-0.05'f32 .. 0.05'f32), 0.065 + i.float32 * 0.008, 0.6 + rand(-0.05'f32 .. 0.05'f32)), vec3(0.045, 0.035, 0.045))
        # Plates
        plate(0.98, 0.52, 0.17); wedge(0.92, 0.52, 0.4, 0.15, 0.05, Bread, Linen); heap(1.07, 0.56, 0.05, 0.028, 0.015, [Pumpkin], 2)
        plate(1.78, 0.6, 0.15, Teal); heap(1.78, 0.6, 0.11, 0.03, 0.015, [Tomato, Coral], 3)
        plate(2.22, 0.12, 0.19); heap(2.22, 0.12, 0.15, 0.032, 0.015, [Pumpkin, Melon, Lemon], 3)
        plate(-0.95, 0.22, 0.17); wedge(-1.0, 0.2, 2.6, 0.15, 0.1, Chocolate, Coral); wedge(-0.9, 0.25, 0.2, 0.15, 0.1, Chocolate, Coral)
        plate(-1.95, -0.1, 0.16, Coral); salad(7, -1.95, -0.1, 0.2, 0.015)
        plate(-2.25, -0.45, 0.19); salad(9, -2.25, -0.45, 0.24, 0.012, 3)
        heap(0.95, 0.12, 0.09, 0.045, 0, [Tomato, Leaf], 2)
        heap(2.4, 0.55, 0.12, 0.052, 0, [Tomato, Leaf, Tomato, Lemon], 2)
        heap(-1.62, 0.6, 0.1, 0.042, 0, [Tomato, Pumpkin], 2)
        # Drinks and tools
        glass(1.22, 0.24, 0.042, 0.13, Pumpkin); glass(1.36, 0.06, 0.042, 0.12, Lemon); glass(1.28, -0.62, 0.042, 0.12, Teal)
        glass(-0.12, 0.2, 0.042, 0.13, Pumpkin); glass(-2.35, 0.2, 0.042, 0.12, Lemon); glass(-0.85, -0.12, 0.042, 0.12, Teal)
        cutlery(-0.5, 0.36); cutlery(1.9, 0.28)
        for (x, z, a) in [(-0.8'f32, 0.68'f32, 0.2'f32), (0.36'f32, 0.68'f32, 1.4'f32), (2.0'f32, -0.62'f32, 2.0'f32), (-1.6'f32, -0.68'f32, 0.1'f32)]:
          at(place(x, 0.006, z, a)):
            hue(Steel).box(vec3(0.05, 0, 0), vec3(0.12, 0.005, 0.016))
            hue(Chocolate).box(vec3(-0.06, 0, 0), vec3(0.1, 0.012, 0.018))
        indoor.plant(2, vec3(2.42, 0, -0.1), 0.52, 0.3, 3)
        # Loose fruit and sprigs find the gaps.
        for (x, z, s, r) in [(-0.22'f32, 0.05'f32, Tomato, 0.05'f32), (0.3'f32, 0.24'f32, Lemon, 0.04'f32), (0.68'f32, 0.62'f32, Peach, 0.055'f32), (1.3'f32, 0.42'f32, Tomato, 0.045'f32), (1.9'f32, 0.06'f32, Lemon, 0.045'f32), (-0.92'f32, -0.42'f32, Tomato, 0.06'f32), (-1.3'f32, 0.5'f32, Peach, 0.05'f32), (-2.35'f32, 0.55'f32, Tomato, 0.05'f32), (1.98'f32, 0.42'f32, Peach, 0.05'f32), (0.2'f32, -0.6'f32, Pumpkin, 0.055'f32), (1.3'f32, -0.45'f32, Lemon, 0.045'f32), (-2.2'f32, 0.1'f32, Lemon, 0.045'f32)]:
          globe(s, x, z, r)
        for (sprite, x, z, h) in [(7, 0.75'f32, -0.12'f32, 0.17'f32), (5, -0.2'f32, 0.36'f32, 0.1'f32), (8, 1.62'f32, 0.16'f32, 0.14'f32), (6, 2.35'f32, 0.34'f32, 0.12'f32), (0, -0.85'f32, -0.62'f32, 0.22'f32), (3, -2.05'f32, -0.62'f32, 0.26'f32), (7, 2.38'f32, -0.5'f32, 0.2'f32), (8, -1.15'f32, 0.36'f32, 0.13'f32)]:
          salad(sprite, x, z, h)
        crowd(first, 2.45, 0.71)
        indoor.plant(0, vec3(-1.55, 0, -0.22), 0.27, 0.0, 3)
    solid(9.4, 2.4, 5.8, 1.8, 0.09)
    solid(8.85, 3.74, 3.4, 0.4, 0.09); solid(8.85, 1.06, 3.4, 0.4, 0.09)
    # Around the table
    stool(11.6, 4.0, y); stool(12.3, 3.2, y, 1); stool(6.3, 4.1, y, 0.5); stool(7.2, 0.5, y); stool(11.3, 0.7, y)
    chair(13.0, 2.1, y, -PI / 2 + 0.1); chair(5.8, 2.6, y, PI / 2)
    at(place(6.3, y + 0.48, 4.1)):
      basket(0, 0, 0.3, 0.24); heap(0, 0, 0.25, 0.07, 0.19, [Tomato, Peach, Leaf], 3)
    at(place(0, level(13.6, 4.4), 0)):
      crate(13.6, 4.5, 0.3); crate(14.5, 3.7, 1.1)
    solid(13.6, 4.5, 1, 0.7, 0.3); solid(14.5, 3.7, 1, 0.7, 1.1)
    at(place(12.8, level(12.8, 5.3), 5.3)):
      basket(0, 0, 0.32, 0.3)
      greens.plant(2, vec3(0, 0.2, 0), 0.4, 0.2, 3); greens.plant(1, vec3(0.05, 0.2, 0.08), 0.5, 1.1, 2)
    at(place(5.3, level(5.3, 1.4), 1.4)):
      pumpkin(0, 0, 0.36); pumpkin(0.55, 0.35, 0.24); pumpkin(-0.15, 0.62, 0.2)
    solid(5.4, 1.6, 0.8, 0.8)
