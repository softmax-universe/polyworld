## Painted chrome. Body bounds are stable across states; only
## manifest-designated quiet strips stretch.
import std/[tables, unicode]
import bumpy, pixie, silky, vmath, windy
import polyworld/[chrome, sounds, webfields]
import amethystart, amethystcontrols, amethystfonts, amethystmaterial
export amethystart

when defined(emscripten):
  {.emit: """
  #include <emscripten.h>
  EM_JS(void, cacAmethystFieldStyle, (const char* idText, float size, int fontKind), {
    var id = UTF8ToString(idText);
    var field = Module.polyworldFields && Module.polyworldFields.boxes[id];
    if (!field) return;
    var family = fontKind === 2 ? 'CaC Grenze' : fontKind === 1 ? 'CaC Gelasio' : 'CaC Rubik';
    var key = fontKind === 2 ? 'cacGrenzeDomFont' : fontKind === 1 ? 'cacGelasioDomFont' : 'cacRubikDomFont';
    var weight = fontKind === 2 ? '600' : fontKind === 1 ? '700' : '400';
    if (!Module[key]) {
      Module[key] = true;
      var font = new FontFace(family, FS.readFile(fontKind === 2
        ? '/polyworld_art/cac/cards/fonts/Grenze-SemiBold.ttf'
        : fontKind === 1 ? '/polyworld_art/cac/ui/amethyst-v2/fonts/Gelasio-Bold.ttf'
        : '/polyworld_art/fonts/Rubik-Regular.ttf'), { weight: weight });
      font.load().then(function(loaded) { document.fonts.add(loaded); });
    }
    var box = field.box;
    box.style.font = weight + ' ' + Math.max(16, size) +
      'px "' + family + '"';
    box.style.background = 'transparent';
    box.style.borderColor = 'transparent';
    box.style.borderRadius = '0';
    box.style.padding = '0 2px';
    box.style.color = document.activeElement === box ? '#faf2da' : 'transparent';
    box.style.caretColor = document.activeElement === box ? '#faf2da' : 'transparent';
  });
  """.}
  proc cacAmethystFieldStyle(id: cstring, size: cfloat, fontKind: cint) {.importc, nodecl.}

const
  AmethystArtScale* = 1.4'f32  ## Reference pixels to CaC's 2400-unit canvas.
  AmethystIvory* = rgbx(250, 242, 218, 255)
  AmethystMuted* = rgbx(182, 174, 190, 255)
  AmethystCopper* = rgbx(244, 178, 145, 255)
  AmethystEdge* = rgbx(164, 139, 224, 255)

type AmethystSlice* = object
  target*, source*: Rect

type AmethystButtonKind* = enum
  AmethystPrimary, AmethystDefault, AmethystSecondary, AmethystDestructive

proc amethystSkin*(id: string): AmethystSkin =
  if id == "button-turn-gold":
    return amethystTurnSkin()
  if id == AmethystTurnSeal.id:
    return AmethystTurnSeal
  if id == AmethystHintPanel.id:
    return AmethystHintPanel
  if id == AmethystPlayerPanel.id:
    return AmethystPlayerPanel
  if id == AmethystResultPanel.id:
    return AmethystResultPanel
  for skin in AmethystSkins:
    if skin.id == id:
      return skin
  raise newException(ValueError, "Unknown amethyst skin: " & id)

proc amethystSlices*(skin: AmethystSkin, body: Rect,
    scale = AmethystArtScale): seq[AmethystSlice] =
  ## Map the recorded BODY to the hit bounds, including each state's
  ## different transparent paint extent. Cap dimensions never track width.
  let
    x = body.x - skin.body[0].float32 * scale
    y = body.y - skin.body[1].float32 * scale
    w = body.w + (skin.width - skin.body[2]).float32 * scale
    h = body.h + (skin.height - skin.body[3]).float32 * scale
    left = skin.caps[0].float32
    top = skin.caps[1].float32
    right = skin.caps[2].float32
    bottom = skin.caps[3].float32
    sy = [0'f32, top, skin.height.float32 - bottom, skin.height.float32]
    dy = [y, y + top * scale, y + h - bottom * scale, y + h]
  var
    sx = [0'f32, left, skin.width.float32 - right, skin.width.float32, 0, 0]
    dx = [x, x + left * scale, x + w - right * scale, x + w, 0, 0]
    columns = 3
  if skin.fixedCenter[1] > 0:
    # The ceremonial seal and gold shoulders must never stretch with width.
    let
      start = skin.fixedCenter[0].float32
      width = skin.fixedCenter[1].float32
      middle = body.x + body.w * 0.5'f32
    sx = [0'f32, left, start, start + width, skin.width.float32 - right, skin.width.float32]
    dx = [x, x + left * scale, middle - width * scale * 0.5'f32,
      middle + width * scale * 0.5'f32, x + w - right * scale, x + w]
    columns = 5
  for row in 0 .. 2:
    for column in 0 ..< columns:
      let target = rect(dx[column], dy[row], dx[column + 1] - dx[column],
        dy[row + 1] - dy[row])
      if target.w > 0 and target.h > 0:
        result.add AmethystSlice(target: target,
          source: rect(sx[column], sy[row], sx[column + 1] - sx[column],
            sy[row + 1] - sy[row]))

proc amethystTint*(color: ColorRGBX, opacity: float32): ColorRGBX =
  let alpha = clamp(opacity, 0, 1)
  rgbx(uint8(color.r.float32 * alpha), uint8(color.g.float32 * alpha),
    uint8(color.b.float32 * alpha), uint8(color.a.float32 * alpha))

proc drawAmethystLayer(sk: Silky, skin: AmethystSkin, layer: string,
    body: Rect, tint: ColorRGBX, scale: float32) =
  ## Vector controls snap their patches while painted pieces use the manifest.
  if skin.isControl:
    sk.drawControlLayer(skin, layer, body, tint, scale)
    return
  let slices = skin.amethystSlices(body, scale)
  if skin.id == AmethystResultPanel.id and layer == "frame":
    for i, tile in AmethystResultFrameTiles:
      if tile.file.len == 0:
        continue
      let
        slice = slices[tile.slice]
        entry = sk.atlas.entries["amethyst/result-frame/" & $i]
        offset = vec2(tile.source[0].float32, tile.source[1].float32)
        size = vec2(tile.source[2].float32, tile.source[3].float32)
        mapping = slice.target.wh / slice.source.wh
      sk.drawQuad(slice.target.xy + (offset - slice.source.xy) * mapping,
        size * mapping, vec2((entry.x + tile.padding).float32,
          (entry.y + tile.padding).float32), size, tint)
    return
  let entry = sk.atlas.entries["amethyst/" & layer & "/" & skin.id]
  # Flat face masks may use fewer pixels than the original painted frame.
  # Their geometry still follows the same native cap/body coordinates.
  let sourceScale = vec2(entry.width.float32 / skin.width.float32,
    entry.height.float32 / skin.height.float32)
  for slice in slices:
    sk.drawQuad(slice.target.xy, slice.target.wh,
      vec2(entry.x.float32, entry.y.float32) + slice.source.xy * sourceScale,
      slice.source.wh * sourceScale, tint)

proc drawAmethystSkin*(sk: Silky, id: string, body: Rect,
    opacity = 1'f32, scale = AmethystArtScale) =
  let
    skin = amethystSkin(id)
    tint = amethystTint(rgbx(255, 255, 255, 255), opacity)
  # Draw the translucent face and the rim exactly once each.
  sk.drawAmethystLayer(skin, "face", body, tint, scale)
  sk.drawAmethystLayer(skin, "frame", body, tint, scale)

proc turnSealCounterRect*(body: Rect): Rect =
  rect(body.xy, vec2(body.h))

proc turnSealCaptionRect*(body: Rect): Rect =
  rect(body.x + body.h * 1.18'f32, body.y + body.h * 0.25'f32,
    body.w - body.h * 1.42'f32, body.h * 0.5'f32)

proc drawAmethystTurnSeal*(sk: Silky, body: Rect) =
  ## Zero vertical insets produce three horizontal strips. The seal, its
  ## junction and the right cap scale uniformly with height; only rails stretch.
  sk.drawAmethystSkin(AmethystTurnSeal.id, body,
    scale = body.h / AmethystTurnSeal.body[3].float32)

proc drawAmethystHintPanel*(sk: Silky, body: Rect, solid = false,
    faceAlpha = -1'f32) =
  ## Both short statuses and wrapped action prompts retain the same corner
  ## radius and slim rim. Only the quiet horizontal/vertical strips stretch.
  if faceAlpha >= 0:
    # The face raster is 65% opaque. Composite only the extra coverage
    # needed by the requested alpha, preserving the frame at full opacity.
    let alpha = clamp(faceAlpha, 0, 1)
    sk.drawAmethystLayer(AmethystHintPanel, "face", body,
      amethystTint(rgbx(255, 255, 255, 255), min(1'f32, alpha / 0.65'f32)),
      AmethystHintScale)
    if alpha > 0.65'f32:
      sk.drawAmethystLayer(AmethystHintPanel, "face", body,
        amethystTint(rgbx(255, 255, 255, 255),
          (alpha - 0.65'f32) / (0.65'f32 * 0.35'f32)), AmethystHintScale)
    sk.drawAmethystLayer(AmethystHintPanel, "frame", body,
      rgbx(255, 255, 255, 255), AmethystHintScale)
    return
  if solid:
    for pass in 0 ..< 3:
      sk.drawAmethystLayer(AmethystHintPanel, "face", body,
        rgbx(255, 255, 255, 255), AmethystHintScale)
  sk.drawAmethystSkin(AmethystHintPanel.id, body, scale = AmethystHintScale)

proc drawAmethystPlayerPanel*(sk: Silky, body: Rect, active: bool,
    opacity = 1'f32, scale = AmethystPlayerScale) =
  ## Scale the frame and rim light together at the final panel bounds.
  sk.drawAmethystSkin(AmethystPlayerPanel.id, body, opacity, scale)
  if active:
    sk.drawAmethystLayer(amethystPlayerLightSkin(), "light", body,
      amethystTint(rgbx(255, 255, 255, 255), opacity), scale)

proc drawAmethystResultPanel*(sk: Silky, body: Rect, scale: float32) =
  sk.drawAmethystSkin(AmethystResultPanel.id, body, scale = scale)

proc amethystResultGlyphRect*(body: Rect, scale: float32): Rect =
  let nativeCenter = AmethystResultPanel.fixedCenter[0].float32 +
    AmethystResultPanel.fixedCenter[1].float32 * 0.5'f32
  rect(body.x + body.w * 0.5'f32 + (AmethystResultGlyph[0].float32 - nativeCenter) * scale,
    body.y + (AmethystResultGlyph[1] - AmethystResultPanel.body[1]).float32 * scale,
    AmethystResultGlyph[2].float32 * scale, AmethystResultGlyph[3].float32 * scale)

proc drawAmethystFocus*(sk: Silky, body: Rect, opacity = 1'f32,
    scale = AmethystArtScale) =
  sk.drawAmethystLayer(amethystSkin("button-primary-focus"), "frame", body,
    amethystTint(rgbx(255, 255, 255, 255), opacity), scale)

proc drawAmethystFrameHighlight*(sk: Silky, id: string, body: Rect,
    opacity = 1'f32, scale = AmethystArtScale) =
  ## Strengthen the existing painted rim at exactly its original bounds.
  ## The face is not redrawn, and a different control's focus shape is not used.
  sk.drawAmethystLayer(amethystSkin(id), "frame", body,
    amethystTint(rgbx(255, 255, 255, 255), opacity * 0.65'f32), scale)

proc drawAmethystGlyphImage(sk: Silky, key: string, area: Rect,
    opacity: float32) =
  ## Uniformly fit the full raster, retaining its original canvas proportions.
  let
    entry = sk.atlas.entries[key]
    natural = entry.logicalSize
    size = natural * min(area.w / natural.x, area.h / natural.y)
  sk.drawSprite(key, area.xy + (area.wh - size) * 0.5'f32, size,
    amethystTint(rgbx(255, 255, 255, 255), opacity))

proc drawAmethystGlyph*(sk: Silky, id: string, area: Rect,
    opacity = 1'f32) =
  ## Select the native SVG size for each control while preserving class art.
  var key = "amethyst/icon/" & id
  case id
  of "check-selected":
    if area.w == 20 or area.w == 25:
      key.add "-" & $area.w.int
  of "chevron-up", "chevron-down":
    if area.w == 24:
      key.add "-24"
  of "warning":
    if area.w == 30:
      key.add "-30"
  else:
    discard
  sk.drawAmethystGlyphImage(key, area, opacity)

proc drawMatchClassGlyph*(sk: Silky, id: string, area: Rect,
    opacity = 1'f32) =
  ## High-resolution restorations are scoped to explicit match call sites.
  sk.drawAmethystGlyphImage("amethyst/match-class/" & id, area, opacity)

proc drawMatchStatGlyph*(sk: Silky, id: string, area: Rect) =
  sk.drawAmethystGlyphImage("amethyst/match-stat/" & id, area, 1)

proc drawAmethystResultDivider*(sk: Silky, area: Rect) =
  let
    natural = vec2(AmethystResultDividerSize[0].float32, AmethystResultDividerSize[1].float32)
    scale = min(area.w / natural.x, area.h / natural.y)
    origin = area.xy + (area.wh - natural * scale) * 0.5'f32
  for i, tile in AmethystResultDividerTiles:
    let
      entry = sk.atlas.entries["amethyst/result-divider/" & $i]
      offset = vec2(tile.source[0].float32, tile.source[1].float32)
      size = vec2(tile.source[2].float32, tile.source[3].float32)
    sk.drawQuad(origin + offset * scale, size * scale,
      vec2((entry.x + tile.padding).float32, (entry.y + tile.padding).float32),
      size, rgbx(255, 255, 255, 255))

proc amethystIconBody*(area: Rect): tuple[body: Rect, scale: float32] =
  ## The octagonal icon plate must retain its native aspect ratio.
  let
    skin = amethystSkin("button-icon-normal")
    size = vec2(skin.body[2].float32, skin.body[3].float32)
  result.scale = min(area.w / size.x, area.h / size.y)
  result.body = rect(area.xy + (area.wh - size * result.scale) * 0.5'f32,
    size * result.scale)

proc drawAmethystIconPlate*(sk: Silky, area: Rect, hovered = false,
    pressed = false, focused = false, opacity = 1'f32) =
  let
    fitted = amethystIconBody(area)
    shade = if pressed: 0.65'f32 else: 1'f32
  if hovered or focused:
    sk.drawAmethystLayer(amethystSkin("button-icon-normal"),
      "glow", fitted.body, amethystTint(rgbx(255, 255, 255, 255), opacity),
      fitted.scale)
  sk.drawAmethystSkin("button-icon-normal", fitted.body,
    opacity * shade, fitted.scale)
  if focused:
    sk.drawAmethystFrameHighlight("button-icon-normal", fitted.body,
      opacity, fitted.scale)

proc labelInk(font: FontAtlas, value: string): Rect =
  var
    pen = 0'f32
    left, top = high(float32)
    right, bottom = low(float32)
    i = 0
    glyph: ptr LetterEntry
  while i < value.len:
    let rune = value.runeAt(i)
    i += rune.size
    if font.lookupLetter(rune, 0, glyph):
      if glyph.boundsWidth > 0 and glyph.boundsHeight > 0:
        left = min(left, pen + glyph.boundsX)
        right = max(right, pen + glyph.boundsX + glyph.boundsWidth)
        top = min(top, glyph.boundsY)
        bottom = max(bottom, glyph.boundsY + glyph.boundsHeight)
      pen += glyph.advance
    if i < value.len:
      pen += font.lookupKerning(rune, value.runeAt(i))
  if left <= right:
    result = rect(left, top, right - left, bottom - top)

proc amethystLabelInk*(sk: Silky, text: string, area: Rect,
    font = "AmethystAction", align = CenterAlign, textScale = 1'f32): Rect =
  ## What drawAmethystLabel's glyphs cover when it sets `text` in `area`:
  ## its ink is centered on the area's height and placed across by `align`.
  if area.w <= 0 or area.h <= 0 or textScale <= 0:
    return
  let
    ink = sk.atlas.fonts[font].labelInk(sk.fittedLabel(text, area.w / textScale, font))
    size = ink.wh * textScale
    x = case align
      of LeftAlign: area.x
      of RightAlign: area.x + area.w - size.x
      of CenterAlign: area.x + (area.w - size.x) * 0.5'f32
  rect(x, area.y + (area.h - size.y) * 0.5'f32, size.x, size.y)

proc drawAmethystLabel*(sk: Silky, text: string, area: Rect,
    font = "AmethystAction", opacity = 1'f32, disabled = false,
    align = CenterAlign, textScale = 1'f32, color = AmethystIvory) =
  ## Fit and center the label with the metrics of its native glyphs.
  if area.w <= 0 or area.h <= 0 or textScale <= 0:
    return
  let
    run = amethystFont(font, textScale)
    value = sk.fittedLabel(text, area.w, run)
    face = sk.atlas.fonts[run]
    ink = face.labelInk(value)
    x = case align
      of LeftAlign: area.x - ink.x
      of RightAlign: area.x + area.w - ink.w - ink.x
      of CenterAlign: area.x + (area.w - ink.w) * 0.5'f - ink.x
    at = vec2(x, area.y + (area.h - ink.h) * 0.5'f - ink.y - face.ascent)
    alpha = opacity * (if disabled: 0.58'f else: 1.0'f)
    shadow = at + vec2(0, max(1.0'f, 2 * textScale))
    tint = amethystTint(if disabled: AmethystMuted else: color, alpha)
  discard sk.drawText(
    run, value, shadow, amethystTint(rgbx(2, 3, 9, 240), alpha), clip = false
  )
  discard sk.drawText(run, value, at, tint, clip = false)

proc drawAmethystInlineText*(sk: Silky, text, font: string, baseline: Vec2,
    textScale: float32, color: ColorRGBX) =
  ## Runs of different fonts share a baseline. Wrapping and widths are
  ## measured by the caller, so no independent fitting/ellipsis is applied.
  let
    run = amethystFont(font, textScale)
    at = baseline - vec2(0, sk.atlas.fonts[run].ascent)
    shadow = at + vec2(0, max(1.0'f, 2 * textScale))
  discard sk.drawText(run, text, shadow, rgbx(2, 3, 9, 240), clip = false)
  discard sk.drawText(run, text, at, color, clip = false)

proc paintAmethystButton*(sk: Silky, area: Rect, label: string,
    interaction: Interaction, kind = AmethystPrimary, focused = false,
    keyHeld = false, opacity = 1'f32, textScale = 1'f32,
    scale = AmethystArtScale, glyph = "") =
  let
    disabled = interaction == Disabled
    pressed = interaction in {Pressed, Held} or keyHeld
    hovered = interaction in {Hovered, Released}
    skin = if kind == AmethystDestructive: "button-destructive-normal"
      elif kind == AmethystDefault: "button-primary-prominent"
      elif kind == AmethystPrimary: "button-primary-normal"
      else: "button-secondary-compact"
    shade = if disabled: 0.45'f32 elif pressed: 0.65'f32 else: 1'f32
  if hovered and not disabled:
    sk.drawAmethystLayer(amethystSkin(skin), "glow",
      area, amethystTint(rgbx(255, 255, 255, 255), opacity), scale)
  sk.drawAmethystSkin(skin, area, opacity * shade, scale)
  if focused and not disabled:
    sk.drawAmethystFocus(area, opacity, scale)
  var content = rect(area.xy + vec2(26 * scale / AmethystArtScale, 0),
    area.wh - vec2(52 * scale / AmethystArtScale, 0))
  if glyph.len > 0:
    let size = min(area.h * 0.55'f32, 44 * scale)
    sk.drawAmethystGlyph(glyph,
      rect(content.x, area.y + (area.h - size) * 0.5'f32, size, size),
      opacity * shade)
    content.x += size + 12 * scale
    content.w -= size + 12 * scale
  sk.drawAmethystLabel(label, content, opacity = opacity * shade,
    textScale = textScale,
    color = if kind == AmethystDestructive: AmethystCopper else: AmethystIvory)

proc amethystButton*(sk: Silky, window: Window, area: Rect, label: string,
    kind = AmethystPrimary, enabled = true, focused = false,
    opacity = 1'f32, textScale = 1'f32, scale = AmethystArtScale,
    glyph = ""): bool =
  let
    interaction = sk.interact(area, enabled)
    focus = enabled and focused
  sk.paintAmethystButton(area, label, interaction, kind, focus,
    focus and (window.buttonDown[KeyEnter] or window.buttonDown[KeySpace]),
    opacity, textScale, scale, glyph)
  result = enabled and (interaction.isReleased(window) or
    (focus and (window.buttonReleased[KeyEnter] or window.buttonReleased[KeySpace])))
  if result:
    playSound(ClickSound)

proc paintAmethystTurnButton*(sk: Silky, area: Rect, label: string,
    interaction: Interaction, keyHeld = false) =
  ## The painted button stays fixed; separate rim light and halo brighten
  ## hover without moving its body, corners, label, or hit area.
  let
    skin = amethystTurnSkin()
    disabled = interaction == Disabled
    pressed = interaction in {Pressed, Held} or keyHeld
    emission = if disabled: 0'f32
      elif pressed: 0.35'f32
      elif interaction in {Hovered, Released}: 1'f32
      else: 0'f32
    shade = if disabled: 0.48'f32
      elif pressed: 0.70'f32
      else: 0.88'f32
    light = uint8(255 * shade)
  if emission > 0:
    sk.drawAmethystLayer(amethystTurnGlowSkin(), "glow", area,
      amethystTint(rgbx(255, 255, 255, 255), emission), AmethystArtScale)
  sk.drawAmethystLayer(skin, "face", area,
    amethystTint(rgbx(255, 255, 255, 255), if disabled: 0.48'f32 else: 1'f32),
    AmethystArtScale)
  sk.drawAmethystLayer(skin, "frame", area, rgbx(light, light, light, 255),
    AmethystArtScale)
  if emission > 0:
    sk.drawAmethystLayer(skin, "light", area,
      amethystTint(rgbx(255, 255, 255, 255), emission), AmethystArtScale)
  sk.drawAmethystLabel(label, rect(area.xy + vec2(26, 0), area.wh - vec2(52, 0)),
    opacity = if disabled: 0.48'f32 else: 1'f32)

proc amethystNameField*(sk: Silky, window: Window, id: string, value: var string,
    area: Rect, font = "AmethystTitle") =
  ## Preserve Silky's editing, selection, clipboard, caret and touch bridge.
  ## Only this field's backing image and type are replaced, then restored.
  let
    savedTheme = sk.theme
    savedFont = sk.textStyle
    patchName = "textbox.9patch"
    hadPatch = patchName in sk.atlas.entries
    savedPatch = sk.atlas.entries.getOrDefault(patchName)
    face = sk.atlas.fonts[font]
    ink = face.labelInk(value)
    height = face.lineHeight + 4
    editor = rect(area.x - ink.x - 2,
      area.y + (area.h - ink.h) * 0.5'f32 - ink.y - face.ascent - 2,
      area.w + 4, height)
  defer:
    sk.theme = savedTheme
    sk.textStyle = savedFont
    if hadPatch: sk.atlas.entries[patchName] = savedPatch
    else: sk.atlas.entries.del(patchName)
  sk.atlas.entries[patchName] = sk.atlas.entries["amethyst/clear-textbox"]
  sk.theme.textboxPatch = 0
  sk.theme.padding = 2
  sk.theme.textColor = AmethystIvory
  sk.theme.errorTextColor = AmethystCopper
  sk.theme.disabledTextColor = amethystTint(AmethystMuted, 0.58)
  sk.textStyle = font
  sk.at = editor.xy
  sk.webField(window, id, value, editor.wh)
  when defined(emscripten):
    cacAmethystFieldStyle(id.cstring,
      (sk.atlas.fonts[font].size * sk.uiScale / max(window.uiDensity, 0.01'f32)).cfloat,
      (if font == "HomeSmall": 2.cint
       elif font == "AmethystTitle": 1.cint else: 0.cint))
  sk.textBox(window, id, value, editor.w, editor.h,
    wrapWords = false, singleLine = true, submitOnEnter = true)
