import gameviews
import
  std/[os, strutils],
  chroma, jsony, pixie, silky, vmath, windy,
  chrome, connections, displays, gameuis, inputs, policies, recordingcontrols,
  rtscameras, sounds, webfields

export chrome.scaleModifier

const
  PreviousDefaultServer = "ws://127.0.0.1:8090/ws"
  ReplayUploadLabel* = "Auto-upload replays"
  ReplayUploadLocked* = "POLYWORLD_RECORDINGS has disabled replay uploads."
  ReplayUploadTemporary* = "Could not save this setting. Check it again next time."
  ReplayUploadDetails* = [
    "Send every player's moves anonymously to Softmax.",
    "Uploads omit names and chat. Local saves stay separate.",
    "In multiplayer, the host controls uploads."
  ]

type
  MenusError* = object of CatchableError
  MenuPage* = enum
    HomeMenu, SingleMenu, MultiplayerMenu, LobbyMenu, SettingsMenu
  SettingsTab = enum
    DisplaySettings = "Display"
    SoundSettings = "Sound"
    ControlsSettings = "Controls"
    NetworkingSettings = "Networking"
  AntiAliasingMode* = enum
    AaOff = "Off"
    Aa2x = "2×"
    Aa4x = "4×"
  TreeLodLevel* = enum
    TreeLod0 = "LOD 0"
    TreeLod1 = "LOD 1"
    TreeLod2 = "LOD 2"
    TreeLod3 = "LOD 3"
    TreeLod4 = "LOD 4"
  Preferences* = object
    name*: string
    server*: string = DefaultMultiplayerServer
    customServer: bool
    fullscreen*: bool
    windowMode*: WindowMode
    resolution*: WindowResolution
    fps*: int = 60
    interpolation*: bool = true
    ambientOcclusion*: bool = true
    disableShadows*: bool
    simpleWater*: bool
    antiAliasing*: AntiAliasingMode = Aa4x
    treeLod*: TreeLodLevel = TreeLod2
    edgeScrolling*: EdgeScrollMode = FullscreenEdgeScroll
    invertScroll*: bool
    scrollStrength*: int = 100
    bindings*: InputBindings = DefaultBindings
    mainVolume*: int = 100
    musicVolume*: int = 25
    fxVolume*: int = 100
    uiVolume*: int = 100
    uiScaleMode*: UiScaleMode
    uiScalePercent*: int = 100
    uiScaleInPoints*: bool
  LocalDriver* = enum
    BasicPlayer, AidePlayer, ExternalPlayer
  LocalPolicy* = object
    name*, bytes*: string
    driver*: LocalDriver
  ControlBinding* = object
    ## One visible action, in the game's preferred order and terminology.
    action*: InputAction
    label*: string
  ControlProfile* = object
    ## Presentation and reset defaults; runtime bindings remain shared.
    actions*: seq[ControlBinding]
    defaults*: InputBindings
  ControlExtension* = object
    ## Optional game-owned rows; the shared menu knows no game actions.
    draw*: proc(sk: Silky, window: Window, origin: Vec2)
    capturing*: proc(): bool
    validateBinding*: proc(action: InputAction, key: Button): string
  LegacySoundPreferences = object
    soundMuted: bool
  SoundLaunch = object
    explicit, silent, applied: bool
    volume, savedVolume: int

const
  DefaultControlProfile* = block:
    var profile = ControlProfile(defaults: DefaultBindings)
    for action in InputAction:
      profile.actions.add ControlBinding(action: action, label: $action)
    profile

  MenuInk* = rgbx(222, 231, 228, 255)
  MenuMuted* = rgbx(137, 158, 150, 255)
  MenuAccent* = rgbx(184, 215, 139, 255)

var
  settingsTab: SettingsTab
  captureAction: InputAction
  captureSlot: int
  bindingError: string
  soundLaunch: SoundLaunch

func aaSampleCount*(mode: AntiAliasingMode): int =
  case mode
  of AaOff: 0
  of Aa2x: 2
  of Aa4x: 4

when defined(emscripten):
  when defined(embedViewer):
    {.emit: """
    #include <emscripten.h>
    static int polyworldPickPolicy(void) { return 0; }
    """.}
  else:
    {.emit: """
    #include <emscripten.h>
    EM_ASYNC_JS(int, polyworldPickPolicy, (), {
      return await new Promise(resolve => {
        const input = document.createElement('input');
        input.type = 'file'; input.accept = '.bas,.zip';
        input.style.display = 'none';
        document.body.appendChild(input);
        let finished = false;
        const done = value => {
          if (finished) return;
          finished = true; input.remove(); resolve(value);
        };
        input.oncancel = () => done(0);
        input.onchange = async () => {
          const file = input.files[0];
          if (!file) return done(0);
          if (file.size > 16 * 1024 * 1024) return done(-1);
          try {
            const bytes = new Uint8Array(await file.arrayBuffer());
            FS.writeFile('/tmp/polyworld-local-policy.bin', bytes);
            FS.writeFile('/tmp/polyworld-local-policy.name', file.name);
            done(1);
          } catch (e) { done(-2); }
        };
        input.click();
      });
    });
    """.}
  {.emit: """
  EM_JS(void, polyworldInvite, (char* output, int length), {
    const url = new URL(window.location.href);
    stringToUTF8(url.origin + url.pathname, output, length);
  });
  EM_JS(void, polyworldParameter, (const char* name, char* output, int length), {
    const value = new URLSearchParams(window.location.search).get(UTF8ToString(name));
    stringToUTF8(value || '', output, length);
  });
  EM_JS(void, polyworldSaveReplay, (const char* bytes, int length), {
    const blob = new Blob([HEAPU8.slice(bytes, bytes + length)],
      {type: 'application/octet-stream'});
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url; link.download = 'gota.replay';
    document.body.appendChild(link); link.click(); link.remove();
    setTimeout(() => URL.revokeObjectURL(url), 10000);
  });
  """.}
  proc polyworldPickPolicy(): cint {.importc, nodecl.}
  proc polyworldInvite(output: cstring, length: cint) {.importc, nodecl.}
  proc polyworldParameter(
    name, output: cstring, length: cint
  ) {.importc, nodecl.}
  proc polyworldSaveReplay(bytes: cstring, length: cint) {.importc, nodecl.}

proc saveReplayFile*(bytes: string, defaultName = "") =
  ## Saves an ordinary replay locally without uploading its contents.
  when defined(emscripten):
    polyworldSaveReplay(bytes.cstring, cint(bytes.len))
  else:
    let path = saveFileDialog("Save replay", @[
      FileDialogFilter(name: "Polyworld replay", extensions: "replay")
    ], defaultName = defaultName)
    if path.len > 0:
      try:
        writeFile(path, bytes)
      except IOError, OSError:
        raise newException(MenusError, "Cannot save replay: " & getCurrentExceptionMsg())

proc configureSoundLaunch*(silent: bool, explicit = true) =
  ## Applies explicit launch flags to Master without replacing saved levels.
  soundLaunch = SoundLaunch(explicit: explicit, silent: silent)

proc readPreferences*(app: string): Preferences =
  ## Loads native or browser settings through Windy's configuration storage.
  when defined(embedViewer):
    discard app
    return Preferences()
  else:
    let bytes = when defined(backendBench): ""
      else: getConfig(app, "settings.json")
    result = Preferences()
    if bytes.len > 0:
      try:
        result = bytes.fromJson(Preferences)
        if not result.customServer and result.server == PreviousDefaultServer:
          result.server = DefaultMultiplayerServer
        if bytes.fromJson(LegacySoundPreferences).soundMuted:
          result.mainVolume = 0
      except JsonError as error:
        raise newException(MenusError, "Cannot read settings: " & error.msg)
    # A cleared server field means no server was chosen: use the default.
    if result.server.strip.len == 0:
      result.server = DefaultMultiplayerServer
    if result.windowMode == BorderlessWindow:
      result.windowMode = Fullscreen
    result.fps = clamp(result.fps, 0, 240)
    result.scrollStrength = clamp(result.scrollStrength, 25, 300)
    result.mainVolume = clamp(result.mainVolume, 0, 100)
    result.musicVolume = clamp(result.musicVolume, 0, 100)
    result.fxVolume = clamp(result.fxVolume, 0, 100)
    result.uiVolume = clamp(result.uiVolume, 0, 100)
    if soundLaunch.explicit:
      if not soundLaunch.applied:
        soundLaunch.savedVolume = result.mainVolume
        soundLaunch.volume =
          if soundLaunch.silent: 0
          elif result.mainVolume > 0: result.mainVolume
          else: 100
        soundLaunch.applied = true
      result.mainVolume = soundLaunch.volume
    result.uiScalePercent = clamp(result.uiScalePercent, 25, 400)
    if result.name.len > 64:
      result.name.setLen(64)

proc savePreferences*(preferences: Preferences, app: string) =
  ## Saves ordinary preferences without bot data or reconnect secrets.
  when defined(embedViewer):
    discard preferences
    discard app
  else:
    var saved = preferences
    saved.customServer = saved.server != DefaultMultiplayerServer
    if soundLaunch.explicit and soundLaunch.applied:
      if preferences.mainVolume == soundLaunch.volume:
        saved.mainVolume = soundLaunch.savedVolume
      else:
        soundLaunch = SoundLaunch()
    setConfig(app, "settings.json", saved.toJson())

proc applyPreferences*(
  preferences: Preferences,
  window: Window,
  configureDisplay = true
) =
  ## Applies shared presentation settings to the existing window.
  inputBindings = preferences.bindings
  chrome.uiScaleMode = preferences.uiScaleMode
  chrome.uiScalePercent = preferences.uiScalePercent
  if configureDisplay:
    when defined(emscripten):
      window.setFullscreen(preferences.fullscreen)
    else:
      window.configureWindow(preferences.windowMode, preferences.resolution)
  framePaceHz = preferences.fps
  interpolateVisuals = preferences.interpolation
  configureSounds(
    false, preferences.mainVolume,
    preferences.fxVolume, preferences.uiVolume, preferences.musicVolume
  )

proc customScale(preferences: var Preferences, percent: int) =
  ## Selects a fixed scale without changing other window settings.
  preferences.uiScaleMode = CustomUiScale
  preferences.uiScalePercent = clamp(percent, 25, 400)
  preferences.uiScaleInPoints = true
  chrome.uiScaleMode = preferences.uiScaleMode
  chrome.uiScalePercent = preferences.uiScalePercent

proc scaleKey*(
  window: Window,
  button: Button,
  preferences: var Preferences,
  currentScale: float32,
  app: string
): bool =
  ## Handles browser-style scale shortcuts and saves the explicit choice.
  var percent =
    if preferences.uiScaleMode == AutoUiScale:
      int(currentScale / uiScaleReference * 100 + 0.5'f)
    else:
      preferences.uiScalePercent
  if not window.adjustUiZoom(button, percent):
    return false
  preferences.customScale(percent)
  preferences.savePreferences(app)
  true

proc selectPolicy*(): LocalPolicy =
  ## Reads a local policy into process memory without uploading it anywhere.
  when defined(emscripten):
    let code = polyworldPickPolicy()
    if code == 0:
      return
    if code < 0:
      raise newException(PolicyError, "Cannot read policy, maximum size is 16 MiB")
    result.bytes = readPolicyBytes("/tmp/polyworld-local-policy.bin")
    result.name = readFile("/tmp/polyworld-local-policy.name")
    removeFile("/tmp/polyworld-local-policy.bin")
    removeFile("/tmp/polyworld-local-policy.name")
  else:
    let path = openFileDialog("Choose local bot", @[
      FileDialogFilter(name: "BASIC policy or package", extensions: "bas,zip")
    ])
    if path.len == 0:
      return
    result.name = path.extractFilename()
    result.bytes = readPolicyBytes(path)
  discard loadPolicy(result.bytes)

proc inviteBase*(): string =
  ## Returns the browser's game URL for an invite, or a native URI prefix.
  when defined(emscripten):
    result = newString(4096)
    polyworldInvite(cast[cstring](result[0].addr), 4096)
    result.setLen(result.find('\0'))
  else:
    result = "polyworld://join"

proc inviteParameter*(name: string): string =
  ## Reads an invitation parameter without treating it as a local bot URL.
  when defined(emscripten):
    result = newString(4096)
    polyworldParameter(name.cstring, cast[cstring](result[0].addr), 4096)
    result.setLen(result.find('\0'))

proc copyInvite*(text: string) =
  ## Copies an invitation using the platform clipboard.
  setClipboardString(text)

proc menuLabel*(
    sk: Silky, text: string, position: Vec2,
    width = 580.0'f, color = MenuInk, font = "Default"
) =
  ## Draws a consistent label on any game's frontend.
  sk.drawLabel(text, position, vec2(width, 28), color, font)

proc menuButton*(
    sk: Silky, window: Window, text: string, position: Vec2,
    width = 280.0'f, enabled = true
): bool =
  ## Draws a shared menu button with a predictable pointer hit area.
  let
    size = vec2(width, 36)
    hovered = sk.mousePos.x >= position.x and
      sk.mousePos.y >= position.y and sk.mousePos.x < position.x + size.x and
      sk.mousePos.y < position.y + size.y
    color =
      if not enabled: rgbx(29, 37, 35, 255)
      elif hovered: rgbx(66, 83, 73, 255)
      else: rgbx(41, 54, 48, 255)
  sk.drawRect(position, size, color)
  sk.hoverSound(GameUiPanel(origin: position, size: size), enabled)
  sk.drawLabel(
    text, position, size, if enabled: MenuInk else: MenuMuted,
    "Default", CenterAlign
  )
  result = enabled and hovered and window.buttonPressed[MouseLeft]
  if result:
    playSound(ClickSound)

template soundButton(label: string, enabled: bool, body: untyped) =
  ## Adds pointer-entry feedback to a standard Silky menu button.
  block:
    let
      soundLabel = label
      soundEnabled = enabled
    sk.startCurrentChildren()
    let size = sk.getTextSize(sk.textStyle, soundLabel) +
      vec2(sk.theme.padding.float32) * 2
    sk.hoverSound(
      GameUiPanel(origin: sk.placedAt(size), size: size), soundEnabled
    )
    button soundLabel, soundEnabled:
      body

template soundButton(label: string, body: untyped) =
  ## Adds pointer-entry feedback to an enabled Silky menu button.
  soundButton(label, true):
    body

proc menuInput*(
    sk: Silky, window: Window, id: string, value: var string,
    position: Vec2, width = 280.0'f, height = 36.0'f,
    multiline = false
) =
  ## Draws an editable field using Silky's native text selection behavior.
  sk.at = position
  sk.webField(window, id, value, vec2(width, height))
  sk.textBox(
    window, id, value, width, height,
    wrapWords = multiline, singleLine = not multiline
  )

proc beginMenu*(sk: Silky, window: Window, title, subtitle: string): Vec2 =
  ## Starts a shared menu frame scaled to fit smaller windows.
  sk.uiScale = window.menuUiScale(vec2(1150, 880))
  sk.beginPixelUi(window)
  sk.mousePos = window.mousePos.vec2 / sk.uiScale
  sk.clearScreen(rgbx(20, 29, 27, 255))
  let size = window.viewSize.vec2 / sk.uiScale
  result = vec2(max(24.0'f, (size.x - 1040) / 2), 28)
  sk.menuLabel(title, result, color = MenuAccent, font = "H1")
  sk.menuLabel(subtitle, result + vec2(0, 42), width = 1040, color = MenuMuted)
  result.y += 92

proc beginSettings*(
    sk: Silky, window: Window, headerHeight = 0.0'f, useHudScale = false
): Vec2 =
  ## Places the shared settings page below its heading at a readable scale.
  sk.uiScale = window.menuUiScale(vec2(800, 540 + headerHeight), useHudScale)
  sk.beginPixelUi(window)
  sk.clearScreen(rgbx(0, 0, 0, 255))
  result = vec2(
    (window.viewSize.x.float32 / sk.uiScale - 720) / 2,
    50 + headerHeight
  )

proc beginOverlay*(sk: Silky, window: Window, size: Vec2,
    useHudScale = false): Vec2 =
  ## Centers a modal over the rendered game without clearing its framebuffer.
  sk.uiScale = window.menuUiScale(size + vec2(48), useHudScale)
  sk.beginPixelUi(window)
  sk.textStyle = "Default"
  let view = window.viewSize.vec2 / sk.uiScale
  sk.drawRect(vec2(0), view, rgbx(0, 0, 0, 110))
  result = (view - size) * 0.5'f

proc resetBindings*(
    preferences: var Preferences, controls = DefaultControlProfile
) =
  ## Resets this game's bindings without changing other preferences.
  preferences.bindings = controls.defaults

proc percentageSlider(
  sk: Silky,
  window: Window,
  caption: string,
  volume: var int,
  origin: Vec2,
  minimum = 0,
  maximum = 100,
  scaleStops = false
) =
  ## Edits a saved percentage with the standard Silky slider.
  sk.drawLabel(caption, origin, vec2(210, 36), sk.theme.defaultTextColor)
  sk.pushLayout(
    origin + vec2(210, 0),
    vec2(420 + sk.theme.padding.float32 * 3, 36)
  )
  let previous = volume
  scrubber("percentage" & caption, volume, minimum, maximum)
  if scaleStops and volume != previous:
    volume = snapUiScalePercent(volume)
  sk.popLayout()
  sk.drawLabel(
    $volume & "%",
    origin + vec2(645, 0),
    vec2(75, 36),
    sk.theme.defaultTextColor
  )

proc bindingsPanel(
    sk: Silky,
    window: Window,
    preferences: var Preferences,
    origin: Vec2,
    height: float32,
    controls: ControlProfile,
    extension: ControlExtension
) =
  ## Edits two bindings per action using the existing Silky buttons.
  let capturing = bindingCapture
  let extensionCapturing = extension.capturing != nil and extension.capturing()
  if capturing and not extensionCapturing:
    for key in Button:
      if key in {ButtonUnknown, DoubleClick, TripleClick, QuadrupleClick}:
        continue
      if window.buttonPressed[key]:
        if key != KeyEscape:
          let binding = if key == KeyBackspace: ButtonUnknown else: key
          bindingError =
            if extension.validateBinding == nil: ""
            else: extension.validateBinding(captureAction, binding)
          if bindingError.len == 0:
            preferences.bindings.bindInput(captureAction, captureSlot, binding)
        bindingCapture = false
        break
  sk.at = origin + vec2(0, 56)
  checkBox "Invert mouse scroll", preferences.invertScroll
  sk.percentageSlider(
    window, "Scroll wheel strength", preferences.scrollStrength,
    origin + vec2(0, 96), 25, 300
  )
  sk.drawLabel(
    if capturing: "Press a key or mouse button. Esc cancels; Backspace clears."
    elif bindingError.len > 0: bindingError
    else: "Click a binding to change it. Conflicting bindings are cleared.",
    origin + vec2(0, 138), vec2(720, 34), sk.theme.defaultTextColor
  )
  frame "Control bindings", origin + vec2(0, 178), vec2(720, height - 224):
    sk.startCurrentChildren()
    let listOrigin = sk.at
    for i, control in controls.actions:
      let
        action = control.action
        row = listOrigin + vec2(0, i.float32 * 38)
      sk.drawLabel(control.label, row, vec2(295, 36), sk.theme.defaultTextColor)
      for slot in 0 .. 1:
        sk.at = row + vec2((300 + slot * 190).float32, 0)
        let label =
          if capturing and action == captureAction and slot == captureSlot:
            "Press a button..."
          else:
            preferences.bindings[action][slot].bindingLabel
        soundButton label, not capturing:
          bindingError = ""
          captureAction = action
          captureSlot = slot
          bindingCapture = true
    if extension.draw != nil:
      extension.draw(sk, window, listOrigin + vec2(0, controls.actions.len.float32 * 38 + 12))
  sk.at = origin + vec2(500, height - 32)
  soundButton "Reset bindings", not capturing:
    preferences.resetBindings(controls)
    bindingError = ""

proc settingsPanel*(
    sk: Silky, window: Window, preferences: var Preferences,
    app: string, origin: Vec2, title = "Settings", height = 440.0'f,
    controls = DefaultControlProfile,
    extension = ControlExtension(),
    supportsAmbientOcclusion = false,
    displayExtension: proc(sk: Silky, preferences: var Preferences,
      origin: Vec2) = nil
): bool =
  ## Edits preferences with the existing Silky theme and widgets.
  when defined(emscripten):
    preferences.fullscreen = window.isFullscreen
  else:
    preferences.windowMode = window.windowMode
  let previous = preferences
  sk.draw9Patch(
    "window.9patch",
    sk.theme.windowPatch,
    origin - vec2(24),
    vec2(768, height + 48)
  )
  if title.len > 0:
    sk.drawLabel(title, origin, vec2(720, 40),
      sk.theme.defaultTextColor, "H1")
  let
    tabsLeft = if title.len > 0: 160.0'f else: 0.0'f
    tabCount = ord(high(SettingsTab)) + 1
    tabWidth = (720 - tabsLeft - (tabCount - 1).float32 * 8) /
      tabCount.float32
  for page in SettingsTab:
    let
      tab = GameUiPanel(
        origin: origin + vec2(tabsLeft + page.ord.float32 * (tabWidth + 8), 0),
        size: vec2(tabWidth, 40)
      )
      interaction = sk.interact(
        rect(tab.origin, tab.size), not bindingCapture, false
      )
    if interaction.isReleased(window):
      settingsTab = page
      playSound(ClickSound)
    sk.hoverSound(tab, not bindingCapture)
    let selected = settingsTab == page
    sk.drawTab(tab, selected, interaction in {Hovered, Pressed, Held})
    sk.drawLabel(
      $page,
      tab.origin,
      tab.size,
      if selected: sk.theme.defaultTextColor else: sk.theme.disabledTextColor,
      "Default",
      CenterAlign
    )
  case settingsTab
  of SoundSettings:
    sk.percentageSlider(
      window, "Master", preferences.mainVolume, origin + vec2(0, 64)
    )
    sk.percentageSlider(
      window, "Music", preferences.musicVolume, origin + vec2(0, 112)
    )
    sk.percentageSlider(
      window, "Sound effects", preferences.fxVolume, origin + vec2(0, 160)
    )
    sk.percentageSlider(
      window, "UI effects", preferences.uiVolume, origin + vec2(0, 208)
    )
    if preferences != previous:
      configureSounds(
        false, preferences.mainVolume,
        preferences.fxVolume, preferences.uiVolume, preferences.musicVolume
      )
      preferences.savePreferences(app)
    let audioEnabled = preferences.mainVolume > 0
    sk.at = origin + vec2(0, 264)
    soundButton "Test combat sound", audioEnabled and preferences.fxVolume > 0:
      playSound(SwordSound)
    sk.at = origin + vec2(320, 264)
    soundButton "Test UI sound", audioEnabled and preferences.uiVolume > 0:
      playSound(ClickSound)
    sk.drawLabel(
      if preferences.mainVolume == 0:
        "Master is at 0%. Raise it to hear music and effects."
      else:
        "Master controls all audio. Music, sound effects and UI have separate volumes.",
      origin + vec2(0, 312),
      vec2(720, 36),
      sk.theme.disabledTextColor
    )
  of ControlsSettings:
    sk.bindingsPanel(window, preferences, origin, height, controls, extension)
    inputBindings = preferences.bindings
    if preferences != previous:
      preferences.savePreferences(app)
  of NetworkingSettings:
    sk.drawLabel("Display name", origin + vec2(0, 64), vec2(210, 36),
      sk.theme.defaultTextColor)
    sk.menuInput(window, "displayName", preferences.name,
      origin + vec2(210, 64), 510)
    sk.drawLabel("Server", origin + vec2(0, 112), vec2(210, 36),
      sk.theme.defaultTextColor)
    sk.menuInput(window, "preferredServer", preferences.server,
      origin + vec2(210, 112), 510)
    if recordingControlVisible():
      let row = origin + vec2(0, 168)
      if recordingControlLocked():
        sk.drawLabel(ReplayUploadLocked, row, vec2(720, 36), sk.theme.disabledTextColor)
      else:
        let enabled = recordingControlEnabled()
        var upload = enabled
        sk.at = row
        checkBox ReplayUploadLabel, upload
        if upload != enabled:
          setRecordingControl(upload)
      for i, line in ReplayUploadDetails:
        sk.drawLabel(line, row + vec2(0, 44 + i.float32 * 30), vec2(720, 30),
          sk.theme.disabledTextColor)
      if recordingControlTemporary():
        sk.drawLabel(ReplayUploadTemporary, row + vec2(0, 134), vec2(720, 30),
          sk.theme.disabledTextColor)
    if preferences != previous:
      preferences.savePreferences(app)
  of DisplaySettings:
    when defined(emscripten):
      sk.at = origin + vec2(0, 80)
      checkBox "Fullscreen", preferences.fullscreen
    else:
      sk.drawLabel("Window mode", origin + vec2(0, 64), vec2(210, 36),
        sk.theme.defaultTextColor)
      sk.pushLayout(origin + vec2(210, 64),
        vec2(510 + sk.theme.padding.float32 * 3, 36))
      dropDown preferences.windowMode, [Windowed, Fullscreen]
      sk.popLayout()
      sk.drawLabel("Resolution", origin + vec2(0, 112), vec2(210, 36),
        sk.theme.defaultTextColor)
      if preferences.windowMode == Fullscreen:
        sk.drawLabel("Desktop resolution", origin + vec2(210, 112),
          vec2(510, 36), sk.theme.defaultTextColor)
      else:
        var resolutions = @[CurrentResolution]
        let limit = window.windowSizeLimit
        for resolution in Resolution720 .. Resolution2160:
          let size = resolution.resolutionSize
          if size.x <= limit.x and size.y <= limit.y:
            resolutions.add resolution
        sk.pushLayout(origin + vec2(210, 112),
          vec2(510 + sk.theme.padding.float32 * 3, 36))
        dropDown preferences.resolution, resolutions
        sk.popLayout()
    sk.at = origin + vec2(0, 160)
    checkBox "Visual interpolation", preferences.interpolation
    if supportsAmbientOcclusion:
      sk.at = origin + vec2(360, 160)
      checkBox "Ambient occlusion", preferences.ambientOcclusion
    if displayExtension != nil:
      displayExtension(sk, preferences, origin + vec2(0, 160))
    sk.drawLabel("FPS limit", origin + vec2(0, 204), vec2(210, 36),
      sk.theme.defaultTextColor)
    for i, fps in [30, 60, 120, 0]:
      sk.at = origin + vec2(210 + i.float32 * 120, 204)
      radioButton (if fps == 0: "Unlimited" else: $fps), preferences.fps, fps
    sk.drawLabel("Edge scrolling", origin + vec2(0, 248), vec2(210, 36),
      sk.theme.defaultTextColor)
    sk.pushLayout(
      origin + vec2(210, 248),
      vec2(510 + sk.theme.padding.float32 * 3, 36)
    )
    dropDown preferences.edgeScrolling,
      [NoEdgeScroll, FullscreenEdgeScroll, AlwaysEdgeScroll]
    sk.popLayout()
    sk.drawLabel("UI scaling", origin + vec2(0, 292), vec2(210, 36),
      sk.theme.defaultTextColor)
    sk.pushLayout(
      origin + vec2(210, 292),
      vec2(180 + sk.theme.padding.float32 * 3, 36)
    )
    dropDown preferences.uiScaleMode, [AutoUiScale, CustomUiScale]
    sk.popLayout()
    let percent =
      if preferences.uiScaleMode == CustomUiScale:
        preferences.uiScalePercent
      else:
        int(sk.uiScale / uiScaleReference * 100 + 0.5'f)
    if preferences.uiScaleMode == CustomUiScale and
      previous.uiScaleMode == AutoUiScale:
      preferences.uiScaleInPoints = true
    sk.at = origin + vec2(420, 292)
    soundButton "-", percent > 25:
      preferences.customScale(percent - 10)
    sk.at = origin + vec2(480, 292)
    soundButton $percent & "%":
      preferences.customScale(100)
    sk.at = origin + vec2(600, 292)
    soundButton "+", percent < 400:
      preferences.customScale(percent + 10)
    if preferences.uiScaleMode == CustomUiScale:
      sk.percentageSlider(
        window, "Scale", preferences.uiScalePercent,
        origin + vec2(0, 344), 25, 400, true
      )
    else:
      sk.drawLabel(
        "Ctrl/Cmd + / - to resize, Ctrl/Cmd 0 for 100%.",
        origin + vec2(0, 344),
        vec2(720, 36),
        sk.theme.disabledTextColor
      )
    let scaleChanged = chrome.uiScaleMode != preferences.uiScaleMode or
      chrome.uiScalePercent != preferences.uiScalePercent
    if (preferences != previous or scaleChanged) and
      not (scaleChanged and window.buttonDown[MouseLeft]):
        # Resize after releasing the slider so its track stays under the mouse.
        preferences.applyPreferences(
          window,
          preferences.fullscreen != previous.fullscreen or
            preferences.windowMode != previous.windowMode or
            preferences.resolution != previous.resolution
        )
        preferences.savePreferences(app)
  sk.at = origin + vec2(0, height - 32)
  soundButton "Back", not bindingCapture:
    playSound(CancelSound)
    result = true
