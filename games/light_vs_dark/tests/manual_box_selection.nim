## Interactive Windy input probe. Run from the repo root:
##   nim r games/light_vs_dark/tests/manual_box_selection.nim
import std/[math, monotimes, random, strformat, times]
import chroma, opengl, pixie, silky, vmath, windy
import polyworld/[chrome, viewers]

const
  Width = 960
  Height = 640
  ArenaBottom = 500
  DragThreshold = 10'f32
  EventInk = rgbx(104, 223, 255, 255)
  FrameInk = rgbx(255, 183, 106, 255)
  TextInk = rgbx(232, 239, 249, 255)
  MutedInk = rgbx(170, 191, 218, 255)

type
  CursorSample = object
    point: IVec2
    time: MonoTime
    valid: bool
  Drag = ref object
    press, release, framePress, frameRelease: CursorSample
  Box = tuple[low, high: Vec2]
  InputProbe = object
    held, latestPress, frameDrag: Drag
    completed: seq[Drag]

proc sample(pos: IVec2): CursorSample =
  CursorSample(point: pos, time: getMonoTime(), valid: true)

proc press(probe: var InputProbe, cursor: CursorSample) =
  probe.held = Drag(press: cursor)
  probe.latestPress = probe.held

proc release(probe: var InputProbe, cursor: CursorSample) =
  if probe.held == nil: return
  probe.held.release = cursor
  probe.completed.add probe.held
  probe.held = nil

proc poll(probe: var InputProbe, cursor: CursorSample, pressed, released: bool) =
  ## Emulates the polled edges and single mouse position used by LvD.
  if pressed:
    probe.frameDrag = probe.latestPress
    if probe.frameDrag != nil:
      probe.frameDrag.framePress = cursor
  if released:
    if probe.completed.len > 0 and probe.frameDrag == probe.completed[^1]:
      probe.frameDrag.frameRelease = cursor
    probe.frameDrag = nil

proc bounds(a, b: Vec2): Box =
  (vec2(min(a.x, b.x), min(a.y, b.y)), vec2(max(a.x, b.x), max(a.y, b.y)))

proc matchPercent(a, b: Box): float32 =
  let
    overlap = max(0'f32, min(a.high.x, b.high.x) - max(a.low.x, b.low.x)) *
      max(0'f32, min(a.high.y, b.high.y) - max(a.low.y, b.low.y))
    spanA = a.high - a.low
    spanB = b.high - b.low
  100 * overlap / (spanA.x * spanA.y + spanB.x * spanB.y - overlap)

proc difference(event, frame: CursorSample): string =
  if not frame.valid: return "no frame sample"
  let
    delta = length((frame.point - event.point).vec2)
    ms = (frame.time - event.time).inNanoseconds.float64 / 1_000_000
  &"{delta:.1f} px  /  {ms:.2f} ms"

proc drawOutline(sk: Silky, box: Box, color: ColorRGBX, dashed = false) =
  let size = box.high - box.low
  if size.x <= 0 or size.y <= 0:
    sk.drawRect(box.low - vec2(2), vec2(5), color)
    return
  if dashed:
    for y in [box.low.y, box.high.y]:
      var x = box.low.x
      while x < box.high.x:
        sk.drawRect(vec2(x, y), vec2(min(7'f32, box.high.x - x), 2), color)
        x += 13
    for x in [box.low.x, box.high.x]:
      var y = box.low.y
      while y < box.high.y:
        sk.drawRect(vec2(x, y), vec2(2, min(7'f32, box.high.y - y)), color)
        y += 13
  else:
    sk.drawRect(box.low, vec2(size.x, 2), color)
    sk.drawRect(box.low + vec2(0, size.y), vec2(size.x, 2), color)
    sk.drawRect(box.low, vec2(2, size.y), color)
    sk.drawRect(box.low + vec2(size.x, 0), vec2(2, size.y), color)

proc runProbe() =
  let
    window = newWindow("LvD Box Selection Timing", ivec2(Width, Height),
      style = Decorated, vsync = false)
    builder = newAtlasBuilder(1024, 2)
  window.makeContextCurrent()
  loadExtensions()
  builder.addDefaultFonts()
  let sk = newSilky(window, builder.atlasImage, builder.atlas)
  var
    probe: InputProbe
    last: Drag
    target: Box
    rng = initRand(getTime().toUnix())
    hz = 60
    completedCount, missingCount: int

  proc newTarget() =
    let
      size = vec2(rand(rng, 150 .. 285).float32, rand(rng, 95 .. 178).float32)
      at = vec2(rand(rng, 73 .. Width - 73 - size.x.int).float32,
        rand(rng, 123 .. ArenaBottom - 48 - size.y.int).float32)
    target = (at, at + size)
    last = nil

  newTarget()
  window.onButtonPress = proc(button: Button) =
    case button
    of MouseLeft: probe.press(sample(window.mousePos))
    of KeyR:
      if probe.held == nil: newTarget()
    of KeySpace:
      hz = if hz == 60: 30 else: 60
    of KeyEscape: window.closeRequested = true
    else: discard
  window.onButtonRelease = proc(button: Button) =
    if button == MouseLeft: probe.release(sample(window.mousePos))
  window.onFocusChange = proc() =
    if not window.focused: probe = InputProbe()

  window.onFrame = proc() =
    let
      cursor = sample(window.mousePos)
      size = window.size
      scale = max(0.001'f32, min(size.x.float32 / Width, size.y.float32 / Height))
      origin = (size.vec2 / scale - vec2(Width, Height)) * 0.5'f32
    probe.poll(cursor, window.buttonPressed[MouseLeft],
      window.buttonReleased[MouseLeft])
    for drag in probe.completed:
      last = drag
      inc completedCount
      if not drag.framePress.valid or not drag.frameRelease.valid:
        inc missingCount
      echo &"Drag {completedCount}  Button {drag.press.point} to {drag.release.point}"
      if drag.framePress.valid and drag.frameRelease.valid:
        echo &"  Frame {drag.framePress.point} to {drag.frameRelease.point}"
      echo &"  Press {difference(drag.press, drag.framePress)}  " &
        &"Release {difference(drag.release, drag.frameRelease)}"
    probe.completed.setLen(0)

    glViewport(0, 0, size.x, size.y)
    glClearColor(0.047, 0.075, 0.129, 1.0)
    glClear(GL_COLOR_BUFFER_BIT)
    sk.uiScale = scale
    sk.beginUi(window, size)
    template logical(point: IVec2): Vec2 = point.vec2 / scale - origin

    sk.drawRect(origin, vec2(Width, 89), rgbx(13, 22, 39, 255))
    sk.drawLabel("Box selection timing", origin + vec2(26, 13),
      vec2(430, 38), TextInk, "H1")
    sk.drawLabel("Drag corner to corner on the gray target.", origin + vec2(27, 52),
      vec2(550, 26), MutedInk, "Default")
    sk.drawLabel(&"R  New target     Space  {hz} FPS", origin + vec2(588, 21),
      vec2(344, 25), TextInk, "Hud", RightAlign)

    sk.drawRect(origin + target.low, target.high - target.low, rgbx(102, 112, 131, 255))
    let targetOnScreen = (origin + target.low, origin + target.high)
    sk.drawOutline(targetOnScreen, rgbx(174, 186, 205, 255))
    for x in [target.low.x, target.high.x]:
      for y in [target.low.y, target.high.y]:
        sk.drawRect(origin + vec2(x - 3, y - 3), vec2(7), rgbx(215, 222, 234, 255))

    let drag = if probe.held != nil: probe.held else: last
    var
      eventMatch = "Draw a box"
      frameMatch = "Waiting for a drag"
      pressShift = "-"
      releaseShift = "-"
    if drag != nil:
      let
        endPoint = if drag.release.valid: drag.release.point else: cursor.point
        exact = bounds(logical(drag.press.point), logical(endPoint))
      sk.drawOutline((origin + exact.low, origin + exact.high), EventInk)
      eventMatch = &"{round(matchPercent(target, exact)).int}% target match"
      if drag.framePress.valid and
          (not drag.release.valid or drag.frameRelease.valid):
        let
          sampledEnd = if drag.release.valid: drag.frameRelease.point else: cursor.point
          drawn = bounds(logical(drag.framePress.point), logical(sampledEnd))
          displacement = length((sampledEnd - drag.framePress.point).vec2)
        sk.drawOutline((origin + drawn.low, origin + drawn.high), FrameInk, dashed = true)
        frameMatch =
          if drag.release.valid and displacement < DragThreshold:
            "Frame read this as a click"
          else:
            &"{round(matchPercent(target, drawn)).int}% target match"
      elif drag.release.valid:
        frameMatch = "Frame edges merged or missing"
      pressShift = difference(drag.press, drag.framePress)
      if drag.release.valid:
        releaseShift = difference(drag.release, drag.frameRelease)

    sk.drawRect(origin + vec2(0, ArenaBottom), vec2(Width, Height - ArenaBottom),
      rgbx(13, 22, 39, 255))
    sk.drawRect(origin + vec2(0, ArenaBottom), vec2(Width, 1),
      rgbx(50, 69, 95, 255))
    sk.drawLabel("Button events", origin + vec2(27, 517), vec2(226, 24),
      EventInk, "Bold")
    sk.drawLabel(eventMatch, origin + vec2(27, 545), vec2(224, 24), TextInk)
    sk.drawLabel("Frame samples", origin + vec2(280, 517), vec2(240, 24),
      FrameInk, "Bold")
    sk.drawLabel(frameMatch, origin + vec2(280, 545), vec2(247, 24), TextInk)
    sk.drawLabel("Event to frame", origin + vec2(545, 517), vec2(360, 24),
      TextInk, "Bold")
    sk.drawLabel("Press    " & pressShift, origin + vec2(545, 545), vec2(370, 22), MutedInk)
    sk.drawLabel("Release  " & releaseShift, origin + vec2(545, 570), vec2(370, 22), MutedInk)
    sk.drawLabel(&"Completed drags {completedCount}  /  Missing frame pairs {missingCount}",
      origin + vec2(27, 603), vec2(480, 22), MutedInk, "Small")

    sk.endUi()
    window.presentFrame(hz)

  echo "LvD Box Selection Timing ready"
  while not window.closeRequested:
    pollEvents()
    waitForDisplay()
  window.close()

when isMainModule:
  runProbe()
