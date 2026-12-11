## Game-specific art and startup routing over the shared main menu.
import polyworld/gameviews
proc opensMultiplayer*(room: string, configuredServer = ""): bool =
  ## Explicit server launches and room invites open the multiplayer menu.
  room.len > 0 or configuredServer.len > 0

when not defined(headless):
  import
    chroma, pixie, silky, vmath, windy,
    polyworld/[chrome, gameuis, menus, sounds, uielements],
    polyworld/homes as sharedHomes, assets
  export sharedHomes

  const
    HomeSize = vec2(1672, 941)

  type LvdHomeAction* = enum
    LvdStayHome, LvdPlaySingle, LvdPlayMultiplayer, LvdOpenReplays,
    LvdOpenSettings, LvdOpenSoftmax, LvdExitGame

  when defined(emscripten):
    const
      HomeLabels = ["Single Player", "Multiplayer", "Replays", "Settings"]
      HomeImages = [
        "button-single-player", "button-multiplayer", "button-settings",
        "button-settings"
      ]
      HomeActions = [
        LvdPlaySingle, LvdPlayMultiplayer, LvdOpenReplays, LvdOpenSettings
      ]
      ButtonHeight = 76.0'f
      ButtonStep = 86.0'f
  elif defined(cogent):
    const
      HomeLabels = [
        "Single Player", "Multiplayer", "Replays", "Settings",
        "Connect with Softmax", "Exit"
      ]
      HomeImages = [
        "button-single-player", "button-multiplayer", "button-settings",
        "button-settings", "button-settings", "button-exit"
      ]
      HomeActions = [
        LvdPlaySingle, LvdPlayMultiplayer, LvdOpenReplays, LvdOpenSettings,
        LvdOpenSoftmax, LvdExitGame
      ]
      # Six buttons fit the canvas at this step.
      ButtonHeight = 70.0'f
      ButtonStep = 74.0'f
  else:
    const
      HomeLabels = [
        "Single Player", "Multiplayer", "Replays", "Settings", "Exit"
      ]
      HomeImages = [
        "button-single-player", "button-multiplayer", "button-settings",
        "button-settings", "button-exit"
      ]
      HomeActions = [
        LvdPlaySingle, LvdPlayMultiplayer, LvdOpenReplays, LvdOpenSettings,
        LvdExitGame
      ]
      ButtonHeight = 70.0'f
      ButtonStep = 80.0'f

  proc drawLvdHome*(
    sk: Silky, window: Window, focus: var int, softmaxSignedIn = false
  ): LvdHomeAction =
    ## Draws LvD's home actions using the same art in each client.
    when defined(emscripten):
      sk.uiScale = window.menuUiScale(vec2(720, HomeSize.y), useHudScale = true)
    else:
      sk.uiScale = gameUiScale(window)
    sk.beginPixelUi(window)
    sk.mousePos = window.mousePos.vec2 / sk.uiScale
    let
      view = window.viewSize.vec2 / sk.uiScale
      origin = (view - HomeSize) * 0.5'f
    sk.drawHomeBackground(window)
    sk.drawSprite("home-shade", origin + vec2(386, 95), vec2(900, 850))
    sk.drawSprite("home-logo", origin + vec2(536, 105), vec2(600, 400))
    focus = clamp(focus, 0, HomeLabels.high)
    if window.buttonPressed[KeyUp]:
      focus = (focus + HomeLabels.len - 1) mod HomeLabels.len
      playSound(SelectSound)
    if window.buttonPressed[KeyDown] or window.buttonPressed[KeyTab]:
      focus = (focus + 1) mod HomeLabels.len
      playSound(SelectSound)
    for index, homeLabel in HomeLabels:
      let
        label =
          if softmaxSignedIn and HomeActions[index] == LvdOpenSoftmax:
            "Softmax"
          else: homeLabel
        at = origin + vec2(596, 490 + index.float32 * ButtonStep)
        size = vec2(480, ButtonHeight)
        panel = GameUiPanel(origin: at, size: size)
        hovered = panel.contains(sk.mousePos)
      if hovered and window.mouseDelta != ivec2(0):
        focus = index
      sk.hoverSound(panel)
      let
        tint = if hovered or focus == index: 255'u8 else: 226'u8
        ink =
          if index == 0: rgbx(39, 24, 10, 255)
          else: rgbx(255, 242, 213, 255)
      sk.drawSprite("home-" & HomeImages[index], at, size,
        rgbx(tint, tint, tint, 255))
      sk.drawLabel(label, at, size, ink, "H1", CenterAlign)
      # Listed in `uielements` by the entry's first label. Multiplayer and
      # the Softmax screen are not a cogent's to use, and Exit would end
      # the game under the player.
      let asked = HomeActions[index] notin
        {LvdPlayMultiplayer, LvdOpenSoftmax, LvdExitGame} and
        uiButton(homeLabel)
      if (hovered and window.buttonReleased[MouseLeft]) or
        (focus == index and window.buttonPressed[KeyEnter]) or asked:
          result = HomeActions[index]
          playSound(ClickSound)

  proc effectivePreferences*(stored: Preferences, queryServer,
    configuredServer: string): Preferences =
    ## Resolves preferences loaded at startup or after returning from a match.
    result = stored
    if queryServer.len > 0:
      result.server = queryServer
    elif configuredServer.len > 0:
      result.server = configuredServer

  proc addHomeAssets*(builder: AtlasBuilder) =
    ## Packs LvD artwork into the common menu atlas.
    sharedHomes.addHomeAssets(builder, assets.MenuRoot, assets.MenuImages)
