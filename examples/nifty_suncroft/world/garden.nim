# The old tree, the kitchen garden, farms, woods, lawn and the city beyond.

proc tree() =
  let base = vec3(Oak.x, land(Oak.x, Oak.y), Oak.y)
  let crown = base + vec3(-0.5, 9.2, 0.8)
  # Buttress roots flow into the trunk.
  for i in 0 .. 7:
    let a = i.float32 * 0.785 + 0.3
    let r = 3.0 + 0.8 * sin(i.float32 * 2.3)
    bark.tube([base + vec3(cos(a) * r, -0.35, sin(a) * r), base + vec3(cos(a) * r * 0.62, 0.12, sin(a) * r * 0.62), base + vec3(cos(a) * 1.4, 1.2, sin(a) * 1.4), base + vec3(cos(a) * 1.2, 3.2, sin(a) * 1.2)],
      [0.16'f32, 0.34, 0.62, 0.2], 10)
  bark.tube([base + vec3(0, -0.4, 0), base + vec3(0, 0.5, 0), base + vec3(-0.05, 1.3, 0.05), base + vec3(-0.1, 2.3, 0.1), base + vec3(0, 3.5, 0.2), base + vec3(0.1, 4.6, 0.2)], [2.3'f32, 1.95, 1.65, 1.5, 1.4, 0.8], 26)
  var tips: seq[Vec3]
  proc grow(p, dir: Vec3, size, long: float32, depth: int) =
    var line = @[p]
    var fat = @[size]
    var (q, d) = (p, dir)
    for i in 1 .. 4:
      d = normalize(d + vec3(rand(-0.24'f32 .. 0.24'f32), rand(-0.08'f32 .. 0.2'f32), rand(-0.24'f32 .. 0.24'f32)))
      q += d * long / 4
      line.add q
      fat.add size * (1 - i.float32 * 0.13)
      if depth >= 1: tips.add q
    bark.tube(line, fat, max(5, 11 - depth * 2))
    if depth < 3:
      for i in 0 ..< (if depth == 0: 3 else: 2 + rand(1)):
        let fork = normalize(d + vec3(rand(-0.95'f32 .. 0.95'f32), rand(-0.15'f32 .. 0.55'f32), rand(-0.95'f32 .. 0.95'f32)))
        grow(mix(line[3], line[4], rand(1'f32)), fork, fat[^1] * 0.72, long * 0.7, depth + 1)
  for i in 0 .. 6:
    let a = i.float32 * 0.9 + 0.35
    grow(base + vec3(cos(a) * 0.35, 3.4 + (i mod 3).float32 * 0.5, sin(a) * 0.35), normalize(vec3(cos(a), 0.42 + 0.22 * (i mod 2).float32, sin(a))), 0.5, 4.8, 0)
  grow(base + vec3(0, 4.4, 0.2), vec3(0.1, 1, 0), 0.5, 4, 0)
  var count = 0
  for p in tips:
    for k in 0 .. 3:
      let q = p + vec3(rand(-0.9'f32 .. 0.9'f32), rand(-0.3'f32 .. 0.9'f32), rand(-0.9'f32 .. 0.9'f32))
      if q.y < base.y + 3.9 or (q.x < 0.4 and q.y < Eave + 4): continue
      let size = rand(1.1'f32 .. 1.9'f32)
      let n = normalize(normalize((q - crown) * vec3(1, 1.5, 1)) + vec3(0, 0.35, 0))
      let shade = if q.y < crown.y - 1.5: 1 elif rand(1.0) < 0.35: 2 else: 0
      leaves.card(shade, q - vec3(0, size / 2, 0), size, rand(3.14'f32), n, 0.05, false, rand(-0.5'f32 .. 0.5'f32))
      inc count
  echo "tree leaves ", count
  solid(base.x, base.z, 3.4, 3.4, 0.4)
  # A dark hedge closes the garden behind the oak.
  for i in 0 ..< 46:
    let t = i.float32 / 45
    let (x, z) = (mix(5.4'f32, 18.6, t) + rand(0.4'f32), mix(10.2'f32, 5.6, t * t) + rand(1.1'f32))
    leaves.plant(4, vec3(x, land(x, z) - 0.15, z), rand(1.7'f32 .. 2.4'f32), rand(3'f32), 3, normalize(vec3(rand(-0.4'f32 .. 0.4'f32), 0.8, -0.3)), 0.02)
    if i mod 2 == 0: solid(x, z, 1.2, 1.2)
  # A plank swing on the far side
  let (sx, sz) = (Oak.x - 2.6'f32, Oak.y + 4.6'f32)
  let gy = land(sx, sz)
  for s in [-1'f32, 1]: hue(Bread).beam(vec3(sx + s * 0.32, gy + 0.55, sz), vec3(sx + s * 0.32, gy + 5.4, sz), 0.025)
  planks.box(vec3(sx, gy + 0.53, sz), vec3(0.8, 0.05, 0.26))

proc garden() =
  # Six raised beds in front of the house
  for index in 0 .. 5:
    let (x, z) = (-14.6'f32 + (index mod 2).float32 * 5.6, 7.6'f32 + (index div 2).float32 * 3.1)
    let y = land(x, z)
    for s in [-1'f32, 1]:
      stone.box(vec3(x, y + 0.12, z + s * 0.78), vec3(4.7, 0.62, 0.22))
      stone.box(vec3(x + s * 2.3, y + 0.12, z), vec3(0.22, 0.62, 1.6))
    soil.box(vec3(x, y + 0.1, z), vec3(4.5, 0.5, 1.45))
    solid(x, z, 4.9, 1.8)
    for lane in 0 .. 1:
      let sprite = [[7, 1], [6, 0], [5, 8], [2, 1], [4, 8], [3, 6]][index][lane]
      let tall = [1.35'f32, 0.5, 0.5, 1.9, 0.75, 0.95, 0.42, 1.65, 0.42, 1.9][sprite]
      let step = tall * 0.32 + 0.3
      for i in 0 ..< (4.1 / step).int:
        crops.plant(sprite, vec3(x - 2.0 + (i.float32 + 0.5) * step, y + 0.33, z + (lane.float32 - 0.5) * 0.7), tall * rand(0.85'f32 .. 1.12'f32), rand(3'f32), 2, vec3(0, 1, 0), 0.03)
  # Sunflowers and corn along the west edge
  for i in 0 ..< 26:
    let (x, z) = (-19.2'f32 + rand(1.6'f32), 4 + i.float32 * 0.55)
    crops.plant(if i mod 3 == 0: 3 else: 9, vec3(x, land(x, z) - 0.03, z), rand(1.8'f32 .. 2.6'f32), rand(3'f32), 2, vec3(0, 1, 0), 0.06)
  for (s, x, z, h) in [(8, -4.4'f32, 2.9'f32, 1.3'f32), (4, -6.95'f32, 2.8'f32, 0.95'f32), (6, -10.0'f32, 2.7'f32, 0.75'f32), (4, -12.5'f32, 2.8'f32, 0.9'f32), (7, -8.9'f32, 2.9'f32, 0.6'f32), (6, -3.6'f32, 3.2'f32, 0.7'f32)]:
    indoor.plant(s, vec3(x, land(x, z) - 0.02, z), h, rand(3'f32), 3, vec3(0, 1, 0), 0.01)
    solid(x, z, 0.5, 0.5)
  # Flower borders hug the walls
  for i in 0 ..< 60:
    let t = i.float32 / 60
    let p =
      if t < 0.4: vec2(X1 + rand(0.5'f32 .. 1.3'f32), mix(Z0 - 1, Z1, t / 0.4))
      elif t < 0.75: vec2(mix(X0 - 1, X1, (t - 0.4) / 0.35), Z0 - rand(0.5'f32 .. 1.3'f32))
      else: vec2(X0 - rand(0.6'f32 .. 1.4'f32), mix(Z0, Z1, (t - 0.75) / 0.25))
    let foot = vec3(p.x, land(p.x, p.y) - 0.07, p.y)
    if i mod 3 == 0: leaves.plant(4, foot, rand(0.7'f32 .. 1.2'f32), rand(3'f32), 3, vec3(0, 1, 0), 0.02)
    else: meadow.plant([4, 8, 7, 4, 3][rand(4)], foot, rand(0.6'f32 .. 1.05'f32), rand(3'f32), 2, vec3(0, 1, 0), 0.04)
  # Blossom arch over the path
  let across = vec2(0.92, -0.42) * 1.25
  let y = land(-0.3, 11.4)
  for s in [-1'f32, 1]:
    let p = vec2(-0.3, 11.4) + across * s
    wood.beam(vec3(p.x, y - 0.1, p.y), vec3(p.x, y + 2.3, p.y), 0.1)
    leaves.plant(8, vec3(p.x, y, p.y), 2.4, 0.4, 2, vec3(0, 0.6, 0.7), 0.02)
    solid(p.x, p.y, 0.4, 0.4)
  var arch: seq[Vec3]
  for i in 0 .. 12:
    let a = i.float32 / 12 * PI.float32
    arch.add vec3(-0.3 - cos(a) * across.x, y + 2.25 + sin(a) * 0.75, 11.4 - cos(a) * across.y)
  wood.tube(arch, [0.05'f32], 6)
  for i in 1 .. 11:
    leaves.card(if i mod 2 == 0: 8 else: 3, arch[i] + vec3(0, 0.2, 0), rand(0.7'f32 .. 1.0'f32), 0.43 + rand(-0.3'f32 .. 0.3'f32), vec3(0, 0.7, 0.7), 0.03, true)
  # Fence down the hill beside the path
  let line = paths[0]
  for i in countup(28, 74, 2):
    let d = normalize(line[i + 2] - line[i])
    let (p, q) = (line[i] + vec2(d.y, -d.x) * 1.7, line[i + 2] + vec2(d.y, -d.x) * 1.7)
    let (a, b) = (vec3(p.x, land(p.x, p.y), p.y), vec3(q.x, land(q.x, q.y), q.y))
    planks.beam(a - vec3(0, 0.2, 0), a + vec3(0, 1, 0), 0.13)
    for h in [0.45'f32, 0.82]: planks.beam(a + vec3(0, h, 0), b + vec3(0, h, 0), 0.05, 0.11)
  # Rocks
  for i in 0 ..< 46:
    let a = rand(TAU.float32)
    let r = rand(17'f32 .. 44'f32)
    let p = vec2(cos(a) * r, sin(a) * r + 3)
    if pathGap(p) < 1.7 or inHouse(p, 2) or (p.x < -2 and p.y in 4'f32 .. 17'f32): continue
    let s = rand(0.2'f32 .. 0.85'f32)
    stone.ball(vec3(p.x, land(p.x, p.y) + s * 0.15, p.y), vec3(s * 1.3, s * 0.75, s), 10)
    if s > 0.4: solid(p.x, p.y, s * 2, s * 1.7)
  # A birdbath that cleans its own water
  at(place(0.6, land(0.6, -0.4), -0.4)):
    stone.lathe([vec2(0.4, -0.1), vec2(0.2, 0.15), vec2(0.17, 0.7), vec2(0.5, 0.86), vec2(0.55, 0.95), vec2(0.48, 0.95), vec2(0.4, 0.88), vec2(0.001, 0.86)], 18)
    lit(Hologram).lathe([vec2(0.42, 0.9), vec2(0.2, 0.903), vec2(0.001, 0.904)], 18)
  solid(0.6, -0.4, 0.9, 0.9)

proc farmhouse(x, z, yaw, w, d, h: float32) =
  at(place(x, land(x, z), z, yaw)):
    plaster.box(vec3(0, h / 2 - 0.5, 0), vec3(w, h + 1, d))
    for s in [-1'f32, 1]:
      wood.box(vec3(0, h * 0.45, s * (d / 2 + 0.02)), vec3(w * 0.7, h * 0.7, 0.05))
      for sx in [-1'f32, 1]: wood.box(vec3(sx * w / 2, h / 2, s * d / 2), vec3(0.3, h, 0.3))
    let top = h + d * 0.42
    for s in [-1'f32, 1]:
      let base = plaster.points.len.uint32
      for p in [vec3(s * w / 2, h, d / 2), vec3(s * w / 2, h, -d / 2), vec3(s * w / 2, top, 0)]:
        discard plaster.vertex(p, vec3(s, 0, 0), vec2(p.z, -p.y) / plaster.tile)
      if s > 0: plaster.face(base, base + 1, base + 2) else: plaster.face(base, base + 2, base + 1)
      pitch(roof, wood, -w / 2 - 0.5, w / 2 + 0.5, s * (d / 2 + 0.7), 0, h - 0.4, top + 0.1, 0.1)
    let up = normalize(vec3(0, top - h + 0.5, -d / 2 - 0.7))
    let n = normalize(vec3(0, -up.z, up.y))
    let a = vec3(-w * 0.38, h - 0.4, d / 2 + 0.7) + up * d * 0.12 + n * 0.3
    let b = a + vec3(w * 0.76, 0, 0)
    solar.quad(a, b, b + up * d * 0.42, a + up * d * 0.42)
    for i in 0 .. 9:
      leaves.card(3, vec3(mix(-w / 2, w / 2, i.float32 / 9), h - 0.2, d / 2 + 0.75), rand(0.8'f32 .. 1.6'f32), 0, vec3(0, 0.5, 0.8), 0.03, true)
  solid(x, z, w, d, yaw)

proc silo(x, z, r, h: float32) =
  ## A water tower under a glass dome of plants.
  at(place(x, land(x, z), z)):
    planks.lathe([vec2(r, -0.5), vec2(r * 1.02, h * 0.5), vec2(r, h)], 18)
    hue(Copper).lathe([vec2(r, h), vec2(r * 1.08, h + 0.05), vec2(r * 1.08, h + 0.25), vec2(r * 0.95, h + 0.28), vec2(0.001, h + 0.28)], 18)
    for i in 0 .. 5:
      var rib: seq[Vec3]
      let a = i.float32 * PI.float32 / 6
      for k in 0 .. 14:
        let t = k.float32 / 14 * PI.float32
        rib.add vec3(cos(t) * cos(a) * r * 0.98, h + 0.2 + sin(t) * r * 1.05, cos(t) * sin(a) * r * 0.98)
      hue(Linen).tube(rib, [0.045'f32], 5)
    for i in 0 .. 6:
      let a = i.float32
      leaves.plant([4, 5, 0][i mod 3], vec3(cos(a) * r * 0.5, h + 0.25, sin(a) * r * 0.5), r * 0.75, a, 2)
  solid(x, z, r * 2, r * 2)

proc greenhouse(x, z, yaw, w, d: float32) =
  at(place(x, land(x, z), z, yaw)):
    stone.box(vec3(0, 0.2, 0), vec3(w, 0.9, d))
    for k in 0 .. 12:
      let t = k.float32 / 12 * PI.float32
      let (y, v) = (0.6 + sin(t) * d * 0.5, cos(t) * d * 0.48)
      if k mod 2 == 0: hue(Linen).beam(vec3(-w / 2, y, v), vec3(w / 2, y, v), 0.08)
    for i in 0 .. 10:
      var rib: seq[Vec3]
      for k in 0 .. 12:
        let t = k.float32 / 12 * PI.float32
        rib.add vec3((i.float32 / 10 - 0.5) * w, 0.6 + sin(t) * d * 0.5, cos(t) * d * 0.48)
      hue(Linen).tube(rib, [0.06'f32], 5)
      if i < 10:
        for s in [-1'f32, 0, 1]:
          crops.plant([0, 3, 7, 9][rand(3)], vec3((i.float32 / 10 - 0.45) * w, 0.65, s * d * 0.25), rand(1.4'f32 .. 2.2'f32), rand(3'f32), 2)
  solid(x, z, w, d, yaw)

const KitePins = [vec2(27, -33), vec2(-52, -78), vec2(92, -120), vec2(6, -190), vec2(170, -250), vec2(-150, -230)]

proc farms() =
  farmhouse(-41, -39, 0.5, 13, 8, 4); farmhouse(-55, -47, 0.35, 8, 6, 3.4)
  silo(-31, -43, 2.1, 5.5); silo(-49, -30, 1.8, 4.5)
  farmhouse(74, -84, -0.4, 14, 9, 4.4); silo(63, -86, 2.2, 6.5)
  farmhouse(-20, -98, 0.2, 11, 7, 3.8); farmhouse(26, 88, 2.6, 11, 7, 3.8)
  greenhouse(60, -108, 0.3, 26, 9); greenhouse(56, -124, 0.3, 26, 9); greenhouse(-72, -112, -0.2, 22, 8)
  # Orange orchard in rows
  for row in 0 .. 7:
    for i in 0 .. 13:
      let (x, z) = (-90'f32 + i.float32 * 3.4 + rand(0.4'f32), -11'f32 + row.float32 * 6.4 + rand(0.4'f32))
      if pathGap(vec2(x, z)) < 2: continue
      let y = land(x, z)
      bark.tube([vec3(x, y - 0.2, z), vec3(x, y + 0.9, z)], [0.12'f32, 0.09], 6)
      leaves.plant(5, vec3(x, y + 0.4, z), rand(2.1'f32 .. 2.7'f32), rand(3'f32), 3, vec3(0, 1, 0), 0.04)
  at(place(0, land(-42, 12), 0)):
    crate(-42, 12, 0.4); crate(-42.4, 14, 1.2)
  # Sun-tracking panels stand in the wheat
  for row in 0 .. 2:
    for i in 0 .. 4:
      let (x, z) = (66'f32 + i.float32 * 9 + row.float32 * 2, -42'f32 + row.float32 * 15)
      let y = land(x, z)
      hue(Steel).beam(vec3(x, y - 0.3, z), vec3(x, y + 3.3, z), 0.22)
      at(translate(vec3(x, y + 3.6, z)) * rotateY(-0.8'f32) * rotateX(-0.85'f32)):
        solar.quad(vec3(-3.1, -2, 0.1), vec3(3.1, -2, 0.1), vec3(3.1, 2, 0.1), vec3(-3.1, 2, 0.1))
        hue(Linen).box(vec3(0), vec3(6.3, 4.1, 0.14))
      solid(x, z, 0.6, 0.6)
  for row in 0 .. 1:
    for i in 0 .. 5:
      let (x, z) = (-86'f32 + i.float32 * 6.2 + row.float32 * 2.4, -36'f32 + row.float32 * 8)
      let y = land(x, z)
      hue(Steel).beam(vec3(x, y - 0.3, z), vec3(x, y + 1.8, z), 0.2)
      at(translate(vec3(x, y + 2.0, z)) * rotateY(-0.5'f32) * rotateX(-0.95'f32)):
        solar.quad(vec3(-2.5, -2.4, 0.1), vec3(2.5, -2.4, 0.1), vec3(2.5, 2.4, 0.1), vec3(-2.5, 2.4, 0.1))
        hue(Linen).box(vec3(0), vec3(5.2, 5.0, 0.14))
  # Hedges, a rail fence and one broad tree around the oranges
  for i in 0 ..< 70:
    let t = i.float32 / 69
    let p = if t < 0.6: vec2(mix(-95'f32, -47, t / 0.6), 40.5) else: vec2(-94.5, mix(-12'f32, 40, (t - 0.6) / 0.4))
    leaves.plant(4, vec3(p.x + rand(1'f32), land(p.x, p.y) - 0.3, p.y + rand(1'f32)), rand(2.2'f32 .. 3.6'f32), rand(3'f32), 2, vec3(0, 1, 0), 0.02)
  for i in 0 ..< 14:
    let (a, b) = (vec2(-95'f32 + i.float32 * 3.3, -19.4), vec2(-95'f32 + (i.float32 + 1) * 3.3, -19.4))
    let (p, q) = (vec3(a.x, land(a.x, a.y), a.y), vec3(b.x, land(b.x, b.y), b.y))
    planks.beam(p - vec3(0, 0.2, 0), p + vec3(0, 1.1, 0), 0.14)
    for h in [0.5'f32, 0.95]: planks.beam(p + vec3(0, h, 0), q + vec3(0, h, 0), 0.06, 0.12)
  let shade = vec3(-48.5, land(-48.5, 6), 6)
  bark.tube([shade - vec3(0, 0.3, 0), shade + vec3(0, 2, 0), shade + vec3(0.2, 5, 0)], [0.9'f32, 0.6, 0.4], 10)
  for i in 0 ..< 90:
    let a = rand(TAU.float32)
    let (r, h) = (5.4'f32 * sqrt(rand(1'f32)), rand(1'f32))
    let q = vec3(cos(a) * r * (1.1 - h * 0.7), 2.4 + h * 7, sin(a) * r * (1.1 - h * 0.7))
    leaves.card(rand(1), shade + q - vec3(0, 1.4, 0), rand(2.4'f32 .. 3.6'f32), rand(3'f32), normalize(vec3(q.x, (q.y - 4) * 1.2, q.z) + vec3(0, 1, 0)), 0.04, false, rand(-0.4'f32 .. 0.4'f32))
  solid(shade.x, shade.z, 2, 2)
  # The nearest wheat stands up from the ground.
  for i in 0 ..< 5200:
    let p = vec2(rand(50'f32 .. 84'f32), rand(-52'f32 .. 30'f32))
    if inWheat(p):
      meadow.plant(5, vec3(p.x, land(p.x, p.y) - 0.05, p.y), rand(0.8'f32 .. 1.15'f32), rand(3'f32), 2, vec3(0, 1, 0), 0.09)
  for p in KitePins:
    at(place(p.x, land(p.x, p.y), p.y)):
      stone.lathe([vec2(1.2, -0.4), vec2(1.1, 0.4), vec2(0.8, 0.5), vec2(0.001, 0.5)], 14)
      hue(Copper).lathe([vec2(0.35, 0.5), vec2(0.4, 0.9), vec2(0.1, 1.2), vec2(0.001, 1.25)], 12)
    solid(p.x, p.y, 2.4, 2.4)

proc woods() =
  # Cypresses mark the lanes near home.
  for (x, z, h) in [(-22'f32, -11'f32, 9'f32), (-24'f32, -6'f32, 11'f32), (-21.5'f32, -16'f32, 8'f32), (24'f32, -20'f32, 9'f32), (27'f32, -15'f32, 11.5'f32), (30'f32, -21'f32, 8.5'f32), (-26'f32, 24'f32, 10'f32), (-29'f32, 28'f32, 8'f32), (38'f32, 34'f32, 11'f32), (41'f32, 27'f32, 9'f32), (14'f32, 47'f32, 10'f32), (4'f32, 50'f32, 8.5'f32)]:
    leaves.plant(6, vec3(x, land(x, z) - 0.2, z), h, rand(3'f32), 3, vec3(0, 1, 0), 0.02)
    solid(x, z, 1.2, 1.2)
  var count = 0
  for i in 0 ..< 60000:
    if count > 4200: break
    let r = 46 + 1050 * pow(rand(1'f32), 1.7'f32)
    let a = rand(TAU.float32)
    let p = vec2(cos(a) * r, sin(a) * r)
    let f = field(p)
    let chance = if f.edge < 2.6: 0.85 elif f.id mod 11 == 0: 0.5 else: 0.012
    if rand(1.0) > chance or stream.gap(p) < 6 or pathGap(p) < 3.4 or inWheat(p) or inOrchard(p): continue
    if p.y < -470 and abs(p.x) < 420 and rand(1.0) < 0.6: continue
    if abs(p.x - 58) < 24 and p.y in -135'f32 .. -96'f32: continue
    var clear = true
    for c in [vec2(-46, -41), vec2(72, -84), vec2(-20, -98), vec2(26, 88)]:
      if length(p - c) < 16: clear = false
    if not clear: continue
    let sprite = if hash(f.id, 3) < 0.3: 6 elif rand(1.0) < 0.6: 7 else: 4
    let h = [0'f32, 0, 0, 0, 2.6, 0, 8.5, 6.2][sprite] * rand(0.7'f32 .. 1.25'f32) * (1 + r / 700)
    let y = land(p.x, p.y) - 0.35
    if r < 230: leaves.plant(sprite, vec3(p.x, y, p.y), h, rand(3'f32), 2, vec3(0, 1, 0), 0.02)
    else: leaves.card(sprite, vec3(p.x, y - 0.4, p.y), h, arctan2(-p.x, -p.y), vec3(0, 1, 0), 0)
    if r < 88: solid(p.x, p.y, 1.2, 1.2)
    inc count
  echo "trees ", count

proc lawn() =
  for i in 0 ..< 26000:
    let r = 46 * pow(rand(1'f32), 0.62'f32)
    let a = rand(TAU.float32)
    let p = vec2(cos(a) * r, sin(a) * r + 3)
    let way = pathGap(p)
    if way < 0.75 + rand(0.4'f32) or inHouse(p, 0.5) or length(p - Oak) < 1.7: continue
    if p.x in -17.3'f32 .. -6.4'f32 and p.y in 6.4'f32 .. 15.1'f32: continue
    let patch = fbm(p.x / 5, p.y / 5)
    var sprite = 0
    var h = rand(0.16'f32 .. 0.34'f32)
    if abs(p.x - Feast.x) < 3.4 and abs(p.y - Feast.y) < 1.7: h *= 0.55
    elif patch > 0.62 and way > 1.2:
      sprite = [2, 3, 4, 6, 1, 2][(noise(p.x / 7 + 30, p.y / 7) * 5.99).int]
      h = rand(0.32'f32 .. 0.6'f32) * (if sprite == 4: 1.35 else: 1)
    elif r > 27 and rand(1.0) < 0.3:
      sprite = 1
      h = rand(0.5'f32 .. 0.95'f32)
    elif rand(1.0) < 0.05:
      sprite = 9
      h = 0.24
    meadow.plant(sprite, vec3(p.x, land(p.x, p.y) - 0.03, p.y), h, rand(3'f32), 2, slope(p.x, p.y), h * 0.12)

proc skyline() =
  ## Paintings of towers at many depths, so the city slides as you walk.
  proc tower(sprite: int, x, z, h: float32) =
    let h = h * 0.66
    let x = x - 70
    city.card(sprite, vec3(x, land(x, z) - h * 0.03, z), h, arctan2(-x, -z), normalize(vec3(0, 0.5, 1)))
  for (sprite, x, z, h) in [(0, 60'f32, -640'f32, 210'f32), (1, 150'f32, -690'f32, 230'f32), (3, -40'f32, -720'f32, 200'f32), (7, 225'f32, -620'f32, 185'f32), (2, -120'f32, -640'f32, 120'f32), (5, 110'f32, -570'f32, 110'f32), (4, 10'f32, -560'f32, 62'f32), (6, 180'f32, -560'f32, 68'f32),
      (0, -190'f32, -780'f32, 190'f32), (1, 300'f32, -760'f32, 200'f32), (5, 270'f32, -580'f32, 95'f32), (4, -90'f32, -540'f32, 52'f32), (6, -60'f32, -590'f32, 62'f32), (2, 350'f32, -660'f32, 105'f32), (7, -240'f32, -700'f32, 160'f32)]:
    tower(sprite, x, z, h)
  for i in 0 ..< 60:
    let z = rand(-1050'f32 .. -600'f32)
    tower([4, 6, 5, 6, 2, 0, 1, 3][rand(7)], rand(-420'f32 .. 520'f32), z, rand(45'f32 .. 95'f32) * (1 + max(0'f32, -z - 700) / 420))
  for i in 0 ..< 240:
    let (x, z) = (rand(-420'f32 .. 520'f32), rand(-760'f32 .. -500'f32))
    leaves.card(7, vec3(x, land(x, z) - 3, z), rand(9'f32 .. 22'f32), arctan2(-x, -z), vec3(0, 1, 0))

proc terrain() =
  const (Rings, Spokes) = (150, 240)
  var radii = @[0'f32]
  while radii.len <= Rings: radii.add radii[^1] + max(0.5'f32, radii[^1] * 0.0375)
  for r in radii:
    for k in 0 .. Spokes:
      let a = k.float32 / Spokes.float32 * TAU.float32
      let p = vec2(cos(a) * r, sin(a) * r)
      discard ground.vertex(vec3(p.x, land(p.x, p.y), p.y), slope(p.x, p.y), p)
  for i in 0 ..< Rings:
    for k in 0 ..< Spokes:
      let a = (i * (Spokes + 1) + k).uint32
      let d = a + Spokes.uint32 + 1
      ground.face(a, a + 1, d); ground.face(a + 1, d + 1, d)
  echo "ground reaches ", radii[^1]
