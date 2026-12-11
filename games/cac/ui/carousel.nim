## Shared coverflow for deck selection and opponent selection.
import std/[algorithm, math, tables]
import bumpy, pixie, silky, vmath, windy
import polyworld/sounds
import ../core/core, amethyst, cardfaces, frontendassets, silkyfaces

const CarouselCardSize* = vec2(CardFaceWidth, CardFaceHeight)
const TileSize = CarouselCardSize
const MotionDuration = 0.48'f32

type
  CarouselState* = object of RootObj
    selected*: int
    carouselPosition*, carouselTarget*: float32
    carouselFrom, motionStart, lastScroll: float32
    motionPending, scrollPending, dragging, dragMoved: bool
    dragStart: Vec2
    dragPosition: float32
  CarouselCard* = object
    art*: Card
    title*, subtitle*, glyph*, notice*: string
    disabled*: bool
  CarouselPose* = object
    center*, stretch*: Vec2
    angle*, opacity*, focus*, distance*: float32

proc wrappedIndex(value, count: int): int = ((value mod count) + count) mod count
proc smooth(value: float32): float32 =
  let t = clamp(value, 0, 1)
  t * t * (3 - 2 * t)

proc resetCarousel*(state: var CarouselState, selected = 0) =
  state.selected = selected
  state.carouselPosition = selected.float32
  state.carouselTarget = state.carouselPosition
  state.carouselFrom = state.carouselPosition
  state.motionPending = false
  state.scrollPending = false
  state.dragging = false

proc selectCarousel*(state: var CarouselState, count, index: int) =
  if count == 0: return
  state.selected = clamp(index, 0, count - 1)
  let cycle = count.float32
  state.carouselTarget = state.selected.float32 +
    round((state.carouselTarget - state.selected.float32) / cycle) * cycle
  state.motionPending = true

proc moveCarousel*(state: var CarouselState, count: int, amount: float32) =
  if count == 0: return
  state.carouselTarget += amount
  state.selected = wrappedIndex(round(state.carouselTarget).int, count)
  state.motionPending = true

proc advanceCarousel*(state: var CarouselState, time: float32) =
  if state.motionPending:
    state.carouselFrom = state.carouselPosition
    state.motionStart = time
    state.motionPending = false
  let
    t = clamp((time - state.motionStart) / MotionDuration, 0, 1)
    eased = 1 - pow(1 - t, 4'f32)
  state.carouselPosition = state.carouselFrom +
    (state.carouselTarget - state.carouselFrom) * eased
  if t >= 1: state.carouselPosition = state.carouselTarget

proc carouselSpacing(area: Rect): float32 =
  min(310'f32, (area.w - 180) * 0.31'f32)

proc carouselPose*(area: Rect, position: float32, index, count: int): CarouselPose =
  let
    cycle = count.float32
    distance = index.float32 - position - round((index.float32 - position) / cycle) * cycle
    depth = abs(distance)
    focus = 1 - smooth(min(1'f32, depth))
    baseScale = min(1'f32, min((area.w - 180) / (TileSize.x * 1.65'f32),
      (area.h - 100) / TileSize.y))
    zoom = 1 - min(depth, 2.5'f32) * 0.19'f32
    x = distance * carouselSpacing(area) / (1 + max(0'f32, depth - 1) * 0.35'f32)
    edgeFade = 1 - smooth((depth - (cycle * 0.5'f32 - 0.24'f32)) / 0.24'f32)
  result.distance = distance
  result.focus = focus
  result.center = area.xy + vec2(area.w * 0.5'f32 + x,
    area.h * 0.5'f32 + 22 * baseScale * (1 - focus))
  result.stretch = vec2(baseScale * zoom * (1 - min(depth, 2'f32) * 0.16'f32), baseScale * zoom)
  result.angle = clamp(distance, -2, 2) * 0.10'f32
  result.opacity = (1 - min(depth, 2.5'f32) * 0.17'f32) * edgeFade

proc carouselPoint*(pose: CarouselPose, point: Vec2): Vec2 =
  let p = point * pose.stretch
  pose.center + vec2(p.x * cos(pose.angle) - p.y * sin(pose.angle),
    p.x * sin(pose.angle) + p.y * cos(pose.angle))

proc carouselContains*(pose: CarouselPose, point: Vec2): bool =
  let
    p = point - pose.center
    local = vec2(p.x * cos(pose.angle) + p.y * sin(pose.angle),
      -p.x * sin(pose.angle) + p.y * cos(pose.angle)) / pose.stretch
  abs(local.x) <= TileSize.x * 0.5'f32 and abs(local.y) <= TileSize.y * 0.5'f32

proc roundedPoint(area: Rect, radius: float32, index: int): Vec2 =
  let
    corner = (index mod 68) div 17
    part = (index mod 17).float32 / 16
    angle = (-0.5'f32 + corner.float32 * 0.5'f32 + part * 0.5'f32) * PI.float32
    pivot = case corner
      of 0: vec2(area.x + area.w - radius, area.y + radius)
      of 1: vec2(area.x + area.w - radius, area.y + area.h - radius)
      of 2: vec2(area.x + radius, area.y + area.h - radius)
      else: vec2(area.x + radius, area.y + radius)
  pivot + vec2(cos(angle), sin(angle)) * radius

proc roundedStroke*(sk: Silky, area: Rect, radius, width: float32,
    color: ColorRGBX) =
  let
    white = sk.atlas.entries[WhiteTileKey]
    uv = vec2(white.x.float32 + 0.5'f32, white.y.float32 + 0.5'f32)
    outer = rect(area.xy - vec2(width * 0.5'f32), area.wh + vec2(width))
    inner = rect(area.xy + vec2(width * 0.5'f32), area.wh - vec2(width))
  for i in 0 ..< 68:
    let
      a = roundedPoint(outer, radius + width * 0.5'f32, i)
      b = roundedPoint(outer, radius + width * 0.5'f32, i + 1)
      c = roundedPoint(inner, max(1'f32, radius - width * 0.5'f32), i)
      d = roundedPoint(inner, max(1'f32, radius - width * 0.5'f32), i + 1)
    sk.drawTriangle([a, b, c], [uv, uv, uv], [color, color, color])
    sk.drawTriangle([b, d, c], [uv, uv, uv], [color, color, color])

proc drawDeckArt*(sk: Silky, card: Card, area: Rect, radius: float32) =
  let
    art = sk.atlas.entries[card.artKey]
    full = vec2(art.width.float32, art.height.float32)
    shown = if area.w / area.h > full.x / full.y:
      vec2(full.x, full.x * area.h / area.w)
      else: vec2(full.y * area.w / area.h, full.y)
    uv = vec2(art.x.float32, art.y.float32) + (full - shown) * vec2(0.5, 0.25)
    layer = sk.drawer.currentLayer
    first = sk.drawer.layers[layer].len
  proc map(point: Vec2): Vec2 = uv + (point - area.xy) / area.wh * shown
  proc piece(part: Rect) =
    sk.drawQuad(part.xy, part.wh, map(part.xy), part.wh / area.wh * shown,
      rgbx(255, 255, 255, 255))
  piece(rect(area.x + radius, area.y, area.w - radius * 2, radius))
  piece(rect(area.x + radius, area.y + area.h - radius,
    area.w - radius * 2, radius))
  for row in 0 ..< 10:
    piece(rect(area.x, area.y + radius +
      (area.h - radius * 2) * row.float32 / 10,
      area.w, (area.h - radius * 2) / 10))
  for corner in 0 ..< 4:
    let
      pivot = case corner
        of 0: vec2(area.x + area.w - radius, area.y + radius)
        of 1: vec2(area.x + area.w - radius, area.y + area.h - radius)
        of 2: vec2(area.x + radius, area.y + area.h - radius)
        else: vec2(area.x + radius, area.y + radius)
      white = rgbx(255, 255, 255, 255)
    for segment in 0 ..< 16:
      let
        a = roundedPoint(area, radius, corner * 17 + segment)
        b = roundedPoint(area, radius, corner * 17 + segment + 1)
      sk.drawTriangle([pivot, a, b], [map(pivot), map(a), map(b)],
        [white, white, white])
  for i in first ..< sk.drawer.layers[layer].len:
    let y = sk.drawer.layers[layer][i].pos.y
    let shade = 1 - smooth((y - area.y - area.h * 0.42'f32) /
      (area.h * 0.58'f32)) * 0.93'f32
    sk.drawer.layers[layer][i].color =
      rgbx(uint8(255 * shade), uint8(255 * shade), uint8(255 * shade), 255)

proc drawCarouselCard(sk: Silky, entry: CarouselCard, pose: CarouselPose,
    hovered: bool, time: float32) =
  let
    area = rect(-TileSize * 0.5'f32, TileSize)
    layer = sk.drawer.currentLayer
    first = sk.drawer.layers[layer].len
    legal = not entry.disabled
    glow = max(pose.focus, if hovered: 0.28'f32 else: 0'f32)
  if glow > 0.01:
    for pass in countdown(12, 1):
      let reach = pass.float32 * 5
      sk.roundedStroke(area, 26, reach,
        amethystTint(rgbx(173, 101, 255, 255), glow * 0.018'f32))
    sk.roundedStroke(area, 26, 9,
      amethystTint(rgbx(191, 132, 255, 255), glow * 0.25'f32))
  sk.drawAmethystHintPanel(area, faceAlpha = 0.8)
  sk.drawDeckArt(entry.art,
    rect(area.xy + vec2(3), area.wh - vec2(6)), 23)
  sk.roundedStroke(area, 26, 2.5,
    amethystTint(rgbx(204, 184, 225, 255), 0.75))
  if glow > 0.01:
    let pulse = 0.94'f32 + 0.06'f32 * sin(time * 2)
    sk.roundedStroke(area, 26, 4,
      amethystTint(rgbx(237, 212, 255, 255), glow * pulse))
    sk.roundedStroke(area, 26, 1.4,
      amethystTint(rgbx(255, 244, 255, 255), glow))
  if entry.subtitle.len == 0:
    sk.drawAmethystGlyph(entry.glyph,
      rect(area.x + area.w * 0.5'f32 - 44, area.y + area.h - 202, 88, 88))
    sk.drawAmethystLabel(entry.title,
      rect(area.x + 30, area.y + area.h - 104, area.w - 60, 76), textScale = 1.6)
  else:
    sk.drawAmethystGlyph(entry.glyph,
      rect(area.x + 28, area.y + area.h - 150, 52, 52))
    sk.drawAmethystLabel(entry.title,
      rect(area.x + 96, area.y + area.h - 160, area.w - 126, 76),
      textScale = 1.1, align = LeftAlign)
    sk.drawAmethystLabel(entry.subtitle,
      rect(area.x + 30, area.y + area.h - 78, area.w - 60, 42),
      font = "AmethystHelper", textScale = 1.05,
      color = if legal: AmethystIvory else: AmethystCopper, align = LeftAlign)
  if entry.notice.len > 0:
    sk.drawAmethystLabel(entry.notice,
      rect(area.x + 30, area.y + area.h - 224, area.w - 60, 38),
      font = "AmethystHelper", color = AmethystCopper, align = LeftAlign)
  for i in first ..< sk.drawer.layers[layer].len:
    sk.drawer.layers[layer][i].pos = pose.carouselPoint(sk.drawer.layers[layer][i].pos)
    var ink = sk.drawer.layers[layer][i].color
    if not legal:
      # Darken premultiplied RGB without reducing the artwork's coverage.
      ink = rgbx(uint8(ink.r.float32 * 0.52'f32),
        uint8(ink.g.float32 * 0.52'f32), uint8(ink.b.float32 * 0.52'f32), ink.a)
    sk.drawer.layers[layer][i].color = amethystTint(ink, pose.opacity)

proc carouselArrow(sk: Silky, window: Window, area: Rect, label: string,
    enabled: bool): bool =
  # Compact arrows need less text padding than the full-width action buttons.
  result = sk.amethystButton(window, area, "", kind = AmethystSecondary,
    enabled = enabled)
  sk.drawAmethystLabel(label,
    rect(area.xy + vec2(12, 0), area.wh - vec2(24, 0)),
    textScale = 0.8, disabled = not enabled)

proc drawSelectionCarousel*(sk: Silky, window: Window, state: var CarouselState,
    cards: openArray[CarouselCard], area, hitArea, previous, next: Rect,
    time: float32, enabled = true) =
  let count = cards.len
  if count == 0: return
  if enabled:
    if window.buttonPressed[KeyLeft]: state.moveCarousel(count, -1)
    if window.buttonPressed[KeyRight]: state.moveCarousel(count, 1)
    if window.buttonPressed[KeyHome]: state.selectCarousel(count, 0)
    if window.buttonPressed[KeyEnd]: state.selectCarousel(count, count - 1)
    if sk.mousePos.overlaps(hitArea) and not state.dragging:
      let wheel = if abs(window.scrollDelta.x) > abs(window.scrollDelta.y):
        window.scrollDelta.x else: window.scrollDelta.y
      if wheel != 0:
        state.moveCarousel(count, clamp(wheel * 0.008'f32, -0.8'f32, 0.8'f32))
        state.lastScroll = time
        state.scrollPending = true
    if state.scrollPending and time - state.lastScroll > 0.14'f32:
      state.moveCarousel(count, round(state.carouselTarget) - state.carouselTarget)
      state.scrollPending = false
  state.advanceCarousel(time)
  var order: seq[tuple[index: int, pose: CarouselPose]]
  for index in 0 ..< count:
    let pose = carouselPose(area, state.carouselPosition, index, count)
    if pose.opacity > 0.01: order.add (index, pose)
  order.sort(proc(a, b: tuple[index: int, pose: CarouselPose]): int =
    cmp(abs(b.pose.distance), abs(a.pose.distance)))
  var hovered = -1
  if enabled and sk.mousePos.overlaps(hitArea):
    for item in order:
      if item.pose.carouselContains(sk.mousePos): hovered = item.index
  let hit = sk.interact(hitArea, enabled)
  if enabled and hit == Pressed and not sk.mousePos.overlaps(previous) and
      not sk.mousePos.overlaps(next):
    state.dragging = true
    state.dragMoved = false
    state.dragStart = sk.mousePos
    state.dragPosition = state.carouselPosition
  if state.dragging and window.buttonDown[MouseLeft]:
    let delta = sk.mousePos.x - state.dragStart.x
    if abs(delta) > 14: state.dragMoved = true
    if state.dragMoved:
      state.carouselPosition = state.dragPosition - delta / max(100'f32, carouselSpacing(area))
      state.carouselTarget = state.carouselPosition
      state.selected = wrappedIndex(round(state.carouselPosition).int, count)
      state.motionPending = false
  if state.dragging and window.buttonReleased[MouseLeft]:
    state.dragging = false
    if state.dragMoved:
      state.moveCarousel(count, round(state.carouselPosition) - state.carouselPosition)
    elif hovered >= 0:
      state.selectCarousel(count, hovered)
      playSound(ClickSound)
  # Layout and input bounds deliberately do not crop the receding cards.
  for item in order:
    sk.drawCarouselCard(cards[item.index], item.pose, hovered == item.index, time)
  let
    dotStep = min(28'f32, (area.w - 160) / count.float32)
    firstDot = area.x + area.w * 0.5'f32 - (count - 1).float32 * dotStep * 0.5'f32
    dotY = area.y + area.h + 30
  for index in 0 ..< count:
    let
      active = index == state.selected
      size = if active: vec2(20, 5) else: vec2(5)
    sk.drawPill(rect(vec2(firstDot + index.float32 * dotStep, dotY) - size * 0.5'f32, size),
      amethystTint(if active: AmethystIvory else: AmethystEdge,
        if active: 1'f32 else: 0.65'f32))
  if sk.carouselArrow(window, previous, "<", enabled): state.moveCarousel(count, -1)
  if sk.carouselArrow(window, next, ">", enabled): state.moveCarousel(count, 1)
