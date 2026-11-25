## The binder's measurements and its images: the leather cover with the
## Cards and Casters wordmark, the inside boards, the pages with their nine
## card pockets and the class tabs. The small images go into the
## UI atlas; the big ones are drawn once into textures of their own.
## ui/binder.nim lays the book out with the same measurements.
##
## Measurements are in book units: a page is 700 wide. The binder draws
## the book scaled to fit its screen.

import
  std/[math, os, random, strutils],
  pixie, silky, vmath,
  polyworld/menus,
  ../paths

const
  PageSize* = vec2(700, 958)
  PageMargin* = 26'f32  ## Between a page's edge and its pockets.
  PocketGap* = 14'f32  ## Between pockets.
  PocketColumns* = 3
  PocketRows* = 3
  PocketsPerPage* = PocketColumns * PocketRows
  SlotSize* = vec2(
    (PageSize.x - PageMargin * 2 - PocketGap * float32(PocketColumns - 1)) /
      PocketColumns.float32,
    (PageSize.x - PageMargin * 2 - PocketGap * float32(PocketColumns - 1)) /
      PocketColumns.float32 * 850 / 600)
    ## A card in its pocket, at a card's proportions.
  SpineGap* = 26'f32  ## The leather hinge between the spine and each page.
  BoardMargin* = 14'f32  ## How far a board reaches past its page.
  BoardSize* = vec2(SpineGap + PageSize.x + BoardMargin,
    PageSize.y + BoardMargin * 2)
    ## One half of the open book, or the closed book.
  BookThickness* = 34'f32
  TabSize* = vec2(92, 150)  ## The whole tab; part of it sits under the board.
  TabReach* = 64'f32  ## How far a tab reaches past the board.
  TabActiveReach* = 18'f32  ## How much further the open section's tab reaches.
  TabGap* = 22'f32
  TabTop* = 70'f32  ## From the top of the board to the first tab.

  WordmarkSvg = staticRead("../web/loading/cnc-wordmark.svg")
    ## Built in: the browser's asset pack doesn't hold the loading screen.
  LeatherDark = rgba(25, 12, 9, 255)
  Gold = rgba(190, 140, 65, 255)
  GoldBright = rgba(246, 215, 145, 255)

var leatherGrain: Image

proc paintColor(color: ColorRGBA): Color =
  color(color.r.float32 / 255, color.g.float32 / 255, color.b.float32 / 255,
    color.a.float32 / 255)

proc slotOrigin*(slot: int): Vec2 =
  ## The top left of a pocket's card, from the page's top left.
  vec2(PageMargin, PageMargin) + vec2(
    float32(slot mod PocketColumns) * (SlotSize.x + PocketGap),
    float32(slot div PocketColumns) * (SlotSize.y + PocketGap))

proc add(builder: AtlasBuilder, name: string, image: Image) =
  if not builder.addImage(name, image):
    raise newException(MenusError, "The UI atlas is too small for the binder")

proc grain(image: Image, seed: int, amount: float32) =
  ## Leather grain: a little noise in every pixel's brightness.
  var rng = initRand(seed)
  for y in 0 ..< image.height:
    for x in 0 ..< image.width:
      let
        pixel = image[x, y]
        shift = rng.rand(-amount .. amount)
        top = pixel.a.float32
      image[x, y] = rgbx(uint8(clamp(pixel.r.float32 + shift, 0, top)),
        uint8(clamp(pixel.g.float32 + shift, 0, top)),
        uint8(clamp(pixel.b.float32 + shift, 0, top)), pixel.a)

proc leather(size: Vec2, seed: int, spineShade: bool,
    interior = false): Image =
  ## Full-grain calfskin, with burnished edges and a pressed hinge. Keep
  ## the grain at book scale, including on the narrow exposed board edges.
  if leatherGrain == nil:
    leatherGrain = readImage(menuArtworkRoot() / "binder-leather.png").resize(768, 768)
  result = newImage(size.x.int, size.y.int)
  for y in 0 ..< result.height:
    for x in 0 ..< result.width:
      let
        p = leatherGrain[(x + seed * 97) mod leatherGrain.width,
          (y + seed * 163) mod leatherGrain.height]
        edge = min(min(x, result.width - 1 - x),
          min(y, result.height - 1 - y)).float32
        rim = exp(-pow((edge - 4) / 2.2'f32, 2))
        rolledEdge = 1 - 0.70'f32 * exp(-edge / 2.5'f32)
        light = (1.05'f32 - 0.20'f32 * y.float32 / size.y) * rolledEdge
        hinge = if spineShade:
            1 - 0.55'f32 * exp(-x.float32 / 16) else: 1'f32
      result[x, y] = rgbx(
        uint8(clamp(p.r.float32 * light * hinge + rim * 29, 0, 255)),
        uint8(clamp(p.g.float32 * light * hinge + rim * 18, 0, 255)),
        uint8(clamp(p.b.float32 * light * hinge + rim * 10, 0, 255)), 255)
      if interior:
        # Grade only the lining, before the gold tooling and stitching:
        # reduce the red channel and HSV saturation by ten percent each.
        var pigment = result[x, y].color
        pigment.r *= 0.9'f32
        var tone = pigment.hsv
        tone.s *= 0.9'f32
        result[x, y] = tone.color.rgbx

proc goldPaint(size: Vec2): Paint =
  result = newPaint(LinearGradientPaint)
  result.gradientHandlePositions = @[vec2(0, 0), size]
  result.gradientStops = @[
    ColorStop(color: rgba(249, 219, 148, 255).paintColor, position: 0),
    ColorStop(color: rgba(188, 131, 49, 255).paintColor, position: 0.28),
    ColorStop(color: rgba(237, 197, 110, 255).paintColor, position: 0.48),
    ColorStop(color: rgba(153, 98, 34, 255).paintColor, position: 0.72),
    ColorStop(color: rgba(225, 180, 93, 255).paintColor, position: 1)]

proc engrave(image: Image, path: Path, width: float32,
    transform = mat3()) =
  ## A shadow-cut channel, its burnished shoulder, then gold foil in the
  ## recess. The subpixel shoulder survives the book's screen scaling.
  image.strokePath(path, rgba(12, 5, 3, 245),
    translate(vec2(0, 1.3)) * transform, strokeWidth = width + 3)
  image.strokePath(path, rgba(195, 132, 77, 130),
    translate(vec2(-0.5, -0.8)) * transform, strokeWidth = width + 1.1)
  image.strokePath(path, goldPaint(vec2(image.width.float32,
    image.height.float32)), transform, strokeWidth = width)

proc gild(image: Image, path: Path, transform = mat3()) =
  image.fillPath(path, rgba(10, 4, 2, 245),
    translate(vec2(0.7, 1.8)) * transform)
  image.fillPath(path, goldPaint(vec2(image.width.float32,
    image.height.float32)), transform)
  image.strokePath(path, rgba(255, 227, 163, 150),
    translate(vec2(-0.35, -0.35)) * transform, strokeWidth = 0.65)

proc framePath(size: Vec2, inset, radius: float32): Path =
  result = newPath()
  result.roundedRect(rect(inset, inset, size.x - inset * 2,
    size.y - inset * 2), radius, radius, radius, radius)

proc stitches(image: Image, inset: float32) =
  let
    context = newContext(image)
    size = vec2(image.width.float32, image.height.float32)
  context.setLineDash(@[4.5'f32, 4])
  context.lineWidth = 2.5
  context.strokeStyle = rgba(12, 5, 3, 245)
  context.strokeRoundedRect(rect(inset, inset + 1, size.x - inset * 2,
    size.y - inset * 2), 10)
  context.lineWidth = 1.2
  context.strokeStyle = rgba(182, 122, 72, 235)
  context.strokeRoundedRect(rect(inset, inset, size.x - inset * 2,
    size.y - inset * 2), 10)

proc goldFrame(image: Image, inset, radius: float32) =
  let size = vec2(image.width.float32, image.height.float32)
  image.engrave(framePath(size, inset, radius), 2.7)
  image.engrave(framePath(size, inset + 9, max(2, radius - 5)), 1.1)

proc diamond(image: Image, center: Vec2, size: float32, color: ColorRGBA) =
  image.fillPath(block:
    let path = newPath()
    path.moveTo(center + vec2(0, -size))
    path.lineTo(center + vec2(size * 0.62'f32, 0))
    path.lineTo(center + vec2(0, size))
    path.lineTo(center + vec2(-size * 0.62'f32, 0))
    path.closePath()
    path, color)

proc cornerFlourish(image: Image, origin, direction: Vec2) =
  ## One acanthus stamp, mirrored into the four corners of the cover.
  let transform = translate(origin) * scale(direction)
  let stems = parsePath("M 0 128 C 4 59 27 16 128 0 " &
    "M 2 105 C 16 55 49 26 101 17 " &
    "M 9 74 C 4 44 6 18 25 8 C 42 -2 58 9 49 23 " &
    "M 36 32 C 65 22 84 24 83 37 C 82 48 67 47 66 40")
  image.engrave(stems, 2, transform)
  for leaf in [
      "M 2 105 C 0 86 8 72 23 65 C 15 77 12 94 2 105 Z",
      "M 7 80 C 12 54 26 44 40 44 C 28 51 22 68 7 80 Z",
      "M 18 56 C 24 34 42 29 53 31 C 41 36 35 49 18 56 Z",
      "M 36 33 C 48 13 65 9 79 13 C 62 16 53 28 36 33 Z",
      "M 62 15 C 80 0 98 -1 113 3 C 95 6 80 14 62 15 Z",
      "M 8 62 C -1 46 -1 32 7 23 C 5 38 14 49 8 62 Z",
      "M 19 28 C 10 15 13 4 23 0 C 19 11 27 20 19 28 Z"]:
    image.gild(parsePath(leaf), transform)

proc compass(image: Image, center: Vec2) =
  let orbit = newPath()
  orbit.circle(center.x, center.y, 55)
  orbit.circle(center.x, center.y, 46)
  image.engrave(orbit, 1.2)
  let rule = newPath()
  rule.moveTo(center - vec2(176, 0))
  rule.lineTo(center + vec2(176, 0))
  image.engrave(rule, 1.3)
  for index in 0 ..< 8:
    let
      angle = index.float32 * PI / 4 - PI / 2
      axis = vec2(cos(angle), sin(angle))
      across = vec2(-axis.y, axis.x)
      reach = if index mod 2 == 0: 72'f32 else: 39'f32
      p = newPath()
    p.moveTo(center + axis * reach)
    p.lineTo(center + axis * 12 + across * 8)
    p.lineTo(center)
    p.closePath()
    image.gild(p)
    let edge = newPath()
    edge.moveTo(center + axis * reach)
    edge.lineTo(center + axis * 12 - across * 8)
    edge.lineTo(center)
    image.engrave(edge, 0.8)
  for index in 0 ..< 48:
    let angle = index.float32 * PI * 2 / 48
    let dot = newPath()
    let at = center + vec2(cos(angle), sin(angle)) * 64
    dot.circle(at.x, at.y, 0.85)
    image.fillPath(dot, Gold)
  for offset in [-176'f32, 176]:
    image.diamond(center + vec2(offset, 0), 4, GoldBright)

proc wordmark(svg: string, width: float32): Image =
  ## The Cards and Casters wordmark (web/loading/cnc-wordmark.svg), `width`
  ## wide. Pixie draws neither the lettering's gold gradient nor its drop
  ## shadow, so the lettering is painted here from its own outlines.
  const
    Native = vec2(560, 350)
    LetteringStart = "<g fill=\"url(#gold)\" filter=\"url(#shadow)\">"
  let
    factor = width / Native.x
    size = Native * factor
    start = svg.find(LetteringStart)
    stop = svg.find("</g>", start)
  if start < 0 or stop < 0:
    raise newException(MenusError, "The wordmark's lettering is missing")
  let lettering = svg[start ..< stop]
  var
    rest = svg[0 ..< start] & svg[stop + 4 .. ^1]
    paths: seq[Path]
    at = 0
  while true:
    let open = lettering.find(" d=\"", at)
    if open < 0:
      break
    let close = lettering.find('"', open + 4)
    paths.add parsePath(lettering[open + 4 ..< close])
    at = close + 1
  result = newImage(size.x.int, size.y.int)
  let transform = scale(vec2(factor))
  # The pressed lettering catches a dark upper lip and a burnished foot.
  let shadow = newImage(result.width, result.height)
  for path in paths:
    shadow.strokePath(path, rgba(10, 4, 2, 245),
      translate(vec2(-0.7, -1.1) * factor) * transform,
      strokeWidth = 2.8)
  shadow.blur(0.65 * factor)
  result.draw(shadow)
  # Rasterize the SVG at its native size before scaling, just as the
  # original letter outlines are scaled. Pixie doesn't scale its viewBox.
  result.draw(decodeImage(rest), transform)
  for path in paths:
    # Each word runs from pale gold at its top to deep gold at its foot.
    let
      bounds = path.computeBounds(transform)
      paint = newPaint(LinearGradientPaint)
    paint.gradientHandlePositions = @[vec2(0, bounds.y),
      vec2(0, bounds.y + bounds.h)]
    paint.gradientStops = @[
      ColorStop(color: parseHtmlColor("#f5d58f"), position: 0),
      ColorStop(color: parseHtmlColor("#dbac57"), position: 0.48),
      ColorStop(color: parseHtmlColor("#a9732c"), position: 1)]
    result.strokePath(path, rgba(255, 221, 152, 170),
      translate(vec2(0.5, 0.8) * factor) * transform, strokeWidth = 1.2)
    result.fillPath(path, paint, transform)
  result.grain(19, 5)

proc pageDetailImage(): Image =
  ## Matching leather pocket sheets: the recesses retain their grain,
  ## with fine gold tooling and small corner stamps around each card.
  result = newImage(PageSize.x.int, PageSize.y.int)
  let context = newContext(result)
  for slot in 0 ..< PocketsPerPage:
    let pocket = rect(slotOrigin(slot) - vec2(4), SlotSize + vec2(8))
    context.fillStyle = rgba(10, 4, 3, 105)
    context.fillRoundedRect(pocket, 11)
    let edge = newPath()
    edge.roundedRect(pocket, 11, 11, 11, 11)
    result.engrave(edge, 1.4)
    let inset = newPath()
    inset.roundedRect(rect(pocket.xy + vec2(3.5),
      pocket.wh - vec2(7)), 8, 8, 8, 8)
    result.engrave(inset, 0.65)
    for x in [pocket.x + 12, pocket.x + pocket.w - 12]:
      for y in [pocket.y + 12, pocket.y + pocket.h - 12]:
        result.diamond(vec2(x, y + 0.8), 3.6, LeatherDark)
        result.diamond(vec2(x, y), 2.7, Gold)
        result.diamond(vec2(x, y), 1.3, LeatherDark)

proc coverImage(): Image =
  ## The binder's front: gold-tooled leather and the wordmark.
  result = leather(BoardSize, 3, spineShade = true)
  result.stitches(16)
  result.goldFrame(30, 18)
  for x in [0, 1]:
    for y in [0, 1]:
      result.cornerFlourish(vec2(
        if x == 0: 57'f32 else: BoardSize.x - 57,
        if y == 0: 57'f32 else: BoardSize.y - 57),
        vec2(if x == 0: 1'f32 else: -1'f32,
          if y == 0: 1'f32 else: -1'f32))
  let
    middle = BoardSize.x * 0.5'f32 + 5
    mark = wordmark(WordmarkSvg, 510)
  result.draw(mark, translate(vec2(
    middle - mark.width.float32 * 0.5'f32,
    BoardSize.y * 0.37'f32 - mark.height.float32 * 0.5'f32)))
  result.compass(vec2(middle, BoardSize.y * 0.66'f32))
  for center in [vec2(middle, 39), vec2(middle, BoardSize.y - 39),
      vec2(39, BoardSize.y * 0.5'f32),
      vec2(BoardSize.x - 39, BoardSize.y * 0.5'f32)]:
    result.diamond(center, 7, GoldBright)
    result.diamond(center, 3.7, LeatherDark)

proc boardDetailImage(): Image =
  ## Gold and stitching stay separate from the tintable leather.
  result = newImage(BoardSize.x.int, BoardSize.y.int)
  result.stitches(6)
  # The inset companion frame would be cut off by the overlaid page.
  result.engrave(framePath(BoardSize, 11, 8), 2.7)

proc tabImages(): (Image, Image) =
  ## A class tab, rounded where it reaches out: its white body, which the
  ## binder tints with the class's colour, and its gold rim.
  let
    body = newImage(TabSize.x.int, TabSize.y.int)
    rim = newImage(TabSize.x.int, TabSize.y.int)
    shape = rect(0, 2, TabSize.x - 2, TabSize.y - 4)
    shade = newPaint(LinearGradientPaint)
  shade.gradientHandlePositions = @[vec2(0, 0), vec2(TabSize.x, 0)]
  shade.gradientStops = @[
    ColorStop(color: color(0.72, 0.72, 0.72, 1), position: 0),
    ColorStop(color: color(1, 1, 1, 1), position: 0.55),
    ColorStop(color: color(0.82, 0.82, 0.82, 1), position: 1)]
  body.fillPath(block:
    let path = newPath()
    path.roundedRect(shape, 0, 16, 16, 0)
    path, shade)
  # Use the same grain as the cover, neutralised so class tints stay true.
  if leatherGrain == nil:
    discard leather(vec2(1), 1, false)
  for y in 0 ..< body.height:
    for x in 0 ..< body.width:
      let
        p = body[x, y]
        source = leatherGrain[x, y]
        grain = 0.62'f32 + source.r.float32 / 350
      body[x, y] = rgbx(uint8(p.r.float32 * grain),
        uint8(p.g.float32 * grain), uint8(p.b.float32 * grain), p.a)
  rim.engrave(block:
    let path = newPath()
    path.roundedRect(shape, 0, 16, 16, 0)
    path, 2.4)
  (body, rim)

type
  BinderSheet* = enum
    ## The binder's big pictures, too big to share the UI atlas.
    CoverSheet, BoardSheet, PageSheet, BoardDetailSheet, PageDetailSheet

proc binderSheets*(): array[BinderSheet, Image] =
  ## Interior leather and decoration are separate so live colour changes
  ## preserve the gold, stitching and card pockets.
  [coverImage(),
    leather(BoardSize, 5, spineShade = true, interior = true),
    leather(PageSize, 7, spineShade = false, interior = true),
    boardDetailImage(), pageDetailImage()]

proc addBinderArt*(builder: AtlasBuilder) =
  ## Draws the binder's small images into the UI atlas.
  let (tab, rim) = tabImages()
  builder.add("binder-tab", tab)
  builder.add("binder-tab-rim", rim)
  let solid = newImage(8, 8)
  solid.fill(rgba(255, 255, 255, 255))
  builder.add("binder-solid", solid)
