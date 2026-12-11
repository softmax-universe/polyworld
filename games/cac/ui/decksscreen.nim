## The Decks screen: the decks the player has built, as stacks of cards on a
## scrolling grid under the in-game night sky. The first slot starts a new
## deck, a click on a deck opens it in the Binder, and a hovered deck shows a
## trash button that asks before deleting it.
##
## Its pieces of chrome (the sky and the title plaque) are shared with the
## Binder; ui/deckbuilder.nim runs the two screens, and their buttons.
import
  bumpy, chroma, opengl, pixie, silky, vmath, windy,
  polyworld/[chrome, sounds],
  ../app, ../core/[core, decks], ../scene/[cardrenderer, courtyard,
    heroselectstage], amethyst, cardfaces, frontendassets, uiscale
from hud import HudGold, HudIvory

when defined(takeScreenshot) or defined(cacUiReview):
  import std/[os, strutils], ../core/cardset

const
  MenuCanvas = vec2(2400, 1500)
    ## The view the screens are laid out in, as the match HUD is.
  PortraitCanvas = vec2(1200, 1500)
  SkyBrightness = 0.22'f32  ## As under the hero selection.
  SkyFov = 42'f32  ## As the hero selection's camera.

  CardSize = vec2(330, 330 * CardFaceHeight / CardFaceWidth)
    ## The card on top of a deck's stack.
  StackDepth = 3  ## Cards drawn under the top one.
  StackStep = 8'f32  ## How much of each card under the top one shows.
  StackSize = CardSize + vec2(StackDepth.float32 * StackStep)
  ClassRow = 52'f32  ## The class indicator, over the stack.
  ClassGap = 18'f32
  NameGap = 16'f32
  NameRow = 48'f32  ## The deck's name, under the stack.
  CellSize = vec2(StackSize.x,
    ClassRow + ClassGap + StackSize.y + NameGap + NameRow)
  ColumnGap = 84'f32
  RowGap = 56'f32
  GridTop = 250'f32  ## Under the title plaque.
  GridMargin = 60'f32  ## Left and right of the grid, and under it.
  GridPadding = 40'f32
    ## Room inside the grid's clip for a lifted, glowing stack.
  GridFadeWidth = 96'f32
    ## Smooth transparency into the live sky at the scroll area's edges.
  HoverLift = 10'f32
  TrashSize = 62'f32
  TrashInset = 12'f32  ## From the top card's top-right corner.
  ClassIconSize = vec2(40)  ## Original raster glyphs keep their own aspect.

type
  DecksAction* = enum
    DecksStay  ## Nothing to do.
    DecksNew  ## Start a new deck in the Binder.
    DecksOpen  ## Open `DecksScreen.opened` in the Binder.

  DecksScreen* = object
    decks*: seq[SavedDeck]
    opened*: int  ## The deck DecksOpen opens.
    error: string  ## Why the decks couldn't be read or saved.
    scroll: FrameState
    deleting: int = -1  ## The deck the delete dialog asks about, or -1.
    deleteFocus: int  ## Cancel first; destructive action needs an explicit step.
    focusSlot: int = -1

proc faded*(color: ColorRGBX, opacity: float32): ColorRGBX =
  ## The colour at `opacity` of its alpha, premultiplied as silky draws it.
  let keep = clamp(opacity, 0, 1)
  rgbx(uint8(color.r.float32 * keep), uint8(color.g.float32 * keep),
    uint8(color.b.float32 * keep), uint8(color.a.float32 * keep))

when defined(takeScreenshot) or defined(cacUiReview):
  proc captureDecks(): seq[SavedDeck] =
    ## Decks for screenshots: the precons under other names and faces, a
    ## long name and a nameless deck, repeated to CAC_CAPTURE_DECKS decks.
    const Picks = [
      ("Arrows at Dawn", Archer, "Assassin"),
      ("Shield Wall", Warrior, "Commander"),
      ("Ooze Laboratory", Mage, "Summon Primordial"),
      ("Hail and Steel", Archer, "Hail of Arrows"),
      ("The Longest Deck Name Anyone Ever Typed", Mage, "Plan"),
      ("Bears!", Warrior, "Bear"),
      ("Control Freak", Mage, "Control"),
      ("", Archer, ""),
      ("Banner Men", Warrior, "Banner"),
      ("Wildfire", Archer, "Wildfire"),
      ("Bubble Trouble", Mage, "Bubble Shield"),
      ("Tactics", Warrior, "Tactician"),
      ("Sniper's Nest", Archer, "Sniper")]
    for index in 0 ..< parseInt(getEnv("CAC_CAPTURE_DECKS", $Picks.len)):
      let (name, heroClass, face) = Picks[index mod Picks.len]
      var deck = SavedDeck(name: name, heroClass: heroClass, face: face)
      for (card, copies) in baseDeckLists[heroClass]:
        deck.cards.add DeckCard(name: card, copies: copies)
      result.add deck

proc loadDecks*(screen: var DecksScreen) =
  ## Reads the kept decks afresh, as the screen opens.
  screen = DecksScreen(scroll: FrameState())
  when defined(takeScreenshot) or defined(cacUiReview):
    # Capture fixtures stay in memory; the kept decks are never read.
    screen.decks = captureDecks()
  else:
    try:
      screen.decks = decodeDecks(getConfig(AppName, DecksFile))
    except DecksError as problem:
      screen.error = problem.msg

proc keepDeck*(screen: var DecksScreen, index: var int,
    deck: SavedDeck): string =
  ## Saves `deck` among the kept decks: in its place, or added when `index`
  ## is -1, which then becomes its place. Returns why it couldn't be saved,
  ## or nothing.
  var
    kept = screen.decks
    place = index
  if place in 0 ..< kept.len:
    kept[place] = deck
  else:
    kept.add deck
    place = kept.high
  when not defined(takeScreenshot) and not defined(cacUiReview):
    try:
      setConfig(AppName, DecksFile, encodeDecks(kept))
    except CatchableError as problem:
      return "Cannot save the deck: " & problem.msg
  screen.decks = kept
  index = place

proc askToDelete*(screen: var DecksScreen, index: int) =
  ## Opens the dialog asking before the deck at `index` is deleted.
  screen.deleting = index
  screen.deleteFocus = 0

proc deleteDeck(screen: var DecksScreen, index: int) =
  ## Deletes the deck from the kept decks, then from the screen.
  var kept = screen.decks
  kept.delete(index)
  when not defined(takeScreenshot) and not defined(cacUiReview):
    try:
      setConfig(AppName, DecksFile, encodeDecks(kept))
    except CatchableError as problem:
      screen.error = "Cannot delete the deck: " & problem.msg
      return
  screen.decks = kept

proc drawNightSky*(app: App, time: float32) =
  ## The night sky the heroes are chosen under, over the whole window.
  let
    size = app.window.size
    aspect = size.x.float32 / max(1, size.y).float32
    eye = selectionCamera(aspect)
    view = lookAt(eye, HeroSelectCameraTarget, vec3(0, 1, 0))
    projection = perspective(SkyFov, aspect, CameraNear, CameraFar)
  glViewport(0, 0, size.x, size.y)
  glDepthMask(GL_TRUE)
  glClearColor(0.035, 0.045, 0.065, 1)
  glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
  app.selectionStage.drawSky(projection * view, eye, time,
    brightness = SkyBrightness)
  glDisable(GL_DEPTH_TEST)

proc beginDeckMenu*(app: App, time: float32, minimumCanvas = vec2(0)): Vec2 =
  ## Starts a Decks or Binder frame over the night sky, scaled as the other
  ## menus are, and returns the view's size in UI units. End it with
  ## `endUiWithFaces`.
  let
    sk = app.sk
    window = app.window
    size = window.size.vec2
    canvas = if size.x < size.y * 1.1'f32: PortraitCanvas else: MenuCanvas
  app.drawNightSky(time)
  sk.uiScale = cacUiScale(window, canvas)
  if minimumCanvas.x > 0 and minimumCanvas.y > 0:
    sk.uiScale = min(sk.uiScale,
      min(size.x / minimumCanvas.x, size.y / minimumCanvas.y))
  sk.beginUi(window, window.size)
  size / sk.uiScale

proc plaqueRect*(view: Vec2, centerX = -1'f32): Rect =
  ## The title plaque, at the top, centred on `centerX` (the screen's
  ## middle by default), clear of the screen's sides.
  let
    middle = if centerX < 0: view.x * 0.5'f32 else: centerX
    width = max(1'f32, min(min(middle - 40, view.x - middle - 40) * 2, 1000))
  rect(middle - width * 0.5'f32, 26, width, 200)

proc plaqueTitleRect*(view: Vec2, centerX = -1'f32): Rect =
  ## Where the plaque's title is written.
  let plaque = plaqueRect(view, centerX)
  rect(plaque.x + 44, plaque.y + 12, plaque.w - 88, 112)

proc drawDeckMenuHeader*(sk: Silky, view: Vec2, title, subtitle: string,
    centerX = -1'f32, showTitle = true, highlighted = false) =
  ## The title plaque, its title and the line under it. `showTitle` false
  ## leaves the title's place empty, for a field to edit it in.
  let
    plaque = plaqueRect(view, centerX)
    body = rect(plaque.x, plaque.y + 8, plaque.w, 120)
  sk.drawAmethystSkin("title", body)
  if highlighted:
    sk.drawAmethystFrameHighlight("title", body)
  if showTitle:
    let at = plaqueTitleRect(view, centerX)
    sk.drawAmethystLabel(title, at, "AmethystTitle", align = LeftAlign)
  sk.drawAmethystLabel(subtitle,
    rect(plaque.x + 44, plaque.y + 138, plaque.w - 88, 36),
    "AmethystHelper", opacity = 0.78, align = LeftAlign)

proc gridColumns(width: float32): int =
  max(1, int((width + ColumnGap) / (CellSize.x + ColumnGap)))

proc drawDeckSelectionHeader*(sk: Silky, view: Vec2, subtitle: string,
    opacity = 1'f32) =
  ## A freestanding page heading; the binder's editable plaque stays separate.
  let
    area = plaqueRect(view)
    ruleWidth = min(160'f32, area.w * 0.5'f32)
  sk.drawAmethystLabel("Decks",
    rect(area.x, area.y + 12, area.w, 100), "AmethystTitle",
    opacity = opacity, textScale = 1.1)
  sk.drawRect(vec2(view.x * 0.5'f32 - ruleWidth * 0.5'f32, area.y + 124),
    vec2(ruleWidth, 2), faded(AmethystEdge, opacity * 0.45'f32))
  sk.drawAmethystLabel(subtitle,
    rect(area.x, area.y + 140, area.w, 36), "AmethystHelper",
    opacity = opacity * 0.78'f32)

proc drawClassBadge(sk: Silky, heroClass: HeroClass, center: Vec2,
    opacity: float32) =
  ## The class's icon and name, centred on `center`.
  let
    name = heroClass.className()
    nameWidth = sk.getTextSize("AmethystAction", name).x * 32'f32 / 44
    left = center.x - (ClassIconSize.x + 12 + nameWidth) * 0.5'f32
  sk.drawAmethystGlyph(["class-archer", "class-warrior", "class-mage"][heroClass.ord],
    rect(left, center.y - ClassIconSize.y * 0.5'f32,
      ClassIconSize.x, ClassIconSize.y), opacity)
  sk.drawAmethystLabel(name,
    rect(left + ClassIconSize.x + 12, center.y - 24, nameWidth + 8, 48),
    opacity = opacity, align = LeftAlign, textScale = 32'f32 / 44)

proc drawGlow(sk: Silky, card: Vec2, opacity: float32) =
  ## The soft gold light under a hovered stack, `card` its top card.
  let scale = CardSize.x / DeckPocketSize.x
  sk.drawSprite("deck-glow", card - vec2(DeckGlowMargin * scale),
    vec2(DeckGlowMargin * 2 * scale) + StackSize, faded(AmethystEdge, opacity))

proc drawStack(sk: Silky, deck: SavedDeck, card: Vec2, opacity: float32) =
  ## The deck as a stack of cards, its face card on top at `card`.
  for depth in countdown(StackDepth, 1):
    let shade = uint8(205 - depth * 40)
    sk.drawSprite(CardBackKey, card + vec2(depth.float32 * StackStep),
      CardSize, faded(rgbx(shade, shade, shade, 255), opacity))
  sk.drawFlatFace(deck.faceCard, card, CardSize,
    faded(rgbx(255, 255, 255, 255), opacity))

proc drawNewDeckSlot(sk: Silky, cell: Vec2, hovered: bool, opacity: float32) =
  let
    card = cell + vec2(StackStep * StackDepth * 0.5'f32,
      ClassRow + ClassGap + StackStep * StackDepth * 0.5'f32)
    ink = faded(AmethystIvory, opacity)
    middle = card + CardSize * 0.5'f32
  if hovered:
    sk.drawGlow(card - vec2(StackStep * StackDepth * 0.5'f32), 0.45 * opacity)
  sk.drawAmethystSkin("panel", rect(card, CardSize),
    opacity * (if hovered: 1'f32 else: 0.8'f32))
  sk.drawRect(middle - vec2(5, 42), vec2(10, 84), ink)
  sk.drawRect(middle - vec2(42, 5), vec2(84, 10), ink)
  sk.drawAmethystLabel("New Deck",
    rect(cell + vec2(0, CellSize.y - NameRow), vec2(CellSize.x, NameRow)),
    opacity = opacity, textScale = 36'f32 / 44)

proc drawRoundRemoveControl*(sk: Silky, area: Rect, hot = false, cross = false) =
  ## Shared disc and destructive hover treatment for deck/opponent removal.
  sk.drawSprite("deck-disc", area.xy - vec2(3), area.wh + vec2(6),
    faded(HudGold, if hot: 0.9 else: 0.55))
  sk.drawSprite("deck-disc", area.xy, area.wh,
    if hot: rgbx(172, 42, 36, 255) else: rgbx(16, 13, 18, 235))
  if cross:
    let
      layer = sk.drawer.currentLayer
      center = area.xy + area.wh * 0.5'f32
      span = area.w * 0.56'f32
      stroke = area.w * 0.065'f32
      diagonal = 0.70710678'f32
    for direction in [-1'f32, 1'f32]:
      let first = sk.drawer.layers[layer].len
      sk.drawPill(rect(-span * 0.5'f32, -stroke * 0.5'f32, span, stroke), HudIvory)
      for i in first ..< sk.drawer.layers[layer].len:
        let p = sk.drawer.layers[layer][i].pos
        sk.drawer.layers[layer][i].pos = center + vec2(
          p.x * diagonal - p.y * diagonal * direction,
          p.x * diagonal * direction + p.y * diagonal)
  else:
    sk.drawSprite("deck-trash", area.xy + vec2(15), area.wh - vec2(30), HudIvory)

proc drawDeleteDialog(sk: Silky, window: Window, view: Vec2,
    screen: var DecksScreen) =
  ## Asks before deleting `screen.deleting`, over everything else.
  sk.pushLayer(PopupsLayer)
  # The dialog takes every click while it is open.
  discard sk.interact(rect(vec2(0), view), true)
  sk.drawRect(vec2(0), view, rgbx(3, 5, 9, 205))
  let
    size = vec2(860, 390)
    at = (view - size) * 0.5'f32
    text = size.x - 120
    deck = screen.decks[screen.deleting]
  sk.drawAmethystSkin("panel", rect(at, size))
  sk.drawAmethystGlyph("warning", rect(at.x + 50, at.y + 48, 44, 44))
  sk.drawAmethystLabel("Delete this deck?",
    rect(at.x + 110, at.y + 36, text - 60, 70), "AmethystTitle",
    textScale = 0.75)
  sk.drawAmethystLabel(deck.displayName,
    rect(at + vec2(60, 112), vec2(text, 48)), textScale = 36'f32 / 44)
  sk.drawAmethystLabel("It will be gone for good.",
    rect(at + vec2(60, 162), vec2(text, 40)), "AmethystHelper",
    opacity = 0.8)
  let
    cancel = rect(at.x + 70, at.y + size.y - 140, 340, 92)
    delete = rect(at.x + size.x - 410, at.y + size.y - 140, 340, 92)
  if window.buttonPressed[KeyTab] or window.buttonPressed[KeyLeft] or
      window.buttonPressed[KeyRight]:
    screen.deleteFocus = 1 - screen.deleteFocus
  if sk.amethystButton(window, cancel, "Cancel", AmethystSecondary,
      focused = screen.deleteFocus == 0) or
      window.buttonPressed[KeyEscape]:
    screen.deleting = -1
  elif sk.amethystButton(window, delete, "Delete", AmethystDestructive,
      focused = screen.deleteFocus == 1, glyph = "trash"):
    screen.deleteDeck(screen.deleting)
    screen.deleting = -1
  sk.popLayer()

proc asking*(screen: DecksScreen): bool =
  ## The delete dialog is open.
  screen.deleting in 0 ..< screen.decks.len

proc subtitle*(screen: DecksScreen): string =
  ## The title plaque's line under "Decks".
  case screen.decks.len
  of 0: "BUILD YOUR FIRST DECK"
  of 1: "1 DECK"
  else: $screen.decks.len & " DECKS"

proc drawDeckGrid*(app: App, screen: var DecksScreen, view: Vec2,
    opacity = 1'f32, interactive = true, bottom = -1'f32): DecksAction =
  ## The decks, faded to `opacity`: the New Deck slot, then a stack for
  ## every deck, and the delete dialog, the grid scrolling above `bottom`
  ## (the screen's foot by default). Only `interactive` answers the
  ## pointer, as the Binder comes and goes.
  let
    sk = app.sk
    window = app.window
  if not screen.asking:
    screen.deleting = -1
  let asking = interactive and screen.asking
  let
    foot = if bottom < 0: view.y - GridMargin * 0.5'f32 else: bottom
    grid = rect(GridMargin, GridTop, view.x - GridMargin * 2, foot - GridTop)
    columns = gridColumns(grid.w - 24)
    slots = screen.decks.len + 1
    rows = (slots + columns - 1) div columns
    span = columns.float32 * CellSize.x + float32(columns - 1) * ColumnGap
    left = grid.x + (grid.w - span) * 0.5'f32
    content = vec2(grid.w, GridPadding * 2 + rows.float32 * CellSize.y +
      float32(rows - 1) * RowGap)
  if screen.scroll == nil:
    screen.scroll = FrameState()
  if interactive and not asking:
    if window.buttonPressed[MouseLeft] or window.buttonPressed[KeyTab]:
      screen.focusSlot = -1
    var step = 0
    if window.buttonPressed[KeyLeft]: step = -1
    if window.buttonPressed[KeyRight]: step = 1
    if window.buttonPressed[KeyUp]: step = -columns
    if window.buttonPressed[KeyDown]: step = columns
    if step != 0:
      screen.focusSlot = if screen.focusSlot < 0:
        0
      else: clamp(screen.focusSlot + step, 0, slots - 1)
      let
        row = screen.focusSlot div columns
        top = GridPadding + row.float32 * (CellSize.y + RowGap)
      screen.scroll.scrollPos.y = clamp(screen.scroll.scrollPos.y,
        max(0'f32, top + CellSize.y - grid.h), top)
  if interactive:
    let scrolled = screen.scroll.scrollPos
    sk.frameScrollbars(window, screen.scroll, grid, content, vec2(1))
    if asking:
      # The grid holds still under the dialog.
      screen.scroll.scrollPos = scrolled
  template cellAt(slot: int): Vec2 =
    vec2(left + float32(slot mod columns) * (CellSize.x + ColumnGap),
      grid.y + GridPadding + float32(slot div columns) *
      (CellSize.y + RowGap) - screen.scroll.scrollPos.y)
  sk.pushClipRect(grid)
  app.deckGridFade.beginFadeLayer(sk)
  var
    hovered = -1
    hoveredCard: Vec2
  if interactive and not asking and sk.mousePos.overlaps(grid):
    for slot in 0 ..< slots:
      if sk.mousePos.overlaps(rect(cellAt(slot), CellSize)):
        hovered = slot
  when defined(takeScreenshot):
    if existsEnv("CAC_CAPTURE_HOVER") and interactive:
      hovered = parseInt(getEnv("CAC_CAPTURE_HOVER"))
    if existsEnv("CAC_CAPTURE_SCROLL"):
      screen.scroll.scrollPos.y = min(parseFloat(getEnv("CAC_CAPTURE_SCROLL")),
        max(0'f32, content.y - grid.h))
  for slot in 0 ..< slots:
    let
      lift = if slot == hovered: HoverLift else: 0'f32
      cell = cellAt(slot)
      area = rect(cell, CellSize)
    if cell.y > grid.y + grid.h or cell.y + CellSize.y < grid.y:
      continue
    if interactive and (sk.interact(area, not asking).isReleased(window) or
        (not asking and screen.focusSlot == slot and
          (window.buttonReleased[KeyEnter] or window.buttonReleased[KeySpace]))):
      playSound(ClickSound)
      if slot == 0:
        result = DecksNew
      else:
        result = DecksOpen
        screen.opened = slot - 1
    if slot == 0:
      sk.drawNewDeckSlot(cell, slot == hovered, opacity)
      if screen.focusSlot == slot:
        sk.drawAmethystFocus(area, opacity, scale = 1)
      continue
    let
      deck = screen.decks[slot - 1]
      card = cell + vec2(0, ClassRow + ClassGap - lift)
    sk.drawClassBadge(deck.heroClass,
      cell + vec2(CellSize.x * 0.5'f32, ClassRow * 0.5'f32), opacity)
    if slot == hovered:
      sk.drawGlow(card, 0.7 * opacity)
      hoveredCard = card
    sk.drawStack(deck, card, opacity)
    let caption = rect(cell + vec2(0, CellSize.y - NameRow),
      vec2(CellSize.x, NameRow))
    sk.drawAmethystLabel(deck.displayName, caption,
      opacity = opacity, textScale = 36'f32 / 44)
    if screen.focusSlot == slot:
      sk.drawAmethystFocus(area, opacity, scale = 1)

  # The hovered deck's trash button, over its face card.
  if hovered > 0:
    sk.pushLayer(PopupsLayer)
    let
      trash = rect(hoveredCard + vec2(CardSize.x - TrashSize - TrashInset,
        TrashInset), vec2(TrashSize))
      interaction = sk.interact(trash, not asking)
      hot = interaction in {Hovered, Pressed, Held, Released}
    sk.drawRoundRemoveControl(trash, hot)
    sk.popLayer()
    if interaction.isReleased(window):
      playSound(ClickSound)
      screen.askToDelete(hovered - 1)
      # The click opens the dialog, not the deck under the button.
      if result == DecksOpen:
        result = DecksStay
  app.deckGridFade.endFadeLayer(sk, grid, GridFadeWidth)
  sk.popClipRect()

  if screen.error.len > 0:
    sk.drawAmethystGlyph("warning", rect(GridMargin, GridTop - 40, 30, 30), opacity)
    sk.drawAmethystLabel(screen.error,
      rect(GridMargin + 42, GridTop - 40, view.x - GridMargin * 2 - 42, 36),
      "AmethystHelper", opacity = opacity, color = AmethystCopper)
  if asking:
    sk.drawDeleteDialog(window, view, screen)
