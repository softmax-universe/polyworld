## Main menu, local setup and shared Polyworld room lifecycle for CaC.
import
  std/[options, os, strutils, tables, times, uri],
  bumpy, chroma, opengl, pixie, silky, vmath, windy,
  polyworld/[chrome, connections, homes, lobbies, menus, policies,
    roomclients, rooms, sounds, viewers],
  app, scene/cardrenderer, core/[battlesetup, decks, replays, sessions, sim], net/[multiplayer, web],
  ui/[amethyst, deckbuilder, multiplayerhub, multiplayerlobby, opponents, settings, singleplayer, transitions], homes as cacHomes

when not defined(emscripten):
  import polyworld/displays, replaylibraries, replaymenus, replaysettings

type
  DeckMenu = enum
    ## The deck screens, which open over the home page.
    NoDeckMenu, DecksMenu
  FrontendKind* = enum
    ExitFrontend, LocalFrontend, NetworkFrontend, ReplayFrontend
  FrontendResult* = object
    kind*: FrontendKind
    seats*: seq[sim.Seat]
    humanSeat*: int
    network*: NetworkMatch
    botSources*, playerNames*: seq[string]
    seed*: int64
    replayPath*: string
  FrontendState = object
    initialized: bool
    setup: BattleSetup
    localPolicies, networkPolicies: seq[LocalPolicy]
    humanSeat: int
    roomName, roomNameDefault: string
    pendingInvite: string
    publicRoom: bool
    browsingReplays: bool
    when not defined(emscripten):
      replayBrowser: ReplayBrowserState
    playerDecks: seq[SavedDeck]  ## The player's decks that can be played.
    unplayableDecks: int  ## Kept decks that can't be, yet.
    humanDeck: int
      ## The player's deck in `playerDecks`, or -1 for their class's precon.
    humanDeckName: string  ## Its name, to find it again among fresh decks.
    onlineDeckName, onlineDeckFace: string
    onlineSeatName: string
      ## The seat name the player last chose in a room (see
      ## `humanSeatName`), claimed again as they join or change seats.

var frontendState: FrontendState

when defined(takeScreenshot):
  const CaptureClock = 1000.0
    ## Captures stop the deck screens' clock, at a moment they choose.

proc eligibleName(name: string): bool =
  ## Keep the relay name limits; the default Player identity is valid.
  validName(name) and name.len <= 64

proc defaultRoomName(name: string): string =
  ## Names new rooms after the chosen player identity.
  if eligibleName(name): name & "'s room" else: ""

proc bundledPolicies(appDir: string): seq[LocalPolicy] =
  ## Read the same bundled policies on native and browser builds.
  for index, file in DefaultBots:
    let path = appDir / "players" / file
    if fileExists(path):
      result.add LocalPolicy(
        name: ["Archer bot", "Warrior bot", "Mage bot", "Mixed bot"][index],
        bytes: readPolicyBytes(path))

proc policySources(policies: seq[LocalPolicy]): seq[string] =
  ## Pass sources only to local policy compilation, never to the relay.
  for policy in policies:
    result.add policy.bytes

proc loadPlayerDecks() =
  ## Reads the player's decks for their seat's selector: those that can be
  ## played. The deck they chose stays chosen if it still can be.
  frontendState.playerDecks.setLen(0)
  frontendState.unplayableDecks = 0
  let kept =
    try: decodeDecks(getConfig(AppName, DecksFile))
    except DecksError: @[]
  for deck in kept:
    if deck.isPlayable:
      frontendState.playerDecks.add deck
    else:
      inc frontendState.unplayableDecks
  let decks = frontendState.playerDecks
  if frontendState.humanDeck notin 0 ..< decks.len or
      decks[frontendState.humanDeck].name != frontendState.humanDeckName:
    frontendState.humanDeck = -1
    for index, deck in decks:
      if deck.name == frontendState.humanDeckName:
        frontendState.humanDeck = index
        break

proc openSinglePlayer(): SinglePlayerScreen =
  loadPlayerDecks()
  let
    seat = max(0, frontendState.humanSeat)
    owned =
      try: decodeDecks(getConfig(AppName, DecksFile))
      except DecksError: @[]
  var selected = -1
  for index, deck in owned:
    if frontendState.humanDeckName.len > 0 and
        deck.name == frontendState.humanDeckName:
      selected = index
      break
  result = initSinglePlayer(owned, selected,
    frontendState.setup.classes[min(seat, frontendState.setup.classes.high)])
  # The lobby and battle setup keep their playable-only index. The carousel
  # also includes drafts, so map each playable entry back into that list.
  var playableIndex = 0
  for entry in result.decks.mitems:
    if entry.starter:
      continue
    if entry.deck.isPlayable:
      entry.savedIndex = playableIndex
      inc playableIndex
    else:
      entry.savedIndex = -1

proc onlineSeatName(seat: int): string =
  ## A room seat starts empty of a deck until Use deck is committed.
  discard seat
  if frontendState.onlineSeatName.len > 0: frontendState.onlineSeatName else: "Human"

proc localSelection(name: string): FrontendResult =
  ## Pack occupied lobby slots into the game's contiguous player order.
  frontendState.setup.validateBattleSetup()
  result.kind = LocalFrontend
  result.humanSeat = -1
  result.seed = frontendState.setup.seed.int64
  for index, heroClass in frontendState.setup.classes:
    if index == frontendState.humanSeat:
      result.humanSeat = result.seats.len
      result.playerNames.add name
      result.botSources.add ""
      if frontendState.humanDeck in 0 ..< frontendState.playerDecks.len:
        # The player's own deck, rather than their class's precon.
        let deck = frontendState.playerDecks[frontendState.humanDeck]
        result.seats.add sim.Seat(heroClass: deck.heroClass,
          deck: deck.deckList)
        continue
    elif frontendState.localPolicies[index].bytes.len > 0:
      result.playerNames.add frontendState.localPolicies[index].name
      result.botSources.add frontendState.localPolicies[index].bytes
    else:
      continue
    result.seats.add precon(heroClass)

proc removePlayerPicker(sk: Silky, window: Window,
    ui: var LobbyUi): SlotChoice =
  ## Lets the host release any guest slot without removing their other seats.
  sk.pushLayer(PopupsLayer)
  let
    view = window.size.vec2 / sk.uiScale
    at = (view - vec2(520, 220)) * 0.5'f
  discard sk.interact(rect(vec2(0), view), true)
  sk.drawRect(vec2(0), view, rgbx(0, 0, 0, 180))
  sk.lobbyPanel(at, vec2(520, 220))
  sk.lobbyLabel("Remove player from this slot?", at + vec2(24, 24), 472,
    "LobbyHeading")
  if sk.lobbyButton("Remove player", at + vec2(24, 132), 226, "minus"):
    result = SlotChoice(chosen: true, clear: true)
  if sk.lobbyButton("Cancel", at + vec2(270, 132), 226, "arrow_left") or
    window.buttonPressed[KeyEscape]:
      ui.selectedSeat = -1
  sk.popLayer()

proc runFrontend*(app: App, connection: var Connection,
    returnToLobby = false): FrontendResult =
  ## Keep the window and room alive while selecting the next playable battle.
  let
    window = app.window
    sk = app.sk
    bots = bundledPolicies(app.appDir)
    initialEntry = not frontendState.initialized
    gameDefaultFont = sk.atlas.fonts["Default"]
    gameHeadingFont = sk.atlas.fonts["H1"]
    gameHudFont = sk.atlas.fonts["Hud"]
    gameSmallFont = sk.atlas.fonts["Small"]
  # A press-activated battle menu may return while its pointer is still held.
  # Drain that input before installing the new screen's release-based buttons.
  window.onFrame = nil
  window.onButtonPress = nil
  while not window.closeRequested and (
    window.buttonDown[MouseLeft] or window.buttonReleased[MouseLeft] or
    window.buttonDown[MouseRight] or window.buttonReleased[MouseRight] or
    window.buttonDown[MouseMiddle] or window.buttonReleased[MouseMiddle]):
      connection.pump()
      pollEvents()
      waitForDisplay()
  # Shared settings need menu-sized fonts; the card HUD keeps larger originals.
  sk.atlas.fonts["Default"] = sk.atlas.fonts["MenuDefault"]
  sk.atlas.fonts["H1"] = sk.atlas.fonts["MenuHeading"]
  sk.atlas.fonts["Hud"] = sk.atlas.fonts["MenuHud"]
  sk.atlas.fonts["Small"] = sk.atlas.fonts["MenuSmall"]
  sk.resetInteractions()
  defer:
    sk.atlas.fonts["Default"] = gameDefaultFont
    sk.atlas.fonts["H1"] = gameHeadingFont
    sk.atlas.fonts["Hud"] = gameHudFont
    sk.atlas.fonts["Small"] = gameSmallFont
  template preferences: untyped = app.preferences
  if preferences.name.strip().len == 0:
    preferences.name = "Player"
  if not frontendState.initialized:
    frontendState = FrontendState(initialized: true,
      setup: app.options.initialBattleSetup(),
      humanSeat: app.options.initialMenuHumanSeat(), publicRoom: true)
    frontendState.roomNameDefault = defaultRoomName(preferences.name)
    frontendState.roomName = frontendState.roomNameDefault
    when not defined(emscripten):
      frontendState.replayBrowser = initReplayBrowser(Library)
    frontendState.localPolicies.setLen(frontendState.setup.classes.len)
    var botIndex = 0
    for index in 0 ..< frontendState.localPolicies.len:
      if index == frontendState.humanSeat:
        continue
      if botIndex < app.options.botPaths.len:
        let path = app.options.botPaths[botIndex]
        frontendState.localPolicies[index] = LocalPolicy(
          name: path.extractFilename(), bytes: readPolicyBytes(path))
        inc botIndex
      elif bots.len > 0:
        frontendState.localPolicies[index] = bots[index mod bots.len]
  var
    activeConnection = connection
    page = if returnToLobby: LobbyMenu else: HomeMenu
    error = app.preferenceError
    prepared: NetworkMatch
    preparedRevision, viewedRevision: uint32
    viewedPayload, matchName, pendingPayload, pendingName: string
    configDirty, configPending, pendingResize: bool
    lobbyUi = LobbyUi()
    settingsUi: CacSettings
    singleUi: SinglePlayerScreen
    multiplayerDeckUi: SinglePlayerScreen
    multiplayerUi: MultiplayerUi
    lobbyState = MultiplayerLobby(botSeat: -1)
    deckChoicePending: string
    pendingPublic: bool
    opponentsUi: OpponentsScreen
    opponentProfiles: seq[LocalPolicy]
    invite = inviteParameter("room")
    joinRequested: bool
    connectRequested: bool
    seatClaim: SeatClaim  ## Takes a free seat on creating or joining a room.
    homeFocus: int
    homeNameEditor: HomeNameEditor
    deckMenu: DeckMenu
    deckBuilder: DeckBuilder
    menuStart = epochTime()  ## The sky's clock on the deck screens.
    menuFrames: int  ## Menu frames drawn, to tell when Home reappears.
    homeFrame = -2  ## The last menu frame that drew Home.
    homeShownAt: float  ## When Home last appeared: its logo fades in.
    frameScreen: string
    launchLocal, launchNetwork: bool
    launchReplay: bool
    selection: FrontendResult

  proc publishLobbyConfig() =
    if activeConnection == nil: return
    let client = activeConnection.client
    if page != LobbyMenu or client.snapshot.participant != client.participant or
        not client.connected or not client.welcomed or client.snapshot.phase != rooms.Lobby or
        not configDirty or configPending or not validName(matchName) or matchName.len > 96:
      return
    pendingPayload = frontendState.setup.encodeBattleSetup()
    pendingName = matchName
    pendingPublic = frontendState.publicRoom
    pendingResize = frontendState.setup.classes.len != client.snapshot.seats.len
    client.error = ""
    error = ""
    client.send(RoomMessage(kind: if pendingResize: ResizeRoom else: ConfigureRoom,
      name: pendingName, number: frontendState.setup.classes.len.uint32,
      tickRate: CacNetworkTickRate.uint32, flag: pendingPublic, payload: pendingPayload))
    configPending = true

  proc applyLobbyAction(action: LobbyAction) =
    if activeConnection == nil or action.kind == LobbyStay: return
    let client = activeConnection.client
    let snapshot = client.snapshot
    let owner = snapshot.participant == client.participant
    let editable = client.connected and client.welcomed and snapshot.phase == rooms.Lobby
    let pending = configPending or configDirty or deckChoicePending.len > 0
    case action.kind
    of LobbyStay: discard
    of LobbyLeave:
      client.send(RoomMessage(kind: LeaveRoom))
      page = MultiplayerMenu
      multiplayerUi = MultiplayerUi(page: MultiplayerHub, server: preferences.server)
      lobbyState = MultiplayerLobby(botSeat: -1)
      frontendState.onlineSeatName = ""
      frontendState.onlineDeckName = ""
      frontendState.onlineDeckFace = ""
      prepared = nil
      preparedRevision = 0
      viewedRevision = 0
      viewedPayload = ""
      configDirty = false
      configPending = false
      pendingResize = false
      pendingPayload = ""
      pendingName = ""
      deckChoicePending = ""
      frontendState.networkPolicies.setLen(0)
      error = ""
      client.error = ""
      sk.resetInteractions()
    of LobbyChooseDeck:
      if not editable or pending: return
      let seat = snapshot.humanSeatFor(client.participant)
      if seat < 0: return
      multiplayerDeckUi = openSinglePlayer()
      let current = snapshot.seats[seat].name.seatChoice
      if current.isSome:
        for index, entry in multiplayerDeckUi.decks:
          if (entry.starter and current.get.cards.len == 0 and
              entry.deck.heroClass == current.get.heroClass) or
              (not entry.starter and entry.deck.choice.encode == current.get.encode):
            multiplayerDeckUi.selectDeck(index)
            break
      if snapshot.participantReady(client.participant):
        client.send(RoomMessage(kind: ReadyStatus, flag: false))
      lobbyState.deckOpen = true
      sk.resetInteractions()
    of LobbyReady:
      if editable and not pending and snapshot.canReady(client.participant):
        client.send(RoomMessage(kind: ReadyStatus,
          flag: not snapshot.participantReady(client.participant)))
        client.error = ""
        error = ""
    of LobbyStart:
      if owner and editable and not pending and snapshot.allPlayersReady:
        client.error = ""
        error = ""
        prepared = client.requestStart(frontendState.networkPolicies.policySources())
        preparedRevision = prepared.revision
    of LobbyCopyInvite:
      copyInvite(inviteBase() & "?server=" & encodeUrl(preferences.server) &
        "&room=" & encodeUrl(snapshot.room))
    of LobbyResize:
      if owner and editable and not pending and action.count in MinBattlePlayers .. MaxBattlePlayers:
        frontendState.setup.resizeSetup(action.count)
        configDirty = true
    of LobbyRemove:
      if owner and editable and not pending and action.seat in 0 ..< snapshot.seats.len:
        let seat = snapshot.seats[action.seat]
        if seat.kind == HumanSeat and seat.owner != client.participant:
          client.send(RoomMessage(kind: KickParticipant, participant: seat.owner))
        elif seat.kind == BotSeat:
          client.send(RoomMessage(kind: ReleaseSeat, seat: action.seat.uint32))
          frontendState.networkPolicies[action.seat] = LocalPolicy()
    of LobbyTakeSeat:
      if editable and not pending:
        client.claimHumanSeat(action.seat, snapshot.humanSeatFor(client.participant),
          onlineSeatName(action.seat))
    of LobbyAddBot, LobbyFillBots:
      if not owner or not editable or pending or bots.len == 0: return
      for index, seat in snapshot.seats:
        if seat.owner != 0 or (action.kind == LobbyAddBot and index != action.seat): continue
        let hero = if action.kind == LobbyAddBot: action.hero else: frontendState.setup.classes[index]
        var profile = hero.ord mod bots.len
        for candidate, bot in bots:
          if bot.name == $hero & " bot": profile = candidate
        if frontendState.setup.classes[index] != hero:
          frontendState.setup.classes[index] = hero
          configDirty = true
          publishLobbyConfig()
        frontendState.networkPolicies[index] = bots[profile]
        client.send(RoomMessage(kind: ClaimSeat, seat: index.uint32,
          seatKind: BotSeat, name: bots[profile].name))
    of LobbySettingsChanged:
      if owner and editable: configDirty = true

  proc prepareOpponents() =
    opponentProfiles = @bots
    for policy in frontendState.localPolicies:
      if policy.bytes.len == 0: continue
      var found = false
      for available in opponentProfiles:
        if available.bytes == policy.bytes:
          found = true
          break
      if not found: opponentProfiles.add policy
    var names: seq[string]
    for profile in opponentProfiles: names.add profile.name
    opponentsUi = initOpponents(names)
    for index, policy in frontendState.localPolicies:
      if index == frontendState.humanSeat or policy.bytes.len == 0: continue
      for profileIndex, available in opponentProfiles:
        if available.bytes == policy.bytes:
          discard opponentsUi.addOpponent(frontendState.setup.classes[index], profileIndex)
          break
    if opponentsUi.lineup.len > 0:
      opponentsUi.selectedRow = 0
      opponentsUi.resetCarousel(opponentsUi.lineup[0].heroClass.ord)

  proc applyOpponents() =
    frontendState.setup.resizeSetup(max(2, opponentsUi.lineup.len + 1))
    frontendState.humanSeat = 0
    frontendState.setup.classes[0] = singleUi.selectedDeck.deck.heroClass
    frontendState.localPolicies = newSeq[LocalPolicy](frontendState.setup.classes.len)
    for index, opponent in opponentsUi.lineup:
      frontendState.setup.classes[index + 1] = opponent.heroClass
      frontendState.localPolicies[index + 1] = opponentProfiles[opponent.profile]

  proc savePlayerName(name: string) =
    ## Both editors share persistence and any existing connection rename.
    var updated = preferences
    updated.name = name
    updated.savePreferences(AppName)
    preferences = updated
    if activeConnection != nil and activeConnection.client.name != preferences.name:
      activeConnection.client.name = preferences.name
      activeConnection.reconnectAfter(0)
    error = ""
  when not defined(emscripten):
    template replayBrowser: untyped = frontendState.replayBrowser
    var
      replayAction: ReplayBrowserResult
      retryReplaySave: bool
    replayBrowser.message = if app.replaySaveError.len > 0:
      app.replaySaveError else: error
    replayBrowser.refreshRequested = frontendState.browsingReplays

    proc drawReplayRetry() =
      ## Keeps failed exports available without discarding the completed match.
      if sk.drawReplaySaveRetry(window, app.unsavedReplays.len > 0):
        retryReplaySave = true

    if app.replaySaveError.len > 0:
      error = app.replaySaveError
  app.preferenceError = ""
  if initialEntry and not returnToLobby:
    let inviteServer = inviteParameter("server")
    if inviteServer.len > 0:
      preferences.server = inviteServer
    if app.options.serverAddress.len > 0:
      preferences.server = app.options.serverAddress
    if app.options.roomCode.len > 0:
      invite = app.options.roomCode
    # Links configure multiplayer, but entering it remains a menu action.
    frontendState.pendingInvite = invite
  if returnToLobby and activeConnection != nil:
    let client = activeConnection.client
    if client.snapshot.participant == client.participant and
      client.snapshot.phase in {rooms.Ended, Desynced}:
        client.send(RoomMessage(kind: ReturnLobby))
        client.error = ""
  var screenshotFrame: int
  when defined(takeScreenshot):
    # Capture fixtures change memory only; saved preferences remain untouched.
    preferences.name = "Player One"
    connectRequested = false
    joinRequested = false
    case getEnv("CAC_CAPTURE_PAGE", "home").toLowerAscii()
    of "home": page = HomeMenu
    of "single":
      page = SingleMenu
      singleUi = openSinglePlayer()
    of "single-opponents":
      page = SingleMenu
      singleUi = openSinglePlayer()
      singleUi.step = ChooseOpponents
      prepareOpponents()
    of "settings": page = SettingsMenu
    of "multiplayer", "multiplayer-hub", "multiplayer-rooms":
      page = MultiplayerMenu
      multiplayerDeckUi = openSinglePlayer()
      multiplayerUi = MultiplayerUi(page: MultiplayerHub, server: preferences.server)
      if getEnv("CAC_CAPTURE_PAGE") == "multiplayer-rooms":
        multiplayerUi.page = MultiplayerRooms
    of "replays":
      when defined(emscripten):
        raise newException(MenusError, "The replay library is desktop-only")
      else:
        frontendState.browsingReplays = true
        replayBrowser.refreshRequested = true
    of "decks", "delete", "binder":
      deckMenu = DecksMenu
      deckBuilder.openDecks()
      case getEnv("CAC_CAPTURE_PAGE").toLowerAscii()
      of "delete": deckBuilder.captureDelete()
      of "binder":
        # CAC_CAPTURE_PHASE: opening, open, closing, flip (to spread
        # CAC_CAPTURE_FLIP_TO) or new, CAC_CAPTURE_T seconds in.
        deckBuilder.captureBinder(getEnv("CAC_CAPTURE_PHASE", "open"),
          parseFloat(getEnv("CAC_CAPTURE_T", "0")), CaptureClock,
          parseInt(getEnv("CAC_CAPTURE_FLIP_TO", "2")))
      else: discard
    of "name":
      page = HomeMenu
      preferences.name = "Player"
    else:
      raise newException(MenusError, "Unknown CAC_CAPTURE_PAGE")
  template presentMenuFrame() =
    when not defined(takeScreenshot):
      app.screenFade.present(window.size, frameScreen, epochTime())
    ## Capture the rendered back buffer before swapping the hidden window.
    if captureFrame(window, screenshotFrame,
      (when defined(takeScreenshot):
        max(1, parseInt(getEnv("CAC_CAPTURE_FRAME", "20")))
      else: 30), app.appDir / "cac_menu.png"):
        when not defined(emscripten):
          window.closeRequested = true
    else:
      window.presentFrame(framePaceHz)
  while not window.closeRequested and not launchLocal and not launchNetwork and
      not launchReplay:
    when not defined(emscripten):
      window.updateWindowSettings()
      replayAction = ReplayBrowserResult()
      retryReplaySave = false
    if page != SettingsMenu and preferences.name.strip().len == 0:
      preferences.name = "Player"
    let roomNameDefault = defaultRoomName(preferences.name)
    if frontendState.roomName == frontendState.roomNameDefault:
      frontendState.roomName = roomNameDefault
    frontendState.roomNameDefault = roomNameDefault
    if connectRequested and eligibleName(preferences.name):
      connectRequested = false
      try:
        preferences.server = serverUrl(preferences.server)
        preferences.savePreferences(AppName)
        activeConnection.close()
        activeConnection = connect(preferences.server, preferences.name,
          cacIdentity())
        prepared = nil
        preparedRevision = 0
        viewedRevision = 0
        viewedPayload = ""
        configDirty = false
        configPending = false
        pendingResize = false
        pendingPayload = ""
        pendingName = ""
        frontendState.networkPolicies.setLen(0)
        error = ""
      except CatchableError as problem:
        error = problem.msg
    if activeConnection != nil:
      activeConnection.pump()
      let client = activeConnection.client
      if client.welcomed and joinRequested and invite.len > 0 and
        client.snapshot.room.len == 0:
          client.send(RoomMessage(kind: JoinRoom, room: invite))
          joinRequested = false
          frontendState.pendingInvite = ""
      if client.snapshot.room.len == 0 and page == LobbyMenu:
        page = MultiplayerMenu
        multiplayerUi.page = MultiplayerHub
        lobbyState = MultiplayerLobby(botSeat: -1)
        deckChoicePending = ""
        frontendState.onlineSeatName = ""
        frontendState.onlineDeckName = ""
        frontendState.onlineDeckFace = ""
        prepared = nil
        preparedRevision = 0
        viewedRevision = 0
        viewedPayload = ""
        configDirty = false
        configPending = false
        pendingResize = false
        pendingPayload = ""
        pendingName = ""
        frontendState.networkPolicies.setLen(0)
      if client.snapshot.room.len > 0:
        page = LobbyMenu
        if not configDirty and not configPending:
          frontendState.publicRoom = client.snapshot.flag
        frontendState.networkPolicies.setLen(client.snapshot.seats.len)
        if viewedRevision != client.snapshot.revision:
          try:
            if configPending and client.snapshot.payload == pendingPayload and
              client.snapshot.name == pendingName and client.snapshot.flag == pendingPublic:
                # Acknowledgements must preserve edits made while in flight.
                configDirty = frontendState.setup.encodeBattleSetup() !=
                  client.snapshot.payload or matchName != client.snapshot.name or
                  frontendState.publicRoom != client.snapshot.flag
                configPending = false
                pendingResize = false
                pendingPayload = ""
                pendingName = ""
                viewedPayload = client.snapshot.payload
            if viewedPayload != client.snapshot.payload:
              if configDirty and
                client.snapshot.participant == client.participant:
                  configDirty = frontendState.setup.encodeBattleSetup() !=
                    client.snapshot.payload or matchName != client.snapshot.name
              else:
                frontendState.setup = parseBattleSetup(client.snapshot.payload)
                configDirty = false
              viewedPayload = client.snapshot.payload
            if not configDirty and not configPending:
              matchName = client.snapshot.name
            viewedRevision = client.snapshot.revision
          except CatchableError as problem:
            error = problem.msg
        if seatClaim.claimFreeSeat(client, onlineSeatName):
          error = ""  # The lost claim's failure: a seat has landed since.
      if deckChoicePending.len > 0:
        let ownSeat = client.snapshot.humanSeatFor(client.participant)
        if client.error.len > 0 or (ownSeat >= 0 and
            client.snapshot.seats[ownSeat].name == deckChoicePending):
          deckChoicePending = ""
      if client.events.len > 0:
        let event = client.events[0]
        client.events.delete(0)
        if event.kind == BeginMatch:
          try:
            if prepared == nil or preparedRevision != event.revision:
              prepared = prepareNetworkMatch(client,
                frontendState.networkPolicies.policySources())
            prepared.automaticBots = false
            prepared.start(event)
            selection = FrontendResult(kind: NetworkFrontend,
              network: prepared, humanSeat: prepared.humanSeat,
              playerNames: prepared.playerNames)
            launchNetwork = true
          except CatchableError as problem:
            error = problem.msg
            client.send(RoomMessage(kind: AbortMatch,
              match: event.match, detail: error))
      if client.error.len > 0:
        error = client.error
      if client.error.len > 0 or (configPending and not client.connected):
        if configPending and pendingResize and client.error.len > 0:
          let
            published = parseBattleSetup(client.snapshot.payload)
            surviving = frontendState.setup.classes.len
          frontendState.setup.resizeSetup(published.classes.len)
          for index in surviving ..< published.classes.len:
            frontendState.setup.classes[index] = published.classes[index]
          configDirty = frontendState.setup.encodeBattleSetup() !=
            client.snapshot.payload or matchName != client.snapshot.name
        configPending = false
        pendingResize = false
        pendingPayload = ""
        pendingName = ""
    if launchNetwork:
      break
    window.onButtonPress = proc(button: Button) =
      ## Reuse browser-style UI scaling shortcuts on every menu.
      discard window.scaleKey(button, preferences, sk.uiScale, AppName)
    window.onFrame = proc() =
      ## Render one menu state while the outer loop owns network pumping.
      inc menuFrames
      when not defined(takeScreenshot):
        if app.screenFade.drawActive(window.size, epochTime()):
          window.presentFrame(framePaceHz)
          return
      frameScreen = $page & "/" & $deckMenu
      if page == SingleMenu: frameScreen.add "/" & $singleUi.step
      if page == MultiplayerMenu: frameScreen.add "/" & $multiplayerUi.page & "/" & $multiplayerUi.connectionOpen
      if page == LobbyMenu: frameScreen.add "/" & $lobbyState.deckOpen & "/" & $lobbyState.settingsOpen
      if page == SettingsMenu: frameScreen.add "/" & $settingsUi.page
      when not defined(emscripten):
        if frontendState.browsingReplays: frameScreen = "Replays"
      app.beginCaptureFrame()
      # The arena's initialization and last battle leave 3D depth state active.
      glDisable(GL_DEPTH_TEST)
      glDisable(GL_STENCIL_TEST)
      glDisable(GL_CULL_FACE)
      glDisable(GL_SCISSOR_TEST)
      updateSounds()
      publishStatus(("Cards and Casters / " &
        (if deckMenu != NoDeckMenu: deckBuilder.status
        elif page == SingleMenu:
          "Single Player / " & $singleUi.step
        else: $page)).cstring)
      when not defined(emscripten):
        if frontendState.browsingReplays:
          replayAction = sk.drawReplayBrowser(window, replayBrowser)
          sk.endUi()
          presentMenuFrame()
          return
      if page == HomeMenu and deckMenu != NoDeckMenu:
        let
          skyTime =
            when defined(takeScreenshot):
              parseFloat(getEnv("CAC_SCENE_TIME", "12")).float32
            else: float32(epochTime() - menuStart)
          now = when defined(takeScreenshot): CaptureClock else: epochTime()
        # The deck screens are laid out as the match HUD is, in its fonts:
        # the card previewer's explanations among them.
        sk.atlas.fonts["Default"] = gameDefaultFont
        sk.atlas.fonts["H1"] = gameHeadingFont
        sk.atlas.fonts["Hud"] = gameHudFont
        sk.atlas.fonts["Small"] = gameSmallFont
        let leaving = app.drawDeckBuilder(deckBuilder, skyTime, now)
        sk.atlas.fonts["Default"] = sk.atlas.fonts["MenuDefault"]
        sk.atlas.fonts["H1"] = sk.atlas.fonts["MenuHeading"]
        sk.atlas.fonts["Hud"] = sk.atlas.fonts["MenuHud"]
        sk.atlas.fonts["Small"] = sk.atlas.fonts["MenuSmall"]
        if leaving:
          deckMenu = NoDeckMenu
        presentMenuFrame()
        return
      if page == MultiplayerMenu:
        sk.atlas.fonts["Default"] = gameDefaultFont
        sk.atlas.fonts["H1"] = gameHeadingFont
        sk.atlas.fonts["Hud"] = gameHudFont
        sk.atlas.fonts["Small"] = gameSmallFont
        let
          connected = activeConnection != nil and activeConnection.client.welcomed
          listings = if connected: activeConnection.client.listings else: @[]
          hubMessage = if error.len > 0: error
            elif activeConnection != nil and not connected and not activeConnection.connecting:
              activeConnection.status()
            else: ""
          action = app.drawMultiplayer(multiplayerUi, frontendState.roomName,
            frontendState.publicRoom, connected, activeConnection.connecting,
            listings, hubMessage)
        try:
          case action.kind
          of MultiplayerStay: discard
          of MultiplayerBack:
            if multiplayerUi.page == MultiplayerRooms:
              multiplayerUi.page = MultiplayerHub
            else:
              activeConnection.close()
              activeConnection = nil
              connectRequested = false
              joinRequested = false
              page = HomeMenu
              error = ""
            sk.resetInteractions()
          of MultiplayerBrowse:
            multiplayerUi.page = MultiplayerRooms
            error = ""
            joinRequested = false
            frontendState.pendingInvite = ""
            if connected:
              activeConnection.client.error = ""
              activeConnection.client.send(RoomMessage(kind: ListRooms))
            sk.resetInteractions()
          of MultiplayerRefresh:
            error = ""
            if connected:
              activeConnection.client.error = ""
              activeConnection.client.send(RoomMessage(kind: ListRooms))
          of MultiplayerConnect:
            preferences.server = multiplayerUi.server
            connectRequested = true
            error = ""
          of MultiplayerDisconnect:
            activeConnection.close()
            activeConnection = nil
            connectRequested = false
            joinRequested = false
            error = ""
          of MultiplayerJoinInvite:
            if connected:
              activeConnection.client.error = ""
              invite = multiplayerUi.invite.inviteRoomCode
              joinRequested = invite.len > 0
              seatClaim = SeatClaim(wanted: joinRequested)
              error = ""
          of MultiplayerJoinListing:
            if connected:
              activeConnection.client.error = ""
              activeConnection.client.send(RoomMessage(kind: JoinRoom, room: action.room))
              seatClaim = SeatClaim(wanted: not action.watch)
              error = ""
          of MultiplayerCreate:
            if connected:
              activeConnection.client.error = ""
              activeConnection.client.send(RoomMessage(kind: CreateRoom,
                name: frontendState.roomName.strip(), number: frontendState.setup.classes.len.uint32,
                tickRate: CacNetworkTickRate.uint32, flag: frontendState.publicRoom,
                payload: frontendState.setup.encodeBattleSetup()))
              seatClaim = SeatClaim(wanted: true)
              error = ""
        except CatchableError as problem:
          error = problem.msg
        sk.atlas.fonts["Default"] = sk.atlas.fonts["MenuDefault"]
        sk.atlas.fonts["H1"] = sk.atlas.fonts["MenuHeading"]
        sk.atlas.fonts["Hud"] = sk.atlas.fonts["MenuHud"]
        sk.atlas.fonts["Small"] = sk.atlas.fonts["MenuSmall"]
        presentMenuFrame()
        return
      if page == LobbyMenu:
        let client = activeConnection.client
        let connected = client.connected and client.welcomed
        let pending = configDirty or configPending or deckChoicePending.len > 0
        sk.atlas.fonts["Default"] = gameDefaultFont
        sk.atlas.fonts["H1"] = gameHeadingFont
        sk.atlas.fonts["Hud"] = gameHudFont
        sk.atlas.fonts["Small"] = gameSmallFont
        try:
          if lobbyState.deckOpen:
            let time = float32(epochTime() - menuStart)
            let choice = app.drawSinglePlayer(multiplayerDeckUi, time, multiplayer = true,
              finish = false, interactive = not lobbyState.settingsOpen,
              confirmEnabled = connected and not pending)
            let view = window.size.vec2 / sk.uiScale
            sk.pushRawClipRect(rect(vec2(0), view))
            sk.pushLayer(PopupsLayer)
            if sk.drawMultiplayerGear(window, view, not lobbyState.settingsOpen):
              lobbyState.settingsOpen = true
              sk.resetInteractions()
            let settingsAction = sk.drawLobbySettings(window, view, lobbyState,
              matchName, frontendState.publicRoom, client.snapshot.seats.len,
              connected and client.snapshot.participant == client.participant)
            applyLobbyAction(settingsAction)
            sk.popLayer()
            sk.popClipRect()
            case choice
            of SingleStay: discard
            of SingleBack:
              lobbyState.deckOpen = false
              sk.resetInteractions()
            of SingleNext:
              let selected = multiplayerDeckUi.selectedDeck
              let ownSeat = client.snapshot.humanSeatFor(client.participant)
              if selected.deck.isPlayable and ownSeat >= 0 and connected and not pending:
                frontendState.humanDeck = selected.savedIndex
                frontendState.humanDeckName = if selected.starter: "" else: selected.deck.name
                frontendState.onlineDeckName = selected.deck.displayName
                frontendState.onlineDeckFace = selected.deck.faceCard.name
                frontendState.onlineSeatName = humanSeatName(
                  if selected.starter: DeckChoice(heroClass: selected.deck.heroClass)
                  else: selected.deck.choice)
                deckChoicePending = frontendState.onlineSeatName
                client.send(RoomMessage(kind: ClaimSeat, seat: ownSeat.uint32,
                  seatKind: HumanSeat, name: deckChoicePending))
                lobbyState.deckOpen = false
                error = ""
                sk.resetInteractions()
            sk.endUiWithFaces()
          else:
            let action = app.drawLobby(lobbyState, client.snapshot, client.participant,
              matchName, frontendState.publicRoom, connected,
              pending, bots.len > 0, frontendState.onlineDeckName, error,
              ownDeckFace = frontendState.onlineDeckFace)
            applyLobbyAction(action)
          publishLobbyConfig()
        except CatchableError as problem:
          error = problem.msg
        sk.atlas.fonts["Default"] = sk.atlas.fonts["MenuDefault"]
        sk.atlas.fonts["H1"] = sk.atlas.fonts["MenuHeading"]
        sk.atlas.fonts["Hud"] = sk.atlas.fonts["MenuHud"]
        sk.atlas.fonts["Small"] = sk.atlas.fonts["MenuSmall"]
        presentMenuFrame()
        return
      if page == SingleMenu and singleUi.step == ChooseDeck:
        let skyTime = when defined(takeScreenshot): 12'f32
          else: float32(epochTime() - menuStart)
        sk.atlas.fonts["Default"] = gameDefaultFont
        sk.atlas.fonts["H1"] = gameHeadingFont
        sk.atlas.fonts["Hud"] = gameHudFont
        sk.atlas.fonts["Small"] = gameSmallFont
        let action = app.drawSinglePlayer(singleUi, skyTime)
        sk.atlas.fonts["Default"] = sk.atlas.fonts["MenuDefault"]
        sk.atlas.fonts["H1"] = sk.atlas.fonts["MenuHeading"]
        sk.atlas.fonts["Hud"] = sk.atlas.fonts["MenuHud"]
        sk.atlas.fonts["Small"] = sk.atlas.fonts["MenuSmall"]
        let selected = singleUi.selectedDeck
        frontendState.humanDeck = selected.savedIndex
        frontendState.humanDeckName = if selected.starter: "" else: selected.deck.name
        frontendState.setup.classes[clamp(frontendState.humanSeat, 0,
          frontendState.setup.classes.high)] = selected.deck.heroClass
        case action
        of SingleStay: discard
        of SingleBack:
          page = HomeMenu
          sk.resetInteractions()
        of SingleNext:
          if not selected.deck.isPlayable:
            presentMenuFrame()
            return
          frontendState.humanSeat = clamp(frontendState.humanSeat, 0,
            frontendState.setup.classes.high)
          frontendState.setup.classes[frontendState.humanSeat] = selected.deck.heroClass
          singleUi.step = ChooseOpponents
          if not opponentsUi.initialized: prepareOpponents()
          lobbyUi = LobbyUi()
          sk.resetInteractions()
        presentMenuFrame()
        return
      if page == SingleMenu and singleUi.step == ChooseOpponents:
        if not opponentsUi.initialized: prepareOpponents()
        let skyTime = when defined(takeScreenshot): 12'f32
          else: float32(epochTime() - menuStart)
        sk.atlas.fonts["Default"] = gameDefaultFont
        sk.atlas.fonts["H1"] = gameHeadingFont
        sk.atlas.fonts["Hud"] = gameHudFont
        sk.atlas.fonts["Small"] = gameSmallFont
        let action = app.drawOpponents(opponentsUi, singleUi.selectedDeck.deck, skyTime)
        sk.atlas.fonts["Default"] = sk.atlas.fonts["MenuDefault"]
        sk.atlas.fonts["H1"] = sk.atlas.fonts["MenuHeading"]
        sk.atlas.fonts["Hud"] = sk.atlas.fonts["MenuHud"]
        sk.atlas.fonts["Small"] = sk.atlas.fonts["MenuSmall"]
        applyOpponents()
        case action
        of OpponentsStay: discard
        of OpponentsBack:
          singleUi.step = ChooseDeck
          singleUi.selectDeck(singleUi.selected)
          sk.resetInteractions()
        of OpponentsStart:
          if opponentsUi.canStart and singleUi.canChooseOpponents:
            frontendState.setup.validateBattleSetup()
            launchLocal = true
        presentMenuFrame()
        return
      if page == HomeMenu:
        let retryPending =
          when defined(emscripten): false
          else: app.unsavedReplays.len > 0
        if homeFrame != menuFrames - 1:
          homeShownAt = epochTime()
        homeFrame = menuFrames
        let shownFor =
          when defined(takeScreenshot):
            parseFloat(getEnv("CAC_HOME_TIME", "10")).float32
          else: float32(epochTime() - homeShownAt)
        case sk.drawCacHome(window, homeFocus, preferences.name, error,
          retryPending, shownFor, homeNameEditor.addr)
        of CacStayHome: discard
        of CacPlaySingle:
          page = SingleMenu
          singleUi = openSinglePlayer()
          frontendState.localPolicies.setLen(frontendState.setup.classes.len)
          frontendState.humanSeat = clamp(frontendState.humanSeat, 0,
            frontendState.setup.classes.high)
          prepareOpponents()
          lobbyUi = LobbyUi()
        of CacPlayMultiplayer:
          page = MultiplayerMenu
          frontendState.setup.resizeSetup(2)
          frontendState.humanSeat = 0
          frontendState.onlineSeatName = ""
          frontendState.onlineDeckName = ""
          frontendState.onlineDeckFace = ""
          multiplayerUi = MultiplayerUi(page: MultiplayerHub,
            server: preferences.server, invite: frontendState.pendingInvite)
          lobbyState = MultiplayerLobby(botSeat: -1)
          deckChoicePending = ""
          connectRequested = preferences.server.strip().len > 0 and
            (activeConnection == nil or not activeConnection.client.connected)
          if frontendState.pendingInvite.len > 0:
            invite = frontendState.pendingInvite.inviteRoomCode
            joinRequested = invite.len > 0
            seatClaim = SeatClaim(wanted: joinRequested)
          lobbyUi = LobbyUi()
          sk.resetInteractions()
        of CacOpenDecks:
          deckBuilder.openDecks()
          deckMenu = DecksMenu
        of CacOpenReplays:
          when not defined(emscripten):
            frontendState.browsingReplays = true
            replayBrowser.refreshRequested = true
            replayBrowser.message = ""
        of CacOpenSettings: page = SettingsMenu
        of CacExitGame:
          when not defined(emscripten):
            window.closeRequested = true
        of CacEditName:
          discard  # Home owns its inline editor; no modal is opened.
        of CacSaveName:
          let name = if homeNameEditor.draft.strip().len == 0: "Player"
            else: homeNameEditor.draft
          if eligibleName(name):
            if name != preferences.name:
              try:
                savePlayerName(name)
              except CatchableError as problem:
                error = problem.msg
          else:
            error = "Use 1–64 printable bytes for your name."
        of CacRetryReplaySave:
          when not defined(emscripten):
            retryReplaySave = true
        sk.endUi()
        presentMenuFrame()
        return
      var layout: lobbies.LobbyLayout
      let origin =
        if page == SettingsMenu:
          sk.beginCacSettings(window)
        else:
          layout = sk.beginLobby(window, lobbyUi,
            if page == MultiplayerMenu: "MULTIPLAYER"
            elif page == SingleMenu: "Single Player" else: "BATTLE SETUP",
            page == MultiplayerMenu)
          layout.origin
      try:
        case page
        of HomeMenu: discard
        of MultiplayerMenu: discard  # The amethyst flow renders above.
        of SingleMenu, LobbyMenu: discard  # Their custom screens render above.
        of SettingsMenu:
          if sk.drawCacSettings(window, settingsUi, preferences, AppName, origin):
            page = HomeMenu
      except CatchableError as problem:
        error = problem.msg
      if error.len > 0:
        sk.drawAmethystLabel(error,
          rect(24, 8, window.size.x.float32 / sk.uiScale - 48, 28),
          font = "AmethystHelper", textScale = 0.72, color = AmethystCopper)
      when not defined(emscripten):
        drawReplayRetry()
      sk.textStyle = "Default"
      sk.endUi()
      presentMenuFrame()
    pollEvents()
    waitForDisplay()
    when not defined(emscripten):
      if retryReplaySave:
        app.retryPendingReplays()
        error = app.replaySaveError
        replayBrowser.refreshRequested = true
      if frontendState.browsingReplays:
        let selected = replayBrowser.updateReplayBrowser(Library, replayAction)
        case selected.action
        of BackFromReplays:
          frontendState.browsingReplays = false
          sk.resetInteractions()
        of PlayReplay:
          selection = FrontendResult(kind: ReplayFrontend,
            replayPath: selected.path)
          launchReplay = true
        else:
          discard
  window.onFrame = nil
  window.onButtonPress = nil
  if launchLocal:
    selection = localSelection(preferences.name)
    activeConnection.close()
    activeConnection = nil
  elif not launchNetwork:
    activeConnection.close()
    activeConnection = nil
  connection = activeConnection
  result = selection
