## Ground-level flames along the tiles damaged by a catapult impact.
import
  std/[math, sequtils],
  chroma, vmath,
  polyworld/[pathing, shapes],
  content, maps, rendervisibility, sim

const
  CatapultSplashTicks* = (TickRate + 1) div 2
  FlamesPerTile = 5

type CatapultSplash* = object
  tile: Tile2
  owner, tick: int32

proc recordCatapultSplashes*(splashes: var seq[CatapultSplash], world: World) =
  ## Collects each damaging stone impact as the simulation resolves it.
  for shot in world.projectileImpacts:
    let tile = shot.catapultSplashTile()
    if world.map.inGrid(tile):
      splashes.add CatapultSplash(tile: tile, owner: shot.owner, tick: world.tick)

proc splashGround(point: Vec2, half: float32): Vec3 =
  ## Lifts the base of the flames just above the terrain.
  let local = point - vec2(half)
  vec3(local.x, surfaceHeight(local.x, local.y) + 0.07'f, local.y)

proc addSplashFlame(shapes: var ShapeRenderer, start, finish, inward: Vec2,
    half, phase, fade: float32) =
  ## Builds one flame and its fading ground glow inside the splash boundary.
  let
    a = splashGround(start, half)
    b = splashGround(finish, half)
    innerA = splashGround(start + inward * 0.18'f, half)
    innerB = splashGround(finish + inward * 0.18'f, half)
    wave = 0.5'f + 0.5'f * sin(phase)
    base = mix(a, b, 0.5'f)
    lean = 0.5'f + 0.3'f * sin(phase * 0.63'f)
    lift = (0.14'f + wave * wave * 0.32'f) * fade
    tip = mix(a, b, lean) + vec3(0, lift, 0)
    core = mix(base, tip, 0.36'f)
    ember = rgbx(255, 74, 14, uint8(175 * fade))
    hot = rgbx(255, 202, 75, uint8(230 * fade))
    glow = rgbx(255, 98, 22, uint8(105 * fade))
    clear = rgbx(255, 76, 16, 0)
  shapes.addTriangle([a, b, innerB], [glow, glow, clear])
  shapes.addTriangle([a, innerB, innerA], [glow, clear, clear])
  shapes.addTriangle([a, b, core], [ember, ember, hot])
  shapes.addTriangle([b, tip, core], [ember, clear, hot])
  shapes.addTriangle([tip, a, core], [clear, ember, hot])

proc addCatapultSplashShapes*(shapes: var ShapeRenderer,
    splashes: var seq[CatapultSplash], world: World, viewMode: int32,
    frameAlpha: float32) =
  ## Traces the impact's tile boundary, clipping enemy effects to current sight.
  let tick = world.tick
  splashes.keepItIf(tick - it.tick < CatapultSplashTicks)
  let
    map = world.map
    half = map.side.float32 * 0.5'f
    radius = CatapultSplashRadiusTiles
  for splash in splashes:
    let
      age = float32(tick - splash.tick) + frameAlpha
      progress = age / CatapultSplashTicks.float32
      fade = 1'f - progress * progress
      left = max(0'i32, splash.tile.x.int32 - radius)
      right = min(map.side, splash.tile.x.int32 + radius + 1)
      top = max(map.topRow, splash.tile.y.int32 - radius)
      bottom = min(map.topRow + map.height, splash.tile.y.int32 + radius + 1)
      corners = [vec2(left.float32, top.float32),
        vec2(right.float32, top.float32), vec2(right.float32, bottom.float32),
        vec2(left.float32, bottom.float32)]
    for side in 0 ..< corners.len:
      let
        corner = corners[side]
        delta = corners[(side + 1) mod corners.len] - corner
        span = (abs(delta.x) + abs(delta.y)).int
        step = delta / span.float32
        inward = vec2(-step.y, step.x)
      for offset in 0 ..< span:
        let
          edge = corner + step * offset.float32
          inside = edge + (step + inward) * 0.5'f
        if viewMode != splash.owner + 1 and not world.renderTileVisible(
            viewMode, inside.x.int32, inside.y.int32):
          continue
        for flame in 0 ..< FlamesPerTile:
          let
            start = edge + step * (flame.float32 / FlamesPerTile.float32)
            finish = edge + step * ((flame + 1).float32 / FlamesPerTile.float32)
            phase = age * 0.9'f + float32(side * 17 + offset * 41 + flame * 11)
          shapes.addSplashFlame(start, finish, inward, half, phase, fade)
