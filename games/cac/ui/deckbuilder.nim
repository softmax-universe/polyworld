## The deck screens together: the Decks screen, and the deck builder that
## comes in over it when a deck is opened or started. Opening one, the decks
## fade, the closed binder flies in and its cover opens; going back, the
## cover closes, the binder leaves and the decks fade in again.
##
## The builder is three columns: the open binder fills the left and middle
## ones, under the deck's name; the right one holds the card previewer, the
## deck list, and Back and Save at the bottom. A card clicked in the binder
## goes into the deck and a line clicked in the list comes out. Changes are
## kept only by Save; Back (or Escape) leaves them, and a new deck never
## saved isn't kept.
import
  std/[options, unicode],
  bumpy, pixie, silky, vmath, windy,
  polyworld/[chrome, sounds, webfields],
  ../app, ../core/[core, cardset, decks], ../scene/cardrenderer, binder,
  deckpanel, decksscreen, hud

when defined(takeScreenshot):
  import std/os

const
  FadeSeconds = 0.3  ## The decks fading out.
  ArriveDelay = 0.15  ## The binder sets off as the decks fade.
  ReturnDelay = LeaveSeconds * 0.6
    ## Into the binder's leaving, the decks start fading in.
  ReturnSeconds = 0.35
  OpeningSeconds = ArriveDelay + ArriveSeconds + OpenSeconds
  ClosingSeconds = CloseSeconds + ReturnDelay + ReturnSeconds
  ColumnTop = 40'f32  ## The right column starts at the top of the screen.
  NameField = "deck-name"
  NameFont = "TurnState"  ## Grenze at 45: the field fits the title's place.
  PlaquePanelMiddle = 70'f32  ## The plaque's middle panel, down from its top.
  MaxNameLength = 40  ## Characters.
  ActionSize = vec2(240, 88)  ## Back and Save, under the deck list.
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
  builder.phase = OpeningBinder
  builder.since = now

proc save(builder: var DeckBuilder, now: float): bool =
  ## Keeps the deck as it now is; false, and says why, when it can't.
  let problem = builder.decks.keepDeck(builder.kept, builder.binder.deck)
  if problem.len > 0:
    builder.panel.notify(problem, now)
    return false
  true

proc actionRects(view: Vec2): tuple[back, save: Rect] =
  ## Back and Save, side by side at the bottom of the right column.
  let
    column = rightColumn(view, ColumnTop)
    y = column.y + column.h - ActionSize.y
  result.save = rect(column.x + column.w - ActionSize.x, y, ActionSize.x,
    ActionSize.y)
  result.back = rect(result.save.x - ActionGap - ActionSize.x, y,
    ActionSize.x, ActionSize.y)

proc panelColumn(view: Vec2): Rect =
  ## The right column over Back and Save.
  result = rightColumn(view, ColumnTop)
  result.h -= ActionSize.y + ActionGap

proc actionButton(sk: Silky, window: Window, area: Rect, label: string,
    enabled, lit: bool, opacity: float32): bool =
  ## A button under the deck list, faded to `opacity`. A `lit` one, Save,
  ## shows its brighter plate always, and glows under the pointer.
  let
    interaction = sk.interact(area, enabled)
    hovered = interaction in {Hovered, Pressed, Held, Released}
    tint = faded(rgbx(255, 255, 255, 255), opacity)
  if lit and enabled and hovered:
    sk.drawSprite("deck-glow", area.xy - vec2(30), area.wh + vec2(60),
      faded(HudGold, 0.65 * opacity))
  sk.hudSprite(
    if not enabled: "button-disabled"
    elif lit or hovered: "button-hover"
    else: "button", area.xy, area.wh, tint)
  if lit and enabled:
    # The plate again, added over itself: silky blends premultiplied, so a
    # tint with no alpha adds light in the plate's own shape, brighter
    # under the pointer. No other image is needed in the full UI atlas.
    let gain = (if hovered: 0.55'f32 else: 0.32'f32) * opacity
    sk.hudSprite("button-hover", area.xy, area.wh, rgbx(uint8(255 * gain),
      uint8(255 * gain), uint8(255 * gain), 0))
  if lit and enabled:
    # A shadow keeps the label clear of the brighter plate.
    sk.drawLabel(label, area.xy + vec2(12, 2), area.wh - vec2(24, 0),
      faded(rgbx(30, 16, 6, 220), opacity), "Heading", CenterAlign)
  sk.drawLabel(label, area.xy + vec2(12, 0), area.wh - vec2(24, 0),
    faded(if not enabled: HudMuted
      elif lit: rgbx(255, 251, 240, 255)
      else: HudIvory, opacity), "Heading", CenterAlign)
  result = interaction.isReleased(window)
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
    title = plaqueTitleRect(view, center)
    plaque = plaqueRect(view, center)
    height = sk.atlas.fonts[NameFont].lineHeight +
      sk.theme.padding.float32 * 2
    # The field fills the plaque's middle panel, between its arms, and is
    # what a click opens: the press lands in it and places its cursor.
    field = rect(center - plaque.w * 0.28'f32,
      plaque.y + PlaquePanelMiddle - height * 0.5'f32, plaque.w * 0.56'f32,
      height)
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
  # How to finish goes under the plaque.
  let style = sk.textStyle
  sk.drawDeckMenuHeader(view, "", "", center, showTitle = false)
  sk.drawLabel("Enter to keep  /  Escape to undo", vec2(plaque.x,
    plaque.y + plaque.h), vec2(plaque.w, 36), HudMuted, "Prompt", CenterAlign)
  sk.textStyle = NameFont
  sk.at = field.xy
  sk.webField(window, NameField, builder.draft, field.wh)
  sk.textBox(window, NameField, builder.draft, field.w, field.h,
    wrapWords = false, singleLine = true, submitOnEnter = true)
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
    decksOpacity = 1 - smooth(elapsed / FadeSeconds)
    arrive = easeOut((elapsed - ArriveDelay) / ArriveSeconds)
    open = easeInOut((elapsed - ArriveDelay - ArriveSeconds) / OpenSeconds)
  of BinderOpen:
    arrive = 1
    open = 1
  of ClosingBinder:
    open = 1 - easeInOut(elapsed / CloseSeconds)
    arrive = 1 - easeIn((elapsed - CloseSeconds) / LeaveSeconds)
    decksOpacity = smooth((elapsed - CloseSeconds - ReturnDelay) /
      ReturnSeconds)
  let
    building = builder.phase == BinderOpen
    # Asked before anything draws: Escape that closes the delete dialog,
    # the class combo or the name field doesn't leave too.
    canLeave = (building and not builder.naming and not builder.panel.choosing) or
      (builder.phase == ShowingDecks and not builder.decks.asking)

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
    # The Decks screen: its title, and Back to the main menu, where the
    # builder's Back is.
    sk.drawDeckMenuHeader(view, "Decks", builder.decks.subtitle)
    if sk.actionButton(window, actionRects(view).back, "Back", canLeave,
        lit = false, decksOpacity) or
        (canLeave and window.buttonPressed[KeyEscape]):
      result = true
  else:
    # The builder: Back leaves the changes, Save keeps them; both close it.
    builder.drawNamePlate(sk, window, view, building, now)
    let
      actions = actionRects(view)
      leaving = sk.actionButton(window, actions.back, "Back", canLeave,
        lit = false, open) or (canLeave and window.buttonPressed[KeyEscape])
      saving = sk.actionButton(window, actions.save, "Save", canLeave,
        lit = true, open)
    if (saving and builder.save(now)) or leaving:
      builder.phase = ClosingBinder
      builder.since = now
  sk.endUiWithFaces()
