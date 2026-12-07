## Flames along the edge of a catapult's circular damage area.
import
  std/[math, sequtils],
  chroma, fixxy, vmath,
  polyworld/[pathing, shapes],
  content, maps, rendervisibility, sim

const
  CatapultSplashTicks* = (TickRate + 2) div 3
  CatapultRingRadius* = CatapultSplashRadius.toFloat32
  CircleSides = 48
  CircleDirections* = block:
    var dirs: array[CircleSides, Vec2]
    for i in 0 ..< dirs.len:
      let angle = i.float32 * (TAU.float32 / CircleSides.float32)
      dirs[i] = vec2(cos(angle), sin(angle))
    dirs
  FlameCount = 16

type
  CatapultSplash* = object
    center*: Vec2
    owner*, tick*: int32
  BlastView* = object
    world: World
    viewer: int32
    half*: float32
    allVisible: bool
    level: bool
  ClipVertex = tuple[pos: Vec3, color: Vec4]
  ClipPolygon = object
    # Clipping a triangle against four half-planes adds at most four vertices.
    vertices: array[7, ClipVertex]
    count: int

proc catapultBlastCenter*(shot: Projectile): Vec2 =
  vec2(shot.destination.x.toFloat32, shot.destination.y.toFloat32)

proc recordCatapultSplashes*(splashes: var seq[CatapultSplash], world: World) =
  for shot in world.projectileImpacts:
    if world.map.inGrid(shot.catapultSplashTile()):
      splashes.add CatapultSplash(center: shot.catapultBlastCenter(),
        owner: shot.owner, tick: world.tick)

proc catapultRingGround*(point: Vec2, half: float32): Vec3 =
  let local = point - vec2(half)
  # Just enough clearance to draw the ground mark over the visible surface.
  vec3(local.x, surfaceHeight(local.x, local.y, includeWater = true) + 0.008'f, local.y)

proc catapultImpactPoint*(shot: Projectile, half: float32): Vec3 =
  ## Shared world-space endpoint for the stone, ground marker and impact burst.
  catapultRingGround(shot.catapultBlastCenter(), half)

proc levelBlastSurface(center: Vec2, half: float32): bool =
  # Each triangular face is planar. Three corners and an interior sample of
  # each half also detect a shoreline where land crosses the water surface.
  let surface = catapultRingGround(center, half).y
  const e = 0.0001'f
  for y in floor(center.y - CatapultRingRadius).int .. floor(center.y + CatapultRingRadius).int:
    for x in floor(center.x - CatapultRingRadius).int .. floor(center.x + CatapultRingRadius).int:
      for offset in [vec2(e,e), vec2(1-e,e), vec2(e,1-e), vec2(1-e,1-e),
                     vec2(1'f/3), vec2(2'f/3)]:
        if abs(catapultRingGround(vec2(x.float32, y.float32) + offset, half).y - surface) > e:
          return false
  true

proc blastView*(world: World, viewMode, owner: int32, center: Vec2): BlastView =
  let viewer = if viewMode == owner + 1: 0'i32 else: viewMode
  let half = world.map.side.float32 * 0.5'f
  BlastView(world: world, viewer: viewer, half: half, level: levelBlastSurface(center, half),
    allVisible: world.renderAreaVisible(viewer, center.x, center.y, CatapultRingRadius))

proc clipEdge(poly: ClipPolygon, nx, nz, boundary: float32): ClipPolygon =
  if poly.count == 0: return
  var a = poly.vertices[poly.count - 1]
  var da = a.pos.x * nx + a.pos.z * nz - boundary
  for i in 0 ..< poly.count:
    let b = poly.vertices[i]
    let db = b.pos.x * nx + b.pos.z * nz - boundary
    if (da < 0 and db > 0) or (da > 0 and db < 0):
      let t = da / (da - db)
      result.vertices[result.count] = (mix(a.pos, b.pos, t), mix(a.color, b.color, t))
      inc result.count
    if db >= 0:
      result.vertices[result.count] = b
      inc result.count
    a = b
    da = db

proc emitPolygon(shapes: var ShapeRenderer, poly: ClipPolygon, grounded: bool,
    left, top, half: float32) =
  if poly.count < 3: return
  var
    points: array[7, Vec3]
    colors: array[7, ColorRGBX]
  for i in 0 ..< poly.count:
    let v = poly.vertices[i]
    points[i] = v.pos
    if grounded:
      # Sample the current tile's own side of a shared edge (cliffs or decks).
      let sample = clamp(vec2(v.pos.x, v.pos.z), vec2(left, top) + vec2(0.0001'f),
        vec2(left + 1, top + 1) - vec2(0.0001'f))
      points[i].y = catapultRingGround(sample + vec2(half), half).y
    colors[i] = rgbx(v.color.x.uint8, v.color.y.uint8, v.color.z.uint8, v.color.w.uint8)
  for i in 1 ..< poly.count - 1:
    shapes.addTriangle([points[0], points[i], points[i + 1]],
      [colors[0], colors[i], colors[i + 1]])

proc addBlastTriangle*(shapes: var ShapeRenderer, view: BlastView,
    points: array[3, Vec3], colors: array[3, ColorRGBX], grounded = false) =
  let conform = grounded and not view.level
  if view.allVisible and not conform:
    shapes.addTriangle(points, colors)
    return
  let
    lo = min(points[0], min(points[1], points[2])) + vec3(view.half, 0, view.half)
    hi = max(points[0], max(points[1], points[2])) + vec3(view.half, 0, view.half)
  var triangle = ClipPolygon(count: 3)
  for i, p in points:
    let c = colors[i]
    triangle.vertices[i] = (p, vec4(c.r.float32, c.g.float32, c.b.float32, c.a.float32))
  for y in floor(lo.z).int32 .. floor(hi.z).int32:
    for x in floor(lo.x).int32 .. floor(hi.x).int32:
      if not view.allVisible and not view.world.renderTileVisible(view.viewer, x, y): continue
      let
        left = x.float32 - view.half
        top = y.float32 - view.half
      var poly = triangle
      if lo.x < x.float32: poly = poly.clipEdge(1, 0, left)
      if hi.x > x.float32 + 1: poly = poly.clipEdge(-1, 0, -left - 1)
      if lo.z < y.float32: poly = poly.clipEdge(0, 1, top)
      if hi.z > y.float32 + 1: poly = poly.clipEdge(0, -1, -top - 1)
      if conform:
        # A decal spanning a crest sinks into the mesh unless it follows the
        # diagonal joining this tile's northeast and southwest corners.
        let diagonal = left + top + 1
        shapes.emitPolygon(poly.clipEdge(-1, -1, -diagonal), true, left, top, view.half)
        shapes.emitPolygon(poly.clipEdge(1, 1, diagonal), true, left, top, view.half)
      else:
        shapes.emitPolygon(poly, false, left, top, view.half)

proc addCatapultSplashShapes*(shapes: var ShapeRenderer,
    splashes: var seq[CatapultSplash], world: World, viewMode: int32,
    frameAlpha: float32) =
  splashes.keepItIf(world.tick - it.tick < CatapultSplashTicks)
  for splash in splashes:
    let
      view = world.blastView(viewMode, splash.owner, splash.center)
      age = float32(world.tick - splash.tick) + frameAlpha
      progress = clamp(age / CatapultSplashTicks.float32, 0'f, 1'f)
      # Flash on contact, crest within the first two ticks, then fall away.
      crest = min(1'f, 0.54'f + progress * 3'f)
      fade = min(1'f, (1'f - progress) / 0.82'f)
      edge = rgbx(255, 108, 18, uint8(222 * fade))
      hot = rgbx(255, 231, 121, uint8(249 * fade))
      red = rgbx(246, 50, 9, uint8(200 * fade))
      clear = rgbx(255, 66, 8, 0)
      innerRadius = CatapultRingRadius * (0.86'f - 0.08'f * fade)
    var outer, inner: array[CircleSides, Vec3]
    for i, dir in CircleDirections:
      outer[i] = catapultRingGround(splash.center + dir * CatapultRingRadius, view.half)
      inner[i] = catapultRingGround(splash.center + dir * innerRadius, view.half)
    for i in 0 ..< CircleSides:
      let next = (i + 1) mod CircleSides
      shapes.addBlastTriangle(view, [outer[i], outer[next], inner[next]], [hot, hot, clear], grounded = true)
      shapes.addBlastTriangle(view, [outer[i], inner[next], inner[i]], [hot, clear, clear], grounded = true)
    const Stride = CircleSides div FlameCount
    for flame in 0 ..< FlameCount:
      let
        i = flame * Stride
        a = outer[i]
        b = outer[(i + Stride) mod CircleSides]
        phase = flame.float32 * 2.39'f + splash.tick.float32 * 0.37'f
        height = (0.92'f + 0.27'f * sin(phase + age * 0.51'f) +
          0.15'f * sin(phase * 1.7'f - age * 0.32'f)) * crest * fade
        bend = mix(inner[i], inner[(i + Stride) mod CircleSides],
          0.52'f + 0.23'f * sin(phase - age * 0.42'f))
        shoulder = mix(mix(a, b, 0.30'f), bend, 0.34'f) + vec3(0, height * 0.47'f, 0)
        tip = bend + vec3(0, height, 0)
        core = mix(mix(a, b, 0.62'f), shoulder, 0.56'f)
      shapes.addBlastTriangle(view, [a, b, core], [hot, hot, hot])
      shapes.addBlastTriangle(view, [a, core, shoulder], [edge, hot, red])
      shapes.addBlastTriangle(view, [core, b, shoulder], [hot, edge, red])
      shapes.addBlastTriangle(view, [shoulder, b, tip], [red, edge, clear])
