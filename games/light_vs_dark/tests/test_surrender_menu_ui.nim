## Native surrender controls use the production menu and input handlers.
import std/[macros, importutils]
import windy/internal
import ../presets, trafficfixture
include ../graphics
privateAccess(Window)

macro productionButtonHandler(): untyped =
  ## Exercises the real Escape routing for the confirmation page.
  for node in parseStmt(staticRead("../graphics.nim")):
    if node.kind == nnkProcDef and node[0].repr == "runGraphics*":
      for child in node[^1]:
        if child.kind == nnkAsgn and
            child[0].repr == "window.onButtonPress" and
            child[1].kind == nnkLambda:
          result = child
  if result.kind == nnkEmpty:
    error("Missing production button handler")

macro productionConfirmationPage(page: static string): untyped =
  ## Runs the same confirmation dispatch as the production menu frame.
  proc findPage(node: NimNode): NimNode =
    ## Locates the confirmation branch without copying its actions.
    if node.kind == nnkElifBranch and
        node[0].repr == "matchMenu == " & page:
      return node[1]
    for child in node:
      let found = findPage(child)
      if found != nil:
        return found
  result = findPage(parseStmt(staticRead("../graphics.nim")))
  if result == nil:
    error("Missing production confirmation page")

macro productionPausePage(): untyped =
  ## Captures production row bounds while retaining the real widget draws.
  proc captureBounds(node: NimNode): NimNode =
    ## Adds rectangle recording to the actual menu's drawing calls.
    if node.kind == nnkDotExpr:
      case node.repr
      of "sk.lobbyButton": return newDotExpr(ident("sk"), ident("checkedButton"))
      of "sk.menuLabel": return newDotExpr(ident("sk"), ident("checkedLabel"))
      of "sk.drawMatchSurrenderButton":
        return newDotExpr(ident("sk"), ident("checkedSurrender"))
      else: discard
    result = copyNimNode(node)
    for child in node:
      result.add captureBounds(child)
  proc findPage(node: NimNode): NimNode =
    ## Finds the pause page adjacent to its confirmation page.
    if node.kind == nnkIfStmt:
      for child in node:
        if child.kind == nnkElifBranch and
            child[0].repr == "matchMenu == ConfirmSurrenderMenu":
          return node[^1][0]
    for child in node:
      let found = findPage(child)
      if found != nil:
        return found
  let page = findPage(parseStmt(staticRead("../graphics.nim")))
  if page == nil:
    error("Missing production pause page")
  result = captureBounds(page)

proc main() =
  ## Checks confirmation, eligibility, paused execution, and retained viewing.
  run = newLocalMatch(defaultConfig(2), ["", ""])
  run.world = trafficFixture(0, "open").world
  options.playerSlot = 1
  viewMode = 1
  clearPlayerCommands()
  resetMatchStats()
  hudNetwork = nil
  hudResultsNetwork = nil
  transport = initPlayer(live = true, durationTicks = run.maximumTicks,
    playing = false)
  window = newWindow("LvD surrender menu", ivec2(1280, 900), visible = false)
  defer: window.close()
  window.makeContextCurrent()
  loadExtensions()
  pollEvents()
  let builder = buildUiAtlas(factionOrder(run.mapSeed.int64))
  sk = newSilky(window, builder.atlasImage, builder.atlas)
  sk.applyThemePatches()
  sk.uiScale = gameUiScale(window)
  inputBindings = LvdControlProfile.defaults
  customBindingsEnabled = true
  var
    matchMenu = PauseMenu
    preferences: Preferences
    network: NetworkMatch
    scene: CharacterScene
    actionCam = initActionCam(subjectMode = true)
    surrenderPending = false
    leaveMatch, quitToMenu: bool
    quit: MatchQuit
    menuRows: seq[GameUiPanel]
  let hooks = GraphicsHooks()
  proc playerMode(): bool =
    ## Supplies the ownership predicate used by the production input callback.
    options.playerSlot > 0 and not run.replayMode
  proc applyPresentedSelection() =
    ## The fixture does not run a world-rendering selection pass.
    discard
  proc rebakeScene(initial = false) =
    doAssert false, "The surrender menu fixture does not render terrain"
  proc saveToLibrary() =
    ## The test never activates replay exports from the pause menu.
    doAssert false, "Unexpected replay-save click"
  productionButtonHandler()

  proc checkedButton(sk: Silky, text: string, at: Vec2, width: float32,
      enabled = true): bool =
    ## Records the real full-width button bounds before rendering it.
    menuRows.add GameUiPanel(origin: at, size: vec2(width, 44))
    sk.lobbyButton(text, at, width, enabled = enabled)

  proc checkedLabel(sk: Silky, text: string, at: Vec2,
      width: float32) =
    ## Records the production label line without substituting its content.
    menuRows.add GameUiPanel(origin: at, size: vec2(width, 28))
    sk.menuLabel(text, at, width)

  proc checkedSurrender(sk: Silky, at: Vec2,
      network: NetworkMatch): bool =
    ## Records the surrender row and delegates its visibility and input.
    menuRows.add GameUiPanel(origin: at, size: vec2(464, 44))
    sk.drawMatchSurrenderButton(at, network)

  proc input(point: Vec2, pressed, released: bool) =
    ## Sends real transient pointer state into the shared menu widgets.
    window.state.perFrame = PerFrame()
    window.state.buttonDown = {}
    window.state.mousePos = (point * sk.uiScale).ivec2
    window.state.mousePrevPos = window.state.mousePos
    if pressed:
      window.state.perFrame.buttonPressed.incl MouseLeft
      window.state.buttonDown.incl MouseLeft
    if released:
      window.state.perFrame.buttonReleased.incl MouseLeft

  proc renderButton(point = vec2(-100), pressed = false,
      released = false): bool =
    ## Draws the production pause-menu action without activating it in code.
    input(point, pressed, released)
    let origin = sk.beginLvdMatchMenu(window, false)
    menuRows.setLen(0)
    matchMenu = PauseMenu
    productionPausePage()
    result = matchMenu == ConfirmSurrenderMenu
    for i, row in menuRows:
      doAssert row.origin.x >= origin.x and row.origin.y >= origin.y
      doAssert row.origin.x + row.size.x <= origin.x + 464
      doAssert row.origin.y + row.size.y <= origin.y + 524,
        "A pause-menu row extends beyond the native panel's inner height"
      doAssert (row.origin.y + row.size.y) * sk.uiScale <= window.size.y.float32
      for j in 0 ..< i:
        let other = menuRows[j]
        doAssert row.origin.y >= other.origin.y + other.size.y or
          other.origin.y >= row.origin.y + row.size.y,
          "Pause-menu rows overlap after inserting Surrender"
    sk.endUi()

  proc renderConfirmation(point = vec2(-100), pressed = false,
      released = false) =
    ## Runs the actual confirmation buttons with the paused-match warning.
    input(point, pressed, released)
    let origin = sk.beginLvdMatchMenu(window, false)
    productionConfirmationPage("ConfirmSurrenderMenu")
    sk.endUi()

  proc renderQuitConfirmation(point = vec2(-100), pressed = false,
      released = false) =
    input(point, pressed, released)
    let origin = sk.beginLvdMatchMenu(window, false)
    productionConfirmationPage("ConfirmQuitMenu")
    sk.endUi()

  proc clickButton(point: Vec2): bool =
    ## Requires a complete pointer press and release for a menu action.
    doAssert not renderButton(point, pressed = true)
    renderButton(point, released = true)

  proc clickConfirmation(point: Vec2) =
    ## Requires a complete pointer press and release for confirmation.
    renderConfirmation(point, pressed = true)
    doAssert matchMenu == ConfirmSurrenderMenu
    renderConfirmation(point, released = true)

  discard renderButton()
  let origin = sk.beginLvdMatchMenu(window, false)
  sk.endUi()
  let baseline = run.stateHash()
  doAssert canSurrenderMatch(network)
  doAssert clickButton(origin + vec2(232, 298))
  doAssert run.stateHash() == baseline
  doAssert not transport.playing
  matchMenu = ConfirmSurrenderMenu
  clickConfirmation(origin + vec2(232, 186))
  doAssert matchMenu == PauseMenu
  doAssert not surrenderPending
  doAssert run.stateHash() == baseline
  doAssert not transport.playing
  run.flushPlayerCommands()
  doAssert not run.world.players[0].defeated

  matchMenu = ConfirmSurrenderMenu
  window.state.perFrame = PerFrame()
  window.onButtonPress(KeyEscape)
  doAssert matchMenu == PauseMenu
  doAssert not run.world.players[0].defeated
  doAssert not transport.playing

  options.playerSlot = 0
  doAssert not canSurrenderMatch(network)
  doAssert not submitMatchSurrender(network)
  options.playerSlot = 1
  run.replayMode = true
  doAssert not canSurrenderMatch(network)
  doAssert not submitMatchSurrender(network)
  run.replayMode = false
  run.historyPlayback = true
  doAssert not canSurrenderMatch(network)
  doAssert not submitMatchSurrender(network)
  run.historyPlayback = false
  run.world.players[0].defeated = true
  doAssert not canSurrenderMatch(network)
  doAssert not submitMatchSurrender(network)
  run.world.players[0].defeated = false
  run.world.over = true
  doAssert not canSurrenderMatch(network)
  doAssert not submitMatchSurrender(network)
  run.world.over = false
  let savedTick = run.world.tick
  run.world.tick = run.maximumTicks
  doAssert not canSurrenderMatch(network)
  run.world.tick = savedTick

  network = NetworkMatch(game: run, started: true, playerSeats: @[0, 1],
    client: RoomClient(participant: 1, match: 1, connected: true,
      welcomed: true))
  network.client.snapshot = RoomMessage(kind: RoomState, phase: rooms.Playing,
    seats: @[Seat(owner: 1, kind: HumanSeat), Seat(owner: 2, kind: HumanSeat)])
  network.client.appliedSeats = network.client.snapshot.seats
  doAssert canSurrenderMatch(network)
  network.client.snapshot.phase = rooms.Waiting
  network.client.snapshot.flag = true
  doAssert canSurrenderMatch(network),
    "A controlling human can confirm surrender while paused"
  options.playerSlot = 2
  doAssert not canSurrenderMatch(network)
  doAssert not submitMatchSurrender(network)
  options.playerSlot = 1
  network.client.participant = 3
  doAssert not canSurrenderMatch(network),
    "An unseated observer cannot surrender another kingdom"
  network.client.participant = 1
  network.client.snapshot.seats[0].owner = 2
  doAssert not canSurrenderMatch(network),
    "Pending controller changes must immediately hide surrender"
  network.client.snapshot.seats[0].owner = 1
  network.client.snapshot.seats[0].kind = BotSeat
  doAssert not canSurrenderMatch(network)
  network.client.snapshot.seats[0].kind = HumanSeat
  network.client.snapshot.phase = rooms.Ended
  doAssert not canSurrenderMatch(network)
  network.client.snapshot.phase = rooms.Playing
  network.finished = true
  doAssert not canSurrenderMatch(network)
  network.finished = false
  run.networked = true
  network.client.snapshot.room = "Active room"
  hudResultsNetwork = network
  discard clickButton(origin + vec2(232, 352))
  doAssert matchMenu == ConfirmQuitMenu
  doAssert quit.target == QuitMainMenu
  doAssert not quit.confirmed and not network.client.leavingRoom
  doAssert network.client.outgoing.len == 0
  let cancel = origin + vec2(110, 144)
  renderQuitConfirmation(cancel, pressed = true)
  renderQuitConfirmation(cancel, released = true)
  doAssert matchMenu == PauseMenu and not quit.confirmed
  doAssert network.client.outgoing.len == 0
  discard clickButton(origin + vec2(232, 352))
  window.onButtonPress(KeyEscape)
  doAssert matchMenu == PauseMenu and not quit.confirmed
  discard clickButton(origin + vec2(232, 352))
  let yes = origin + vec2(354, 144)
  renderQuitConfirmation(yes, pressed = true)
  doAssert not quit.confirmed
  renderQuitConfirmation(yes, released = true)
  doAssert quit.confirmed and quit.player == 0 and not quit.quitReady(network),
    $quit & " can surrender: " & $canSurrenderMatch(network) & " menu: " & $matchMenu
  doAssert not network.client.leavingRoom
  run.world.players[0].defeated = true
  run.world.players[0].surrendered = true
  doAssert quit.quitReady(network)
  run.world.players[0].defeated = false
  run.world.players[0].surrendered = false
  run.networked = false
  quit = MatchQuit()
  clearPlayerCommands()
  hudResultsNetwork = nil
  network.client.connected = false
  doAssert not canSurrenderMatch(network)
  matchMenu = ConfirmQuitMenu
  quit = MatchQuit(target: QuitApplication)
  renderQuitConfirmation(yes, pressed = true)
  renderQuitConfirmation(yes, released = true)
  doAssert quit.confirmed and quit.quitReady(network),
    "Disconnected player must be able to confirm and complete quit"
  quit = MatchQuit()
  matchMenu = HiddenMatchMenu
  network = nil

  matchMenu = ConfirmSurrenderMenu
  clickConfirmation(origin + vec2(232, 242))
  doAssert matchMenu == HiddenMatchMenu
  doAssert surrenderPending
  doAssert transport.playing, "A confirmed paused surrender must resume"
  doAssert run.stateHash() == baseline,
    "Confirmation must queue an order, not bypass the simulation tick"
  for tick in 0 ..< DecisionTicks:
    advanceGame()
    if run.world.players[0].defeated:
      break
  doAssert run.world.players[0].defeated
  doAssert run.world.players[0].surrendered
  doAssert run.recorder.data.actions.len == 1
  doAssert run.recorder.data.actions[0].kind == ActionSurrender
  doAssert run.recorder.data.actions[0].playerId == 0
  doAssert not canSurrenderMatch(network)
  doAssert options.playerSlot == 1,
    "Surrender should retain the player's match view"
  doAssert matchExitAction == NoMatchExit,
    "Surrender must not send the player to a lobby or main menu"
  doAssert not leaveMatch and not quitToMenu
  echo "Surrender confirmation, input, and paused execution passed"

main()
