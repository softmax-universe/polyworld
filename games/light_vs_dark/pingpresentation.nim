## Allied ping flares and their minimap markers.
import
  std/math,
  chroma, silky, vmath,
  polyworld/shapes

const
  MapPingVisualSeconds* = 4.0'f
  PingRingSegments = 32
  PingCircle = block:
    var directions: array[PingRingSegments, Vec2]
    for index in 0 ..< directions.len:
      let angle = index.float32 * (TAU.float32 / PingRingSegments.float32)
      directions[index] = vec2(cos(angle), sin(angle))
    directions
  FlareProfile = [
    (height: 0.0'f, width: 1.00'f, light: 0.88'f),
    (height: 0.10'f, width: 0.83'f, light: 1.00'f),
    (height: 0.32'f, width: 0.53'f, light: 0.90'f),
    (height: 0.60'f, width: 0.31'f, light: 0.62'f),
    (height: 0.83'f, width: 0.18'f, light: 0.28'f),
    (height: 1.0'f, width: 0.03'f, light: 0.0'f)
  ]

proc pingOpacity(age: float32): float32 =
  if age < 0: 0.0'f
  else: clamp((MapPingVisualSeconds - age) / 0.8'f, 0.0'f, 1.0'f)

proc flareAlpha(color: ColorRGBX, opacity: float32): ColorRGBX =
  ## The world renderer blends straight alpha and reserves 255 for a default tint.
  rgbx(color.r, color.g, color.b, uint8(color.a.float32 * clamp(opacity, 0.0'f, 1.0'f)))

proc addFlareLayer(shapes: var ShapeRenderer, ground, right: Vec3,
    height, width, age, opacity: float32, color: ColorRGBX) =
  ## Two gradient strips share a bright spine and have fully transparent edges.
  let clear = color.flareAlpha(0)
  var
    previous = ground
    previousWidth = width
    previousInk = color.flareAlpha(opacity * FlareProfile[0].light)
  for index in 1 ..< FlareProfile.len:
    let
      level = FlareProfile[index]
      bend = 0.28'f * level.height * sin(age * 4.0'f + level.height * 5.0'f)
      center = ground + right * bend + vec3(0, level.height * height, 0)
      radius = width * level.width
      ink = color.flareAlpha(opacity * level.light)
    for side in [-1.0'f, 1.0'f]:
      let
        lowEdge = previous + right * (previousWidth * side)
        highEdge = center + right * (radius * side)
      shapes.addTriangle([previous, lowEdge, highEdge], [previousInk, clear, clear])
      shapes.addTriangle([previous, highEdge, center], [previousInk, clear, ink])
    previous = center
    previousWidth = radius
    previousInk = ink

proc addMapPingFlare*(shapes: var ShapeRenderer, ground, right: Vec3, age: float32) =
  ## Draws a short pulse of light from the marked tile, including over fog.
  let opacity = pingOpacity(age)
  if opacity <= 0:
    return
  let
    pulse = 0.93'f + 0.07'f * cos(age * TAU.float32)
    height = 5.3'f * (0.78'f + 0.22'f * min(1.0'f, age * 6.0'f))
    pool = rgbx(255, 185, 30, 206)
    clear = pool.flareAlpha(0)
    radius = 0.94'f * pulse
  for index, a in PingCircle:
    let b = PingCircle[(index + 1) mod PingCircle.len]
    shapes.addTriangle([ground, ground + vec3(a.x, 0, a.y) * radius,
      ground + vec3(b.x, 0, b.y) * radius],
      [pool.flareAlpha(opacity), clear, clear])

  shapes.addFlareLayer(ground, right, height * 1.08'f, 1.10'f * pulse,
    age, opacity, rgbx(255, 164, 22, 168))
  shapes.addFlareLayer(ground, right, height, 0.54'f * pulse,
    age, opacity, rgbx(255, 214, 62, 238))
  shapes.addFlareLayer(ground, right, height * 0.85'f, 0.23'f * pulse,
    age, opacity, rgbx(255, 250, 185, 250))

  for index in 0 ..< 7:
    let
      travel = age * 0.80'f + index.float32 * 0.173'f
      progress = travel - floor(travel)
      offset = sin(index.float32 * 2.4'f + progress * 5.0'f) * (0.24'f + progress * 0.42'f)
      point = ground + right * offset + vec3(0, progress * height * 0.91'f, 0)
      across = right * (0.034'f + (index mod 3).float32 * 0.013'f)
      rise = vec3(0, 0.12'f, 0)
      spark = rgbx(255, 233, 123, 233).flareAlpha(opacity * sin(progress * PI.float32))
      edge = spark.flareAlpha(0)
    shapes.addTriangle([point - across, point, point + rise], [edge, spark, edge])
    shapes.addTriangle([point, point + across, point + rise], [spark, edge, edge])

proc faded(color: ColorRGBX, opacity: float32): ColorRGBX =
  ## Scales premultiplied color and alpha together for a clean fade.
  let opacity = clamp(opacity, 0.0'f, 1.0'f)
  rgbx(
    uint8(color.r.float32 * opacity),
    uint8(color.g.float32 * opacity),
    uint8(color.b.float32 * opacity),
    uint8(color.a.float32 * opacity)
  )

proc drawPingRing(sk: Silky, center: Vec2, radius, width: float32,
    tint: ColorRGBX) =
  ## Builds an untextured annulus in the existing clipped UI batch.
  let
    tile = sk.atlas.entries[WhiteTileKey]
    uv = vec2(tile.x.float32 + tile.width.float32 / 2,
      tile.y.float32 + tile.height.float32 / 2)
    inner = max(0.0'f, radius - width / 2)
    outer = radius + width / 2
  for index in 0 ..< PingRingSegments:
    let
      angle0 = index.float32 * (2.0'f * PI.float32 / PingRingSegments.float32)
      angle1 = (index + 1).float32 *
        (2.0'f * PI.float32 / PingRingSegments.float32)
      direction0 = vec2(cos(angle0), sin(angle0))
      direction1 = vec2(cos(angle1), sin(angle1))
      inner0 = center + direction0 * inner
      inner1 = center + direction1 * inner
      outer0 = center + direction0 * outer
      outer1 = center + direction1 * outer
    sk.drawTriangle([inner0, outer0, outer1], [uv, uv, uv],
      [tint, tint, tint])
    sk.drawTriangle([inner0, outer1, inner1], [uv, uv, uv],
      [tint, tint, tint])

proc drawMinimapPing*(sk: Silky, center: Vec2, age: float32) =
  ## A hot gold point stays anchored while a soft pulse travels outward.
  let opacity = pingOpacity(age)
  if opacity <= 0:
    return
  let
    phase = age - floor(age)
    glow = faded(rgbx(236, 168, 18, 240), opacity)
    clear = rgbx(0, 0, 0, 0)
    whiteTile = sk.atlas.entries[WhiteTileKey]
    uv = vec2(whiteTile.x.float32 + whiteTile.width.float32 / 2,
      whiteTile.y.float32 + whiteTile.height.float32 / 2)
  for index, a in PingCircle:
    let b = PingCircle[(index + 1) mod PingCircle.len]
    sk.drawTriangle([center, center + a * 10, center + b * 10], [uv, uv, uv],
      [glow, clear, clear])
  sk.drawPingRing(center, 5.6'f + phase * 6.4'f, 1.2'f,
    faded(rgbx(180, 132, 12, 190), opacity * (1.0'f - phase)))
  sk.drawRect(center - vec2(2), vec2(4), faded(rgbx(255, 237, 122, 255), opacity))
  sk.drawRect(center - vec2(1), vec2(2), faded(rgbx(255, 255, 210, 255), opacity))

proc drawAttackAlertMarker*(sk: Silky, center: Vec2, ageSeconds: float32) =
  ## Red combat alerts use their existing four-second minimap ring.
  if ageSeconds < 0 or ageSeconds >= MapPingVisualSeconds:
    return
  let
    phase = ageSeconds - floor(ageSeconds)
    radius = 5.0'f + 7.0'f * phase
    opacity = min(1.0'f, MapPingVisualSeconds - ageSeconds)
    dark = faded(rgbx(5, 8, 12, 235), opacity)
    light = faded(rgbx(245, 245, 245, 245), opacity)
    colored = faded(rgbx(255, 65, 55, 255), opacity)
    width = 1.5'f
    pointSize = 3.0'f
  sk.drawPingRing(center, radius, width + 3, dark)
  sk.drawPingRing(center, radius, width + 1.5'f, light)
  sk.drawPingRing(center, radius, width, colored)
  sk.drawRect(center - vec2((pointSize + 4) / 2),
    vec2(pointSize + 4), dark)
  sk.drawRect(center - vec2((pointSize + 2) / 2),
    vec2(pointSize + 2), light)
  sk.drawRect(center - vec2(pointSize / 2), vec2(pointSize), colored)
