## Single Player's deck-first flow. Decks are values: inspecting one never
## hands a mutable deck to the editor or writes the player's collection.
import std/tables
import bumpy, pixie, silky, vmath, windy
import polyworld/[homes, renderer, sounds]
import ../app, ../core/[core, cardset, decks, explanations], ../scene/cardrenderer,
  amethyst, cardfaces, deckpanel, frontendassets, hud, silkyfaces, uiscale, carousel, multiplayerchrome, navigation
export carousel

const
  DeckTileSize* = vec2(CardFaceWidth, CardFaceHeight)
  ClassGlyphs = ["class-archer", "class-warrior", "class-mage"]

type
  SinglePlayerStep* = enum
    ChooseDeck, ChooseOpponents
  SingleDeck* = object
    deck*: SavedDeck
    savedIndex*: int = -1
    starter*: bool
  SinglePlayerAction* = enum
    SingleStay, SingleBack, SingleNext
  SinglePlayerScreen* = object of CarouselState
    decks*: seq[SingleDeck]
    step*: SinglePlayerStep
    previewLine*: int
    inspectedDeck*: int = -1
    inspectedLine: int = -1
    listScroll, readerScroll: FrameState
    actionFocus: int = -1
  SinglePlayerLayout* = object
    carousel*, previous*, next*, viewer*, back*, opponents*: Rect
  DeckViewerLayout* = object
    bounds*, list*, reader*: Rect

proc starterDeck*(heroClass: HeroClass): SavedDeck =
  result = SavedDeck(name: $heroClass & " Starter", heroClass: heroClass)
  for (name, count) in baseDeckLists[heroClass]:
    result.cards.add DeckCard(name: name, copies: count)
  result.face = ["Assassin", "Commander", "Summon Primordial"][heroClass.ord]

proc initSinglePlayer*(owned: openArray[SavedDeck], savedIndex = -1,
    heroClass = Archer): SinglePlayerScreen =
  result = SinglePlayerScreen(listScroll: FrameState())
  for index, deck in owned:
    if index == savedIndex:
      result.selected = result.decks.len
    result.decks.add SingleDeck(deck: deck, savedIndex: index)
  let firstStarter = result.decks.len
  for hero in HeroClass:
    result.decks.add SingleDeck(deck: starterDeck(hero), starter: true)
  if savedIndex notin 0 ..< owned.len:
    result.selected = firstStarter + heroClass.ord
  result.resetCarousel(result.selected)

proc selectedDeck*(screen: SinglePlayerScreen): SingleDeck =
  screen.decks[clamp(screen.selected, 0, screen.decks.high)]

proc canChooseOpponents*(screen: SinglePlayerScreen): bool =
  screen.selectedDeck.deck.isPlayable

proc selectDeck*(screen: var SinglePlayerScreen, index: int) =
  screen.selectCarousel(screen.decks.len, index)

proc moveCarousel*(screen: var SinglePlayerScreen, amount: float32) =
  screen.moveCarousel(screen.decks.len, amount)

proc prepareDeckInspection*(screen: var SinglePlayerScreen) =
  if screen.inspectedDeck == screen.selected:
    return
  screen.inspectedDeck = screen.selected
  screen.inspectedLine = -1
  screen.previewLine = 0
  screen.listScroll = FrameState()
  screen.readerScroll = FrameState()
  let deck = screen.selectedDeck.deck
  for index, line in deck.lines:
    if line.card.name == deck.faceCard.name:
      screen.previewLine = index
      break

proc singlePlayerCanvas*(pixels: Vec2): Vec2 =
  if pixels.x < pixels.y * 1.1'f32: vec2(1200, 2400)
  else: vec2(2100, 1450)

proc singlePlayerLayout*(view: Vec2): SinglePlayerLayout =
  let
    footerY = view.y - 160
    top = 350'f32
    bottom = footerY - 90
    width = view.x - 140
  if view.x >= 1800:
    let carouselWidth = width * 0.41'f32
    result.carousel = rect(40, top, carouselWidth + 30, bottom - top - 56)
    result.viewer = rect(70 + carouselWidth + 54, top,
      width - carouselWidth - 54, bottom - top)
  else:
    let height = (bottom - top - 40) * 0.48'f32
    result.carousel = rect(40, top, view.x - 80, height - 44)
    result.viewer = rect(70, top + height + 40, width, bottom - top - height - 40)
  let middle = result.carousel.y + result.carousel.h * 0.5'f32
  result.previous = rect(result.carousel.x + 12, middle - 42, 84, 84)
  result.next = rect(result.carousel.x + result.carousel.w - 96, middle - 42, 84, 84)
  let navigation = navigationLayout(view)
  result.back = navigation.back
  result.opponents = navigation.footerAction(580)

proc carouselPose*(view: Vec2, position: float32, index, count: int): CarouselPose =
  carouselPose(singlePlayerLayout(view).carousel, position, index, count)

proc deckViewerLayout*(view: Vec2): DeckViewerLayout =
  let
    bounds = singlePlayerLayout(view).viewer
    listWidth = min(480'f32, (bounds.w - 96) * 0.39'f32)
  result.bounds = bounds
  result.list = rect(bounds.xy + vec2(28, 148), vec2(listWidth, bounds.h - 180))
  result.reader = rect(bounds.x + listWidth + 64, bounds.y + 148,
    bounds.w - listWidth - 92, bounds.h - 180)

proc drawFlowBreadcrumb*(sk: Silky, window: Window, center: Vec2,
    captions: openArray[string], active: int, enabled = true,
    scale = 1'f32, clickableThrough = high(int)): int =
  result = -1
  let
    unit = min(scale, window.size.x.float32 / sk.uiScale / 1340)
    width = (if captions.len == 2: 520'f32 else: 360'f32) * unit
    height = 88 * unit
    gap = (if captions.len == 2: 200'f32 else: 80'f32) * unit
    total = captions.len.float32 * width + (captions.len - 1).float32 * gap
    start = center.x - total * 0.5'f32
  for index, caption in captions:
    let
      area = rect(start + index.float32 * (width + gap), center.y, width, height)
      selected = index == active
      hit = sk.interact(area, enabled and index <= clickableThrough)
      ink = if selected: AmethystIvory else: AmethystMuted
      number = rect(area.xy, vec2(height))
    if index < captions.high:
      let line = rect(area.x + width, center.y + height * 0.5'f32 - unit,
        gap, 2 * unit)
      sk.drawRect(line.xy, line.wh, amethystTint(AmethystEdge, 0.85))
      sk.drawAmethystLabel(">", rect(line.x + line.w - 22 * unit,
        center.y, 30 * unit, height), textScale = unit, color = AmethystEdge)
    if selected:
      sk.paintAmethystButton(area, "", hit, kind = AmethystDefault,
        scale = AmethystArtScale * unit)
      sk.drawAmethystSkin("button-icon-normal", number,
        scale = AmethystArtScale * unit)
    else:
      sk.drawPill(area, rgbx(11, 10, 22, 170))
      sk.roundedStroke(area, height * 0.5'f32, 2 * unit,
        amethystTint(AmethystEdge, 0.75))
      sk.drawPill(number, rgbx(32, 27, 47, 210))
      sk.roundedStroke(number, height * 0.5'f32, 2 * unit,
        amethystTint(AmethystEdge, 0.75))
    sk.drawAmethystLabel($(index + 1), number,
      textScale = 1.1'f32 * unit, color = ink)
    sk.drawAmethystLabel(caption,
      rect(area.x + height + 12 * unit, area.y,
        area.w - height - 34 * unit, area.h),
      textScale = (if captions.len == 2: 1.05'f32 else: 0.82'f32) * unit,
      color = ink)
    if hit.isReleased(window):
      result = index
      playSound(ClickSound)

proc drawSingleBreadcrumb*(sk: Silky, window: Window, center: Vec2,
    step: SinglePlayerStep, enabled = true, scale = 1'f32): int =
  sk.drawFlowBreadcrumb(window, center, ["Choose deck", "Opponents"], step.ord,
    enabled, scale)

proc scrollFrame*(sk: Silky, window: Window, state: FrameState,
    area: Rect, content: Vec2) =
  ## Style just these scrollbars; the binder's existing widgets stay intact.
  let
    track = sk.atlas.entries["scrollbar.track.9patch"]
    thumb = sk.atlas.entries["scrollbar.9patch"]
    theme = sk.theme
  defer:
    sk.atlas.entries["scrollbar.track.9patch"] = track
    sk.atlas.entries["scrollbar.9patch"] = thumb
    sk.theme = theme
  sk.atlas.entries["scrollbar.track.9patch"] = sk.atlas.entries["amethyst/settings/slider-track"]
  sk.atlas.entries["scrollbar.9patch"] = sk.atlas.entries["amethyst/settings/slider-fill"]
  sk.theme.scrollbarTrackPatch = 3
  sk.theme.scrollbarPatch = 3
  sk.frameScrollbars(window, state, area, content, vec2(1))

proc drawDeckViewer*(sk: Silky, window: Window, screen: var SinglePlayerScreen,
    view: Vec2, enabled = true) =
  screen.prepareDeckInspection()
  let
    layout = deckViewerLayout(view)
    deck = screen.selectedDeck.deck
    lines = deck.lines
  sk.drawAmethystLabel(deck.displayName,
    rect(layout.bounds.xy + vec2(28, 20), vec2(layout.bounds.w - 56, 64)),
    font = "AmethystTitle", textScale = 0.85)
  sk.drawAmethystLabel($deck.heroClass & " · " & $deck.cardCount & "/" &
      $DeckSize & " cards" & (if deck.isPlayable: "" else: " · Invalid deck"),
    rect(layout.bounds.xy + vec2(28, 94), vec2(layout.bounds.w - 56, 32)),
    font = "AmethystHelper", color = if deck.isPlayable: AmethystMuted else: AmethystCopper)
  if screen.inspectedLine < 0:
    screen.listScroll.scrollPos.y = max(0'f32,
      screen.previewLine.float32 * 60 + 54 - layout.list.h)
  if enabled and (window.buttonPressed[KeyUp] or window.buttonPressed[KeyDown]):
    screen.previewLine = clamp(screen.previewLine +
      (if window.buttonPressed[KeyUp]: -1 else: 1), 0, max(0, lines.high))
    let top = screen.previewLine.float32 * 60
    screen.listScroll.scrollPos.y = clamp(screen.listScroll.scrollPos.y,
      max(0'f32, top + 54 - layout.list.h), top)
  if enabled: sk.scrollFrame(window, screen.listScroll, layout.list,
    vec2(layout.list.w, lines.len.float32 * 60))
  sk.pushClipRect(layout.list)
  for index, line in lines:
    let area = rect(layout.list.x,
      layout.list.y + index.float32 * 60 - screen.listScroll.scrollPos.y,
      layout.list.w - 16, 54)
    if area.y + area.h < layout.list.y or area.y > layout.list.y + layout.list.h:
      continue
    let hit = sk.interact(area, enabled)
    if hit in {Hovered, Pressed, Held, Released}:
      screen.previewLine = index
    sk.drawReadOnlyDeckLine(area, line, index == screen.previewLine)
  sk.popClipRect()
  if lines.len == 0:
    sk.drawAmethystLabel("This deck has no cards yet.", layout.list,
      font = "AmethystHelper", color = AmethystMuted)
    return
  if screen.inspectedLine != screen.previewLine:
    screen.readerScroll = FrameState()
    screen.inspectedLine = screen.previewLine
  let
    shown = lines[clamp(screen.previewLine, 0, lines.high)].card
    sideBySide = layout.reader.w >= 780
    width = if sideBySide:
      min(500'f32, layout.reader.h * CardFaceWidth / CardFaceHeight)
      else: min(480'f32, layout.reader.w - 16)
    height = width * CardFaceHeight / CardFaceWidth
    beside = if sideBySide: layout.reader.w - width - 28 else: 0'f32
    origin = vec2(if sideBySide: 0'f32 else: (layout.reader.w - width) * 0.5'f32, 0)
    card = UiRect(origin: origin, size: vec2(width, height))
    hints = sk.cardHintLayout(shown.mechanics(), card, besideWidth = beside)
    contentHeight = max(height, hints.bounds.y + hints.bounds.h)
  if enabled: sk.scrollFrame(window, screen.readerScroll, layout.reader,
    vec2(layout.reader.w, contentHeight))
  sk.pushClipRect(layout.reader)
  discard sk.drawCardReading(UiRect(origin: layout.reader.xy + origin -
      vec2(0, screen.readerScroll.scrollPos.y), size: card.size),
    shown, extraCost = shown.extraCost(deck.heroClass, 0),
    besideWidth = beside, hintStyle = AmethystCardHints)
  sk.popClipRect()

proc beginSinglePlayer*(app: App, title = "Single Player"): Vec2 =
  let
    sk = app.sk
    window = app.window
    pixels = window.size.vec2
    canvas = if pixels.x < pixels.y * 1.1'f32: vec2(1200, 1500)
      else: vec2(2400, 1500)
  sk.uiScale = min(cacUiScale(window, canvas),
    min(pixels.x / singlePlayerCanvas(pixels).x,
      pixels.y / singlePlayerCanvas(pixels).y))
  sk.beginGameUi(window, window.size)
  sk.drawHomeBackground(window)
  result = pixels / sk.uiScale
  sk.drawRect(vec2(0), result, rgbx(7, 8, 20, 172))
  sk.drawAmethystLabel(title, rect(80, 28, result.x - 160, 154),
    font = "AmethystTitle", textScale = 1.6)

proc drawSinglePlayer*(app: App, screen: var SinglePlayerScreen,
    time: float32, multiplayer = false, finish = true,
    interactive = true, confirmEnabled = true): SinglePlayerAction =
  let
    sk = app.sk
    window = app.window
    view = app.beginSinglePlayer(if multiplayer: "Choose deck" else: "Single Player")
    baseLayout = singlePlayerLayout(view)
    carouselHitArea = rect(0, baseLayout.carousel.y,
      if view.x >= 1800: baseLayout.viewer.x else: view.x, baseLayout.carousel.h)
    playable = screen.canChooseOpponents
    navigation = sk.navigationLayout(window)
  var layout = baseLayout
  layout.back = navigation.back
  layout.opponents = navigation.footerAction(580)
  let step = if multiplayer:
    sk.drawFlowBreadcrumb(window, vec2(view.x * 0.5'f32, 218),
      MultiplayerSteps, 1, false)
    else: sk.drawSingleBreadcrumb(window, vec2(view.x * 0.5'f32, 218),
      ChooseDeck, interactive and playable)
  if step == ChooseOpponents.ord:
    result = SingleNext
  if interactive and window.buttonPressed[KeyTab]:
    let shift = window.buttonDown[KeyLeftShift] or window.buttonDown[KeyRightShift]
    screen.actionFocus = if screen.actionFocus < 0:
      (if shift and playable: 1 else: 0) else: 1 - screen.actionFocus
    if not playable: screen.actionFocus = 0
  var cards: seq[CarouselCard]
  for entry in screen.decks:
    cards.add CarouselCard(art: entry.deck.faceCard, title: entry.deck.displayName,
      subtitle: $entry.deck.heroClass & " · " & $entry.deck.cardCount & "/" & $DeckSize & " cards",
      glyph: ClassGlyphs[entry.deck.heroClass.ord], disabled: not entry.deck.isPlayable,
      notice: if entry.deck.isPlayable: "" else: "Invalid deck")
  sk.drawSelectionCarousel(window, screen, cards, layout.carousel, carouselHitArea,
    layout.previous, layout.next, time, interactive)
  sk.drawDeckViewer(window, screen, view, interactive)
  let footRuleY = layout.back.y + layout.back.h * 0.5'f32
  sk.drawRect(vec2(layout.back.x + layout.back.w + 72, footRuleY),
    vec2(max(0'f32, layout.opponents.x - layout.back.x - layout.back.w - 144), 1.5),
    amethystTint(AmethystEdge, 0.55))
  if sk.drawNavigationBack(window, interactive, focused = screen.actionFocus == 0) or
      (interactive and window.buttonPressed[KeyEscape]):
    result = SingleBack
  if sk.amethystButton(window, layout.opponents,
      if multiplayer: "Use deck" else: "Next: opponents",
      kind = AmethystDefault, enabled = interactive and playable and confirmEnabled,
      focused = screen.actionFocus == 1, textScale = navigation.unit,
      scale = AmethystArtScale * navigation.unit) or
      (interactive and playable and confirmEnabled and screen.actionFocus < 0 and
        window.buttonReleased[KeyEnter]):
    result = SingleNext
  if not playable:
    sk.drawAmethystLabel(if multiplayer: "Complete this deck before using it."
      else: "Complete this deck before choosing opponents.",
      rect(layout.opponents.x - 100, layout.opponents.y - 64,
        layout.opponents.w + 200, 40), font = "AmethystHelper",
      color = AmethystCopper, textScale = 0.9)
  if finish: sk.endUiWithFaces()
