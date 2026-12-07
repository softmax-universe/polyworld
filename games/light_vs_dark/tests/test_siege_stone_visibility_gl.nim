import
  std/[math, os],
  chroma, opengl, vmath, windy,
  polyworld/[common, particles, particleshaders, pathing, rtscameras, shapes],
  ../[siegesplashes, siegestones, siegestonerenderer, siegewarnings],
  trafficfixture

const Size = 256

let window = newWindow("LvD stone fragment visibility", ivec2(Size, Size),
  visible = false, vsync = false)
window.makeContextCurrent()
loadExtensions()
var framebuffer, texture, depth: GLuint
glGenFramebuffers(1, framebuffer.addr)
glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
glGenTextures(1, texture.addr)
glBindTexture(GL_TEXTURE_2D, texture)
glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, Size, Size, 0,
  GL_RGBA, GL_UNSIGNED_BYTE, nil)
glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
  GL_TEXTURE_2D, texture, 0)
glGenRenderbuffers(1, depth.addr)
glBindRenderbuffer(GL_RENDERBUFFER, depth)
glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24, Size, Size)
glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT,
  GL_RENDERBUFFER, depth)
doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
let
  stone = loadSiegeStone(DataRoot / "vehicles/catapult-game.glb")
  view = lookAt(vec3(0, 3, 0), vec3(0), vec3(0, 0, -1))
  projection = ortho(-0.35'f, 0.35'f, -0.35'f, 0.35'f, 0.1'f, 10'f)
  matrix = projection * view
var renderer = initSiegeStoneRenderer(stone)

proc capture(
    sight: openArray[uint8], clip: bool,
    origin = vec2(-1), width = 2
): seq[uint8] =
  ## Renders the actual stone with the production per-fragment sight shader.
  renderer.updateSight(sight, width, origin)
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glViewport(0, 0, Size, Size)
  glDepthMask(GL_TRUE)
  glClearColor(0, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
  glDisable(GL_DEPTH_TEST)
  glDepthMask(GL_FALSE)
  glEnable(GL_BLEND)
  glEnable(GL_CULL_FACE)
  glActiveTexture(GL_TEXTURE2)
  renderer.drawStone(vec3(0), 0, matrix, clip)
  var mask: GLboolean
  var active: GLint
  glGetBooleanv(GL_DEPTH_WRITEMASK, mask.addr)
  glGetIntegerv(GL_ACTIVE_TEXTURE, active.addr)
  doAssert mask == GL_FALSE
  doAssert glIsEnabled(GL_DEPTH_TEST) == GL_FALSE
  doAssert glIsEnabled(GL_BLEND) == GL_TRUE
  doAssert glIsEnabled(GL_CULL_FACE) == GL_TRUE
  doAssert active == GL_TEXTURE2.GLint
  result = newSeq[uint8](Size * Size * 4)
  glReadPixels(0, 0, Size, Size, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)
  doAssert glGetError() == GL_NO_ERROR

proc count(pixels: seq[uint8]): int =
  ## Counts non-background color samples.
  for i in 0 ..< Size * Size:
    if pixels[i * 4] != 0 or pixels[i * 4 + 1] != 0 or
      pixels[i * 4 + 2] != 0:
        inc result

let
  full = capture([255'u8, 255, 255, 255], true)
  hidden = capture([0'u8, 0, 0, 0], true)
  owned = capture([0'u8, 0, 0, 0], false)
  boundary = capture([255'u8, 0, 255, 0], true)
doAssert full.count > 1000
doAssert hidden.count == 0, "Enemy stone must disappear outside current sight"
doAssert owned == full, "Owned stone must stay fully visible through fog"
doAssert boundary.count > 100 and boundary.count < full.count
var
  visibleEdgePixels: int
  depths = newSeq[float32](Size * Size)
glReadPixels(0, 0, Size, Size, GL_DEPTH_COMPONENT, cGL_FLOAT, depths[0].addr)
for y in 0 ..< Size:
  for x in 0 ..< Size:
    let offset = (y * Size + x) * 4
    if x >= Size div 2:
      doAssert boundary[offset] == 0 and boundary[offset + 1] == 0 and
        boundary[offset + 2] == 0,
        "Enemy stone fragments must not spill across a sight-cell boundary"
      doAssert depths[y * Size + x] == 1,
        "Discarded fragments must not write depth into hidden terrain"
    else:
      for channel in 0 ..< 4:
        doAssert boundary[offset + channel] == full[offset + channel],
          "Visible stone fragments must retain their original color"
      if boundary[offset] > 0:
        inc visibleEdgePixels
        doAssert depths[y * Size + x] < 1,
          "Visible opaque stone fragments must write depth"
doAssert visibleEdgePixels > 100
doAssert capture([255'u8, 255, 255, 255], true, vec2(2)).count == 0
doAssert capture([255'u8], true).count == 0
doAssert capture([], true).count == full.count
renderer.close()
renderer.close()

block burningStoneInFlight:
  let
    muzzle = vec3(-2, 0, 0)
    landing = vec3(2, 0, 0)
    flightView = lookAt(vec3(0, 0, 5), vec3(0), vec3(0, 1, 0))
    flightMatrix = ortho(-2'f, 2'f, -2'f, 2'f, 0.1'f, 10'f) * flightView
    fullSight = [255'u8, 255, 255, 255]
    halfSight = [255'u8, 0, 255, 0]
    emptySight = [0'u8, 0, 0, 0]
  var effects = initParticleSystem()
  proc trailFrame(elapsed: float32, sight: openArray[uint8], viewer = 1'i32): seq[uint8] =
    glDepthMask(GL_TRUE)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    let flight = ParticleFlight(kind: SiegeFireTrail, owner: 0, origin: muzzle,
      target: landing, elapsed: elapsed, duration: 1, seed: 37)
    effects.drawParticles(flightMatrix, vec3(1, 0, 0), vec3(0, 1, 0), vec3(0, 0, -1),
      visibility = sight, visibilityWidth = 2, visibilityOrigin = vec2(-1),
      viewer = viewer, clipToSight = true, flights = [flight])
    result = newSeq[uint8](Size * Size * 4)
    glReadPixels(0, 0, Size, Size, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)
    doAssert glGetError() == GL_NO_ERROR
  let
    lit = trailFrame(0.5'f, [], viewer = -1)
    clipped = trailFrame(0.5'f, halfSight)
    ownedTrail = trailFrame(0.5'f, emptySight, viewer = 0)
    seen = trailFrame(0.5'f, fullSight)
    head = siegeFlightPosition(muzzle, landing, 0.5'f)
  doAssert ownedTrail == lit and trailFrame(0.5'f, emptySight).count == 0
  doAssert clipped.count > 0 and clipped.count < seen.count
  var flameAtStone = false
  for y in 0 ..< Size:
    for x in 0 ..< Size:
      let offset = (y * Size + x) * 4
      for channel in 0 ..< 3:
        if x < Size div 2:
          doAssert clipped[offset + channel] == seen[offset + channel]
        else:
          doAssert clipped[offset + channel] == 0
      let worldPoint = vec2((x.float32 + 0.5'f) * 4 / Size - 2,
        (y.float32 + 0.5'f) * 4 / Size - 2)
      if length(worldPoint - vec2(head.x, head.y)) < 0.24'f and
          lit[offset] > 80 and lit[offset + 2] < lit[offset] div 2:
        flameAtStone = true
  doAssert flameAtStone, "Fire must follow the raised stone at the apex of its arc"
  doAssert trailFrame(0.75'f, [], viewer = -1) != lit
  effects.advanceParticles(4)
  doAssert trailFrame(0.5'f, [], viewer = -1) == lit,
    "A paused or rewound flight must use its simulation age"
  effects.closeParticles()

block warningAndFireMatchTheDamageCircle:
  const
    Radius = CatapultSplashRadius.toFloat32
    ViewWidth = 2 * Radius + 0.8'f
  let
    world = trafficFixture(0, "open").world
    shooter = world.spawnUnit(0, CatapultUnit, tile2(20, 20))
    half = world.map.side.float32 * 0.5'f
  doAssert world.applyAttackGround(0, shooter, 27, 20, offset = fixedVec2(0.25'fx, -0.125'fx))
  var stone: Projectile
  for _ in 0 ..< 5 * TickRate:
    world.tickWorld(nil)
    for shot in world.projectiles:
      if shot.sourceId == shooter and shot.impactTick > 0: stone = shot
    if stone.impactTick > 0: break
  doAssert stone.impactTick > world.tick and stone.catapultSplashTile() == tile2(27, 20)
  let
    aim = vec2(stone.destination.x.toFloat32, stone.destination.y.toFloat32)
    center = vec2(27.5'f, 20.5'f)
    target = vec3(center.x - half, 0, center.y - half)
    topView = ortho(-ViewWidth / 2, ViewWidth / 2, -ViewWidth / 2, ViewWidth / 2, 0.1'f, 10'f) *
      lookAt(target + vec3(0, 5, 0), target, vec3(0, 0, -1))
  var ring = initShapeRenderer()
  proc captureShapes(matrix = topView): seq[uint8] =
    glDepthMask(GL_TRUE)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    ring.draw(matrix)
    result.setLen(Size * Size * 4)
    glReadPixels(0, 0, Size, Size, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)
    ring.clear()
  proc renderWarning(mode: int32, viewProjection = topView): seq[uint8] =
    ring.addCatapultWarning(world, mode, stone, center, 0)
    captureShapes(viewProjection)
  proc revealWestSide() =
    for y in 18'i32 .. 22:
      for x in 25'i32 .. 27:
        world.visibleStamp[1][world.map.tileIndex(x, y)] = world.visionGeneration[1]
  let warning = renderWarning(0)
  # Recover the painted footprint in world space from opposite oblique views.
  # A height offset moves the apparent center in opposite directions as the camera turns.
  let
    clicked = vec3(aim.x - half, surfaceHeight(aim.x - half, aim.y - half, true), aim.y - half)
    impact = stone.catapultImpactPoint(half)
  doAssert length(impact - clicked) < 0.012'f
  for offset in [vec3(1.6'f, 2.8'f, 2.2'f), vec3(-1.6'f, 2.8'f, -2.2'f)]:
    let
      camera = perspective(45'f, 1'f, 0.1'f, 10'f) *
        lookAt(clicked + offset, clicked, vec3(0, 1, 0))
      pixels = renderWarning(0, camera)
    var lo = vec2(1e6'f)
    var hi = vec2(-1e6'f)
    for y in 0 ..< Size:
      for x in 0 ..< Size:
        if pixels[(y * Size + x) * 4] == 0: continue
        let
          screen = vec2(x.float32 + 0.5'f, Size.float32 - y.float32 - 0.5'f)
          ground = pickGroundPoint(screen, vec2(Size.float32), camera, clicked.y)
          mapPoint = vec2(ground.x + half, ground.z + half)
        lo = min(lo, mapPoint)
        hi = max(hi, mapPoint)
    doAssert length((lo + hi) * 0.5'f - aim) < 0.025'f
    doAssert length(lo - (aim - vec2(Radius))) < 0.03'f
    doAssert length(hi - (aim + vec2(Radius))) < 0.03'f
  block ridgeThroughWarning:
    let
      savedLayers = layers
      ridge = QuadLayer(originX: GridTiles div 2 + 27 - half.int,
        originZ: GridTiles div 2 + 19 - half.int, width: 2, depth: 3)
    for z in 0 ..< ridge.depth:
      ridge.tiles.add Tile(flags: TileExists, tops: [0'i16, 4, 0, 4])
      ridge.tiles.add Tile(flags: TileExists, tops: [4'i16, 0, 4, 0])
    installImmutableLayers(@[ridge])
    glDepthMask(GL_TRUE)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    for x in 27 .. 28:
      let
        left = x.float32 - half
        right = left + 1
        leftY = if x == 27: 0'f else: 0.5'f
        rightY = 0.5'f - leftY
      ring.addQuad(vec3(left, leftY, 19 - half), vec3(right, rightY, 19 - half),
        vec3(right, rightY, 22 - half), vec3(left, leftY, 22 - half), rgbx(0, 0, 0, 255))
    ring.draw(topView, opaque = true)
    ring.clear()
    ring.addCatapultWarning(world, 0, stone, center, 0)
    ring.draw(topView)
    ring.clear()
    var painted = newSeq[uint8](Size * Size * 4)
    glReadPixels(0, 0, Size, Size, GL_RGBA, GL_UNSIGNED_BYTE, painted[0].addr)
    for y in 0 ..< Size:
      for x in 0 ..< Size:
        let ground = center + vec2((x.float32 + 0.5'f) / Size - 0.5'f,
          0.5'f - (y.float32 + 0.5'f) / Size) * ViewWidth
        if length(ground - aim) < Radius - ViewWidth / Size:
          doAssert painted[(y * Size + x) * 4] > 0, "The ridge must not mask one side of the warning"
    installImmutableLayers(savedLayers)
  doAssert renderWarning(1) == warning and renderWarning(2).count == 0
  revealWestSide()
  let partialWarning = renderWarning(2)
  doAssert partialWarning.count > 0 and partialWarning.count < warning.count

  var splashes: seq[CatapultSplash]
  while world.tick < stone.impactTick:
    world.tickWorld(nil)
    splashes.recordCatapultSplashes(world)
  doAssert world.projectileImpacts.len == 1 and splashes.len == 1
  proc renderRing(mode: int32, matrix = topView): seq[uint8] =
    ring.addCatapultSplashShapes(splashes, world, mode, 0)
    captureShapes(matrix)
  for stamp in world.visibleStamp[1].mitems: stamp = 0
  let fire = renderRing(0)
  doAssert fire.count > 500
  doAssert renderRing(1) == fire and renderRing(2).count == 0
  revealWestSide()
  let partial = renderRing(2)
  doAssert partial.count > 0 and partial.count < fire.count
  for y in 0 ..< Size:
    for x in 0 ..< Size:
      let
        pixel = (y * Size + x) * 4
        dx = ((x.float32 + 0.5'f) / Size - 0.5'f) * ViewWidth
        dz = (0.5'f - (y.float32 + 0.5'f) / Size) * ViewWidth
        point = center + vec2(dx, dz)
        distance = length(point - aim)
      # Allow one pixel at the rim for the inscribed polygon and rasterization.
      if distance < Radius - ViewWidth / Size:
        doAssert warning[pixel] > 0, "Interior of the circular damage area must be marked"
      if distance > Radius + ViewWidth / Size:
        doAssert warning[pixel] == 0 and fire[pixel] == 0, "Safe ground must be clear"
      if distance < Radius * 0.6'f:
        doAssert fire[pixel] == 0, "Impact flames should leave the center open"
      if distance >= Radius * 0.93'f and distance <= Radius * 0.97'f:
        doAssert fire[pixel] > 0, "The impact should light the circumference on every side"
      if point.x >= 28:
        doAssert partialWarning[pixel] == 0 and partial[pixel] == 0

  # A side view measures the upward splash independently of the ground radius.
  let sideView = ortho(-ViewWidth / 2, ViewWidth / 2, 0'f, 2'f, 0.1'f, 10'f) *
    lookAt(target + vec3(0, 0, 5), target, vec3(0, 1, 0))
  let impactTick = world.tick
  var highestPixel = 0
  for elapsed in 0 .. 2:
    world.tick = impactTick + elapsed.int32
    let silhouette = renderRing(0, sideView)
    for y in 0 ..< Size:
      for x in 0 ..< Size:
        if silhouette[(y * Size + x) * 4] > 30: highestPixel = max(y, highestPixel)
  doAssert highestPixel.float32 * 2 / Size > 0.7'f, "The burst should rise more than 0.7 tile"
  world.tick = impactTick
  doAssert CatapultSplashTicks * 3 == TickRate
  world.tick += CatapultSplashTicks div 2
  let fading = renderRing(0)
  doAssert fading.count > 0 and fading != fire
  world.tick += CatapultSplashTicks - CatapultSplashTicks div 2
  doAssert renderRing(0).count == 0 and splashes.len == 0
  ring.closeShapeRenderer()

block splashAtWaterSurface:
  let
    bed = QuadLayer(originX: GridTiles div 2, originZ: GridTiles div 2,
      width: 1, depth: 1, tiles: @[Tile(flags: TileExists)])
    water = QuadLayer(originX: bed.originX, originZ: bed.originZ,
      width: 1, depth: 1, water: true, tiles: @[Tile(flags: TileExists,
        tops: [4'i16, 4, 4, 4])])
  installImmutableLayers(@[bed, water])
  doAssert surfaceHeight(0.5'f, 0.5'f) == 0
  let
    aimed = Projectile(kind: SiegeStone, destination: fixedVec2(0.5'fx, 0.5'fx))
    ringCenter = catapultRingGround(vec2(0.5'f), 0)
  doAssert abs(ringCenter.y - 0.508'f) < 0.0001'f
  doAssert aimed.catapultImpactPoint(0) == ringCenter

glDeleteRenderbuffers(1, depth.addr)
glDeleteTextures(1, texture.addr)
glDeleteFramebuffers(1, framebuffer.addr)
window.close()
echo "Catapult stone, trail and fire-ring visibility passed: owned=", owned.count,
  ", hidden=", hidden.count, ", clipped boundary=", boundary.count
