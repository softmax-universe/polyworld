## Bake the static Sunvale island into byte-exact column and lighting textures.
import std/[algorithm, math, random]
when isMainModule:
  import traveler, menuart
  import std/os
  from pixie/fileformats/png import encodePng

const
  Size* = 1280
  SkySize* = 512
  Sea* = 24
  Tile* = 8
  Variants* = 16
  Game* = "examples/nifty_sunvale/game"
  Seed = 4219

type
  Column* = object
    ground*, wood*, bottom*, crown*: uint8
  Surface* = object
    soil*, leaves*, day*, dusk*: uint8
  CoverKind* = enum Grass, Rock, Bush
  Cover* = object
    model*, tint*: uint8
  Sprout* = object
    height*, tint*, contact*, shadow*: uint8
  Cloud* = object
    bottom*, top*, distance*: uint8
  Crown* = object
    bottom*, top*, palette*, more*: uint8
  World* = object
    crowns*: seq[Crown]
    splits: seq[tuple[index, first: int]]
    clouds*: seq[Cloud]
    cover*: seq[Cover]
    models*: seq[Sprout]
    columns*: seq[Column]
    surfaces*: seq[Surface]
    farColumns*: seq[Column]
    farSurface*: seq[Surface]
    bounds*: seq[array[4, uint8]]

func blend(a, b, f: float): float = a + (b - a) * f

func smooth(a, b, t: float): float =
  let f = clamp((t - a) / (b - a), 0.0, 1.0)
  f * f * (3 - 2 * f)

func hash(x, z: int): float =
  var n = uint32(x) * 0x8da6b343'u32 + uint32(z) * 0xd8163841'u32 + Seed
  n = (n xor (n shr 16)) * 0x7feb352d'u32
  n = (n xor (n shr 15)) * 0x846ca68b'u32
  float(n xor (n shr 16)) / 2147483648.0 - 1

func noise(x, z, span: float): float =
  let
    u = x / span
    v = z / span
    i = floor(u).int
    j = floor(v).int
    a = smooth(0, 1, u - i.float)
    b = smooth(0, 1, v - j.float)
  blend(blend(hash(i, j), hash(i + 1, j), a),
        blend(hash(i, j + 1), hash(i + 1, j + 1), a), b)

func sq(v: float): float = v * v

func land(x, z: float): tuple[ground, soil: uint8] =
  # Warp the ridgelines independently of the river. The low pass between
  # the two northern ranges lets the setting sun reach the valley floor.
  let
    rough = noise(x, z, 26) * 0.7 + noise(x, z, 11) * 0.3
    hill = noise(x, z, 113) * 15 + noise(x, z, 54) * 6 + rough * 3.2
    u = x + 39 * noise(x + 311, z, 93) + 12 * rough
    v = z + 36 * noise(x, z + 701, 85) + 8 * rough
    coast = sqrt(sq((u - 640) / 608) + sq((v - 640) / 600))
  var mountain = 0.0
  for (a, b, height, radius) in [(272, 420, 165, 244), (390, 304, 178, 225),
      (480, 220, 133, 187), (955, 305, 141, 196), (1093, 483, 168, 244),
      (964, 571, 117, 171), (223, 805, 122, 209), (420, 1020, 93, 170),
      (1058, 880, 128, 211), (822, 1090, 84, 162)]:
    let d = sqrt(sq(u - a.float) + sq(v - b.float)) / radius.float
    if d < 1:
      let ridge = (1.0 - smooth(0, 1, d)) * 0.72 + (1.0 - d) * 0.28
      mountain = max(mountain, 0.87 * height.float * ridge)
  let
    rock = mountain * (1.0 + rough * 0.08)
    # Short, steep escarpments break up the long grassy slopes.
    shelf = smooth(0.47, 0.66, noise(u + 20, v, 86) + rough * 0.12) * 21
    highland = 20 + hill + rock + shelf
    river = 605 + 64 * sin((z - 630) * 0.014) + 32 * sin((z - 480) * 0.026)
    width = 16 + 6 * sin(z * 0.032) + 50 * exp(-sq((z - 571) / 64)) +
      29 * exp(-sq((z - 959) / 73))
    bank = abs(x - river) - width + rough * 4
    valley = blend(clamp(bank * 0.28, -11.0, 5.0), highland, smooth(4, 121, bank))
    elevation = blend(valley, -15, smooth(0.84, 1.0, coast))
    h = clamp(round(elevation).int + Sea, 1, 230)
    trail = river + 71 + 18 * sin(z * 0.026 + 2) + 9 * sin(z * 0.058)
    fork = river - 80 + 32 * sin(z * 0.019)
    path = min(abs(x - trail), abs(x - fork))
    meadow = noise(x + 730, z, 72) * 0.6 + noise(x, z + 247, 24) * 0.4
  var soil = clamp(66 + int(meadow * 37) + int(hill), 16, 120)
  if h <= Sea + 1 + int(rough * 1.5): soil = 1
  elif h > 138 + int(rough * 20): soil = 4
  elif rock + 16 * rough > 49 or (shelf > 3 and shelf < 19): soil = 3
  elif path < 3.6 + rough * 0.9: soil = 2
  (h.uint8, soil.uint8)

proc tree(world: var World, branches: var seq[seq[Crown]], rng: var Rand, x, z: int) =
  # Connected lobes with open space below them. A column can contain
  # a trunk, a canopy, or both. The trunk never replaces the ground.
  let
    base = world.columns[z * Size + x].ground.int
    scale = rng.rand(0.61 .. 1.33)
    top = base + int(11 * scale)
    hue = if rng.rand(100) < 7: rng.rand(205..249) else: rng.rand(1..174)
  for dz in -2..2:
    for dx in -2..2:
      let
        d = abs(dx) + abs(dz)
        index = (z + dz) * Size + x + dx
      if d <= 1 or (d == 2 and scale > 1.13 and abs(dx) == 1):
        world.columns[index].wood = (top + 2).uint8
      elif d == 2 and rng.rand(2) != 0:
        world.columns[index].wood = (base + rng.rand(1..3)).uint8
  let lobes = rng.rand(4..7)
  let angle = rng.rand(2 * PI)
  for lobe in 0..lobes:
    let
      a = angle + 2 * PI * lobe.float / lobes.float
      spread = if lobe == 0: 0.0 else: scale * rng.rand(3.4 .. 6.9)
      cx = x + round(cos(a) * spread).int
      cz = z + round(sin(a) * spread).int
      cy = top + (if lobe == 0: int(2.8 * scale) else: rng.rand(-2..2))
      radius = scale * (if lobe == 0: 6.6 else: rng.rand(3.8 .. 6.0))
      tall = radius * rng.rand(0.57 .. 0.88)
      bound = ceil(radius).int
      color = clamp(hue + rng.rand(-13..13), 1, 255).uint8
    for dz in -bound..bound:
      for dx in -bound..bound:
        let d = 1 - float(dx * dx + dz * dz) / sq(radius)
        if d <= 0: continue
        let
          height = max(1, round(tall * sqrt(d)).int)
          i = (cz + dz) * Size + cx + dx
          c = addr world.columns[i]
          lo = max(c.ground.int + 1, cy - height)
          hi = cy + height
        if hi <= lo: continue
        branches[i].add Crown(bottom: lo.uint8, top: hi.uint8, palette: color)

proc mergeCrowns*(lobes: var seq[Crown]) =
  # Work down from the treetops. Only intervals sharing a face or
  # overlapping in Y can become one solid run of leaves.
  if lobes.len < 2: return
  lobes.sort(proc(a, b: Crown): int = cmp(b.top, a.top))
  var last = 0
  for j in 1..<lobes.len:
    if lobes[j].top >= lobes[last].bottom:
      lobes[last].bottom = min(lobes[last].bottom, lobes[j].bottom)
    else:
      inc last
      lobes[last] = lobes[j]
  lobes.setLen(last + 1)

proc finishTrees(world: var World, branches: var seq[seq[Crown]]) =
  for i, lobes in branches.mpairs:
    if lobes.len == 0: continue
    mergeCrowns(lobes)
    # Keep the highest run inline for shadow sweeps, LOD and tile bounds.
    let high = lobes[0]
    doAssert high.bottom < 128
    world.columns[i].bottom = high.bottom
    world.columns[i].crown = high.top
    world.surfaces[i].leaves = high.palette
    if lobes.len > 1:
      doAssert lobes.len <= 3, "More than three leaf runs at column " & $i
      doAssert world.crowns.len < 32768, "Crown index exceeds 15 bits"
      world.splits.add (i, world.crowns.len)
      for j, lobe in lobes:
        var run = lobe
        run.more = uint8(lobes.len - j - 1)
        world.crowns.add run
  world.crowns.setLen(max(1, (world.crowns.len + 255) div 256) * 256)

proc packedColumns*(world: World): seq[Column] =
  # Tree heights fit in seven bits. Tag only split columns with the
  # high bit and use the other 15 bits to address the first run.
  result = world.columns
  for (i, first) in world.splits:
    result[i].bottom = uint8(128 + first div 256)
    result[i].crown = uint8(first mod 256)

func peak(c: Column): uint8 = max(c.ground, max(c.wood, c.crown))

proc bakeSun(columns: openArray[Column], surfaces: var seq[Surface], scale: int) =
  # Shear each scanline into light space and carry the highest shadow
  # forward. Store its absolute altitude so faces and mist share the light.
  let stride = Size div scale
  for (slope, rise, sunset) in [(0.42, 0.96, false), (0.13, 0.078, true)]:
    for start in 0 ..< stride + int(ceil(slope * stride.float)):
      var shadow = 0.0
      for z in 0..<stride:
        let x = start - int(round(z.float * slope))
        if x >= stride: continue
        if x < 0: break
        let i = z * stride + x
        if sunset: surfaces[i].dusk = uint8(round(shadow))
        else: surfaces[i].day = uint8(round(shadow))
        shadow = max(0.0, max(shadow, columns[i].peak.float) - rise * scale.float)

proc downsample(world: var World) =
  # Aggregate the whole footprint, including the share of dry land.
  # A single tap at the center would lose thin river bends and tree lines.
  const
    Stride = Size div Tile
    Count = Tile * Tile
  func snap(sum, n: int): int =
    ((sum + n * Tile div 2) div (n * Tile)) * Tile
  world.farColumns.setLen(Stride * Stride)
  world.farSurface.setLen(Stride * Stride)
  for z in 0..<Stride:
    for x in 0..<Stride:
      var
        ground, land, grass, grassTone, leaves, leafTone, top: int
        soil: array[5, int]
      for dz in 0..<Tile:
        for dx in 0..<Tile:
          let
            i = (z * Tile + dz) * Size + x * Tile + dx
            c = world.columns[i]
            s = world.surfaces[i]
          ground += c.ground.int
          if c.ground > Sea: inc land
          if s.soil >= 16:
            inc grass
            grassTone += s.soil.int
          else:
            inc soil[s.soil]
          if c.crown != 0:
            inc leaves
            top += c.crown.int
            leafTone += s.leaves.int
      let
        j = z * Stride + x
        c = addr world.farColumns[j]
        s = addr world.farSurface[j]
        h = snap(ground, Count)
      if land * 2 > Count: c.ground = max(Sea + Tile, h).uint8
      else: c.ground = min(Sea, h).uint8
      var dominant = 1
      for material in 2..4:
        if soil[material] > soil[dominant]: dominant = material
      if grass > soil[dominant]: s.soil = (grassTone div grass).uint8
      else: s.soil = dominant.uint8
      # Forests become solid masses of foliage, anchored to the new
      # terrace instead of leaving floating crowns and oversized trunks.
      if leaves >= Count div 4 and c.ground > Sea:
        c.bottom = c.ground
        c.crown = max(c.ground.int + Tile, snap(top, leaves)).uint8
        s.leaves = (leafTone div leaves).uint8
  bakeSun(world.farColumns, world.farSurface, Tile)

func kind*(model: uint8): CoverKind =
  CoverKind((model.int - 1) div Variants)

proc makeModels(world: var World) =
  # One 8x8 height field per model. All three axes use 1/8-block units.
  var rng = initRand(Seed + 1)
  for model in 1..3 * Variants:
    var shape: array[64, Sprout]
    let plant = kind(model.uint8)
    case plant
    of Grass:
      # Short, spreading clumps and taller, narrower tufts. Move the
      # centre within the tile to break up rows of neighbouring plants.
      let
        cx = rng.rand(2..5)
        cz = rng.rand(2..5)
        height = rng.rand(3..6)
        spread = if height >= 5: 2 else: 3
      for blade in 1..rng.rand(5..12):
        let
          x = clamp(cx + rng.rand(-spread..spread), 0, 7)
          z = clamp(cz + rng.rand(-spread..spread), 0, 7)
          d = max(abs(x - cx), abs(z - cz))
          h = max(1, height - d + rng.rand(-1..1))
          tint = rng.rand(55..233).uint8
        if h > 1 or d < 2:
          shape[z * 8 + x] = Sprout(height: h.uint8, tint: tint)
      shape[cz * 8 + cx] = Sprout(height: height.uint8, tint: 199)
    of Rock, Bush:
      let bush = plant == Bush
      for lobe in 0..(if bush: 4 else: 2):
        let
          cx = if lobe == 0: rng.rand(3..4) else: rng.rand(1..6)
          cz = if lobe == 0: rng.rand(3..4) else: rng.rand(1..6)
          radius = if lobe == 0: rng.rand(2.45..3.5) else: rng.rand(1.25..2.6)
          tall = radius * (if bush: rng.rand(1.55..2.15) else: rng.rand(0.72..1.22))
          tint = rng.rand(24..192)
        for z in 0..7:
          for x in 0..7:
            let d = 1 - float((x-cx)*(x-cx) + (z-cz)*(z-cz)) / sq(radius)
            if d <= 0: continue
            let
              p = addr shape[z * 8 + x]
              y = max(1, round(tall * sqrt(d)).int)
            if y > p.height.int:
              p.height = y.uint8
              p.tint = (tint + rng.rand(40)).uint8
              if bush and model mod 3 == 0 and rng.rand(15) == 0: p.tint = 255
    # Pad by one block on each side so the shadow can cross onto
    # adjacent ground at the same elevation.
    for z in -8..15:
      for x in -8..15:
        var contact, shadow = 0.0
        for v in 0..7:
          for u in 0..7:
            let
              height = shape[v * 8 + u].height.float
              dx = (x - u).float
              dz = (z - v).float
            if height == 0: continue
            contact = max(contact, 1.0 - smooth(0, 3.0, sqrt(sq(dx) + sq(dz))))
            if dz >= 0 and dz <= height:
              shadow = max(shadow, 1.0 - smooth(0.25, 1.25, abs(dx + 0.42 * dz)))
        var p: Sprout
        if x in 0..7 and z in 0..7: p = shape[z * 8 + x]
        p.contact = uint8(contact * 255)
        p.shadow = uint8(shadow * 255)
        world.models.add p

func shoreDistances(world: World): seq[uint8] =
  # Two distance sweeps from the actual waterline. Count three units
  # per straight step and four per diagonal, saturating beyond the bank.
  result = newSeq[uint8](Size * Size)
  for i, c in world.columns:
    if c.ground > Sea: result[i] = 60
  for direction in [1, -1]:
    for row in 1 ..< Size - 1:
      for col in 1 ..< Size - 1:
        let i = if direction == 1: row * Size + col else: Size * Size - 1 - row * Size - col
        let prev = i - direction * Size
        result[i] = min(result[i], min(
          min(result[i - direction], result[prev]) + 3,
          min(result[prev - 1], result[prev + 1]) + 4))

proc scatter(world: var World) =
  let shore = world.shoreDistances()
  world.cover.setLen(Size * Size)
  for z in 5 ..< Size - 5:
    for x in 5 ..< Size - 5:
      let
        i = z * Size + x
        c = world.columns[i]
        soil = world.surfaces[i].soil
        h = c.ground.int
      if h <= Sea or soil in [2'u8, 4] or c.wood != 0: continue

      # Measure the slope across several terraces. One isolated step
      # should not break a meadow, but a cliff or a steep bank should.
      var
        low = h
        high = h
        grove = false
      for d in [-1, 1, -Size, Size]:
        let other = world.columns[i + d * 3].ground.int
        low = min(low, other)
        high = max(high, other)
        if world.columns[i + d * 5].crown > 0: grove = true
      let
        u = x.float
        v = z.float
        steep = smooth(2, 6, float(high - low))
        plain = 1.0 - smooth(Sea + 10, Sea + 52, h.float)
        wet = (1.0 - smooth(12, 54, shore[i].float)) * (1.0 - smooth(Sea + 4, Sea + 13, h.float))
        # Broad swathes, ragged edges and small islands of growth.
        patch = 0.43 * noise(u + 71, v, 19) + 0.37 * noise(u, v + 401, 6.5) +
          0.20 * noise(u + 823, v, 2.4)
        growth = smooth(0.02, 0.42, patch + 0.16 * wet)
        roll = 0.5 + 0.5 * hash(x + 4927, z + 1857)
        gravel = smooth(0.08, 0.57, noise(u + 514, v, 5.5))
        exposed = if soil == 3: 1.0 else: steep
        rock = (0.0005 + 0.003 * wet + 0.021 * exposed) * (0.14 + gravel)
      var plant: CoverKind
      if roll < rock:
        plant = Rock
      elif soil >= 16 and steep < 1.0:
        let
          edge = if grove and c.crown == 0: 0.035 else: 0.002
          bush = (edge + wet * 0.008) * (0.15 + growth) * (1.0 - steep)
          grass = (0.003 + growth * (0.26 + wet * 0.17)) *
            (0.04 + 0.96 * plain) * (1.0 - steep)
        if roll < rock + bush: plant = Bush
        elif c.crown == 0 and roll < rock + bush + grass: plant = Grass
        else: continue
      else: continue
      let
        variation = hash(x + 771, z + 3573)
        variant = clamp(int((variation + 1.0) * 0.5 * Variants), 0, Variants - 1)
      world.cover[i].model = uint8(plant.ord * Variants + variant + 1)
      if plant == Grass:
        let warmth = 0.50 + 0.32 * noise(u, v + 96, 9) - 0.30 * wet + variation * 0.16
        world.cover[i].tint = uint8(round(clamp(warmth, 0.0, 1.0) * 3))

proc packedCover*(world: World): seq[array[4, uint8]] =
  # Four independent tiles per pixel. Each channel holds a six-bit
  # model number and two bits of colour variation.
  static: doAssert 3 * Variants < 64 and Size mod 2 == 0
  const width = Size div 2
  result.setLen(width * width)
  for i, item in world.cover:
    if item.model == 0: continue
    let
      x = i mod Size
      z = i div Size
    result[(z div 2) * width + x div 2][(z mod 2) * 2 + x mod 2] =
      item.model + item.tint * 64

func skyIndex(x, z: int): int =
  # Wrap both the lobes and the empty-space distances at the wind seam.
  (z and (SkySize - 1)) * SkySize + (x and (SkySize - 1))

proc makeClouds(world: var World) =
  var rng = initRand(Seed + 3)
  world.clouds.setLen(SkySize * SkySize)
  # A taller billow surrounded by overlapping, lower puffs. Round the
  # two surfaces separately so the undersides have steps of their own.
  for cluster in 0..<166:
    let
      x = rng.rand(SkySize - 1)
      z = rng.rand(SkySize - 1)
      y = rng.rand(6..10)
      radius = rng.rand(3.8..6.6)
      angle = rng.rand(2 * PI)
      lobes = rng.rand(4..8)
    for i in 0..lobes:
      let
        a = angle + 2 * PI * i.float / lobes.float
        spread = if i == 0: 0.0 else: radius * rng.rand(0.72..1.35)
        cx = x + round(cos(a) * spread * 1.18).int
        cz = z + round(sin(a) * spread * 0.85).int
        cy = y + (if i == 0: 2 else: rng.rand(-1..1))
        r = radius * (if i == 0: 1.0 else: rng.rand(0.48..0.86))
        bound = ceil(r).int
      for dz in -bound..bound:
        for dx in -bound..bound:
          let d = sq(r) - float(dx * dx + dz * dz)
          if d <= 0: continue
          let
            h = sqrt(d)
            lo = uint8(cy - max(1, round(h * 0.74).int))
            hi = uint8(cy + max(1, round(h).int))
            c = addr world.clouds[skyIndex(cx + dx, cz + dz)]
          if c.top == 0 or lo < c.bottom: c.bottom = lo
          c.top = max(c.top, hi)

  # Eight-neighbour flood from occupied columns. A ray can jump to
  # the edge of this entire empty square without missing a voxel.
  var queue: seq[int]
  for i, c in world.clouds.mpairs:
    if c.top > 0: queue.add i
    else: c.distance = high(uint8)
  var head = 0
  while head < queue.len:
    let i = queue[head]
    inc head
    for dz in -1..1:
      for dx in -1..1:
        let j = skyIndex(i mod SkySize + dx, i div SkySize + dz)
        if world.clouds[j].distance == high(uint8):
          world.clouds[j].distance = world.clouds[i].distance + 1
          queue.add j

proc generate*(): World =
  result.makeClouds()
  result.columns.setLen(Size * Size)
  result.surfaces.setLen(Size * Size)
  for z in 0..<Size:
    for x in 0..<Size:
      let i = z * Size + x
      (result.columns[i].ground, result.surfaces[i].soil) = land(x.float, z.float)
  var rng = initRand(Seed)
  var branches = newSeq[seq[Crown]](Size * Size)
  for z in countup(24, Size - 40, 13):
    for x in countup(24, Size - 40, 13):
      let
        u = x + rng.rand(11)
        v = z + rng.rand(11)
        i = v * Size + u
        c = result.columns[i]
        grove = noise(u.float + 136, v.float, 57)
      if result.surfaces[i].soil < 16 or c.ground < Sea + 4 or c.ground > 97 or
          branches[i].len > 0 or rng.rand(1.0) > 0.33 + grove * 0.56: continue
      var flat = true
      for off in [-3, 3, -3 * Size, 3 * Size]:
        if abs(result.columns[i + off].ground.int - c.ground.int) > 2: flat = false
      if flat: result.tree(branches, rng, u, v)
  result.finishTrees(branches)
  result.scatter()
  result.makeModels()
  bakeSun(result.columns, result.surfaces, 1)
  result.downsample()
  # Store three conservative maxima per 8x8 tile, so a ray can skip
  # 128, 32 or 8 columns based on a single texture lookup.
  let stride = Size div Tile
  result.bounds.setLen(stride * stride)
  for i, c in result.farColumns:
    result.bounds[i][3] = c.ground
  for channel, span in [Tile, 32, 128]:
    for z in countup(0, Size - 1, span):
      for x in countup(0, Size - 1, span):
        var high = 0'u8
        for j in z..<z + span:
          for i in x..<x + span:
            high = max(high, result.columns[j * Size + i].peak)
        # Culling must be conservative at both endpoints of the LOD blend.
        for j in countup(z, z + span - 1, Tile):
          for i in countup(x, x + span - 1, Tile):
            high = max(high, result.farColumns[j div Tile * stride + i div Tile].peak)
        for j in countup(z, z + span - 1, Tile):
          for i in countup(x, x + span - 1, Tile):
            result.bounds[j div Tile * stride + i div Tile][channel] = high

proc walkMap*(world: World): seq[array[3, uint8]] =
  ## Pixie reads straight RGB from an opaque image. Three consecutive
  ## heights per pixel keep both dimensions below its 1024-pixel limit.
  const width = Size div 2
  result.setLen(width * ((Size * Size + 3 * width - 1) div (3 * width)))
  for i, c in world.columns:
    result[i div 3][i mod 3] = if c.wood != 0: 255'u8 else: c.ground

when isMainModule:
  proc save[T](name: string, data: seq[T], width: int) =
    writeFile(Game / name, encodePng(width, data.len div width, sizeof(T), data[0].addr, data.len * sizeof(T)))
  let world = generate()
  save("columns.png", world.packedColumns(), Size)
  save("crowns.png", world.crowns, 256)
  save("surface.png", world.surfaces, Size)
  save("bounds.png", world.bounds, Size div Tile)
  save("cover.png", world.packedCover(), Size div 2)
  save("models.png", world.models, 24)
  save("far_columns.png", world.farColumns, Size div Tile)
  save("far_surface.png", world.farSurface, Size div Tile)
  save("clouds.png", world.clouds, SkySize)
  save("walk.png", world.walkMap(), Size div 2)
  save("traveler.png", traveler(), AtlasWidth)
  save("menu.png", menuArt(), MenuWidth)
