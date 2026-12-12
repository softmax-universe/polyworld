from polyworld/renderer import beginGameUi
import
  std/tables,
  pixie, silky, vmath, windy,
  polyworld/[chrome, connections, inputs, lobbies, menus, rooms, roomclients,
    sounds],
  ../app, ../net/multiplayer, amethyst, settings

const
  BattleMenuSize =
    when defined(emscripten): vec2(520, 324)
    else: vec2(520, 384)
  # Removing rows must not promote the menu to the next automatic zoom step.
  # Retain the original overlay's scale, then center the shorter box inside it.
  BattleMenuScaleSize =
    when defined(emscripten): vec2(520, 560)
    else: vec2(520, 620)
  BattleMenuInset = vec2(32)
  BattleMenuWidth = 456'f
  # The overlay uses menu units rather than the match's 2400-unit canvas.
  # Keep the painted caps at one fixed scale across all action states.
  BattleMenuArtScale = 0.8'f32
  BattleMenuTextScale = 0.6'f32

type
  MatchMenuPage = enum
    MenuHidden, MenuBattle, MenuSettings
  MatchMenu* = object
    page, previousPage: MatchMenuPage
    origin: Vec2
    paused*: bool
    pausedOnline: bool
    waitingToLeave: bool
    settings: CacSettings

proc screenKey*(menu: MatchMenu): string =
  result = $menu.page
  if menu.page == MenuSettings: result.add "/" & $menu.settings.page

proc visible*(menu: MatchMenu): bool =
  ## Reports whether the overlay owns gameplay input.
  menu.page != MenuHidden

proc battlePaused*(menu: MatchMenu): bool =
  ## The battle and Settings overlays both suspend the local simulation.
  menu.paused or menu.visible

proc pauseOnline(menu: var MatchMenu, app: App) =
  let network = app.network
  if network != nil and network.client.connected and
      not network.isSpectator and
      network.client.snapshot.phase in {Playing, Waiting} and
      not network.client.snapshot.flag:
    network.client.send(RoomMessage(kind: PauseMatch,
      match: network.client.match, flag: true))
    menu.pausedOnline = true

proc resume(menu: var MatchMenu, app: App) =
  let network = app.network
  if menu.pausedOnline and network != nil and network.client.connected and
      not network.isSpectator and
      network.client.snapshot.phase in {Playing, Waiting}:
    network.client.send(RoomMessage(kind: PauseMatch,
      match: network.client.match, flag: false))
  menu.pausedOnline = false
  menu.paused = false
  menu.page = MenuHidden

proc handleEscape*(menu: var MatchMenu, app: App,
    cancelingAction: bool) =
  ## Lets targeting consume Escape before opening the battle menu.
  if menu.waitingToLeave or not app.window.actionPressed(MenuInput):
    return
  if menu.page == MenuSettings and menu.settings.ownsEscape:
    return
  case menu.page
  of MenuSettings:
    playSound(CancelSound)
    menu.page = MenuBattle
  of MenuBattle:
    playSound(CancelSound)
    menu.resume(app)
  of MenuHidden:
    if not cancelingAction:
      menu.page = MenuBattle
      menu.pauseOnline(app)

proc open*(menu: var MatchMenu, app: App) =
  ## Opens the battle menu, as Escape does: the on-screen MENU button.
  if not menu.waitingToLeave and menu.page == MenuHidden:
    playSound(ClickSound)
    menu.page = MenuBattle
    menu.pauseOnline(app)

proc footer(menu: MatchMenu, app: App): string =
  if menu.waitingToLeave:
    "Waiting for the server to confirm."
  elif app.network != nil:
    if not app.network.client.connected: "Connection lost"
    elif app.network.client.snapshot.phase in {Playing, Waiting} and
        not app.network.isSpectator:
      "Leaving ends the battle for every player."
    else: ""
  else: ""

proc size(menu: MatchMenu, app: App): Vec2 =
  result = BattleMenuSize
  if menu.footer(app).len > 0:
    result.y += 40
  when not defined(emscripten):
    if app.replaySaveError.len > 0 or app.replaySavedPath.len > 0:
      result.y += 36

proc leave*(menu: var MatchMenu, app: App) =
  ## Leaves the match, as the battle menu's last button says: offline, for
  ## the main menu. Online, a spectator leaves the room, and a player ends
  ## a match still running for everyone, once the server confirms it.
  let network = app.network
  if network != nil:
    if network.isSpectator:
      network.client.send(RoomMessage(kind: LeaveRoom))
    elif network.client.snapshot.phase in {Playing, Waiting}:
      network.abort("Ended the match from the battle menu.")
      menu.waitingToLeave = network.client.connected
    app.connection.pump()
  if menu.waitingToLeave:
    # The menu says it is waiting, and leaves once the server confirms.
    menu.page = MenuBattle
  else:
    app.returnToMenu = true

proc beginFrame*(menu: var MatchMenu, app: App) =
  ## Starts one UI input frame for the battle or its active modal.
  let
    sk = app.sk
    window = app.window
  if menu.page != menu.previousPage:
    sk.resetInteractions()
    menu.previousPage = menu.page
  if not menu.visible:
    sk.beginGameUi(window, window.size)
    return
  menu.origin = sk.beginOverlay(window,
    if menu.page == MenuSettings: CacSettingsSize else: BattleMenuScaleSize)
  if menu.page != MenuSettings:
    menu.origin += (BattleMenuScaleSize - menu.size(app)) * 0.5'f32

proc draw*(menu: var MatchMenu, app: App) =
  ## Draws only the active modal inside the current UI input frame.
  if not menu.visible:
    return
  let
    sk = app.sk
    window = app.window
    origin = menu.origin
  if menu.waitingToLeave and (not app.network.client.connected or
      app.network.client.snapshot.phase in {Ended, Desynced, Lobby}):
    app.returnToMenu = true
    return
  if menu.page == MenuSettings:
    if sk.drawCacSettings(window, menu.settings, app.preferences, AppName, origin):
      menu.page = MenuBattle
    return
  let
    network = app.network
    online = network != nil
    active = online and network.client.snapshot.phase in {Playing, Waiting}
    spectator = online and network.isSpectator
    content = origin + BattleMenuInset
  sk.drawAmethystHintPanel(rect(origin, menu.size(app)))
  sk.drawAmethystLabel("Battle Menu",
    rect(content - vec2(0, 8), vec2(BattleMenuWidth, 42)),
    font = "AmethystTitle", textScale = BattleMenuTextScale)
  sk.drawRect(content + vec2(104, 46),
    vec2(BattleMenuWidth - 208, 1), amethystTint(AmethystEdge, 0.55))
  if sk.amethystButton(window, rect(origin + vec2(32, 94),
      vec2(BattleMenuWidth, 58)), "Resume", kind = AmethystDefault,
      enabled = not menu.waitingToLeave, textScale = BattleMenuTextScale,
      scale = BattleMenuArtScale):
    menu.resume(app)
  if sk.amethystButton(window, rect(origin + vec2(32, 166),
      vec2(BattleMenuWidth, 48)), "Settings", kind = AmethystSecondary,
      enabled = not menu.waitingToLeave, textScale = BattleMenuTextScale,
      scale = BattleMenuArtScale):
    menu.page = MenuSettings
  when not defined(emscripten):
    if sk.amethystButton(window, rect(origin + vec2(32, 226),
        vec2(BattleMenuWidth, 48)), "Save replay", kind = AmethystSecondary,
        enabled = not menu.waitingToLeave and app.replay == nil and
          app.recording != nil, textScale = BattleMenuTextScale,
        scale = BattleMenuArtScale):
      try:
        discard app.saveCurrentReplay()
      except CatchableError as error:
        app.replaySaveError = "Cannot save replay: " & error.msg
  let replayRow = when defined(emscripten): 0.0'f else: 60.0'f
  sk.drawRect(origin + vec2(32, 230 + replayRow), vec2(BattleMenuWidth, 1),
    amethystTint(AmethystEdge, 0.3))
  let leaveText =
    if not online: "Return to main menu"
    elif spectator: "Leave match"
    elif active: "End match and return"
    elif network.client.snapshot.participant == network.client.participant:
      "Return room to lobby"
    else: "Back to multiplayer"
  if sk.amethystButton(window, rect(origin + vec2(32, 244 + replayRow),
      vec2(BattleMenuWidth, 48)), leaveText,
      kind = if active and not spectator: AmethystDestructive
        else: AmethystSecondary,
      enabled = not menu.waitingToLeave, textScale = BattleMenuTextScale,
      scale = BattleMenuArtScale):
    menu.leave(app)
  let footer = menu.footer(app)
  sk.drawAmethystLabel(footer,
    rect(origin + vec2(32, 310 + replayRow), vec2(BattleMenuWidth, 28)),
    font = "AmethystHelper", textScale = BattleMenuTextScale,
    color = AmethystMuted)
  when not defined(emscripten):
    let message =
      if app.replaySaveError.len > 0: app.replaySaveError
      elif app.replaySavedPath.len > 0: "Replay saved to your library."
      else: ""
    sk.drawAmethystLabel(message,
      rect(origin + vec2(32, 370 + (if footer.len > 0: 40'f32 else: 0)),
        vec2(BattleMenuWidth, 24)),
      font = "AmethystHelper", textScale = 0.55,
      color = if app.replaySaveError.len > 0: AmethystCopper else: AmethystIvory)
