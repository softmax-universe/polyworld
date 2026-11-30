## Lightweight ping rings shared by the battlefield overlay and minimap.
import
  std/math,
  chroma, silky, vmath

const
  MapPingVisualSeconds* = 4.0'f
  PingRingSegments = 32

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

proc drawMapPingMarker*(sk: Silky, center: Vec2, tint: ColorRGBX,
    ageSeconds: float32, minimap = false) =
  ## Pulses a team-colored ring for four seconds, fading during the last second.
  if ageSeconds < 0 or ageSeconds >= MapPingVisualSeconds:
    return
  let
    phase = ageSeconds - floor(ageSeconds)
    radius =
      if minimap: 5.0'f + 7.0'f * phase
      else: 12.0'f + 16.0'f * phase
    opacity = min(1.0'f, MapPingVisualSeconds - ageSeconds)
    dark = faded(rgbx(5, 8, 12, 235), opacity)
    light = faded(rgbx(245, 245, 245, 245), opacity)
    colored = faded(tint, opacity)
    width = if minimap: 1.5'f else: 2.5'f
    pointSize = if minimap: 3.0'f else: 5.0'f
  sk.drawPingRing(center, radius, width + 3, dark)
  sk.drawPingRing(center, radius, width + 1.5'f, light)
  sk.drawPingRing(center, radius, width, colored)
  sk.drawRect(center - vec2((pointSize + 4) / 2),
    vec2(pointSize + 4), dark)
  sk.drawRect(center - vec2((pointSize + 2) / 2),
    vec2(pointSize + 2), light)
  sk.drawRect(center - vec2(pointSize / 2), vec2(pointSize), colored)
