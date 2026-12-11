## The Binder: every base-set card in a leather binder, a section per class,
## nine pockets to a page. It is drawn as a book in 3D, of flat sheets
## turning on the spine: it arrives closed, opens its cover, turns its pages
## when a class tab is clicked, and closes and leaves again. Open and at
## rest it lies exactly in the screen's plane, so its tabs and cards are
## clicked like any other control. A card shows how many copies the deck
## holds.
##
## The sheets are drawn back to front, without a depth buffer: cards lie on
## their pages, and pages on one another.
import
  std/[algorithm, math, options],
  bumpy, chroma, opengl, pixie, silky, vmath, windy,
  polyworld/[chrome, sounds],
  ../app, ../core/[core, cardset, decks], ../scene/cardrenderer, binderart,
  deckpanel, frontendassets, hud

const
  ArriveSeconds* = 0.7  ## The closed binder flying in.
  OpenSeconds* = 0.75  ## Its cover opening.
  CloseSeconds* = 0.6
  LeaveSeconds* = 0.5
  TurnSeconds = 0.55  ## One page turning.
  TurnStagger = 0.11  ## Between pages turning together.
  MaxTurningPages = 3  ## Pages turned to show a longer jump.
  CameraDistance = 2.4'f32  ## In view heights.
  BinderTop* = 250'f32  ## Under the title plaque.
  ScreenMargin = 60'f32
  ColumnGutter = 40'f32
  ShadowOffset = vec2(22, -26)
  TabTint: array[HeroClass, Vec3] = [vec3(0.36, 0.62, 0.38),
    vec3(0.72, 0.30, 0.25), vec3(0.34, 0.45, 0.80)]
  Edge = vec3(0.18, 0.085, 0.055)  ## The book's burnished leather sides.
  binderInteriorDefaultHsv* = vec3(14.9, 47.0, 25.5)
    ## Interior leather: hue in degrees, saturation and value in percent.

type
  Turn = object
    sheet: int
      ## The sheet turning: its front is page 2 * sheet + 1, its back page
      ## 2 * sheet + 2.
    delay: float  ## After the flip began.

  Flip = object
    active: bool
    fromSpread, toSpread: int
    began: float
    turns: seq[Turn]

  Binder* = object
    deck*: SavedDeck  ## The deck being built.
    pages: BinderPages
    spread: int  ## The open spread: pages 2 * spread and 2 * spread + 1.
    flip: Flip

  BinderPick* = object
    ## What the pointer is on in the open binder, and what it clicked.
    hovered*, clicked*: Option[Card]

  Pose = object
    ## Where the book is: its spine's middle, its turn and its scale.
    origin: Vec3
    rotation: Mat4
    scale: float32

  PieceKind = enum
    AtlasPiece, SheetPiece, FacePiece

  Piece = object
    ## One quad: an atlas image, one of the big binder pictures, or a card.
    corners: array[4, Vec3]  ## Top left, bottom left, bottom right, top right.
    case kind: PieceKind
    of AtlasPiece: image: string
    of SheetPiece: sheet: BinderSheet
    of FacePiece: card: Card
    brightness: float32
    tint: Vec3

  Layer = object
    order: float32  ## Back to front.
    pieces: seq[Piece]

  Surface = proc(at: Vec2): Vec3
    ## A flat part of the book: a point on it, in its own units from its top
    ## left, to world space.

var
  sheetTextures: array[BinderSheet, GLuint]
  sheetSizes: array[BinderSheet, Vec2]
  binderInteriorHsv* = binderInteriorDefaultHsv
  binderInteriorReferenceHsv: Vec3

proc prepareBinderArt*() =
  ## Draws the binder's big pictures into their textures, once. Needs the
  ## window's GL context.
  if sheetTextures[CoverSheet] != 0:
    return
  let sheets = binderSheets()
  var
    pigment = vec3(0)
    samples: int
  let lining = sheets[PageSheet]
  for y in countup(48, lining.height - 48, 16):
    for x in countup(48, lining.width - 48, 16):
      let p = lining[x, y].color
      pigment += vec3(p.r, p.g, p.b)
      inc samples
  pigment /= samples.float32
  let reference = color(pigment.x, pigment.y, pigment.z).hsv
  binderInteriorReferenceHsv = vec3(reference.h, reference.s, reference.v)
  for sheet in BinderSheet:
    sheetTextures[sheet] = imageTexture(sheets[sheet])
    sheetSizes[sheet] = vec2(sheets[sheet].width.float32,
      sheets[sheet].height.float32)

proc binderInteriorAdjustment*(): Vec4 =
  ## Grade from the source leather to the chosen colour, keeping the
  ## grain's variation in hue, saturation and brightness.
  vec4((binderInteriorHsv.x - binderInteriorReferenceHsv.x) / 360,
    binderInteriorHsv.y / max(0.001'f32, binderInteriorReferenceHsv.y),
    binderInteriorHsv.z / max(0.001'f32, binderInteriorReferenceHsv.z), 1)

proc openBinder*(deck: SavedDeck): Binder =
  ## The binder for `deck`, open at its class's cards.
  result = Binder(deck: deck, pages: binderPages(baseCards, PocketsPerPage))
  result.spread = result.pages.sectionSpread[deck.heroClass]

proc section*(binder: Binder): HeroClass =
  ## The class whose cards are open, or are turning into view.
  let spread = if binder.flip.active: binder.flip.toSpread else: binder.spread
  result = Archer
  for heroClass in HeroClass:
    if binder.pages.sectionSpread[heroClass] <= spread:
      result = heroClass

proc easeInOut(t: float32): float32 =
  let x = clamp(t, 0, 1)
  if x < 0.5: 4 * x * x * x else: 1 - pow(-2 * x + 2, 3) / 2

proc flipTo(binder: var Binder, spread: int, now: float) =
  ## Turns the pages to `spread`: one page, or for a longer jump a few
  ## pages riffled one after another.
  if binder.flip.active or spread == binder.spread:
    return
  let
    forward = spread > binder.spread
    jump = abs(spread - binder.spread)
    shown = min(MaxTurningPages, jump)
  binder.flip = Flip(active: true, fromSpread: binder.spread,
    toSpread: spread, began: now)
  for index in 0 ..< shown:
    let step = if shown == 1: 0 else: index * (jump - 1) div (shown - 1)
    binder.flip.turns.add Turn(delay: index.float * TurnStagger,
      sheet: if forward: binder.spread + step else: binder.spread - 1 - step)
  playSound(SelectSound)

proc update(binder: var Binder, now: float) =
  if binder.flip.active and now - binder.flip.began >=
      binder.flip.turns[^1].delay + TurnSeconds:
    binder.spread = binder.flip.toSpread
    binder.flip.active = false

proc flipToClass*(binder: var Binder, heroClass: HeroClass, now: float) =
  ## Turns the pages to the class's cards.
  binder.flipTo(binder.pages.sectionSpread[heroClass], now)

when defined(takeScreenshot):
  proc captureFlip*(binder: var Binder, spread: int, elapsed, now: float) =
    ## For screenshots: the pages `elapsed` seconds into turning to `spread`.
    binder.flipTo(spread, now - elapsed)

# Where the book goes.

proc bookArea(view: Vec2): Rect =
  ## The left and middle of the screen's three columns.
  let column = (view.x - ScreenMargin * 2 - ColumnGutter * 2) / 3
  rect(ScreenMargin, BinderTop, column * 2 + ColumnGutter,
    view.y - BinderTop - ScreenMargin * 0.5'f32)

proc bookCenter*(view: Vec2): float32 =
  ## The middle of the binder's columns, for what goes over it.
  let area = bookArea(view)
  area.x + area.w * 0.5'f32

proc rightColumn*(view: Vec2, top: float32): Rect =
  ## The screen's right column, from `top` down.
  let area = bookArea(view)
  rect(area.x + area.w + ColumnGutter, top,
    view.x - ScreenMargin - area.x - area.w - ColumnGutter,
    view.y - top - ScreenMargin * 0.5'f32)

proc restScale(view: Vec2): float32 =
  ## UI units per book unit, open and at rest.
  let area = bookArea(view)
  min(area.w / (BoardSize.x * 2 + TabReach + TabActiveReach),
    area.h / BoardSize.y)

proc restSpine(view: Vec2): Vec2 =
  ## The spine's middle, in UI units, open and at rest.
  let
    area = bookArea(view)
    width = (BoardSize.x * 2 + TabReach + TabActiveReach) * restScale(view)
  vec2(area.x + (area.w - width) * 0.5'f32 + BoardSize.x * restScale(view),
    area.y + area.h * 0.5'f32)

proc camera(view: Vec2): (Mat4, Vec3) =
  ## A camera whose view of the plane z = 0 is the UI's: world x is UI x,
  ## world y is UI y upside down.
  let
    distance = view.y * CameraDistance
    center = vec3(view.x * 0.5'f32, -view.y * 0.5'f32, 0)
    eye = center + vec3(0, 0, distance)
    fov = radToDeg(2 * arctan(view.y * 0.5'f32 / distance))
  (perspective(fov, view.x / view.y, distance * 0.1'f32, distance * 8) *
    lookAt(eye, center, vec3(0, 1, 0)), eye)

proc bookPose(view: Vec2, arrive, open: float32): Pose =
  ## The book `arrive` of the way in (0 below and far away, 1 in place) and
  ## `open` of the way open. The closed book sits over the middle of the
  ## spread, and slides right as its cover opens.
  let
    away = 1 - arrive
    scale = restScale(view)
    spine = restSpine(view)
    slide = -BoardSize.x * 0.5'f32 * (1 - open) * scale
  Pose(scale: scale,
    origin: vec3(spine.x + slide, -spine.y, 0) +
      vec3(view.x * 0.06'f32, -view.y * 0.62'f32, -view.y * 1.5'f32) * away,
    rotation: rotateZ(-0.16'f32 * away) * rotateY(-0.32'f32 * away) *
      rotateX(-1.05'f32 * away))

proc place(pose: Pose, local: Vec3): Vec3 =
  pose.origin + pose.rotation * (local * pose.scale)

proc facing(pose: Pose, normal: Vec3): Vec3 =
  ## A book-space direction in world space.
  pose.rotation * normal

proc hinged(u, v, angle: float32): Vec3 =
  ## A point on a sheet turned `angle` about the spine: `u` from the spine,
  ## `v` up from the middle. 0 lies on the right, PI on the left.
  vec3(u * cos(angle), v, u * sin(angle))

# Building the book's quads.

proc quad(surface: Surface, area: Rect): array[4, Vec3] =
  [surface(area.xy), surface(vec2(area.x, area.y + area.h)),
    surface(area.xy + area.wh), surface(vec2(area.x + area.w, area.y))]

proc image(layer: var Layer, surface: Surface, area: Rect, key: string,
    brightness: float32, tint = vec3(1, 1, 1)) =
  layer.pieces.add Piece(kind: AtlasPiece, corners: surface.quad(area),
    image: key, brightness: brightness, tint: tint)

proc picture(layer: var Layer, surface: Surface, area: Rect,
    sheet: BinderSheet, brightness: float32) =
  layer.pieces.add Piece(kind: SheetPiece, corners: surface.quad(area),
    sheet: sheet, brightness: brightness, tint: vec3(1, 1, 1))

proc pageCards(layer: var Layer, surface: Surface, cards: seq[Card],
    brightness: float32, hovered = "") =
  ## A page and the cards in its pockets; the `hovered` one lit up.
  layer.picture(surface, rect(vec2(0), PageSize), PageSheet, brightness)
  for slot, card in cards:
    layer.pieces.add Piece(kind: FacePiece, corners: surface.quad(rect(
      slotOrigin(slot), SlotSize)), card: card,
      brightness: brightness * (if card.name == hovered: 1.12'f32 else: 1),
      tint: vec3(1, 1, 1))

proc page(binder: Binder, index: int): seq[Card] =
  if index in 0 ..< binder.pages.pages.len: binder.pages.pages[index]
  else: @[]

proc light(pose: Pose, normal: Vec3): float32 =
  ## How brightly a surface facing `normal` (book space) shows: full facing
  ## the screen, darker as it turns away.
  0.5'f32 + 0.5'f32 * clamp(pose.facing(normal).z, 0, 1)

proc sheetLayer(pose: Pose, eye: Vec3, angle: float32, front: proc(
    layer: var Layer, surface: Surface, brightness: float32),
    back: proc(layer: var Layer, surface: Surface, brightness: float32),
    order: float32): Layer =
  ## A sheet turned `angle` about the spine, showing whichever side faces
  ## the camera.
  result.order = order
  let
    normal = vec3(-sin(angle), 0, cos(angle))
    middle = pose.place(hinged(BoardSize.x * 0.5'f32, 0, angle))
    showsFront = dot(pose.facing(normal), eye - middle) >= 0
    brightness = pose.light(if showsFront: normal else: -normal)
  if showsFront:
    front(result, proc(at: Vec2): Vec3 =
      pose.place(hinged(at.x, BoardSize.y * 0.5'f32 - at.y, angle)),
      brightness)
  else:
    back(result, proc(at: Vec2): Vec3 =
      pose.place(hinged(BoardSize.x - at.x, BoardSize.y * 0.5'f32 - at.y,
        angle)), brightness)

proc onPage(surface: Surface): Surface =
  ## A page's own units on a board-sized surface: past the spine's gap,
  ## and centred top to bottom.
  proc(at: Vec2): Vec3 = surface(at + vec2(SpineGap, BoardMargin))

proc onLeftPage(surface: Surface): Surface =
  ## As `onPage`, for a board seen from behind, whose spine is on the
  ## right.
  proc(at: Vec2): Vec3 = surface(at + vec2(BoardMargin, BoardMargin))

proc stackOrder(angle: float32, flat: float32): float32 =
  ## Stack flat sheets on each side of the hinge; lifted sheets draw above
  ## both stacks, with their order following the turning angle.
  if angle >= PI - 0.0001'f32: 10 + flat
  elif angle <= 0.0001'f32: 30 + flat
  else: 40 + sin(angle)

proc tabRect(heroClass: HeroClass, active: bool): Rect =
  ## A tab on the back board's right edge, in book units from the spine's
  ## middle, y up.
  let reach = TabReach + (if active: TabActiveReach else: 0)
  rect(BoardSize.x + reach - TabSize.x,
    BoardSize.y * 0.5'f32 - TabTop - heroClass.ord.float32 *
      (TabSize.y + TabGap), TabSize.x, TabSize.y)

proc tabScreenRect(view: Vec2, heroClass: HeroClass, active: bool): Rect =
  ## The part of a tab past the board, on screen, at rest.
  let
    scale = restScale(view)
    spine = restSpine(view)
    tab = tabRect(heroClass, active)
    left = BoardSize.x
  rect(spine.x + left * scale, spine.y - tab.y * scale,
    (tab.x + tab.w - left) * scale, tab.h * scale)

proc slotScreenRect(view: Vec2, onLeft: bool, slot: int): Rect =
  ## A card's pocket on screen, the binder open and at rest.
  let
    scale = restScale(view)
    spine = restSpine(view)
    origin = slotOrigin(slot)
    x = if onLeft: origin.x - SpineGap - PageSize.x else: SpineGap + origin.x
  rect(spine.x + x * scale, spine.y - (PageSize.y * 0.5'f32 - origin.y) *
    scale, SlotSize.x * scale, SlotSize.y * scale)

proc bookLayers(binder: Binder, view: Vec2, pose: Pose, eye: Vec3,
    cover: float32, now: float, hovered: int, hoveredCard: string):
    seq[Layer] =
  ## Every part of the book, as layers to draw back to front.
  let flat = proc(at: Vec2): Vec3 =
    ## The back board, from its top left at the spine.
    pose.place(vec3(at.x, BoardSize.y * 0.5'f32 - at.y, 0))
  let
    bookLight = pose.light(vec3(0, 0, 1))
    forward = binder.flip.toSpread > binder.flip.fromSpread
    leftPage =
      if not binder.flip.active: 2 * binder.spread
      elif forward: 2 * binder.flip.fromSpread
      else: 2 * binder.flip.toSpread
    rightPage =
      if not binder.flip.active: 2 * binder.spread + 1
      elif forward: 2 * binder.flip.toSpread + 1
      else: 2 * binder.flip.fromSpread + 1

  # Its shadow on the sky, its sides, and the tabs.
  var back = Layer(order: 0)
  let
    opened = cover / PI
    reach = (BoardSize.x + TabReach) * 1.0'f32
    shadowScale = BoardSize.y / DeckPocketSize.y
    shadow = proc(at: Vec2): Vec3 =
      pose.place(vec3(at.x + ShadowOffset.x, BoardSize.y * 0.5'f32 - at.y +
        ShadowOffset.y, -BookThickness - 2))
    margin = DeckGlowMargin * shadowScale
  back.image(shadow, rect(-BoardSize.x * opened - margin, -margin,
    reach + BoardSize.x * opened + margin * 2, BoardSize.y + margin * 2),
    "deck-glow", 0, vec3(0, 0, 0))
  let sides: array[4, (Surface, Vec3, Vec2)] = [
    (proc(at: Vec2): Vec3 =
      pose.place(vec3(BoardSize.x, BoardSize.y * 0.5'f32 - at.y, -at.x)),
      vec3(1, 0, 0), vec2(BookThickness, BoardSize.y)),
    (proc(at: Vec2): Vec3 =
      pose.place(vec3(at.x, BoardSize.y * 0.5'f32, -at.y)),
      vec3(0, 1, 0), vec2(BoardSize.x, BookThickness)),
    (proc(at: Vec2): Vec3 =
      pose.place(vec3(at.x, -BoardSize.y * 0.5'f32, -at.y)),
      vec3(0, -1, 0), vec2(BoardSize.x, BookThickness)),
    (proc(at: Vec2): Vec3 =
      pose.place(vec3(0, BoardSize.y * 0.5'f32 - at.y, -at.x)),
      vec3(-1, 0, 0), vec2(BookThickness, BoardSize.y))]
  for (surface, normal, size) in sides:
    back.image(surface, rect(vec2(0), size), "binder-solid",
      pose.light(normal) * 0.9'f32, Edge)
  let active = binder.section
  for heroClass in HeroClass:
    let
      tab = tabRect(heroClass, heroClass == active)
      shine = if heroClass == active: 1.1'f32
        elif heroClass.ord == hovered: 1.0'f32 else: 0.72'f32
      tabSurface = proc(at: Vec2): Vec3 =
        pose.place(vec3(tab.x + at.x, tab.y - at.y, 0))
      visible = TabReach + (if heroClass == active: TabActiveReach else: 0)
      icon = vec2(40, 55)
    back.image(tabSurface, rect(vec2(0), TabSize), "binder-tab",
      bookLight * shine, TabTint[heroClass])
    back.image(tabSurface, rect(vec2(0), TabSize), "binder-tab-rim",
      bookLight * shine)
    back.image(tabSurface, rect(vec2(TabSize.x - visible * 0.5'f32 - icon.x *
      0.5'f32 - 4, (TabSize.y - icon.y) * 0.5'f32), icon),
      "hud/" & HudClassIcon[heroClass], bookLight * shine)
  back.picture(flat, rect(vec2(0), BoardSize), BoardSheet, bookLight)
  result.add back

  # The right page, under any page turning.
  var right = Layer(order: 1)
  right.pageCards(flat.onPage, binder.page(rightPage), bookLight,
    hoveredCard)
  result.add right

  # The cover: leather outside, and inside the left page it holds.
  let
    coverPage = binder.page(leftPage)
    outside = proc(layer: var Layer, surface: Surface, brightness: float32) =
      layer.picture(surface, rect(vec2(0), BoardSize), CoverSheet, brightness)
    inside = proc(layer: var Layer, surface: Surface, brightness: float32) =
      layer.picture(surface, rect(vec2(0), BoardSize), BoardSheet,
        brightness)
      layer.pageCards(surface.onLeftPage, coverPage, brightness, hoveredCard)
  result.add sheetLayer(pose, eye, cover, outside, inside,
    stackOrder(cover, if cover <= 0.0001'f32: 9 else: 0))

  # The pages turning.
  if binder.flip.active:
    let elapsed = now - binder.flip.began
    for index, turn in binder.flip.turns:
      let
        progress = easeInOut(float32((elapsed - turn.delay) / TurnSeconds))
        angle = if forward: PI * progress else: PI * (1 - progress)
        started = elapsed >= turn.delay
        frontPage = binder.page(2 * turn.sheet + 1)
        backPage = binder.page(2 * turn.sheet + 2)
        front = proc(layer: var Layer, surface: Surface,
            brightness: float32) =
          layer.pageCards(surface.onPage, frontPage, brightness)
        back = proc(layer: var Layer, surface: Surface,
            brightness: float32) =
          layer.pageCards(surface.onLeftPage, backPage, brightness)
        # Waiting pages lie with the first to turn on top; turned pages
        # with the last to turn on top.
        stacked = if started and progress >= 1: index.float32
          else: float32(binder.flip.turns.len - index)
      result.add sheetLayer(pose, eye, angle, front, back,
        stackOrder(angle, 1 + stacked * 0.1'f32))

  result.sort(proc(a, b: Layer): int = cmp(a.order, b.order))

proc drawCopies(sk: Silky, area: Rect, copies: int) =
  ## How many copies the deck holds, on the deck list's own chip, astride
  ## the card's foot.
  let size = sk.countChipSize()
  sk.drawCountChip(vec2(area.x + (area.w - size.x) * 0.5'f32,
    area.y + area.h - size.y * 0.6'f32), copies)

proc drawOutline(sk: Silky, area: Rect, color: ColorRGBX, width: float32) =
  sk.drawRect(area.xy - vec2(width), vec2(area.w + width * 2, width), color)
  sk.drawRect(vec2(area.x - width, area.y + area.h), vec2(area.w + width * 2,
    width), color)
  sk.drawRect(area.xy - vec2(width, 0), vec2(width, area.h), color)
  sk.drawRect(vec2(area.x + area.w, area.y), vec2(width, area.h), color)

proc drawBinder*(app: App, binder: var Binder, view: Vec2, arrive,
    open: float32, interactive: bool, now: float): BinderPick =
  ## The binder, `arrive` of the way in and `open` of the way open, with its
  ## tabs and cards answering the pointer when `interactive`. Call inside
  ## the frame, before silky draws over it.
  let sk = app.sk
  binder.update(now)
  if arrive <= 0:
    return
  var hovered = -1
  let atRest = interactive and not binder.flip.active
  if atRest:
    for heroClass in HeroClass:
      let area = tabScreenRect(view, heroClass, heroClass == binder.section)
      if sk.mousePos.overlaps(area):
        hovered = heroClass.ord
      if sk.interact(area, true).isReleased(app.window):
        binder.flipTo(binder.pages.sectionSpread[heroClass], now)
    for onLeft in [true, false]:
      let cards = binder.page(2 * binder.spread + (if onLeft: 0 else: 1))
      for slot, card in cards:
        let area = slotScreenRect(view, onLeft, slot)
        if sk.mousePos.overlaps(area):
          result.hovered = some(card)
        if sk.interact(area, true).isReleased(app.window):
          result.clicked = some(card)
  let
    (viewProjection, eye) = camera(view)
    pose = bookPose(view, clamp(arrive, 0, 1), clamp(open, 0, 1))
    layers = binder.bookLayers(view, pose, eye, PI * clamp(open, 0, 1), now,
      hovered, if result.hovered.isSome: result.hovered.get.name else: "")
  prepareBinderArt()
  app.cards.clear()
  for layer in layers:
    for piece in layer.pieces:
      case piece.kind
      of AtlasPiece:
        app.cards.addSurface(sk, piece.corners, piece.image, piece.brightness,
          tint = piece.tint)
      of SheetPiece:
        app.cards.addTextured(piece.corners, sheetTextures[piece.sheet],
          sheetSizes[piece.sheet], piece.brightness,
          materialHsv = if piece.sheet in {BoardSheet, PageSheet}:
            binderInteriorAdjustment() else: vec4(0, 1, 1, 0))
        if piece.sheet in {BoardSheet, PageSheet}:
          let detail = if piece.sheet == BoardSheet: BoardDetailSheet
            else: PageDetailSheet
          app.cards.addTextured(piece.corners, sheetTextures[detail],
            sheetSizes[detail], piece.brightness)
      of FacePiece:
        app.cards.addFace(sk, piece.corners, FaceState(card: piece.card,
          power: -1, toughness: -1), piece.brightness)
  glViewport(0, 0, sk.framebufferSize.x, sk.framebufferSize.y)
  app.cards.draw(sk, viewProjection, depthTest = false)
  glDisable(GL_DEPTH_TEST)

  # Over the cards, while the binder lies open: what the deck holds, and
  # the card under the pointer.
  if open >= 1 and not binder.flip.active:
    for onLeft in [true, false]:
      let cards = binder.page(2 * binder.spread + (if onLeft: 0 else: 1))
      for slot, card in cards:
        let
          area = slotScreenRect(view, onLeft, slot)
          copies = binder.deck.copies(card.name)
        if result.hovered == some(card):
          sk.drawOutline(area, HudGold, 3)
        if copies > 0:
          sk.drawCopies(area, copies)
