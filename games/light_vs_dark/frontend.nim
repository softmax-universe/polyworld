import polyworld/gameviews
import
  std/[os, random, strutils, uri],
  bumpy, chroma, jsony, silky, vmath, windy,
  polyworld/[renderer, displays, chrome, connections, menus, roomclients, rooms, policies,
    pointers, keygrabs, recordingcontrols, recordingsessions, sounds, viewers],
  content, controls, game, graphics, homes, lobbies, multiplayer, presets, replays,
  rosterstate, participantcontext, lobbyreadiness, joiningseats, resultsactions,
  cogentchat, cogentopponents, cogentpanels, cogentreplays, reconnectstore,
  replaymenus, replaysettings, replaystores

when defined(cogent) or defined(agentServer):
  import localagents

from polyworld/cli import WindowSizeFlag, BotFlag, PlayerFlag, RecordFlag,
  SeedFlag, DurationFlags, ServerFlag, RoomFlag

when not defined(emscripten):
  import polyworld/[replaysaves, tapes]

const
  AppName = "Polyworld LvD"
  RoomRefreshSeconds = 3.0

proc bundledBot(name, file: string): LocalPolicy =
  ## Loads a built-in bot from the packaged app folder, native checkout, or web data bundle.
  let path =
    when defined(emscripten):
      "/policies/lvd/" & file & ".bas"
    else:
      let packaged = getAppDir() / "players" / (file & ".bas")
      if fileExists(packaged): packaged
      else: currentSourcePath().parentDir / "players" / (file & ".bas")
  LocalPolicy(name: name, bytes: readPolicyBytes(path))

proc playCompletedReplay*(connection: Connection = nil,
    network: NetworkMatch = nil): bool {.discardable.} =
  ## Watches the completed recording while retaining its rematch context.
  let
    completed = run
    previousOptions = options
    data = if completed.replayMode: completed.replayPlayer.data
      else: recordingData()
  try:
    options.playerSlot = 0
    options.viewMode = 0
    options.pauseOnStart = false
    options.speed = 1
    options.replayPath = ""
    options.recordPath = ""
    while not window.closeRequested:
      initializeReplayMatch(data)
      result = runGraphics(connection = connection, resultsNetwork = network,
        rematchAvailable = not completed.replayMode, resultsPlayback = true)
      if matchExitAction != WatchReplay: break
  finally:
    options = previousOptions
    clearPlayerCommands()
    run = completed

proc runFrontend*() =
  ## Owns menu, lobby, match and return transitions on the same window.
  initializeGraphics()
  var
    captureTarget: ScreenshotTarget
    screenshotFrame = 0
  defer: releaseScreenshotTarget(captureTarget)

  proc presentMenu() =
    ## Captures every menu path before presentation and leaves normal cleanup active.
    when not defined(emscripten):
      if captureFrame(window, screenshotFrame, 30, "light_vs_dark.png"):
        window.closeRequested = true
    window.presentFrame(if captureActive(): 0 else: framePaceHz)
    reportReplayFrame(0, 0)

  let inviteServer = inviteParameter("server")
  var
    preferences = Preferences()
    page = if matchExitAction == ReturnToLobby: SingleMenu else: HomeMenu
    error: string
    roomName: string
    matchName, namedRoom, publishedName: string
    invite = if options.roomCode.len > 0: options.roomCode
      else: inviteParameter("room")
    joinRequested = invite.len > 0
    connection: Connection
    nextRoomRefresh: float64
    prepared: NetworkMatch
    preparedRevision = 0'u32
    joiningSeat: JoiningSeat
    viewedRevision = 0'u32
    config = defaultLobbyConfig()
    viewedPayload: string
    roster: RosterState
    lobbyUi = LobbyUi()
    rosterScroll = FrameState()
    participantMenu: ParticipantContext
    teamPicker = TeamPicker()
    contextDismissGuard: bool
    rng = initRand(2026)
    publicRoom = true
    humanSeat = -1
    multiplayerHuman = -1
    localPolicies = newSeq[LocalPolicy](config.playerCount)
    networkPolicies = newSeq[LocalPolicy](config.playerCount)
    chosenPolicy: LocalPolicy
    launchLocal, launchNetwork: bool
    rematchPending: bool
    homeFocus: int
    playerName: string
    editingPlayer: bool
    connectRequested: bool
    softmaxScreen: bool
    savedRoom, rememberedRoom, rejoining: SavedLvdRoom
    rejoinRequested, cancelRejoin: bool

  proc forgetRoom(room: SavedLvdRoom) =
    if room.room.len > 0:
      discard clearLvdRoom(room, lvdIdentity())
      if savedRoom == room:
        savedRoom = SavedLvdRoom()

  proc rememberRoom() =
    ## Records an acknowledged seat once and removes it on a deliberate leave.
    let
      client = connection.client
      snapshot = client.snapshot
    if not client.welcomed and not client.leavingRoom:
      return
    var current: SavedLvdRoom
    if not client.leavingRoom and snapshot.room.len > 0 and
        snapshot.phase in {rooms.Lobby, rooms.Playing, Waiting} and
        snapshot.humanSeatFor(client.participant) >= 0:
      current = connection.membership()
    if current.sameMembership(rememberedRoom) and
        (snapshot.phase != rooms.Lobby or current == rememberedRoom):
      return
    forgetRoom(rememberedRoom)
    rememberedRoom = current
    if current.room.len > 0:
      discard saveLvdRoom(current, lvdIdentity())
      savedRoom = current

  proc stopRejoining(problem: string) =
    connection.close()
    connection = nil
    rejoining = SavedLvdRoom()
    prepared = nil
    page = MultiplayerMenu
    error = problem

  proc enterSingleSetup() =
    ## Seats the local player once per entry, leaving later choices editable.
    localPolicies.setLen(config.playerCount)
    humanSeat = localPolicies.localHumanSeat(humanSeat)
    config.playerSlot = 0
    page = SingleMenu

  var
    replayPreferences = ReplayPreferences()
    browsingReplays = false
    replayBrowser = ReplayBrowserState(folder: ReplayStoreLocation)
    replayAction, replayRead: ReplayBrowserResult
    listRequest, loadRequest: FileStoreRequest
    importedPath: string
  when defined(emscripten):
    var importRequest: FileStoreRequest
  else:
    var droppedReplays: seq[string]

  proc enableReplayImports(active: bool) =
    ## Only the library screen accepts drops, including when returning from Watch.
    when defined(emscripten):
      setBrowserReplayMenu(active)
      if not active:
        discardFileRequest(importRequest)
    else:
      if active:
        window.onFileDropPaths = proc(paths: seq[string]) =
          droppedReplays.add paths
      else:
        window.onFileDropPaths = nil
        droppedReplays.setLen(0)

  proc replayImported(path: string) =
    # A previous listing may predate this write. Select only after the refresh.
    discardFileRequest(listRequest)
    importedPath = path
    replayBrowser.refreshRequested = true
    replayBrowser.message = "Replay imported."

  defer:
    if browsingReplays:
      enableReplayImports(false)
    discardFileRequest(listRequest)
    discardFileRequest(loadRequest)
  when not defined(emscripten):
    var
      unsavedReplays: seq[ReplayData]
      retryReplaySave: bool

    proc retainUnsavedReplay(problem: ref CatchableError) =
      ## Keeps failed automatic and manual saves available on the menu.
      window.closeRequested = false
      if shouldRetainReplay(replayPreferences.saveReplay, problem) and
        run != nil and
        run.recorder != nil and not run.replayMode:
          try:
            unsavedReplays.add(recordingData())
          except ReplayError:
            discard

    proc drawReplayRetry() =
      ## Offers a retry without losing the recording when the disk is full.
      if sk.drawReplaySaveRetry(unsavedReplays.len > 0):
        retryReplaySave = true

  template automaticReplaySave(): bool =
    replayPreferences.saveReplay and not captureActive()

  try:
    preferences = readLvdPreferences(
      if captureActive(): nil else: window)
    replayPreferences = readReplayPreferences()
  except MenusError, IOError, OSError:
    error = getCurrentExceptionMsg()
  preferences = effectivePreferences(preferences, inviteServer, options.serverUrl)
  savedRoom = loadLvdRoom(preferences.server, lvdIdentity())
  if savedRoom.room.len > 0 and invite.strip().toUpperAscii() == savedRoom.room:
    joinRequested = false
  preferences.applyPreferences(window, configureDisplay =
    not captureActive() and WindowSizeFlag notin options.specifiedFlags)
  window.updateCursorConfinement(preferences.edgeScrolling)
  window.updateKeyboardGrab()
  roomName = defaultGameName(preferences.name)
  let
    base = bundledBot("Base bot", "base")
    bundled = @[base, bundledBot("Beliy (v14)", "beliy"),
      bundledBot("Macromackie (Wave13)", "wave13_generalist"),
      bundledBot("James Botts (Dec 7)", "james-botts-dec-7"),
      bundledBot("Nightjar (v42)", "nightjar"),
      bundledBot("Keen Cat Scout (v12)", "keen-cat-scout")]
  var
    bots = bundled
    opponentsSeen = -1

  proc readOpponents() =
    ## Offers the league policies the player downloaded, and the policies
    ## their cogent sent, beside the bundled bots.
    if opponentsSeen == opponentRevision():
      return
    opponentsSeen = opponentRevision()
    bots = bundled
    when not defined(emscripten):
      for opponent in listOpponents():
        if opponent.problem.len == 0:
          try:
            bots.add LocalPolicy(name: opponent.title,
              bytes: opponent.opponentSource)
          except IOError:
            discard

  chosenPolicy = base
  config.seed = options.seed
  if options.specifiedFlags * DurationFlags != {}:
    config.maxTicks = options.maximumTicks
  config.mapSettings = mapSettings
  config.diplomacySettings = diplomacySettings
  if opensMultiplayer(invite, options.serverUrl):
    page = MultiplayerMenu
    connectRequested = true
  elif page == SingleMenu:
    enterSingleSetup()

  while not window.closeRequested:
    pumpCogent()
    readOpponents()
    when defined(emscripten):
      pumpBrowserReplaySave()
    when not defined(emscripten):
      if not captureActive():
        window.updateWindowSettings()
    launchLocal = false
    launchNetwork = false
    replayAction = ReplayBrowserResult()
    when not defined(emscripten):
      retryReplaySave = false
    if cancelRejoin:
      cancelRejoin = false
      stopRejoining("")
    if connectRequested and not editingPlayer and
      confirmedPlayerName(preferences.name):
        connectRequested = false
        try:
          preferences.server = serverUrl(preferences.server)
          preferences.savePreferences(AppName)
          connection.close()
          rejoining = if rejoinRequested: savedRoom else: SavedLvdRoom()
          rememberedRoom = rejoining
          rejoinRequested = false
          connection = connect(
            preferences.server,
            preferences.name,
            lvdIdentity(),
            token = rejoining.token
          )
          prepared = nil
          preparedRevision = 0
          viewedRevision = 0
          joiningSeat = JoiningSeat()
          viewedPayload = ""
          roster = RosterState()
          multiplayerHuman = -1
          nextRoomRefresh = networkTime() + RoomRefreshSeconds
          networkPolicies = newSeq[LocalPolicy](config.playerCount)
          rematchPending = false
          error = ""
        except CatchableError as problem:
          rejoining = SavedLvdRoom()
          error = problem.msg
    if connection != nil and not editingPlayer and
        confirmedPlayerName(preferences.name):
      connection.pump()
      let client = connection.client
      if rejoining.room.len > 0:
        if client.error.len > 0 or
            (client.welcomed and client.snapshot.room != rejoining.room):
          if client.restartRejected or
              (client.welcomed and client.snapshot.room != rejoining.room):
            forgetRoom(rejoining)
          stopRejoining(if client.error.len > 0: client.error
            else: SavedRoomUnavailable)
          continue
        if client.welcomed and client.snapshot.phase == rooms.Lobby:
          rejoining = SavedLvdRoom()
      rememberRoom()
      if page == MultiplayerMenu and client.welcomed and
          client.snapshot.room.len == 0 and networkTime() >= nextRoomRefresh:
        client.send(RoomMessage(kind: ListRooms))
        nextRoomRefresh = networkTime() + RoomRefreshSeconds
      if not client.leavingRoom:
        let joinedSeat = joiningSeat.claimJoiningSeat(client)
        if joinedSeat.updated:
          multiplayerHuman = joinedSeat.seat
      if client.welcomed and not editingPlayer and
        confirmedPlayerName(preferences.name) and joinRequested and invite.len > 0 and
        client.snapshot.room.len == 0:
        client.send(RoomMessage(kind: JoinRoom, room: invite))
        joinRequested = false
      if client.snapshot.room.len == 0 and
          (page == LobbyMenu or viewedRevision != 0 or prepared != nil):
        if page == LobbyMenu:
          page = MultiplayerMenu
          lobbyUi.scroll = 0
        prepared = nil
        preparedRevision = 0
        viewedRevision = 0
        viewedPayload = ""
        roster = RosterState()
        multiplayerHuman = -1
        networkPolicies = newSeq[LocalPolicy](config.playerCount)
        rematchPending = false
      if client.snapshot.room.len > 0:
        if namedRoom != client.snapshot.room:
          namedRoom = client.snapshot.room
          publishedName = client.snapshot.name
          matchName = publishedName
        page = LobbyMenu
        if viewedRevision != client.snapshot.revision:
          if viewedPayload != client.snapshot.payload or
            publishedName != client.snapshot.name or roster.pending:
            try:
              if roster.acceptSettings(config, matchName, client.snapshot):
                networkPolicies.setLen(config.playerCount)
                viewedPayload = client.snapshot.payload
                publishedName = client.snapshot.name
            except CatchableError as problem:
              error = problem.msg
          viewedRevision = client.snapshot.revision
      if rematchPending and client.snapshot.phase == rooms.Lobby and not client.leavingRoom:
        rematchPending = false
        if client.snapshot.participant == client.participant:
          try:
            var sources = newSeq[string](networkPolicies.len)
            for i, policy in networkPolicies: sources[i] = policy.bytes
            prepared = client.requestStart(sources)
            preparedRevision = prepared.revision
          except CatchableError as problem:
            error = problem.msg
      if client.events.len > 0 and not client.leavingRoom:
        let event = client.events[0]
        client.events.delete(0)
        try:
          if prepared == nil or preparedRevision != event.revision:
            var sources = newSeq[string](networkPolicies.len)
            for i, policy in networkPolicies:
              sources[i] = policy.bytes
            prepared = prepareNetworkMatch(client, sources)
            preparedRevision = event.revision
          prepared.start(event)
          launchNetwork = rejoining.room.len == 0
          rematchPending = false
        except CatchableError as problem:
          error = problem.msg
          if rejoining.room.len > 0:
            stopRejoining(error)
            continue
          else:
            client.send(RoomMessage(
              kind: AbortMatch, match: event.match, detail: error
            ))
      if client.error.len > 0:
        rematchPending = false
        error = client.error
        if roster.pending and client.snapshot.room.len > 0:
          roster.rejectSettings(config, matchName, client.snapshot)
          networkPolicies.setLen(config.playerCount)
      if rejoining.room.len > 0 and prepared != nil and prepared.started:
        try:
          # Replay history without building the renderer for every old tick.
          let deadline = networkTime() + 0.012
          while prepared.advance():
            if networkTime() >= deadline:
              break
          if not client.catchingUp:
            if client.snapshot.phase == rooms.Ended:
              forgetRoom(rejoining)
            launchNetwork = true
        except CatchableError as problem:
          stopRejoining(problem.msg)
          continue
    if launchNetwork:
      let restart = rejoining
      rejoining = SavedLvdRoom()
      run = prepared.game
      options.playerSlot = int32(
        prepared.humanPlayerFor(connection.client.participant) + 1
      )
      options.replayPath = ""
      var
        quitToMenu = false
        matchError: string
      try:
        proc rememberRecording(session: var Recording) =
          let current = connection.roomRecording(restart, session, recordingOptOutId())
          if restart.room.len > 0 and session.started > 0:
            session.resumeRecording()
          if current.sameMembership(rememberedRoom) and current != rememberedRoom:
            rememberedRoom = current
            savedRoom = current
            discard saveLvdRoom(current, lvdIdentity())

        let hooks = GraphicsHooks(recording: rememberRecording, frame: proc(): bool =
          rememberRoom()
          false
        )
        quitToMenu = runGraphics(prepared, connection, hooks,
          autoSaveReplay = automaticReplaySave())
        rememberRoom()
        if matchExitAction == WatchReplay:
          quitToMenu = playCompletedReplay(connection, prepared)
      except CatchableError as problem:
        matchError = problem.msg
        quitToMenu = connection.client.snapshot.room.len == 0
        when not defined(emscripten):
          retainUnsavedReplay(problem)
      preferences = effectivePreferences(
        readLvdPreferences(), inviteServer, options.serverUrl
      )
      rematchPending = not quitToMenu and matchError.len == 0 and
        matchExitAction == Rematch
      if quitToMenu:
        connection.close()
        connection = nil
        page = HomeMenu
        error = ""
        viewedRevision = 0
        multiplayerHuman = -1
        networkPolicies = newSeq[LocalPolicy](config.playerCount)
        viewedPayload = ""
        roster = RosterState()
      prepared = nil
      preparedRevision = 0
      clearPlayerCommands()
      run = nil
      if matchError.len > 0:
        error = matchError
      continue

    window.onButtonPress = proc(button: Button) =
      ## Captures on clicks and adjusts UI scale with browser-style shortcuts.
      window.captureCursorConfinement(button)
      discard window.scaleKey(
        button, preferences, sk.uiScale, AppName
      )
    window.onFrame = proc() =
      ## Draws this lifecycle state without constructing a hidden match.
      cogentScreen = if page == HomeMenu: "menu" else: "lobby"
      reportPlayback(Playback(menu: page == HomeMenu))
      window.updateCogentPanel()
      discard beginScreenshotFrame(captureTarget, window)
      updateSounds()
      window.updateCursorConfinement(preferences.edgeScrolling)
      window.updateKeyboardGrab()
      var contextInputBlocked = false
      if page notin {SingleMenu, LobbyMenu}:
        participantMenu.dismiss()
        teamPicker.dismiss()
        contextDismissGuard = false
      let needsPlayerName = not confirmedPlayerName(preferences.name)
      if editingPlayer or (page == MultiplayerMenu and needsPlayerName):
          sk.textStyle = "Default"
          discard sk.beginSettings(window, useHudScale = true)
          sk.drawHomeBackground(window)
          let
            view = window.viewSize.vec2 / sk.uiScale
            at = (view - vec2(620, 260)) * 0.5'f
          sk.drawRect(vec2(0), view, rgbx(0, 0, 0, 110))
          sk.lobbyPanel(at, vec2(620, 260))
          sk.drawLabel(if needsPlayerName: "Please enter your player name"
            else: "Change your player name",
            at + vec2(24, 20), vec2(572, 40),
            sk.theme.defaultTextColor, "H1")
          sk.menuInput(window, "newPlayerName", playerName,
            at + vec2(24, 80), 572, 44)
          let
            name = playerName
            valid = confirmedPlayerName(name)
          if playerName.len > 0 and not valid:
            sk.drawLabel("Choose a name other than Player (max 64 bytes, no controls).",
              at + vec2(24, 128), vec2(572, 28),
              sk.theme.disabledTextColor)
          if sk.lobbyButton("Cancel", at + vec2(24, 188), 180) or
            window.buttonPressed[KeyEscape]:
              if needsPlayerName and page == MultiplayerMenu:
                page = HomeMenu
                connectRequested = false
                joinRequested = false
              editingPlayer = false
              playerName = ""
              error = ""
          elif sk.lobbyButton(if needsPlayerName: "Continue" else: "Save",
            at + vec2(396, 188), 200,
            enabled = valid) or (valid and window.buttonPressed[KeyEnter]):
              var updated = preferences
              updated.name = name
              try:
                updated.savePreferences(AppName)
                if roomName == defaultGameName(preferences.name):
                  roomName = defaultGameName(updated.name)
                preferences = updated
                editingPlayer = false
                if connection != nil and connection.client.name != name:
                  connection.client.name = name
                  connection.reconnectAfter(0)
                error = ""
              except MenusError, IOError, OSError:
                error = getCurrentExceptionMsg()
          if error.len > 0:
            sk.menuLabel(error, at + vec2(0, 272), color = LobbyRed)
          sk.drawCogentPanel(window)
          sk.finishUi()
          presentMenu()
          return
      if browsingReplays:
        replayAction = sk.drawReplayBrowser(window, replayBrowser)
        sk.drawCogentPanel(window)
        sk.finishUi()
        presentMenu()
        return
      when not defined(emscripten):
        if softmaxScreen:
          softmaxScreen = sk.drawSoftmaxScreen(window)
          sk.drawCogentPanel(window)
          sk.finishUi()
          presentMenu()
          return
      if rejoining.room.len > 0:
        discard sk.beginSettings(window, useHudScale = true)
        sk.drawHomeBackground(window)
        let
          view = window.viewSize.vec2 / sk.uiScale
          at = (view - vec2(560, 187)) * 0.5'f
          client = connection.client
          message = if client.began:
            "Catching up to the match (" & $client.applied & " / " &
              $client.serverTick & " ticks)"
            else: connection.status()
        sk.lobbyPanel(at, vec2(560, 187))
        sk.lobbyLabel("Rejoining " & rejoining.room, at + vec2(24, 14), 512,
          "LobbyHeading")
        sk.lobbyLabel(message, at + vec2(24, 56), 512)
        if sk.lobbyButton("Cancel", at + vec2(24, 118), 180) or
            window.buttonPressed[KeyEscape]:
          cancelRejoin = true
        sk.finishUi()
        presentMenu()
        return
      if page == HomeMenu:
        case sk.drawLvdHome(window, homeFocus, cogentSignedIn())
        of LvdStayHome: discard
        of LvdPlaySingle:
          roster = RosterState()
          enterSingleSetup()
          lobbyUi.scroll = 0
          lobbyUi.selectedSeat = -1
          rosterScroll.scrollPos = vec2(0)
        of LvdPlayMultiplayer:
          config.playerSlot = 0
          page = MultiplayerMenu
          connectRequested = preferences.server.strip().len > 0 and
            not connection.connecting() and
            (connection == nil or not connection.client.connected)
          lobbyUi.scroll = 0
          lobbyUi.selectedSeat = -1
        of LvdOpenReplays:
          browsingReplays = true
          enableReplayImports(true)
          replayBrowser.refreshRequested = true
          replayBrowser.message = ""
        of LvdOpenSoftmax:
          when not defined(emscripten):
            softmaxScreen = true
        of LvdOpenSettings: page = SettingsMenu
        of LvdExitGame:
          when not defined(emscripten):
            window.closeRequested = true
        if error.len > 0:
          sk.menuLabel(error, vec2(24, 24), color = rgbx(245, 151, 139, 255))
        let
          versionAt = vec2(16, window.viewSize.y.float32 / sk.uiScale - 56)
          versionWidth = sk.getTextSize("LobbyBody", LvdVersionLabel).x
        sk.drawRect(versionAt, vec2(versionWidth + 24, 40), rgbx(18, 15, 20, 200))
        sk.lobbyLabel(LvdVersionLabel, versionAt + vec2(12, 0), versionWidth + 2)
        when not defined(emscripten):
          drawReplayRetry()
        else:
          if browserReplaySaveFailed:
            if sk.lobbyButton("Download unsaved replay", vec2(24, 64), 280):
              discard downloadUnsavedBrowserReplay()
            sk.lobbyLabel(browserReplaySaveStatus, vec2(24, 110), 520,
              tint = LobbyRed)
        sk.drawCogentPanel(window)
        sk.finishUi()
        presentMenu()
        return
      var layout: LobbyLayout
      let
        battleSetup = page in {SingleMenu, LobbyMenu}
        grid = if battleSetup: config.rosterGrid() else: RosterGrid()
      let origin =
        if page == SettingsMenu:
          sk.textStyle = "Default"
          sk.beginLobbySettings(window, useHudScale = true)
        else:
          layout =
            if battleSetup:
              sk.beginLvdBattle(window, lobbyUi, grid.height,
                participantMenu.isOpen or teamPicker.isOpen or contextDismissGuard)
            else:
              sk.beginLobby(window, lobbyUi, "MULTIPLAYER", true, useHudScale = true)
          layout.origin
      try:
        case page
        of HomeMenu:
          discard
        of MultiplayerMenu:
          let
            connected = not editingPlayer and confirmedPlayerName(preferences.name) and
              connection != nil and connection.client.welcomed
            p = layout.origin + vec2(32, 144)
            totalWidth = if layout.compact: 936.0'f else: 1450.0'f
          sk.lobbyPanel(p, vec2(totalWidth, 74))
          sk.lobbyLabel("Server", p + vec2(20, 16), 90, "LobbyBold")
          let previousServer = preferences.server
          sk.lobbyInput(window, "server", preferences.server,
            p + vec2(112, 15), totalWidth - 470)
          if preferences.server != previousServer:
            preferences.savePreferences(AppName)
            savedRoom = loadLvdRoom(preferences.server, lvdIdentity())
          if sk.lobbyButton(if connected: "Reconnect" else: "Connect",
            p + vec2(totalWidth - 340, 15), 160):
              connectRequested = true
          sk.lobbyIcon("status", p + vec2(totalWidth - 156, 23), 24,
            if connected: rgbx(130, 215, 110, 255) else: LobbyMuted)
          sk.lobbyLabel(if connected: "Connected" else: "Offline",
            p + vec2(totalWidth - 122, 16), 116)
          sk.lobbyPanel(layout.left, vec2(layout.leftWidth, layout.panelHeight))
          let list = layout.left + vec2(22)
          sk.lobbyIcon("units", list + vec2(0, 8), 38)
          sk.lobbyLabel("PUBLIC ROOMS", list + vec2(50, 0), 500,
            "LobbyHeading")
          const versionLabel = roomVersionLabel(lvdIdentity(), ReplayFormatVersion)
          sk.lobbyLabel(versionLabel, list + vec2(50, 38),
            500, tint = LobbyMuted)
          if sk.lobbyButton("Refresh", list + vec2(layout.leftWidth - 204, 6),
            160, "loop", connected):
              connection.client.send(RoomMessage(kind: ListRooms))
              nextRoomRefresh = networkTime() + RoomRefreshSeconds
          sk.lobbyIcon("search", list + vec2(4, 94))
          sk.lobbyInput(window, "roomSearch", lobbyUi.search,
            list + vec2(44, 84), layout.leftWidth - 88)
          sk.lobbyLabel("ROOM", list + vec2(0, 136), 360, tint = LobbyMuted)
          sk.lobbyLabel("PLAYERS", list + vec2(390, 136), 130,
            tint = LobbyMuted)
          sk.lobbyLabel("STATUS", list + vec2(540, 136), 130,
            tint = LobbyMuted)
          var matches: seq[int]
          if connected:
            for i, room in connection.client.listings:
              if lobbyUi.search.toLowerAscii() in room.name.toLowerAscii():
                matches.add i
          let
            rowsAt = list + vec2(0, 184)
            rowsSize = vec2(layout.leftWidth - 44, layout.panelHeight - 268)
            contentSize = vec2(rowsSize.x, matches.len.float32 * 68)
          if lobbyUi.roomScroll == nil:
            lobbyUi.roomScroll = FrameState()
          lobbyUi.roomListOverflow = contentSize.y > rowsSize.y
          sk.frameScrollbars(window, lobbyUi.roomScroll,
            rect(rowsAt, rowsSize), contentSize, vec2(1))
          sk.pushClipRect(rect(rowsAt, rowsSize - vec2(14, 0)))
          let rowsOrigin = rowsAt - lobbyUi.roomScroll.scrollPos
          for row in 0 ..< matches.len:
            let
              room = connection.client.listings[matches[row]]
              point = rowsOrigin + vec2(0, row.float32 * 68)
              watching = room.phase != rooms.Lobby or room.occupied == room.seats
            sk.lobbyPanel(point, vec2(rowsSize.x - 16, 60), true)
            sk.lobbyLabel(room.name, point + vec2(12, 10), 365, "LobbyBold")
            sk.lobbyLabel($room.occupied & " / " & $room.seats,
              point + vec2(390, 10), 130)
            sk.lobbyIcon("status", point + vec2(540, 20), 20,
              if watching: LobbyMuted else: rgbx(130, 215, 110, 255))
            sk.lobbyLabel(if room.phase != rooms.Lobby: $room.phase
              elif watching: "Full" else: "Open", point + vec2(570, 10), 120)
            if sk.lobbyButton(if watching: "Watch" else: "Join",
              point + vec2(rowsSize.x - 156, 8), 128, "arrow_right"):
                connection.client.send(RoomMessage(kind: JoinRoom, room: room.id))
                lobbyUi.scroll = 0
          sk.popClipRect()
          if matches.len == 0:
            sk.lobbyLabel(if connected: "No rooms found. Create one to begin."
              elif error.len > 0: error
              else: connection.status(),
              list + vec2(12, 200), layout.leftWidth - 68, tint = LobbyMuted)
            if not connected:
              sk.lobbyLabel("Plain server: ws://host:port/ws",
                list + vec2(12, 240), layout.leftWidth - 68, tint = LobbyMuted)
              sk.lobbyLabel("wss:// requires a server with TLS enabled.",
                list + vec2(12, 278), layout.leftWidth - 68, tint = LobbyMuted)
          sk.lobbyLabel($matches.len & " rooms",
            list + vec2(0, layout.panelHeight - 68), 300)
          if savedRoom.room.len > 0 and sk.lobbyButton("Rejoin match",
              list + vec2(layout.leftWidth - 248, layout.panelHeight - 72),
              202, "loop"):
            rejoinRequested = true
            connectRequested = true
            joinRequested = false
          sk.lobbyPanel(layout.right, vec2(layout.rightWidth, layout.panelHeight))
          let
            create = layout.right + vec2(22)
            width = layout.rightWidth - 44
          sk.lobbyIcon("cross", create + vec2(0, 8), 32)
          sk.lobbyLabel("CREATE ROOM", create + vec2(44, 0), width - 44,
            "LobbyHeading")
          sk.lobbyLabel("Room name", create + vec2(0, 52), width)
          sk.lobbyInput(window, "roomName", roomName,
            create + vec2(0, 96), width)
          sk.lobbyLabel("Visibility", create + vec2(0, 146), width)
          if sk.lobbyButton("Public", create + vec2(0, 190),
            width / 2 - 6, "globe", selected = publicRoom):
              publicRoom = true
          if sk.lobbyButton("Private", create + vec2(width / 2 + 6, 190),
            width / 2 - 6, "lock", selected = not publicRoom):
              publicRoom = false
          sk.lobbyLabel(if publicRoom: "Listed in public rooms."
            else: "Only people with an invite can join.",
            create + vec2(0, 238), width, tint = LobbyMuted)
          if sk.lobbyButton("Create Room", create + vec2(0, 288), width,
            "cross", connected and roomName.strip().len > 0):
              connection.client.send(RoomMessage(
                kind: CreateRoom, name: roomName, number: uint32(config.playerCount),
                tickRate: LvdRelayTickRate.uint32, flag: publicRoom,
                payload: config.toJson()
              ))
              lobbyUi.scroll = 0
          sk.lobbyIcon("link", create + vec2(0, 368))
          sk.lobbyLabel("JOIN BY INVITE", create + vec2(44, 360), width - 44,
            "LobbyHeading")
          sk.lobbyLabel("Invite link or room code", create + vec2(0, 410), width)
          sk.lobbyInput(window, "inviteRoom", invite,
            create + vec2(0, 456), width)
          if sk.lobbyButton("Join Room", create + vec2(0, layout.panelHeight - 72), width,
            "arrow_right", connected and invite.strip().len > 0):
              if invite.contains("?"):
                let parsed = parseUri(invite)
                for key, value in decodeQuery(parsed.query):
                  if key == "room":
                    invite = value
              joinRequested = true
              lobbyUi.scroll = 0
          if sk.lobbyButton("Back", layout.footer, 190, "arrow_left"):
            connection.close()
            connection = nil
            error = ""
            page = HomeMenu
        of SingleMenu, LobbyMenu:
          let
            online = page == LobbyMenu
            client = if online: connection.client else: nil
            snapshot = if online: client.snapshot else: RoomMessage()
            editable = not online or (snapshot.phase == rooms.Lobby and not client.leavingRoom)
            owner = not online or snapshot.participant == client.participant
            canChangeTeam = owner and editable and not config.diplomacySettings.enabled
            contextBlocked = participantMenu.isOpen or teamPicker.isOpen or
              contextDismissGuard
            modal = lobbyUi.selectedSeat != -1 or contextBlocked
          # Keep the underlying UI inert for the entire dismissal gesture.
          contextInputBlocked = contextBlocked
          contextDismissGuard = contextBlocked and window.buttonDown[MouseLeft]
          if participantMenu.teamSeat >= 0 and (not canChangeTeam or
              participantMenu.teamSeat >= config.playerCount):
            participantMenu.dismiss()
          participantMenu.update(client, sk.mousePos, window.viewSize.vec2 / sk.uiScale,
            leftPressed = window.buttonPressed[MouseLeft],
            leftReleased = window.buttonReleased[MouseLeft],
            rightPressed = window.buttonPressed[MouseRight],
            escape = window.buttonPressed[KeyEscape])
          if online and not roster.pending and snapshot.seats.len != config.playerCount:
            raise newException(MenusError, "Room roster does not match its settings")
          if teamPicker.isOpen and not canChangeTeam:
            teamPicker.dismiss()
          var occupiedSeats: seq[int]
          for i in 0 ..< config.playerCount:
            let occupied =
              if online: i < snapshot.seats.len and snapshot.seats[i].owner != 0
              else: i == humanSeat or localPolicies[i].bytes.len > 0 or localPolicies[i].driver != BasicPlayer
            if occupied:
              occupiedSeats.add i
          sk.lvdRosterPanel(layout, config.diplomacySettings.enabled)
          sk.beginRoster(window, layout, rosterScroll, grid.height, not modal)
          let
            scroll = rosterScroll.scrollPos.y
            colors = config.rosterColors()
          sk.drawRosterHeadings(layout, grid, scroll, config, colors)
          var
            emptyCount = 0
            ownCount = 0
            selfReady = client.cosmeticReady()
          for card in grid.cards:
            let
              i = card.seat
              seat = if online and i < snapshot.seats.len: snapshot.seats[i] else: Seat()
              empty = if online: seat.owner == 0
                else: i != humanSeat and localPolicies[i].bytes.len == 0 and
                    localPolicies[i].driver == BasicPlayer
              mine = not online or seat.owner == client.participant
              human = if online: seat.kind == HumanSeat else: i == humanSeat
            var
              name = if empty: "Add player"
                elif human:
                  if preferences.name.len > 0: preferences.name else: "Player"
                elif online: seat.name else: localPolicies[i].name
              controller = if empty: "Empty slot" elif human: "HUMAN" else: "BOT"
            if online and not empty:
              for participant in snapshot.participants:
                if participant.id == seat.owner:
                  controller = participant.name
                  controller.add(if participant.ready: " / Ready" else: " / Not ready")
                  if human:
                    name = participant.name

              if mine:
                inc ownCount
            if empty:
              inc emptyCount
            if sk.seatButton(layout, card, scroll, name, controller, human, empty,
              editable and (owner or mine or empty) and not modal and
                roster.assignmentsEnabled(online), colors[i],
              team = if config.diplomacySettings.enabled: -1
                else: config.playerTeam(i).int):
                lobbyUi.selectedSeat = i
            if not modal and window.buttonPressed[MouseRight] and
                rosterCardHit(layout, card, scroll, sk.mousePos):
              if canChangeTeam and teamBadgeHit(layout, card, scroll, sk.mousePos):
                teamPicker.openTeamPicker(i, sk.mousePos)
              else:
                participantMenu.openSeat(client, i, sk.mousePos, canChangeTeam)
          sk.popClipRect()
          let rosterAt = rosterControlsPosition(layout)
          sk.lobbyLabel($config.playerCount & " players", rosterAt + vec2(454, 0), 180)
          if owner:
            let
              canResize = owner and editable and not modal and not roster.pending
              step = config.rosterStep()
              minimum = if config.mapSettings.layout.requiresEqualTeams: 2 else: 1
            if sk.lobbyButton(if step == 2: "Add 2 players" else: "Add player",
              rosterAt, 210, "cross", canResize and config.playerCount + step <= MaxSeats):
                if online: client.error = ""
                roster.resizeRoster(config, client, config.playerCount + step,
                  if online: snapshot.flag else: publicRoom)
                if online:
                  networkPolicies.setLen(config.playerCount)
                else:
                  localPolicies.setLen(config.playerCount)
            if sk.lobbyButton(if step == 2: "Remove 2 slots"
              else: "Remove slot " & $config.playerCount,
              rosterAt + vec2(222, 0), 210, "minus",
              canResize and config.playerCount - step >= minimum):
                if online: client.error = ""
                roster.resizeRoster(config, client, config.playerCount - step,
                  if online: snapshot.flag else: publicRoom)
                if online:
                  networkPolicies.setLen(config.playerCount)
                  multiplayerHuman = humanAfterRemoval(multiplayerHuman, config.playerCount, step)
                else:
                  localPolicies.setLen(config.playerCount)
                  humanSeat = humanAfterRemoval(humanSeat, config.playerCount, step)
            let
              fill = layout.left + vec2(22, layout.panelHeight - 164)
              botWidth = 346.0'f
            sk.lobbyLabel("Fill empty slots", fill, 156, "LobbyBold")
            var botNames: seq[string]
            for bot in bots:
              botNames.add bot.name
            if chosenPolicy.name notin botNames:
              botNames.add chosenPolicy.name
            sk.lobbyBotSelect(window, lobbyUi.selectedBot, botNames,
              lobbyUi.fillBotMenu, fill + vec2(162, 0), botWidth,
              editable and not modal)
            for bot in bots:
              if bot.name == lobbyUi.selectedBot:
                chosenPolicy = bot
            if sk.lobbyButton("Fill " & $emptyCount & " slots",
              fill + vec2(520, 0), 168, "cross",
              editable and emptyCount > 0 and not modal and
                roster.assignmentsEnabled(online)):
                for i in 0 ..< config.playerCount:
                  if online:
                    if snapshot.seats[i].owner == 0 and i != multiplayerHuman:
                      networkPolicies[i] = chosenPolicy
                      client.send(RoomMessage(kind: ClaimSeat, seat: uint32(i),
                        name: chosenPolicy.name, seatKind: BotSeat))
                  elif i != humanSeat and localPolicies[i].bytes.len == 0 and
                    localPolicies[i].driver == BasicPlayer:
                    localPolicies[i] = chosenPolicy
            if sk.lobbyButton("Shuffle players",
              fill + vec2(700, 0), layout.leftWidth - 744, "shuffle",
              editable and not modal and roster.assignmentsEnabled(online)):
                var seats: seq[int]
                for i in 0 ..< config.playerCount:
                  if not online or snapshot.seats[i].owner == client.participant:
                    seats.add i
                var shuffled = seats
                rng.shuffle(shuffled)
                let
                  oldPolicies = if online: networkPolicies else: localPolicies
                  oldHuman = if online: multiplayerHuman else: humanSeat
                for j, destination in seats:
                  let source = shuffled[j]
                  if online:
                    networkPolicies[destination] = oldPolicies[source]
                    if oldHuman == source:
                      multiplayerHuman = destination
                    client.send(RoomMessage(kind: ClaimSeat,
                      seat: uint32(destination), name: snapshot.seats[source].name,
                      seatKind: snapshot.seats[source].kind))
                  else:
                    localPolicies[destination] = oldPolicies[source]
                    if oldHuman == source:
                      humanSeat = destination
            sk.lobbyLabel(if online and roster.pending: "Syncing settings..."
              elif online: "The host manages all slots. Ready is only an indicator."
              else: "Fill keeps assigned humans and bots. Clear a slot to replace it.",
              fill + vec2(0, 54), layout.leftWidth - 44, tint = LobbyMuted)
          if sk.configPanel(window, lobbyUi, config, layout.right,
            layout.rightWidth, layout.panelHeight,
            owner and editable and not modal,
            showControls = owner,
            gameName = if online: addr matchName else: nil,
            occupied = occupiedSeats):
              roster.dirty = online
          if online:
            let info = layout.left + vec2(22, layout.panelHeight - 72)
            sk.lobbyLabel(snapshot.name, info, 600,
              tint = LobbyMuted)
            if sk.lobbyButton("Copy invite", layout.footer + vec2(204, 0),
              200, "link", not modal):
                copyInvite(inviteBase() & "?server=" & encodeUrl(preferences.server) &
                  "&room=" & encodeUrl(snapshot.room))
            if sk.lobbyButton(if selfReady: "Ready" else: "Not ready",
              layout.footer + vec2(420, 0), 190, "status",
              editable and ownCount > 0 and not roster.dirty and
                not roster.pending and matchName == snapshot.name and not modal,
              iconTint = readinessColor(selfReady)):
                client.toggleCosmeticReady()
            if owner:
              if sk.lobbyButton("Start Game", layout.primary,
                250, "arrow_right",
                editable and not roster.dirty and not roster.pending and
                  matchName == snapshot.name and not modal,
                tint = LobbyGreen):
                  var sources = newSeq[string](networkPolicies.len)
                  for i, policy in networkPolicies: sources[i] = policy.bytes
                  prepared = client.requestStart(sources)
                  preparedRevision = prepared.revision
            if sk.lobbyButton(
              if client.leavingRoom: "Leaving room..."
              elif owner and snapshot.phase in {rooms.Ended, Desynced}:
                "Return to lobby" else: "Leave room",
              layout.footer, 190, "arrow_left", not modal and not client.leavingRoom
            ):
              if owner and snapshot.phase in {rooms.Ended, Desynced}:
                client.send(RoomMessage(kind: ReturnLobby))
                client.error = ""
                error = ""
              else:
                client.requestLeaveRoom()
          else:
            if sk.lobbyButton("Back", layout.footer, 190, "arrow_left", not modal):
              page = HomeMenu
            if sk.lobbyButton("Start Game", layout.primary,
              250, "arrow_right", emptyCount == 0 and not modal,
              tint = LobbyGreen):
                discard parseConfig(config.toJson())
                launchLocal = true
            sk.lobbyLabel(if humanSeat < 0: "Spectating bots"
              else: "Playing seat " & $(humanSeat + 1),
              layout.left + vec2(22, layout.panelHeight - 74), 800, tint = LobbyMuted)
          if sk.drawReplaySaveOption(
            window, layout.left + vec2(22, layout.panelHeight - 38),
            replayPreferences.saveReplay, not modal
          ):
            replayPreferences.saveReplayPreferences()
          let selectedSeat = lobbyUi.selectedSeat
          var drivers: set[LocalDriver]
          if not online:
            when defined(cogent):
              if cogentConnected(): drivers.incl AidePlayer
            when defined(agentServer):
              if getEnv("POLYWORLD_AGENT_TOKEN").len >= 24: drivers.incl ExternalPlayer
            for index, policy in localPolicies:
              if index != selectedSeat: drivers.excl policy.driver
          let choice =
            if modal and not contextBlocked and lobbyUi.selectedSeat >= 0:
              sk.seatPicker(window, lobbyUi, bots, drivers)
            else: SlotChoice()
          if choice.chosen:
            var selected = if choice.driver == AidePlayer:
                LocalPolicy(name: "AIDE player", driver: AidePlayer)
              elif choice.driver == ExternalPlayer:
                LocalPolicy(name: "External player", driver: ExternalPlayer)
              elif choice.file: selectPolicy()
              elif choice.human or choice.clear: LocalPolicy()
              else: bots[choice.bot]
            if not choice.file or selected.bytes.len > 0:
              if choice.file:
                chosenPolicy = selected
                lobbyUi.selectedBot = selected.name
              if online:
                joiningSeat.cancelJoiningSeat()
                if choice.human:
                  client.claimHumanSeat(selectedSeat, multiplayerHuman)
                  for i, seat in snapshot.seats:
                    if i == multiplayerHuman or
                      (seat.owner == client.participant and seat.kind == HumanSeat):
                        networkPolicies[i] = LocalPolicy()
                  multiplayerHuman = selectedSeat
                else:
                  if multiplayerHuman == selectedSeat:
                    multiplayerHuman = -1
                  client.send(RoomMessage(
                    kind: if choice.clear: ReleaseSeat else: ClaimSeat,
                    seat: uint32(selectedSeat), name: selected.name, seatKind: BotSeat
                  ))
                networkPolicies[selectedSeat] = selected
              else:
                if choice.human:
                  if humanSeat >= 0 and humanSeat != selectedSeat:
                    localPolicies[humanSeat] = LocalPolicy()
                  humanSeat = selectedSeat
                elif humanSeat == selectedSeat:
                  humanSeat = -1
                localPolicies[selectedSeat] = selected
              lobbyUi.selectedSeat = -1
          if sk.drawTeamPicker(window, teamPicker, config, occupiedSeats):
            roster.dirty = online
          if online and owner and editable and page == LobbyMenu:
            if roster.publishSettings(config, client, matchName):
              error = ""
            elif client.error.len > 0:
              error = client.error
          if participantMenu.isOpen:
            sk.pushLayer(PopupsLayer)
            let
              view = window.viewSize.vec2 / sk.uiScale
              panel = participantMenu.bounds(view)
            discard sk.interact(rect(vec2(0), view), true)
            sk.lobbyPanel(panel.xy, panel.wh)
            if participantMenu.teamSeat in 0 ..< colors.len:
              let item = participantMenu.teamItemRect(view)
              if sk.lobbyButton("Change team", item.xy, item.w,
                  "chevron_down", tint = colors[participantMenu.teamSeat]):
                teamPicker.openTeamPicker(participantMenu.teamSeat, panel.xy)
                participantMenu.dismiss()
            if participantMenu.target != 0:
              let item = participantMenu.itemRect(view)
              discard sk.lobbyButton(participantMenu.label(client), item.xy,
                item.w, tint = LobbyRed)
              sk.lobbyLabel(participantMenu.warning(client), item.xy + vec2(0, 48),
                item.w, tint = LobbyMuted)
            sk.popLayer()
        of SettingsMenu:
          let height = max(440.0'f,
            window.viewSize.y.float32 / sk.uiScale - origin.y - 50)
          if sk.lvdSettingsPanel(
            window, preferences, AppName, origin, "", height
          ):
            page = HomeMenu
            preferences = effectivePreferences(preferences, inviteServer,
              options.serverUrl)
      except CatchableError as problem:
        error = problem.msg
      if page in {MultiplayerMenu, LobbyMenu, SettingsMenu} and
        not participantMenu.isOpen and not teamPicker.isOpen and
        not contextInputBlocked and
        lobbyUi.selectedSeat == -1 and
        sk.playerButton(window, preferences.name,
          page != LobbyMenu or connection.client.snapshot.phase == rooms.Lobby):
          playerName = if confirmedPlayerName(preferences.name): preferences.name else: ""
          editingPlayer = true
      if error.len > 0:
        sk.lobbyLabel(error, vec2(24, 0), 1400, tint = rgbx(245, 151, 139, 255))
      when not defined(emscripten):
        drawReplayRetry()
      sk.textStyle = "Default"
      sk.drawCogentPanel(window)
      sk.finishUi()
      presentMenu()
    pollEvents()
    waitForDisplay()
    template watchLibraryReplay(initialize: untyped) =
      ## Plays one library replay and comes back to this menu.
      let previousOptions = options
      if browsingReplays:
        enableReplayImports(false)
      try:
        window.onFrame = nil
        options.replayPath = ""
        options.recordPath = ""
        options.botGroups.setLen(0)
        options.playerSlot = 0
        options.serverUrl = ""
        options.roomCode = ""
        options.specifiedFlags = options.specifiedFlags -
          {BotFlag, PlayerFlag, RecordFlag, SeedFlag, ServerFlag, RoomFlag} -
          DurationFlags
        options.viewMode = 0
        initialize
        runGraphics()
        if matchExitAction == WatchReplay:
          discard playCompletedReplay()
        if matchExitAction == ReturnToLobby:
          browsingReplays = false
          enterSingleSetup()
        preferences = effectivePreferences(
          readLvdPreferences(), inviteServer, previousOptions.serverUrl
        )
        replayBrowser.message = ""
      finally:
        if browsingReplays:
          enableReplayImports(true)
        options = previousOptions
        clearPlayerCommands()
        run = nil
        replayBrowser.refreshRequested = true
    when not defined(emscripten):
      if retryReplaySave:
        try:
          unsavedReplays.retryReplaySaves(
            proc(data: ReplayData): string =
              ## Writes a retained game recording to its desktop library.
              saveStoredReplay(data)
          )
          error = ""
          replayBrowser.refreshRequested = true
        except CatchableError as problem:
          error = "Cannot save replay: " & problem.msg
      let asked = takeReplayRequest()
      if asked.path.len > 0:
        # The player's cogent asked to open a replay.
        try:
          watchLibraryReplay:
            if asked.stored:
              initializeReplayMatch(loadStoredReplay(asked.path))
              options.replayPath = asked.name & ".replay"
            else:
              options.replayPath = asked.path
              initializeMatch()
        except CatchableError as problem:
          replayOpenFailed(asked, problem.msg)
        continue
    if browsingReplays:
      try:
        case replayAction.action
        of BackFromReplays:
          enableReplayImports(false)
          discardFileRequest(listRequest)
          discardFileRequest(loadRequest)
          browsingReplays = false
          sk.resetInteractions()
          continue
        of RefreshReplays:
          replayBrowser.refreshRequested = true
          replayBrowser.message = ""
        of ImportReplayFile:
          when defined(emscripten):
            pickBrowserReplay()
          else:
            let source = openFileDialog("Import replay", @[
              FileDialogFilter(name: "Polyworld replay", extensions: "replay")
            ])
            if source.len > 0:
              droppedReplays.add source
        of PlayReplay, DownloadReplayFile:
          if not loadRequest.pending:
            replayRead = replayAction
            loadRequest = beginReplayStoreLoad(replayRead.path)
            replayBrowser.message = "Loading replay..."
        else:
          discard
        when defined(emscripten):
          if importRequest.pending:
            let imported = pollFileRequest(importRequest)
            if imported.ready:
              if imported.error.len > 0:
                replayBrowser.message = imported.error
              else:
                replayImported(imported.data)
          else:
            let file = pollBrowserReplay()
            if file.bytes.len > 0:
              importRequest = beginBrowserReplayImport(file.bytes, file.name)
              replayBrowser.message = "Importing replay..."
        else:
          if droppedReplays.len > 0:
            let source = droppedReplays[0]
            droppedReplays.delete(0)
            replayImported(importStoredReplay(source))
        if replayBrowser.refreshRequested and not listRequest.pending:
          replayBrowser.refreshRequested = false
          listRequest = beginReplayStoreList()
          if replayBrowser.message.len == 0:
            replayBrowser.message = "Loading replay library..."
        let listing = pollFileRequest(listRequest)
        if listing.ready:
          if listing.error.len > 0:
            replayBrowser.message = listing.error
          else:
            replayBrowser.entries = replayStoreEntries(listing.entries)
            if importedPath.len > 0:
              replayBrowser.ui.selectedPath = importedPath
              replayBrowser.ui.scroll = nil
              importedPath = ""
            if replayBrowser.message == "Loading replay library...":
              replayBrowser.message = ""
        let loaded = pollFileRequest(loadRequest)
        if loaded.ready:
          if loaded.error.len > 0:
            replayBrowser.message = loaded.error
          else:
            var name = "LvD.replay"
            for entry in replayBrowser.entries:
              if entry.path == replayRead.path:
                name = entry.name
                break
            if replayRead.action == PlayReplay:
              watchLibraryReplay:
                initializeReplayMatch(decodeReplay(loaded.data))
                options.replayPath = name
            else:
              when defined(emscripten):
                replayBrowser.message = if downloadBrowserFile(name, loaded.data):
                  "Replay downloaded." else: "Could not download replay."
              else:
                replayBrowser.message = ""
                saveReplayFile(loaded.data, defaultName = name)
      except CatchableError as problem:
        replayBrowser.message = problem.msg
      continue
    if launchLocal:
      connection.close()
      connection = nil
      error = ""
      window.onFrame = nil
      config.players.setLen(config.playerCount)
      var sources = newSeq[string](config.playerCount)
      for i, policy in localPolicies:
        if i != humanSeat:
          sources[i] = policy.bytes
          config.players[i].name = policy.name
      try:
        config.playerSlot = int32(humanSeat + 1)
        page = HomeMenu
        while not window.closeRequested:
          if humanSeat >= 0:
            config.players[humanSeat].name = preferences.name
          initializeLocalMatch(config, sources)
          block:
            when defined(cogent) or defined(agentServer):
              defer:
                when defined(cogent): setDirectSeat(nil)
                closePlayers()
              for i, policy in localPolicies:
                if policy.driver == BasicPlayer or i == humanSeat: continue
                let seat = localPlayer(run, i, policy.driver == ExternalPlayer)
                when defined(cogent):
                  if policy.driver == AidePlayer: setDirectSeat(seat)
                else: discard seat
            runGraphics(autoSaveReplay = automaticReplaySave())
          if matchExitAction == WatchReplay:
            discard playCompletedReplay()
          preferences = effectivePreferences(
            readLvdPreferences(), inviteServer, options.serverUrl
          )
          if matchExitAction == ReturnToLobby:
            enterSingleSetup()
          if matchExitAction != Rematch: break
      except CatchableError as problem:
        error = problem.msg
        when not defined(emscripten):
          retainUnsavedReplay(problem)
      clearPlayerCommands()
      run = nil
  window.onFrame = nil
  connection.close()
