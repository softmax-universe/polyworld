## Allied ping flares and their minimap markers.
import
  std/math,
  chroma, pixie, silky, vmath,
  polyworld/[chrome, shapes],
  mappings

const
  MapPingVisualSeconds* = 4.0'f
  MapPingWheelMargin* = 83.0'f
  PingWheelDeadZone = 14.0'f
  PingWheelRadius = 54.0'f
  PingWheelIconRadius = 38.0'f
  PingWheelStops = 12
  PingChoices = [AttackPing, DefendPing, WarningPing, FallbackPing,
    HeartPing, BrokenHeartPing]
  PingChoiceAngle = TAU.float32 / PingChoices.len.float32
  PingRingSegments = 32
  PingGlowLift = 0.20'f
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

proc flareHeight(age: float32): float32 =
  5.3'f * (0.78'f + 0.22'f * min(1.0'f, age * 6.0'f))

proc flareBend(height, age: float32): float32 =
  0.28'f * height * sin(age * 4.0'f + height * 5.0'f)

proc mapPingFlareTop*(ground, right: Vec3, age: float32): Vec3 =
  ## Anchors the badge at the tip of the same outer layer drawn by the flare.
  ground + right * flareBend(1, age) + vec3(0, flareHeight(age) * 1.08'f, 0)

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
      bend = flareBend(level.height, age)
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
    height = flareHeight(age)
    glowCenter = ground + vec3(0, PingGlowLift, 0)
    pool = rgbx(255, 185, 30, 206)
    clear = pool.flareAlpha(0)
    radius = 0.94'f * pulse
  for index, a in PingCircle:
    let b = PingCircle[(index + 1) mod PingCircle.len]
    shapes.addTriangle([glowCenter, glowCenter + vec3(a.x, 0, a.y) * radius,
      glowCenter + vec3(b.x, 0, b.y) * radius],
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

proc whiteTileUv(sk: Silky): Vec2 =
  let tile = sk.atlas.entries[WhiteTileKey]
  vec2(tile.x.float32 + tile.width.float32 / 2,
    tile.y.float32 + tile.height.float32 / 2)

proc pingIconColor(kind: MapPingKind): ColorRGBX =
  case kind
  of NeutralPing: rgbx(255, 228, 130, 255)
  of AttackPing: rgbx(255, 145, 115, 255)
  of DefendPing: rgbx(136, 211, 252, 255)
  of WarningPing: rgbx(255, 218, 108, 255)
  of FallbackPing: rgbx(199, 181, 255, 255)
  of HeartPing: rgbx(255, 149, 184, 255)
  of BrokenHeartPing: rgbx(238, 178, 202, 255)

proc drawPingIcon(sk: Silky, center: Vec2, radius: float32, kind: MapPingKind,
    ink, background: ColorRGBX) =
  ## Sized relative to the same center for the wheel, battlefield and minimap.
  let uv = sk.whiteTileUv()
  proc polygon(points: openArray[Vec2], color: ColorRGBX) =
    let origin = center + points[0] * radius
    var previous = center + points[1] * radius
    for i in 2 ..< points.len:
      let next = center + points[i] * radius
      sk.drawTriangle([origin, previous, next], [uv, uv, uv],
        [color, color, color])
      previous = next
  proc stroke(a, b: Vec2, width: float32, color: ColorRGBX) =
    let
      delta = b - a
      normal = vec2(-delta.y, delta.x) * (width / (2 * length(delta)))
    polygon([a - normal, a + normal, b + normal, b - normal], color)

  case kind
  of NeutralPing:
    polygon([vec2(0, -0.45), vec2(0.45, 0), vec2(0, 0.45), vec2(-0.45, 0)], ink)
  of AttackPing:
    for side in [-1.0'f, 1.0'f]:
      let
        blade = vec2(0.707'f * side, -0.707'f)
        cross = vec2(-blade.y, blade.x)
        hilt = -blade * 0.43'f
      polygon([blade * 0.95'f, blade * 0.55'f + cross * 0.16'f,
        hilt + cross * 0.11'f, hilt - cross * 0.11'f,
        blade * 0.55'f - cross * 0.16'f], ink)
      stroke(hilt - cross * 0.29'f, hilt + cross * 0.29'f, 0.15'f, ink)
      stroke(hilt, -blade * 0.88'f, 0.16'f, ink)
  of DefendPing:
    polygon([vec2(0, -0.88), vec2(0.73, -0.65), vec2(0.61, 0.20),
      vec2(0.34, 0.62), vec2(0, 0.87), vec2(-0.34, 0.62),
      vec2(-0.61, 0.20), vec2(-0.73, -0.65)], ink)
    polygon([vec2(0, -0.61), vec2(0.44, -0.47), vec2(0.37, 0.15),
      vec2(0, 0.54)], background)
  of WarningPing:
    polygon([vec2(0, -0.86), vec2(0.84, 0.68), vec2(-0.84, 0.68)], ink)
    stroke(vec2(0, -0.30), vec2(0, 0.14), 0.17'f, background)
    stroke(vec2(0, 0.32), vec2(0, 0.48), 0.17'f, background)
  of FallbackPing:
    stroke(vec2(0, -0.80), vec2(0, 0.28), 0.30'f, ink)
    polygon([vec2(-0.72, 0.09), vec2(0.72, 0.09), vec2(0, 0.82)], ink)
  of HeartPing, BrokenHeartPing:
    const Outline = [vec2(0, -0.41), vec2(0.27, -0.69), vec2(0.58, -0.70),
      vec2(0.79, -0.51), vec2(0.86, -0.22), vec2(0.74, 0.08),
      vec2(0.49, 0.36), vec2(0, 0.77)]
    for side in [-1.0'f, 1.0'f]:
      for i in 1 ..< Outline.len:
        polygon([vec2(0, 0.10), Outline[i - 1] * vec2(side, 1),
          Outline[i] * vec2(side, 1)], ink)
    if kind == BrokenHeartPing:
      let
        top = vec2(0.22, -0.73)
        upperBend = vec2(-0.13, -0.12)
        lowerBend = vec2(0.19, 0.10)
        bottom = vec2(-0.10, 0.82)
      stroke(top, upperBend, 0.17'f, background)
      stroke(upperBend, lowerBend, 0.17'f, background)
      stroke(lowerBend, bottom, 0.17'f, background)

proc drawPingBadge(sk: Silky, center: Vec2, radius, opacity: float32,
    kind: MapPingKind) =
  let
    ink = kind.pingIconColor()
    surface = rgbx(25, 28, 35, 255)
  sk.drawRoundedImage(WhiteTileKey, center - vec2(radius), vec2(radius * 2),
    radius, faded(ink, opacity))
  let inner = radius - 1
  sk.drawRoundedImage(WhiteTileKey, center - vec2(inner), vec2(inner * 2),
    inner, faded(surface, opacity))
  sk.drawPingIcon(center, radius * 0.76'f, kind, faded(ink, opacity),
    faded(surface, opacity))

proc drawMapPingBadge*(sk: Silky, center: Vec2, kind: MapPingKind, age: float32) =
  let opacity = pingOpacity(age)
  if kind != NeutralPing and opacity > 0:
    sk.drawPingBadge(center, 14, opacity, kind)

proc mapPingWheelChoice*(delta: Vec2): MapPingKind =
  ## Six equally sized wedges, centered clockwise from twelve o'clock.
  if lengthSq(delta) < PingWheelDeadZone * PingWheelDeadZone:
    return NeutralPing
  let angle = arctan2(delta.x, -delta.y)
  let index = int(floor(angle / PingChoiceAngle + 0.5'f))
  PingChoices[(index + PingChoices.len) mod PingChoices.len]

proc drawMapPingWheel*(sk: Silky, center: Vec2, selected: MapPingKind) =
  const
    Edge = rgbx(119, 108, 83, 255)
    Panel = rgbx(13, 16, 22, 255)
    Wedge = rgbx(33, 38, 47, 255)
    SelectedWedge = rgbx(88, 73, 48, 255)
    HalfWedge = PingChoiceAngle / 2 - 0.027'f
    Labels: array[MapPingKind, string] = ["Ping", "Attack", "Defend", "Warning",
      "Fall Back", "Heart", "Broken Heart"]
  let uv = sk.whiteTileUv()
  sk.drawRoundedImage(WhiteTileKey, center - vec2(PingWheelRadius + 2),
    vec2((PingWheelRadius + 2) * 2), PingWheelRadius + 2, Edge)
  sk.drawRoundedImage(WhiteTileKey, center - vec2(PingWheelRadius + 1),
    vec2((PingWheelRadius + 1) * 2), PingWheelRadius + 1, Panel)
  for i, choice in PingChoices:
    let
      angle = i.float32 * PingChoiceAngle
      color = if choice == selected: SelectedWedge else: Wedge
    var previous = vec2(sin(angle - HalfWedge), -cos(angle - HalfWedge))
    for segment in 1 .. PingWheelStops:
      let
        turn = angle - HalfWedge + 2 * HalfWedge * segment.float32 / PingWheelStops.float32
        next = vec2(sin(turn), -cos(turn))
        a = center + previous * PingWheelDeadZone
        b = center + previous * PingWheelRadius
        c = center + next * PingWheelRadius
        d = center + next * PingWheelDeadZone
      sk.drawTriangle([a, b, c], [uv, uv, uv], [color, color, color])
      sk.drawTriangle([a, c, d], [uv, uv, uv], [color, color, color])
      previous = next
    let iconCenter = center + vec2(sin(angle), -cos(angle)) * PingWheelIconRadius
    sk.drawPingIcon(iconCenter, 12, choice, choice.pingIconColor(), color)
  sk.drawPingIcon(center, 11, NeutralPing, NeutralPing.pingIconColor(), Panel)
  let
    labelPosition = center + vec2(-52, 59)
    labelSize = vec2(104, 20)
  sk.drawRoundedImage(WhiteTileKey, labelPosition, labelSize, 8, Panel)
  sk.drawLabel(Labels[selected], labelPosition, labelSize, selected.pingIconColor(),
    "Small", CenterAlign)

proc drawPingRing(sk: Silky, center: Vec2, radius, width: float32,
    tint: ColorRGBX) =
  ## Builds an untextured annulus in the existing clipped UI batch.
  let
    uv = sk.whiteTileUv()
    inner = max(0.0'f, radius - width / 2)
    outer = radius + width / 2
  for index, direction0 in PingCircle:
    let
      direction1 = PingCircle[(index + 1) mod PingCircle.len]
      inner0 = center + direction0 * inner
      inner1 = center + direction1 * inner
      outer0 = center + direction0 * outer
      outer1 = center + direction1 * outer
    sk.drawTriangle([inner0, outer0, outer1], [uv, uv, uv],
      [tint, tint, tint])
    sk.drawTriangle([inner0, outer1, inner1], [uv, uv, uv],
      [tint, tint, tint])

proc drawMinimapPing*(sk: Silky, center: Vec2, age: float32, kind = NeutralPing) =
  ## The arrival ring contracts into the gold point, which stays marked.
  let opacity = pingOpacity(age)
  if opacity <= 0:
    return
  let
    glow = faded(rgbx(236, 168, 18, 240), opacity)
    clear = rgbx(0, 0, 0, 0)
    uv = sk.whiteTileUv()
  for index, a in PingCircle:
    let b = PingCircle[(index + 1) mod PingCircle.len]
    sk.drawTriangle([center, center + a * 10, center + b * 10], [uv, uv, uv],
      [glow, clear, clear])
  let remaining = 1.0'f - age / 0.9'f
  if remaining > 0:
    let
      finalRadius = if kind == NeutralPing: 3.0'f else: 8.0'f
      radius = finalRadius + (23.0'f - finalRadius) * remaining * remaining
      ringOpacity = opacity * min(1.0'f, remaining * 3.0'f)
    sk.drawPingRing(center, radius, 1.5'f, faded(rgbx(232, 175, 38, 238), ringOpacity))
  if kind == NeutralPing:
    sk.drawRect(center - vec2(2), vec2(4), faded(rgbx(255, 237, 122, 255), opacity))
    sk.drawRect(center - vec2(1), vec2(2), faded(rgbx(255, 255, 210, 255), opacity))
  else:
    sk.drawPingBadge(center, 7.5, opacity, kind)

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
