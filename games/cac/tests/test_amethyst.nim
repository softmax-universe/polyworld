## Runtime geometry and packaging contract for the first painted deck pass.
import std/[os, strutils]
import pixie, vmath
import ../ui/[amethyst, amethystmaterial]

proc mapped(slices: seq[AmethystSlice], point: Vec2): Vec2 =
  for slice in slices:
    let source = slice.source
    if point.x >= source.x and point.x <= source.x + source.w and
        point.y >= source.y and point.y <= source.y + source.h:
      return slice.target.xy + (point - source.xy) / source.wh * slice.target.wh
  raise newException(ValueError, "Point outside artwork")

for skin in AmethystSkins:
  let
    file = amethystRoot() / skin.frame
    image = readImage(file)
  doAssert image.width == skin.width and image.height == skin.height
  for width in [188'f32, 240, 560, 1000]:
    for height in [88'f32, 120]:
      let
        body = rect(137, 211, width, height)
        slices = skin.amethystSlices(body)
        origin = vec2(skin.body[0].float32, skin.body[1].float32)
        endPoint = origin + vec2(skin.body[2].float32, skin.body[3].float32)
      doAssert slices.len == 9
      # Align actual body boundaries, rather than the glow/texture extents.
      doAssert (slices.mapped(origin) - body.xy).length < 0.001
      doAssert (slices.mapped(endPoint) - (body.xy + body.wh)).length < 0.001
      # Resizing the widget preserves native corner paint thickness.
      doAssert abs(slices[0].target.w - skin.caps[0].float32 *
        AmethystArtScale) < 0.001
      doAssert abs(slices[0].target.h - skin.caps[1].float32 *
        AmethystArtScale) < 0.001
      for slice in slices:
        doAssert slice.target.w > 0 and slice.target.h > 0
  if skin.id != "button-primary-focus":
    let face = readImage(amethystRoot() / skin.face)
    let alpha = face[face.width div 2, face.height div 2].a
    doAssert alpha > 0 and alpha <= 36 # 0.055–0.14, never an opaque backing.
    let
      material = amethystFaceImage(skin, face)
      center = material[material.width div 2, material.height div 2]
    if skin.id notin ["menu-row-hover", "menu-row-selected"]:
      doAssert center.a >= 92 and center.a <= 115
    for i, pixel in face.data:
      doAssert (material.data[i].a == 0) == (pixel.a == 0),
        "The body mask changed: " & skin.id
      doAssert material.data[i].r <= material.data[i].a and
        material.data[i].g <= material.data[i].a and
        material.data[i].b <= material.data[i].a
    if skin.id == "title":
      doAssert material[material.width - 4, material.height div 2].a < center.a,
        "The title's fading end must remain"

block:
  let
    gold = amethystTurnSkin()
    primary = amethystSkin("button-primary-prominent")
    source = readImage(amethystRoot() / primary.frame)
    frame = amethystGoldFrame(source)
    face = amethystFaceImage(gold, readImage(amethystRoot() / gold.face), gold = true)
    glowSkin = amethystTurnGlowSkin()
    glow = amethystTurnGlow(frame)
    light = amethystTurnLight(frame)
  doAssert gold.body == primary.body and gold.caps == primary.caps
  doAssert frame.width == source.width and frame.height == source.height
  for i, pixel in source.data:
    doAssert frame.data[i].a == pixel.a, "Gold changed the painted silhouette"
    doAssert frame.data[i].r >= frame.data[i].g and
      frame.data[i].g >= frame.data[i].b, "Gold frame must remain warm"
  doAssert face[face.width div 2, face.height div 2].a == 117
  doAssert glow.width == glowSkin.width and glow.height == glowSkin.height
  doAssert glow[glow.width div 2, glow.height div 2].a == 0,
    "Rim light must not add a second body fill"
  doAssert glow[glow.width div 2, AmethystTurnGlowMargin - 3].a > 0,
    "The gold halo must extend beyond the painted edge"
  for i, pixel in light.data:
    if frame.data[i].a == 0:
      doAssert pixel.a == 0, "Rim light changed the button silhouette"
  let
    body = rect(137, 211, 460, 126)
    slices = glowSkin.amethystSlices(body)
  doAssert (slices.mapped(vec2(glowSkin.body[0].float32,
    glowSkin.body[1].float32)) - body.xy).length < 0.001
  doAssert (slices.mapped(vec2((glowSkin.body[0] + glowSkin.body[2]).float32,
    (glowSkin.body[1] + glowSkin.body[3]).float32)) - (body.xy + body.wh)).length < 0.001

for file in amethystFiles():
  doAssert fileExists(amethystRoot() / file)
  doAssert file.startsWith("frames/") or file.startsWith("faces/") or
    file.startsWith("icons/1x/") or file.startsWith("icons/hd/") or
    file.startsWith("settings/") or
    file in ["fonts/Gelasio-Bold.ttf", "fonts/Gelasio-OFL.txt"]
  doAssert not file.contains("reference") and not file.contains("preview")

for icon in AmethystMatchClassIcons:
  let
    original = readImage(amethystRoot() / "icons/1x" / (icon & ".png"))
    hd = readImage(amethystRoot() / "icons/hd" / (icon & ".png"))
  doAssert hd.width == original.width * AmethystMatchClassScale
  doAssert hd.height == original.height * AmethystMatchClassScale
  for x in 0 ..< hd.width:
    doAssert hd[x, 0].a == 0 and hd[x, hd.height - 1].a == 0
  for y in 0 ..< hd.height:
    doAssert hd[0, y].a == 0 and hd[hd.width - 1, y].a == 0

for width in [48'f32, 62, 72, 120]:
  let fitted = amethystIconBody(rect(30, 50, width, width))
  doAssert abs(fitted.body.w / fitted.body.h - 73'f32 / 70) < 0.001

block:
  let
    skin = AmethystTurnSeal
    frame = readImage(amethystRoot() / skin.frame)
    face = readImage(amethystRoot() / skin.face)
    center = (x: skin.body[0] + skin.body[2] div 2,
      y: skin.body[1] + skin.body[3] div 2)
    sealCenter = (x: skin.body[0] + skin.body[3] div 2,
      y: skin.body[1] + skin.body[3] div 2)
  doAssert frame.width == skin.width and frame.height == skin.height
  doAssert face.width == skin.width and face.height == skin.height
  doAssert frame[center.x, center.y].a == 0 and
    frame[sealCenter.x, sealCenter.y].a == 0, "Seal frame contains baked text/face"
  doAssert face[center.x, center.y].a == 166 and
    face[sealCenter.x, sealCenter.y].a == 166, "Face must be one 65% layer"
  doAssert face[0, 0].a == 0 and frame[0, 0].a == 0
  for width in [240'f32, 320, 560, 920]:
    let
      body = rect(137, 211, width, 96)
      scale = body.h / skin.body[3].float32
      slices = skin.amethystSlices(body, scale)
    doAssert slices.len == 3, "Only the quiet middle rails may stretch"
    doAssert abs(slices[0].target.w - skin.caps[0].float32 * scale) < 0.001
    doAssert abs(slices[2].target.w - skin.caps[2].float32 * scale) < 0.001
    doAssert (slices.mapped(vec2(skin.body[0].float32, skin.body[1].float32)) -
      body.xy).length < 0.001
    doAssert (slices.mapped(vec2((skin.body[0] + skin.body[2]).float32,
      (skin.body[1] + skin.body[3]).float32)) - (body.xy + body.wh)).length < 0.001

for (skin, artScale) in [(AmethystHintPanel, AmethystHintScale),
    (AmethystPlayerPanel, AmethystPlayerScale)]:
  let
    frame = readImage(amethystRoot() / skin.frame)
    face = readImage(amethystRoot() / skin.face)
    center = (x: skin.body[0] + skin.body[2] div 2,
      y: skin.body[1] + skin.body[3] div 2)
  doAssert frame.width == skin.width and frame.height == skin.height
  doAssert face.width == skin.width and face.height == skin.height
  doAssert frame[center.x, center.y].a == 0, "Hint rim contains a baked face/text"
  doAssert face[center.x, center.y].a == 166, "Hint face must be one 65% layer"
  doAssert face[0, 0].a == 0 and frame[0, 0].a == 0
  for pixel in face.data:
    doAssert pixel.r <= pixel.a and pixel.g <= pixel.a and pixel.b <= pixel.a
  for width in [240'f32, 320, 560, 820]:
    for height in [72'f32, 156, 300]:
      let
        body = rect(137, 211, width, height)
        slices = skin.amethystSlices(body, artScale)
      doAssert slices.len == 9
      doAssert abs(slices[0].target.w - skin.caps[0].float32 * artScale) < 0.001
      doAssert abs(slices[0].target.h - skin.caps[1].float32 * artScale) < 0.001
      doAssert (slices.mapped(vec2(skin.body[0].float32, skin.body[1].float32)) -
        body.xy).length < 0.001
      doAssert (slices.mapped(vec2((skin.body[0] + skin.body[2]).float32,
        (skin.body[1] + skin.body[3]).float32)) - (body.xy + body.wh)).length < 0.001

block:
  let
    frame = readImage(amethystRoot() / AmethystPlayerPanel.frame)
    light = amethystPlayerLight(frame)
    skin = amethystPlayerLightSkin()
    body = rect(24, 18, 680, 140)
    slices = skin.amethystSlices(body, AmethystPlayerScale)
  doAssert light.width == skin.width and light.height == skin.height
  doAssert light[light.width div 2, light.height div 2].a == 0,
    "Active light must not double the face"
  doAssert light[light.width div 2, AmethystPlayerGlowMargin + AmethystPlayerPanel.body[1] - 3].a > 0,
    "Active rim should emit a small outer halo"
  doAssert (slices.mapped(vec2(skin.body[0].float32, skin.body[1].float32)) -
    body.xy).length < 0.001
  doAssert (slices.mapped(vec2((skin.body[0] + skin.body[2]).float32,
    (skin.body[1] + skin.body[3]).float32)) - (body.xy + body.wh)).length < 0.001

block:
  let
    skin = AmethystResultPanel
    frame = readImage(amethystRoot() / skin.frame)
    face = readImage(amethystRoot() / skin.face)
    crestCenter = vec2(AmethystResultCrest[0].float32 + AmethystResultCrest[2].float32 / 2,
      AmethystResultCrest[1].float32 + AmethystResultCrest[3].float32 / 2)
    bodyCenter = vec2(skin.body[0].float32 + skin.body[2].float32 / 2,
      skin.body[1].float32 + skin.body[3].float32 / 2)
  doAssert frame.width == skin.width and frame.height == skin.height
  doAssert face.width == AmethystResultFaceSize[0] and face.height == AmethystResultFaceSize[1]
  for point in [crestCenter, bodyCenter]:
    doAssert frame[point.x.int, point.y.int].a == 0
    doAssert face[(point.x * face.width.float32 / frame.width.float32).int,
      (point.y * face.height.float32 / frame.height.float32).int].a == 204,
      "Result body and seal must share one 80% union face"
  doAssert frame[0, 0].a == 0 and face[0, 0].a == 0
  for factor in [0.25'f32, 0.5, 1, 1.3]:
    let
      body = rect(137, 211, 720 * factor, 240 * factor)
      scale = AmethystResultScale * factor
      slices = skin.amethystSlices(body, scale)
    doAssert slices.len == 15, "B needs fixed corners AND a fixed center crest"
    doAssert abs(slices[2].target.w - skin.fixedCenter[1].float32 * scale) < 0.001
    doAssert abs(slices[0].target.w - skin.caps[0].float32 * scale) < 0.001
    doAssert abs(slices[0].target.h - skin.caps[1].float32 * scale) < 0.001
    for slice in slices:
      doAssert slice.target.w > 0 and slice.target.h > 0
    doAssert (slices.mapped(vec2(skin.body[0].float32, skin.body[1].float32)) -
      body.xy).length < 0.001
    doAssert (slices.mapped(vec2((skin.body[0] + skin.body[2]).float32,
      (skin.body[1] + skin.body[3]).float32)) - (body.xy + body.wh)).length < 0.001
    let glyph = amethystResultGlyphRect(body, scale)
    doAssert abs(glyph.w / glyph.h - 1) < 0.001
    doAssert abs(glyph.x + glyph.w * 0.5'f32 - (body.x + body.w * 0.5'f32)) < 0.001

echo "Amethyst caps, source/runtime alpha, original glyphs, fixed result crest, single face and production allowlist passed."
