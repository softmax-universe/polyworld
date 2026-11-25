## Live interior-leather colour controls. Only the leather is graded;
## gold, stitching, cards and the outside cover retain their own colours.
import
  std/[json, math, strutils],
  bumpy, chroma, pixie, silky, vmath, windy,
  polyworld/chrome,
  ../app, binder, hud

const
  BinderColorPanelHeight* = 440'f32
  ColorFile = "binder-interior-color.json"

type BinderColorControls* = object
  open*: bool
  loaded, dirty, copying: bool
  dragging: int = -1
  feedback: string
  feedbackUntil: float

when defined(emscripten):
  {.emit: """
  #include <emscripten.h>
  EM_JS(void, cacCopyBinderColor, (const char* text), {
    const value = UTF8ToString(text);
    Module.cacBinderColorCopy = 0;
    const fallback = () => {
      const field = document.createElement('textarea');
      field.value = value;
      field.style.cssText = 'position:fixed;left:-9999px;top:0';
      document.body.appendChild(field);
      field.select();
      try { Module.cacBinderColorCopy = document.execCommand('copy') ? 1 : -1; }
      catch (_) { Module.cacBinderColorCopy = -1; }
      field.remove();
      Module.canvas.focus();
    };
    if (navigator.clipboard && window.isSecureContext) {
      navigator.clipboard.writeText(value).then(() => {
        Module.cacBinderColorCopy = 1;
      }).catch(fallback);
    } else { fallback(); }
  });
  EM_JS(int, cacBinderColorCopyStatus, (), {
    return Module.cacBinderColorCopy || 0;
  });
  """.}
  proc copyColor(text: cstring) {.importc: "cacCopyBinderColor", nodecl.}
  proc colorCopyStatus(): cint {.importc: "cacBinderColorCopyStatus", nodecl.}

proc number(value: float32): string = formatFloat(value, ffDecimal, 1)

proc binderColorText*(): string =
  "Binder interior HSV: H=" & number(binderInteriorHsv.x) &
    " deg, S=" & number(binderInteriorHsv.y) & "%, V=" &
    number(binderInteriorHsv.z) & "%"

proc loadBinderColor*(controls: var BinderColorControls) =
  if controls.loaded: return
  controls.loaded = true
  try:
    let saved = getConfig(AppName, ColorFile)
    if saved.len > 0:
      let
        node = parseJson(saved)
        h = node["h"].getFloat().float32
        s = node["s"].getFloat().float32
        v = node["v"].getFloat().float32
      if h >= 0 and h <= 360 and s >= 0 and s <= 100 and v >= 0 and v <= 100:
        binderInteriorHsv = vec3(h, s, v)
  except CatchableError:
    discard

proc save(controls: var BinderColorControls, now: float) =
  if not controls.dirty: return
  try:
    setConfig(AppName, ColorFile, $(%*{
      "h": binderInteriorHsv.x,
      "s": binderInteriorHsv.y,
      "v": binderInteriorHsv.z}))
    controls.dirty = false
  except CatchableError:
    controls.feedback = "Could not save; you can still copy the HSV values."
    controls.feedbackUntil = now + 4

proc colorButton(sk: Silky, window: Window, area: Rect, label: string): bool =
  let hit = sk.interact(area, true)
  sk.hudSprite(if hit in {Hovered, Pressed, Held}: "button-hover" else:
    "button", area.xy, area.wh)
  sk.drawLabel(label, area.xy + vec2(6, 0), area.wh - vec2(12, 0),
    HudIvory, "Class", CenterAlign)
  hit.isReleased(window)

proc slider(sk: Silky, window: Window, controls: var BinderColorControls,
    area: Rect, index: int, value: var float32, limit: float32,
    label: string): bool =
  let before = value
  sk.drawLabel(label, area.xy, vec2(area.w - 225, 34), HudIvory, "Prompt")
  sk.drawLabel(number(value), area.xy + vec2(area.w - 210, 0),
    vec2(110, 34), HudGold, "Prompt", RightAlign)
  if sk.colorButton(window, rect(area.x + area.w - 82, area.y, 34, 34), "-"):
    value = max(0, value - 1)
  if sk.colorButton(window, rect(area.x + area.w - 36, area.y, 34, 34), "+"):
    value = min(limit, value + 1)
  let track = rect(area.x, area.y + 42, area.w, 20)
  let hit = rect(track.x - 8, track.y - 9, track.w + 16, track.h + 18)
  if controls.dragging < 0 and sk.mousePos.overlaps(hit) and
      sk.buttonPressed[MouseLeft]:
    controls.dragging = index
  if controls.dragging == index:
    value = round(clamp((sk.mousePos.x - track.x) / track.w, 0, 1) *
      limit * 10) / 10
  # Small adjacent rectangles give a smooth gradient without another atlas.
  const Steps = 96
  for step in 0 ..< Steps:
    let t = step.float32 / (Steps - 1).float32
    var sample = hsv(binderInteriorHsv.x, binderInteriorHsv.y,
      binderInteriorHsv.z)
    case index
    of 0: sample = hsv(t * 360, 85, 90)
    of 1: sample.s = t * 100
    else: sample.v = t * 100
    sk.drawRect(track.xy + vec2(track.w * step.float32 / Steps, 0),
      vec2(track.w / Steps + 1, track.h), sample.color.rgbx)
  let at = track.x + track.w * value / limit
  sk.drawRect(vec2(at - 4, track.y - 5), vec2(8, 30), rgbx(10, 12, 16, 255))
  sk.drawRect(vec2(at - 2, track.y - 4), vec2(4, 28), HudIvory)
  result = value != before

proc drawBinderColorControls*(sk: Silky, window: Window,
    controls: var BinderColorControls, column: Rect, now: float) =
  controls.loadBinderColor()
  sk.pushLayer(PopupsLayer)
  defer: sk.popLayer()
  if not controls.open:
    let button = rect(column.x + column.w - 260, column.y, 260, 52)
    if sk.colorButton(window, button, "Leather color"):
      controls.open = true
    return

  let area = rect(column.xy, vec2(column.w, BinderColorPanelHeight))
  sk.drawRect(area.xy, area.wh, HudGold)
  sk.drawRect(area.xy + vec2(2), area.wh - vec2(4), rgbx(12, 18, 23, 255))
  sk.drawLabel("INTERIOR LEATHER", area.xy + vec2(20, 10),
    vec2(area.w - 96, 46), HudGold, "Heading")
  if sk.colorButton(window, rect(area.x + area.w - 58, area.y + 12, 42, 40),
      "X") or window.buttonPressed[KeyEscape]:
    controls.open = false
    controls.dragging = -1
    controls.save(now)
    return
  sk.drawLabel("Drag to preview the color on the binder.",
    area.xy + vec2(20, 56), vec2(area.w - 40, 34), HudMuted, "Prompt")
  for index in 0 ..< 3:
    let row = rect(area.x + 24, area.y + 98 + index.float32 * 72,
      area.w - 48, 64)
    case index
    of 0:
      if sk.slider(window, controls, row, 0, binderInteriorHsv.x, 360,
          "Hue (degrees)"): controls.dirty = true
    of 1:
      if sk.slider(window, controls, row, 1, binderInteriorHsv.y, 100,
          "Saturation (%)"): controls.dirty = true
    else:
      if sk.slider(window, controls, row, 2, binderInteriorHsv.z, 100,
          "Value (%)"): controls.dirty = true
  if not sk.buttonDown[MouseLeft]:
    controls.dragging = -1
    controls.save(now)

  let swatch = hsv(binderInteriorHsv.x, binderInteriorHsv.y,
    binderInteriorHsv.z).color
  sk.drawRect(area.xy + vec2(24, 322), vec2(48, 38), HudGold)
  sk.drawRect(area.xy + vec2(26, 324), vec2(44, 34), swatch.rgbx)
  sk.drawLabel(swatch.toHtmlHex(), area.xy + vec2(88, 322),
    vec2(area.w - 112, 38), HudIvory, "Prompt")
  let buttonWidth = (area.w - 60) * 0.5'f32
  if sk.colorButton(window, rect(area.x + 24, area.y + 370, buttonWidth, 48),
      "Reset"):
    binderInteriorHsv = binderInteriorDefaultHsv
    controls.dirty = true
    controls.save(now)
    controls.feedback = "Default interior restored."
    controls.feedbackUntil = now + 2.5
  if sk.colorButton(window, rect(area.x + 36 + buttonWidth,
      area.y + 370, buttonWidth, 48), "Copy HSV"):
    controls.save(now)
    when defined(emscripten):
      copyColor(binderColorText().cstring)
      controls.copying = true
    else:
      setClipboardString(binderColorText())
      controls.feedback = "Copied HSV. Paste it into chat."
      controls.feedbackUntil = now + 3
  when defined(emscripten):
    if controls.copying and colorCopyStatus() != 0:
      controls.copying = false
      controls.feedback = if colorCopyStatus() > 0:
        "Copied HSV. Paste it into chat."
        else: "Copy unavailable. Send the three slider values."
      controls.feedbackUntil = now + 4
  if controls.feedback.len > 0 and now < controls.feedbackUntil:
    sk.drawLabel(controls.feedback, area.xy + vec2(20, area.h + 8),
      vec2(area.w - 40, 40), HudIvory, "Prompt")
