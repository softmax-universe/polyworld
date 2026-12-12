## The deck screens together: the Decks screen, and the deck builder that
## comes in over it when a deck is opened or started. Opening one, the decks
## fade, the closed binder flies in and its cover opens; going back, the
## cover closes, the binder leaves and the decks fade in again.
##
## The builder is three columns: the open binder fills the left and middle
## ones, under the deck's name; the right one holds the card previewer, the
## deck list, with Save below it and Back at the bottom-left. A card clicked in the binder
## goes into the deck and a line clicked in the list comes out. Changes are
## kept only by Save; Back (or Escape) leaves them, and a new deck never
## saved isn't kept.
import
  std/[options, unicode],
  bumpy, pixie, silky, vmath, windy,
  polyworld/[sounds, webfields],
  ../app, ../core/[core, cardset, decks], ../scene/cardrenderer, binder,
  deckpanel, decksscreen, amethyst, navigation, transitions

when defined(takeScreenshot):
  import std/os

const
  ArriveDelay = 0.15  ## The binder sets off as the decks fade.
  ReturnDelay = LeaveSeconds * 0.6
    ## Into the binder's leaving, the decks start fading in.
  ReturnSeconds = 0.35
  OpeningSeconds = ArriveDelay + ArriveSeconds + OpenSeconds
  ClosingSeconds = CloseSeconds + ReturnDelay + ReturnSeconds
  ColumnTop = 40'f32  ## The right column starts at the top of the screen.
  NameField = "deck-name"
  NameFont = "AmethystTitle"
  MaxNameLength = 40  ## Characters.
  ActionSize = vec2(240, 88)  ## Shared Back and Save button dimensions.
  ActionGap = 24'f32

type
  BuilderPhase = enum
    ShowingDecks, OpeningBinder, BinderOpen, ClosingBinder

  DeckBuilder* = object
    decks: DecksScreen
    binder: Binder
    panel: DeckPanel
    kept: int  ## The deck's place among the kept decks; -1 until it's kept.
    phase: BuilderPhase
    since: float  ## When the phase began, in seconds.
    naming: bool  ## The deck's name is being edited.
    draft: string  ## The name as it is being typed.
    actionFocus: int = -1  ## Keyboard focus; -1 is pointer navigation.

proc status*(builder: DeckBuilder): string =
  ## The screen showing, for the browser's status line and its tests.
  case builder.phase
  of ShowingDecks: "DecksMenu"
  of OpeningBinder: "BinderOpening"
  of BinderOpen: "BinderMenu / " & $builder.binder.section
  of ClosingBinder: "BinderClosing"

proc openDecks*(builder: var DeckBuilder) =
  ## The Decks screen, its decks read afresh.
  builder = DeckBuilder()
  builder.decks.loadDecks()
  # Drawn now, rather than as the first deck is opened.
  prepareBinderArt()

proc showBinder(builder: var DeckBuilder, deck: SavedDeck, kept: int,
    now: float) =
  builder.binder = openBinder(deck)
  builder.panel = DeckPanel()
  builder.kept = kept
  builder.naming = false
  builder.actionFocus = -1
  builder.phase = OpeningBinder
  builder.since = now

proc save(builder: var DeckBuilder, now: float): bool =
  ## Keeps the deck as it now is; false, and says why, when it can't.
  let problem = builder.decks.keepDeck(builder.kept, builder.binder.deck)
  if problem.len > 0:
    builder.panel.notify(problem, now)
    return false
  true

proc actionRects*(view: Vec2): tuple[back, save: Rect] =
  let navigation = navigationLayout(view)
  result.back = navigation.back
  result.save = navigation.footerAction(240)

proc deckSelectionBackRect*(view: Vec2): Rect =
  ## The overview's lone action uses the shared bottom-left anchor.
  actionRects(view).back

proc panelColumn(view: Vec2): Rect =
  ## The right column over Save.
  result = rightColumn(view, ColumnTop)
  result.h -= ActionSize.y + ActionGap

proc actionButton(sk: Silky, window: Window, area: Rect, label: string,
    enabled, lit: bool, opacity: float32, focused = false): bool =
  ## Existing hit bounds, painted face/frame, independent focus, fresh type.
  var
    interaction = sk.interact(area, enabled)
    focus = focused and enabled
  when defined(takeScreenshot):
    if lit or getEnv("CAC_CAPTURE_PAGE") == "decks":
      case getEnv("CAC_CAPTURE_ACTION")
      of "hover": interaction = Hovered
      of "pressed": interaction = Held
      of "focus": focus = true
      of "focus-hover":
        focus = true
        interaction = Hovered
      of "disabled":
        interaction = Disabled
        focus = false
      else: discard
  let fit = min(1'f32, min(area.w / ActionSize.x, area.h / ActionSize.y))
  # Modal/animation input locks do not make an otherwise available action
  # visually disabled. Keep its normal frame and label while clicks are blocked.
  sk.paintAmethystButton(area, label, if enabled: interaction else: None,
    kind = if lit: AmethystDefault else: AmethystSecondary,
    focused = focus,
    keyHeld = focus and (window.buttonDown[KeyEnter] or window.buttonDown[KeySpace]),
    opacity = opacity, textScale = fit, scale = AmethystArtScale * fit)
  result = enabled and (interaction.isReleased(window) or
    (focus and (window.buttonReleased[KeyEnter] or window.buttonReleased[KeySpace])))
  if result:
    playSound(ClickSound)

when defined(takeScreenshot):
  proc captureDelete*(builder: var DeckBuilder) =
    builder.decks.askToDelete(0)

  proc captureBinder*(builder: var DeckBuilder, phase: string,
      elapsed, now: float, flipTo: int) =
    ## For screenshots: the first deck's binder, `elapsed` seconds into
    ## `phase` (opening, open, closing, flip, or new for a new deck).
    if phase == "new":
      builder.showBinder(newDeck(), -1, now - elapsed)
    else:
      builder.showBinder(builder.decks.decks[0], 0, now - elapsed)
    case phase
    of "opening": discard
    of "closing": builder.phase = ClosingBinder
    else:
      builder.phase = BinderOpen
      if phase == "flip":
        builder.binder.captureFlip(flipTo, elapsed, now)

proc smooth(t: float): float32 =
  let x = clamp(t, 0, 1).float32
  x * x * (3 - 2 * x)

proc easeOut(t: float): float32 =
  let x = clamp(t, 0, 1).float32
  1 - (1 - x) * (1 - x) * (1 - x)

proc easeIn(t: float): float32 =
  let x = clamp(t, 0, 1).float32
  x * x * x

proc easeInOut(t: float): float32 =
  let x = clamp(t, 0, 1).float32
  if x < 0.5: 4 * x * x * x else: 1 - (2 - 2 * x) * (2 - 2 * x) * (2 - 2 * x) / 2

proc addCard(builder: var DeckBuilder, card: Card, now: float) =
  ## Puts a copy of `card` into the deck, or says why it can't go in.
  case builder.binder.deck.addCard(card)
  of CardAdded:
    playSound(ClickSound)
  of TooManyCopies:
    playSound(ErrorSound)
    builder.panel.notify("No more than " & $MaxCopies & " copies of " &
      card.name & ".", now)
  of DeckFull:
    playSound(ErrorSound)
    builder.panel.notify("A deck holds " & $DeckSize & " cards.", now)

proc drawNamePlate(builder: var DeckBuilder, sk: Silky, window: Window,
    view: Vec2, interactive: bool, now: float) =
  ## The deck's name, over the binder. A click edits it; Enter or a click
  ## anywhere else keeps the new name, and Escape the old one.
  let
    center = bookCenter(view)
    field = plaqueTitleRect(view, center)
    pointed = interactive and sk.mousePos.overlaps(field)
  if not builder.naming and interactive:
    # On a touchscreen the name is also a real text box, so the tap that
    # renames it opens the keyboard (see webField).
    var shown = builder.binder.deck.name
    sk.at = field.xy
    if sk.webField(window, NameField, shown, field.wh):
      builder.naming = true
      builder.draft = builder.binder.deck.name
  if not builder.naming and pointed and sk.buttonPressed[MouseLeft]:
    builder.naming = true
    builder.draft = builder.binder.deck.name
  if not builder.naming:
    sk.drawDeckMenuHeader(view, builder.binder.deck.displayName,
      if pointed: "CLICK TO RENAME" else: "DECK", center)
    return
  let style = sk.textStyle
  sk.drawDeckMenuHeader(view, "", "", center, showTitle = false,
    highlighted = true)
  sk.amethystNameField(window, NameField, builder.draft, field, NameFont)
  sk.textStyle = style
  let state = textBoxStates[NameField]
  if window.buttonPressed[KeyEscape]:
    state.focused = false
    builder.naming = false
  elif state.submitted or not state.focused:
    state.focused = false
    builder.naming = false
    var name = builder.draft.strip()
    if name.runeLen > MaxNameLength:
      name = name.runeSubStr(0, MaxNameLength)
    if name.len > 0:
      builder.binder.deck.name = name

proc drawDeckBuilder*(app: App, builder: var DeckBuilder, skyTime: float32,
    now: float): bool =
  ## One frame of the deck screens, `now` in seconds; true when the player
  ## leaves them.
  let
    sk = app.sk
    window = app.window
    view = app.beginDeckMenu(skyTime)
  if builder.phase == OpeningBinder and now - builder.since >= OpeningSeconds:
    builder.phase = BinderOpen
  elif builder.phase == ClosingBinder and
      now - builder.since >= ClosingSeconds:
    builder.phase = ShowingDecks
  let elapsed = now - builder.since
  var arrive, open, decksOpacity: float32
  case builder.phase
  of ShowingDecks:
    decksOpacity = 1
  of OpeningBinder:
    decksOpacity = 1 - uiFade(elapsed)
    arrive = easeOut((elapsed - ArriveDelay) / ArriveSeconds)
    open = easeInOut((elapsed - ArriveDelay - ArriveSeconds) / OpenSeconds)
  of BinderOpen:
    arrive = 1
    open = 1
  of ClosingBinder:
    open = 1 - easeInOut(elapsed / CloseSeconds)
    arrive = 1 - easeIn((elapsed - CloseSeconds) / LeaveSeconds)
    decksOpacity = uiFade(elapsed - CloseSeconds - ReturnDelay, ReturnSeconds)
  let
    building = builder.phase == BinderOpen
    # Asked before anything draws: Escape that closes the delete dialog,
    # the class combo or the name field doesn't leave too.
    canLeave = (building and not builder.naming and not builder.panel.choosing) or
      (builder.phase == ShowingDecks and not builder.decks.asking)

  if not canLeave or window.buttonPressed[MouseLeft] or
      (not building and (window.buttonPressed[KeyLeft] or
        window.buttonPressed[KeyRight] or window.buttonPressed[KeyUp] or
        window.buttonPressed[KeyDown])):
    builder.actionFocus = -1
  if canLeave and window.buttonPressed[KeyTab]:
    let count = if building: 2 else: 1
    let backwards = window.buttonDown[KeyLeftShift] or window.buttonDown[KeyRightShift]
    builder.actionFocus =
      if builder.actionFocus < 0: (if backwards: count - 1 else: 0)
      else: (builder.actionFocus + (if backwards: count - 1 else: 1)) mod count

  if builder.phase != ShowingDecks:
    let pick = app.drawBinder(builder.binder, view, arrive, open,
      building and not builder.panel.choosing, now)
    if pick.clicked.isSome:
      builder.addCard(pick.clicked.get, now)
    var pointed = pick.hovered
    when defined(takeScreenshot):
      # CAC_CAPTURE_POINT: a card for the previewer.
      if existsEnv("CAC_CAPTURE_POINT"):
        pointed = some(baseCardNamed(getEnv("CAC_CAPTURE_POINT")))
    case sk.drawDeckPanel(window, builder.panel, builder.binder.deck,
      panelColumn(view), open, building, pointed, now)
    of NothingChanged, CardRemoved: discard
    of ClassChanged:
      builder.binder.flipToClass(builder.binder.deck.heroClass, now)
  if decksOpacity > 0:
    case app.drawDeckGrid(builder.decks, view, decksOpacity,
      builder.phase == ShowingDecks,
      bottom = actionRects(view).back.y - ActionGap)
    of DecksStay: discard
    of DecksNew:
      builder.showBinder(newDeck(), -1, now)
    of DecksOpen:
      builder.showBinder(builder.decks.decks[builder.decks.opened],
        builder.decks.opened, now)

  if decksOpacity >= 0.5:
    # The overview's unframed heading and shared Back action.
    sk.drawDeckSelectionHeader(view, builder.decks.subtitle, decksOpacity)
    if sk.drawNavigationBack(window, canLeave, focused = builder.actionFocus == 0,
        opacity = decksOpacity) or
        (canLeave and window.buttonPressed[KeyEscape]):
      result = true
  else:
    # The builder: Back leaves the changes, Save keeps them; both close it.
    builder.drawNamePlate(sk, window, view, building, now)
    let
      navigation = sk.navigationLayout(window)
      actions = (back: navigation.back, save: navigation.footerAction(240))
      leaving = sk.actionButton(window, actions.back, "Back", canLeave,
        lit = false, open, focused = builder.actionFocus == 0) or
        (canLeave and window.buttonPressed[KeyEscape])
      saving = sk.actionButton(window, actions.save, "Save", canLeave,
        lit = true, open, focused = builder.actionFocus == 1)
    if (saving and builder.save(now)) or leaving:
      builder.phase = ClosingBinder
      builder.since = now
  sk.endUiWithFaces()
