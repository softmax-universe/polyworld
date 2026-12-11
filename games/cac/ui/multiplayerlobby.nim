## Roster & Deck Lobby. The relay owns seats, decks and ready state.
import std/options
import bumpy, pixie, silky, vmath, windy
import polyworld/[rooms, sounds]
import ../app, ../core/[core, decks], ../net/multiplayer,
  ../scene/cardrenderer, amethyst, carousel, decksscreen, frontendassets, multiplayerchrome,
  multiplayerhub, singleplayer, deckpanel

type
  MultiplayerLobby* = object
    settingsOpen*, deckOpen*: bool
    botSeat*: int = -1
    rosterScroll, deckScroll: FrameState
    shownDeck: string
  LobbyActionKind* = enum
    LobbyStay, LobbyLeave, LobbyChooseDeck, LobbyReady, LobbyStart,
    LobbyCopyInvite, LobbyResize, LobbyRemove, LobbyTakeSeat, LobbyAddBot,
    LobbyFillBots, LobbySettingsChanged
  LobbyAction* = object
    kind*: LobbyActionKind
    seat*, count*: int
    hero*: HeroClass
  LobbyLayout* = object
    room*, players*, gallery*, deck*, banner*, deckList*, choose*, slots*, fill*,
      leave*, ready*, start*, message*: Rect
    cards*: seq[Rect]
    content*: Vec2
    portrait*: bool

proc lobbyLayout*(view: Vec2, count: int, host: bool): LobbyLayout =
  let footer = view.y - 150
  result.portrait = view.x < 1800 or view.x < view.y * 1.1'f32
  result.room = rect(80, 350, view.x - 160, if result.portrait: 210'f32 else: 112'f32)
  let navigation = navigationLayout(view)
  result.leave = navigation.back
  result.start = navigation.footerAction(580)
  result.ready = if host:
    rect(if result.portrait: navigation.footerAction(360).x
      else: result.start.x - 384, result.leave.y -
      (if result.portrait: 114'f32 else: 0'f32), 360, 88)
    else: navigation.footerAction(360)
  result.message = rect(90, footer - 56, view.x - 180, 40)
  let top = result.room.y + result.room.h + 30
  let bottom = footer - (if result.portrait: 150'f32 else: 76'f32)
  let height = bottom - top
  if result.portrait:
    let rosterHeight = (height - 28) * 0.52'f32
    result.players = rect(80, top, view.x - 160, rosterHeight)
    result.deck = rect(80, top + rosterHeight + 28, view.x - 160,
      height - rosterHeight - 28)
  else:
    let width = (view.x - 190) * 0.62'f32
    result.players = rect(80, top, width, height)
    result.deck = rect(110 + width, top, view.x - width - 190, height)
  let panel = result.players
  let headerY = panel.y + 30
  result.slots = rect(if result.portrait: panel.x + 30 else: panel.x + panel.w - 840,
    headerY + (if result.portrait: 88'f32 else: 0'f32), 400, 84)
  result.fill = rect(panel.x + panel.w - 410, result.slots.y, 380, 84)
  let headerHeight = if result.portrait: 230'f32 else: 142'f32
  result.gallery = rect(panel.x + 30, panel.y + headerHeight,
    panel.w - 60, panel.h - headerHeight - 30)
  result.banner = rect(result.deck.xy + vec2(30, 132),
    vec2(result.deck.w - 60, min(270'f32, result.deck.h * 0.3'f32)))
  result.choose = rect(result.banner.x + result.banner.w - 350,
    result.banner.y + result.banner.h - 102, 330, 82)
  result.deckList = rect(result.deck.x + 30, result.banner.y + result.banner.h + 24,
    result.deck.w - 60, result.deck.y + result.deck.h - result.banner.y - result.banner.h - 54)
  if count <= 0: return
  const Gap = 18'f32
  let visible = min(4, count)
  let rowHeight = min(240'f32,
    (result.gallery.h - Gap * (visible - 1).float32) / visible.float32)
  result.content = vec2(result.gallery.w,
    max(result.gallery.h, count.float32 * (rowHeight + Gap) - Gap))
  for index in 0 ..< count:
    result.cards.add rect(result.gallery.xy + vec2(0, index.float32 * (rowHeight + Gap)),
      vec2(result.gallery.w - 18, rowHeight))

proc lobbyDeck*(snapshot: RoomMessage, participant: uint32,
    ownDeckName = "", ownDeckFace = ""): Option[SavedDeck] =
  ## Read the committed seat, never the deck merely focused in the carousel.
  let seat = snapshot.humanSeatFor(participant)
  if seat < 0: return
  let choice = snapshot.seats[seat].name.seatChoice
  if choice.isNone: return
  var deck = starterDeck(choice.get.heroClass)
  if choice.get.cards.len > 0:
    deck.cards.setLen(0)
    deck.face = ""
    for (name, copies) in choice.get.cards:
      deck.cards.add DeckCard(name: name, copies: copies)
    deck.name = $deck.heroClass & " deck"
  if ownDeckName.len > 0: deck.name = ownDeckName
  if ownDeckFace.len > 0: deck.face = ownDeckFace
  some(deck)

proc lobbyBattleSetup*(snapshot: RoomMessage): BattleSetup =
  ## A pending resize changes the host's draft before the relay's seats.
  ## Render classes from the same confirmed snapshot as those seats.
  result = parseBattleSetup(snapshot.payload)
  if result.classes.len != snapshot.seats.len:
    raise newException(BattleSetupError, "Room settings do not match its seat count")

proc stepper(sk: Silky, window: Window, area: Rect, count: int,
    enabled: bool): int =
  result = count
  sk.drawAmethystLabel("Slots", rect(area.xy, vec2(110, area.h)),
    textScale = 0.72, align = LeftAlign)
  let minus = rect(area.x + 120, area.y + 4, 76, 76)
  let plus = rect(area.x + area.w - 76, area.y + 4, 76, 76)
  if sk.amethystButton(window, minus, "-", kind = AmethystSecondary,
      scale = AmethystArtScale * 0.72'f32, enabled = enabled and count > MinBattlePlayers):
    dec result
  sk.drawAmethystLabel($count, rect(minus.x + 76, area.y,
    max(1'f32, plus.x - minus.x - 76), 84), textScale = 0.86)
  if sk.amethystButton(window, plus, "+", kind = AmethystSecondary,
      scale = AmethystArtScale * 0.72'f32, enabled = enabled and count < MaxBattlePlayers):
    inc result

proc drawLobbySettings*(sk: Silky, window: Window, view: Vec2,
    state: var MultiplayerLobby, roomName: var string, publicRoom: var bool,
    count: int, editable: bool): LobbyAction =
  if not state.settingsOpen: return
  sk.drawRect(vec2(0), view, rgbx(2, 3, 10, 200))
  let area = rect((view - vec2(1080, 620)) * 0.5'f32, vec2(1080, 620))
  sk.drawAmethystHintPanel(area, faceAlpha = 0.95)
  sk.drawAmethystLabel("Room settings", rect(area.xy + vec2(50, 22), vec2(980, 90)),
    font = "AmethystTitle", textScale = 1.15)
  sk.drawAmethystLabel("Room name", rect(area.xy + vec2(60, 140), vec2(960, 54)),
    textScale = 0.86, align = LeftAlign)
  let previousName = roomName
  sk.drawMultiplayerField(window, "lobbyRoomName", roomName,
    rect(area.xy + vec2(60, 210), vec2(960, 76)), enabled = editable)
  if roomName != previousName: result.kind = LobbySettingsChanged
  sk.drawAmethystLabel("Visibility", rect(area.xy + vec2(60, 320), vec2(240, 76)),
    textScale = 0.86, align = LeftAlign)
  for index, label in ["Public", "Private"]:
    if sk.amethystButton(window, rect(area.xy + vec2(320 + index.float32 * 350, 312), vec2(340, 92)),
        label, kind = if publicRoom == (index == 0): AmethystDefault else: AmethystSecondary,
        enabled = editable, textScale = 0.86):
      publicRoom = index == 0
      result.kind = LobbySettingsChanged
  let changed = sk.stepper(window, rect(area.xy + vec2(60, 435), vec2(400, 84)), count, editable)
  if changed != count: result = LobbyAction(kind: LobbyResize, count: changed)
  if sk.amethystButton(window, rect(area.xy + vec2(700, 492), vec2(320, 92)),
      "Close", kind = AmethystSecondary) or window.buttonPressed[KeyEscape]:
    state.settingsOpen = false
    sk.resetInteractions()

proc readyToggle(sk: Silky, window: Window, area: Rect,
    ready, enabled: bool): bool =
  let hit = sk.interact(area, enabled)
  sk.drawAmethystLabel("Ready", rect(area.xy, vec2(area.w - 154, area.h)),
    textScale = 1, color = if enabled: AmethystIvory else: AmethystMuted)
  let track = rect(area.x + area.w - 142, area.y + 14, 128, 64)
  sk.drawPill(track, if ready: rgbx(54, 103, 68, 240) else: rgbx(43, 34, 62, 240))
  sk.roundedStroke(track, 32, 2, amethystTint(AmethystEdge, if enabled: 1'f32 else: 0.4'f32))
  sk.drawPill(rect(track.x + (if ready: 70'f32 else: 8'f32), track.y + 8, 48, 48),
    if enabled: AmethystIvory else: amethystTint(AmethystMuted, 0.5))
  result = hit.isReleased(window)
  if result: playSound(ClickSound)

proc drawBotPicker(sk: Silky, window: Window, view: Vec2,
    state: var MultiplayerLobby): LobbyAction =
  sk.drawRect(vec2(0), view, rgbx(2, 3, 10, 200))
  let area = rect((view - vec2(1120, 740)) * 0.5'f32, vec2(1120, 740))
  sk.drawAmethystHintPanel(area, faceAlpha = 0.95)
  sk.drawAmethystLabel("Add bot", rect(area.xy + vec2(50, 20), vec2(1020, 90)),
    font = "AmethystTitle", textScale = 1.15)
  for hero in HeroClass:
    let card = rect(area.xy + vec2(60 + hero.ord.float32 * 340, 135), vec2(320, 450))
    sk.drawMultiplayerArt(hero.ord + 2, card, radius = 20, gallery = true)
    sk.roundedStroke(card, 20, 2, AmethystEdge)
    if sk.amethystButton(window, rect(card.x + 10, card.y + card.h - 100, card.w - 20, 84),
        $hero, textScale = 0.86):
      result = LobbyAction(kind: LobbyAddBot, seat: state.botSeat, hero: hero)
      state.botSeat = -1
      sk.resetInteractions()
  if sk.amethystButton(window, rect(area.xy + vec2(400, 620), vec2(320, 92)),
      "Cancel", kind = AmethystSecondary) or window.buttonPressed[KeyEscape]:
    state.botSeat = -1
    sk.resetInteractions()

proc panelHeading(sk: Silky, title: string, area: Rect, endX: float32) =
  let width = if title == "Players": 330'f32 else: 480'f32
  sk.drawAmethystLabel(title, rect(area.xy + vec2(34, 22), vec2(width, 90)),
    font = "AmethystTitle", textScale = 1.1, align = LeftAlign)
  if endX > area.x + width + 60:
    sk.drawRect(vec2(area.x + width + 60, area.y + 70),
      vec2(endX - area.x - width - 60, 1.5), amethystTint(AmethystEdge, 0.65))

proc drawRosterSlate(sk: Silky, area: Rect) =
  let ink = rgbx(19, 18, 32, 255)
  sk.drawPill(rect(area.xy, vec2(area.w, 48)), ink)
  sk.drawRect(area.xy + vec2(0, 24), area.wh - vec2(0, 48), ink)
  sk.drawPill(rect(area.x, area.y + area.h - 48, area.w, 48), ink)

proc drawOwnDeck(sk: Silky, window: Window, state: var MultiplayerLobby,
    layout: LobbyLayout, snapshot: RoomMessage, participant: uint32,
    ownDeckName, ownDeckFace: string, enabled, editable, pending: bool): LobbyAction =
  let selected = snapshot.lobbyDeck(participant, ownDeckName, ownDeckFace)
  let banner = layout.banner
  sk.drawAmethystHintPanel(layout.deck, faceAlpha = 0.8)
  sk.panelHeading("Your deck", layout.deck, layout.deck.x + layout.deck.w - 34)
  sk.drawRosterSlate(banner)
  if selected.isSome:
    sk.drawDeckArt(selected.get.faceCard, banner, 24)
  else:
    sk.drawMultiplayerArt(0, banner, radius = 24, banner = true)
  sk.roundedStroke(banner, 24, 2, AmethystEdge)
  let title = if selected.isSome: selected.get.displayName else: "No deck chosen"
  sk.drawAmethystLabel(title,
    rect(banner.x + 28, banner.y + banner.h - 102, banner.w - 400, 82),
    font = "AmethystTitle", textScale = 0.78, align = LeftAlign)
  if sk.amethystButton(window, layout.choose, "Choose deck", textScale = 0.82,
      enabled = enabled and editable and not pending and snapshot.humanSeatFor(participant) >= 0):
    result.kind = LobbyChooseDeck
  if selected.isNone:
    sk.drawAmethystLabel(if snapshot.humanSeatFor(participant) < 0:
        "Take a seat to choose your deck." else: "Choose a deck to see its cards.",
      layout.deckList, font = "AmethystHelper", color = AmethystMuted)
    return
  let deck = selected.get
  let key = snapshot.seats[snapshot.humanSeatFor(participant)].name
  if state.shownDeck != key:
    state.shownDeck = key
    state.deckScroll = FrameState()
  if state.deckScroll == nil: state.deckScroll = FrameState()
  let lines = deck.lines
  const Pitch = 70'f32
  if enabled: sk.scrollFrame(window, state.deckScroll, layout.deckList,
    vec2(layout.deckList.w, lines.len.float32 * Pitch))
  sk.pushClipRect(layout.deckList)
  for index, line in lines:
    let area = rect(layout.deckList.xy + vec2(0, index.float32 * Pitch) -
      state.deckScroll.scrollPos, vec2(layout.deckList.w - 18, 62))
    if area.y + area.h < layout.deckList.y or
        area.y > layout.deckList.y + layout.deckList.h: continue
    let hit = sk.interact(area, enabled)
    sk.drawReadOnlyDeckLine(area, line, hit in {Hovered, Pressed, Held, Released})
  sk.popClipRect()

proc drawLobby*(app: App, state: var MultiplayerLobby, snapshot: RoomMessage,
    participant: uint32, roomName: var string,
    publicRoom: var bool, connected, pending, botsAvailable: bool,
    ownDeckName = "", message = "", ownDeckFace = ""): LobbyAction =
  let
    sk = app.sk
    window = app.window
    setup = snapshot.lobbyBattleSetup()
    view = app.beginSinglePlayer("Multiplayer")
    owner = snapshot.participant == participant
    editable = connected and snapshot.phase == rooms.Lobby
    baseLayout = lobbyLayout(view, snapshot.seats.len, owner)
    enabled = not state.settingsOpen and state.botSeat < 0
    mine = snapshot.humanSeatFor(participant)
    selfReady = snapshot.participantReady(participant)
    navigation = sk.navigationLayout(window)
  var layout = baseLayout
  layout.leave = navigation.back
  layout.start = navigation.footerAction(580)
  layout.ready = navigation.footerAction(360)
  if owner:
    let
      left = layout.start.x - 384 * navigation.unit
      beside = left >= layout.leave.x + layout.leave.w + 24 * navigation.unit
    layout.ready = rect(
      if beside: left
      else: navigation.footerAction(360).x,
      layout.leave.y - (if beside: 0'f32
        else: 114 * navigation.unit), 360 * navigation.unit, layout.leave.h)
  sk.drawMultiplayerStatus(view, connected)
  let bar = layout.room
  sk.drawAmethystHintPanel(bar, faceAlpha = 0.58)
  let
    unit = min(1'f32, (bar.w - 60) / 991)
    centerY = bar.y + (if layout.portrait: bar.h - 60 else: bar.h * 0.5'f32)
    copy = rect(bar.x + bar.w - 30 - 300 * unit, centerY - 42 * unit,
      300 * unit, 84 * unit)
    code = rect(copy.x - 488 * unit, centerY - 38 * unit, 460 * unit, 76 * unit)
    visibility = rect(code.x - 203 * unit, centerY - 30 * unit, 175 * unit, 60 * unit)
  sk.drawAmethystLabel(snapshot.name,
    rect(bar.x + 30, if layout.portrait: bar.y + 8 else: centerY - 44,
      if layout.portrait: bar.w - 60 else: visibility.x - bar.x - 60, 88),
    font = "AmethystTitle", textScale = 0.78, align = LeftAlign)
  sk.drawPill(visibility, rgbx(21, 18, 34, 225))
  sk.roundedStroke(visibility, 30 * unit, 2, amethystTint(AmethystEdge, 0.8))
  sk.drawAmethystLabel(if snapshot.flag: "Public" else: "Private", visibility,
    textScale = 0.7 * unit)
  sk.drawAmethystLabel("Room code: " & snapshot.room,
    code, textScale = 0.86 * unit, align = RightAlign)
  if sk.amethystButton(window, copy, "Copy link", textScale = 0.78 * unit,
      kind = AmethystSecondary, enabled = enabled and connected):
    result.kind = LobbyCopyInvite
  sk.drawAmethystHintPanel(layout.players, faceAlpha = 0.8)
  sk.panelHeading("Players", layout.players, layout.slots.x - 30)
  let changed = sk.stepper(window, layout.slots, snapshot.seats.len,
    enabled and editable and owner and not pending)
  if changed != snapshot.seats.len:
    result = LobbyAction(kind: LobbyResize, count: changed)
  var empty = 0
  for seat in snapshot.seats:
    if seat.owner == 0: inc empty
  if owner and sk.amethystButton(window, layout.fill, "Fill with bots",
      kind = AmethystSecondary, textScale = 0.78,
      enabled = enabled and editable and not pending and empty > 0 and botsAvailable):
    result.kind = LobbyFillBots
  if state.rosterScroll == nil: state.rosterScroll = FrameState()
  if enabled: sk.scrollFrame(window, state.rosterScroll, layout.gallery, layout.content)
  sk.pushClipRect(layout.gallery)
  for index, seat in snapshot.seats:
    let
      row = rect(layout.cards[index].xy - state.rosterScroll.scrollPos, layout.cards[index].wh)
      open = seat.owner == 0
      human = seat.kind == HumanSeat
      self = not open and human and seat.owner == participant
      choice = if not open and human: seat.name.seatChoice else: none(DeckChoice)
      chosen = not open and seat.hasChosenDeck
      hero = if choice.isSome: choice.get.heroClass else: setup.classes[index]
      ready = not open and chosen and (not human or snapshot.participantReady(seat.owner))
      ink = if ready: rgbx(147, 232, 152, 255) else: AmethystCopper
      unit = min(1'f32, row.h / 160)
    if row.y + row.h < layout.gallery.y or row.y > layout.gallery.y + layout.gallery.h:
      continue
    sk.drawRosterSlate(row)
    sk.drawMultiplayerArt(if not chosen: 0 else: hero.ord + 2,
      rect(row.xy, vec2(min(row.w * 0.48'f32, row.h * 2.4'f32), row.h)),
      radius = 24, banner = true)
    if self:
      for pass in countdown(6, 1):
        sk.roundedStroke(row, 24, pass.float32 * 2, amethystTint(AmethystEdge, 0.016))
    sk.roundedStroke(row, 24, if self: 3'f32 else: 2'f32, AmethystEdge)
    if open:
      let width = min(330'f32, row.w * 0.29'f32)
      let right = row.x + row.w - width - 30
      let take = if owner: right - width - 20 else: right
      let y = row.y + (row.h - 84 * unit) * 0.5'f32
      if mine < 0 and sk.amethystButton(window, rect(take, y, width, 84 * unit),
          "Take seat", textScale = 0.86 * unit,
          enabled = enabled and editable and not pending):
        result = LobbyAction(kind: LobbyTakeSeat, seat: index)
      if owner and sk.amethystButton(window, rect(right, y, width, 84 * unit),
          "Add bot", textScale = 0.86 * unit, kind = AmethystSecondary,
          enabled = enabled and editable and not pending and botsAvailable):
        state.botSeat = index
        sk.resetInteractions()
      if mine >= 0:
        let x = row.x + row.w * 0.43'f32
        sk.drawAmethystLabel("Available seat", rect(x, row.y,
          (if owner: right - x - 20 else: row.x + row.w - x - 30), row.h),
          textScale = 0.8 * unit, align = LeftAlign, color = AmethystMuted)
    else:
      var name = seat.name
      if human:
        for player in snapshot.participants:
          if player.id == seat.owner: name = player.name
      let
        x = row.x + row.w * 0.43'f32
        textWidth = row.w * 0.32'f32 - 30
        y = row.y + (row.h - 158 * unit) * 0.5'f32
        role = if human and seat.owner == snapshot.participant:
            (if self: "Host / You" else: "Host")
          elif self: "You" else: ""
      sk.drawAmethystLabel(name, rect(x, y, textWidth, 66 * unit),
        font = "AmethystTitle", textScale = 0.9 * unit, align = LeftAlign)
      let deckName = if not chosen: "No deck chosen"
        elif self and ownDeckName.len > 0: ownDeckName
        elif choice.isSome and choice.get.cards.len > 0: $hero & " deck"
        else: $hero & " Starter"
      let glyph = 34 * unit
      if chosen:
        sk.drawAmethystGlyph(["class-archer", "class-warrior", "class-mage"][hero.ord],
          rect(x, y + 74 * unit, glyph, glyph))
      sk.drawAmethystLabel(deckName,
        rect(x + (if chosen: 46 * unit else: 0), y + 66 * unit,
          textWidth - (if chosen: 46 * unit else: 0), 50 * unit),
        textScale = 0.73 * unit, align = LeftAlign)
      if role.len > 0:
        sk.drawAmethystLabel(role, rect(x, y + 118 * unit, textWidth, 38 * unit),
          textScale = 0.6 * unit, align = LeftAlign, color = AmethystMuted)
      let statusX = row.x + row.w * 0.76'f32
      sk.drawRect(vec2(statusX - 20, row.y + 36 * unit),
        vec2(1.5, row.h - 72 * unit), amethystTint(AmethystEdge, 0.5))
      sk.drawPill(rect(statusX, row.y + row.h * 0.5'f32 - 11 * unit,
        22 * unit, 22 * unit), ink)
      sk.drawAmethystLabel(if ready: "Ready" else: "Not ready",
        rect(statusX + 36 * unit, row.y, row.w * 0.24'f32 - 100 * unit, row.h),
        textScale = 0.82 * unit, color = ink, align = LeftAlign)
      if owner and not self:
        let remove = rect(row.x + row.w - 82 * unit,
          row.y + (row.h - 64 * unit) * 0.5'f32, 64 * unit, 64 * unit)
        let hit = sk.interact(remove, enabled and editable and not pending)
        sk.drawRoundRemoveControl(remove, hit in {Hovered, Released}, cross = true)
        if hit.isReleased(window):
          result = LobbyAction(kind: LobbyRemove, seat: index)
          playSound(ClickSound)
  sk.popClipRect()
  let deckAction = sk.drawOwnDeck(window, state, layout, snapshot, participant,
    ownDeckName, ownDeckFace, enabled, editable, pending)
  if deckAction.kind != LobbyStay: result = deckAction
  if sk.drawNavigationBack(window, enabled, caption = "Leave room") or (enabled and window.buttonPressed[KeyEscape]):
    result.kind = LobbyLeave
  if sk.readyToggle(window, layout.ready, selfReady,
      enabled and editable and not pending and snapshot.canReady(participant)):
    result.kind = LobbyReady
  if owner and sk.amethystButton(window, layout.start, "Start battle",
      kind = AmethystDefault, enabled = enabled and editable and not pending and snapshot.allPlayersReady,
      textScale = navigation.unit, scale = AmethystArtScale * navigation.unit):
    result.kind = LobbyStart
  if message.len > 0:
    sk.drawAmethystLabel(message, layout.message, font = "AmethystHelper", color = AmethystCopper)
  let step = sk.drawFlowBreadcrumb(window, vec2(view.x * 0.5'f32, 218),
    MultiplayerSteps, 1, enabled, clickableThrough = 0)
  if step == 0: result.kind = LobbyLeave
  if sk.drawMultiplayerGear(window, view, enabled):
    state.settingsOpen = true
    sk.resetInteractions()
  if state.botSeat >= 0:
    let action = sk.drawBotPicker(window, view, state)
    if action.kind != LobbyStay: result = action
  if state.settingsOpen:
    let action = sk.drawLobbySettings(window, view, state, roomName, publicRoom,
      snapshot.seats.len, editable and owner)
    if action.kind != LobbyStay: result = action
  sk.endUiWithFaces()
