## Runtime material adjustments. Source PNGs remain intact; a single face
## replaces their faint proof fill, preserving its mask and fading title end.
import pixie, vmath
import amethystart

const AmethystTurnGlowMargin* = 18
const AmethystPlayerGlowMargin* = 24

proc amethystButtonGlowSkin*(skin: AmethystSkin): AmethystSkin =
  result = skin
  result.width += AmethystTurnGlowMargin * 2
  result.height += AmethystTurnGlowMargin * 2
  result.body[0] += AmethystTurnGlowMargin
  result.body[1] += AmethystTurnGlowMargin
  for inset in result.caps.mitems:
    inset += AmethystTurnGlowMargin

proc amethystButtonGlow*(frame: Image): Image =
  let padded = frame.superImage(-AmethystTurnGlowMargin,
    -AmethystTurnGlowMargin, frame.width + AmethystTurnGlowMargin * 2,
    frame.height + AmethystTurnGlowMargin * 2)
  result = padded.shadow(vec2(0), 1, 8, rgba(181, 145, 255, 175))

proc amethystPlayerLightSkin*(): AmethystSkin =
  result = AmethystPlayerPanel
  result.width += AmethystPlayerGlowMargin * 2
  result.height += AmethystPlayerGlowMargin * 2
  result.body[0] += AmethystPlayerGlowMargin
  result.body[1] += AmethystPlayerGlowMargin
  for inset in result.caps.mitems:
    inset += AmethystPlayerGlowMargin

proc amethystPlayerLight*(frame: Image): Image =
  ## Active-turn light follows the painted rim; the face is never doubled.
  let
    padded = frame.superImage(-AmethystPlayerGlowMargin, -AmethystPlayerGlowMargin,
      frame.width + AmethystPlayerGlowMargin * 2,
      frame.height + AmethystPlayerGlowMargin * 2)
    core = newImage(frame.width, frame.height)
  result = padded.shadow(vec2(0), 1, 12, rgba(177, 139, 255, 135))
  for i, pixel in frame.data:
    if pixel.a > 0:
      core.data[i] = rgba(239, 222, 255,
        uint8(pixel.a.float32 * 0.48'f32 + 0.5'f32)).rgbx
  result.draw(core, translate(vec2(AmethystPlayerGlowMargin.float32)))

proc amethystFaceAlpha*(id: string): float32 =
  case id
  of "menu-row-hover": 0.08'f32
  of "menu-row-selected": 0.15'f32
  of "button-primary-disabled": 0.36'f32
  of "panel", "dropdown": 0.45'f32
  else: 0.43'f32

proc amethystFaceImage*(skin: AmethystSkin, source: Image,
    gold = false): Image =
  result = newImage(source.width, source.height)
  let
    referenceAlpha = source[source.width div 2, source.height div 2].a.float32
    alpha = if gold: 0.46'f32 else: amethystFaceAlpha(skin.id)
    # The original lavender hue, deepened so ivory text reads over a scene.
    ink = if gold: [88'u8, 49, 16]
      elif skin.id == "button-destructive-normal": [80'u8, 35, 31]
      else: [48'u8, 40, 70]
  if referenceAlpha <= 0:
    return
  for i, pixel in source.data:
    if pixel.a > 0:
      let coverage = min(1'f32, pixel.a.float32 / referenceAlpha)
      # rgba -> rgbx premultiplies once, as readImage does for source PNGs.
      result.data[i] = rgba(ink[0], ink[1], ink[2],
        uint8(255 * alpha * coverage + 0.5'f32)).rgbx

proc amethystTurnSkin*(): AmethystSkin =
  for skin in AmethystSkins:
    if skin.id == "button-primary-prominent":
      result = skin
      result.id = "button-turn-gold"
      return

proc amethystTurnGlowSkin*(): AmethystSkin =
  ## Extra light extent, with the original button's body and caps aligned.
  result = amethystTurnSkin()
  result.width += AmethystTurnGlowMargin * 2
  result.height += AmethystTurnGlowMargin * 2
  result.body[0] += AmethystTurnGlowMargin
  result.body[1] += AmethystTurnGlowMargin
  for inset in result.caps.mitems:
    inset += AmethystTurnGlowMargin

proc amethystGoldFrame*(source: Image): Image =
  ## Recolor each painted pixel; alpha, facets, body and native caps are exact.
  result = newImage(source.width, source.height)
  for i, pixel in source.data:
    if pixel.a == 0:
      continue
    let
      light = (pixel.r.float32 * 0.2126'f32 +
        pixel.g.float32 * 0.7152'f32 + pixel.b.float32 * 0.0722'f32) /
        pixel.a.float32
      shadow = [70'f32, 31, 10]
      middle = [204'f32, 132, 39]
      highlight = [255'f32, 239, 181]
      t = if light < 0.55'f32: light / 0.55'f32
        else: (light - 0.55'f32) / 0.45'f32
    var color: array[3, uint8]
    for channel in 0 .. 2:
      let
        a = if light < 0.55'f32: shadow[channel] else: middle[channel]
        b = if light < 0.55'f32: middle[channel] else: highlight[channel]
      color[channel] = uint8(clamp(a + (b - a) * t, 0, 255) + 0.5'f32)
    result.data[i] = rgba(color[0], color[1], color[2], pixel.a).rgbx

proc amethystTurnGlow*(frame: Image): Image =
  ## Light radiates from the supplied painted rim, never from a filled plate.
  let padded = frame.superImage(-AmethystTurnGlowMargin,
    -AmethystTurnGlowMargin, frame.width + AmethystTurnGlowMargin * 2,
    frame.height + AmethystTurnGlowMargin * 2)
  result = padded.shadow(vec2(0), 2, 9, rgba(255, 172, 32, 220))
  result.draw(padded.shadow(vec2(0), 1, 3, rgba(255, 224, 137, 245)))

proc amethystTurnLight*(frame: Image): Image =
  ## A hot ivory/gold rim follows the original paint's exact pixel support.
  result = newImage(frame.width, frame.height)
  for i, pixel in frame.data:
    if pixel.a == 0:
      continue
    let
      light = (pixel.r.float32 * 0.2126'f32 + pixel.g.float32 * 0.7152'f32 +
        pixel.b.float32 * 0.0722'f32) / pixel.a.float32
      strength = clamp((light - 0.12'f32) / 0.65'f32, 0, 1)
    result.data[i] = rgba(255, 246, 198,
      uint8(pixel.a.float32 * strength * 0.78'f32 + 0.5'f32)).rgbx
