## Preference edits persist through the real settings panel without leaving it.
import
  std/[importutils, monotimes],
  opengl, windy/internal,
  polyworld/viewers
include ../src/polyworld/menus

privateAccess(Window)

proc testSettingsAutosave() =
  ## Uses an isolated settings namespace and a hidden native window.
  let
    app = "Polyworld instant settings test " & $getCurrentProcessId() &
      "-" & $getMonoTime().ticks
    directory = getConfigHome(app)
    window = newWindow("Instant settings", ivec2(1000, 800), visible = false)
  doAssert not dirExists(directory)
  defer:
    bindingCapture = false
    window.close()
    if dirExists(directory):
      removeDir(directory)
  window.makeContextCurrent()
  loadExtensions()
  let sources = newHudSources(newHudArt())
  sources.addDefaultFonts()
  let sk = newHudUi(window, sources)
  var preferences = Preferences(name: "Original", server: "ws://original/ws")
  preferences.savePreferences(app)

  block zoomShortcuts:
    var percent = 100
    doAssert not window.adjustUiZoom(KeyEqual, percent)
    for modifier in [KeyLeftControl, KeyRightSuper]:
      window.state.buttonDown = {modifier}
      doAssert window.adjustUiZoom(KeyEqual, percent) and percent == 110
      doAssert window.adjustUiZoom(KeyMinus, percent) and percent == 100
      doAssert window.adjustUiZoom(NumpadSubtract, percent) and percent == 90
      doAssert window.adjustUiZoom(Key0, percent) and percent == 100
      bindingCapture = true
      doAssert not window.adjustUiZoom(KeyEqual, percent)
      bindingCapture = false
    window.state.buttonDown = {}
    doAssert percent == 100

  proc frame(pressed: set[Button] = {}) =
    ## Draws one settings frame without activating the navigation button.
    window.state.perFrame = PerFrame(buttonPressed: pressed)
    window.state.buttonDown = {}
    sk.beginUi(window, window.size)
    sk.mousePos = vec2(950, 750)
    doAssert not sk.settingsPanel(window, preferences, app, vec2(50, 50))
    sk.endUi()

  settingsTab = ControlsSettings
  captureAction = CameraInput
  captureSlot = 0
  bindingCapture = true
  frame({KeyJ})
  doAssert not bindingCapture
  doAssert inputBindings[CameraInput][0] == KeyJ
  doAssert readPreferences(app).bindings[CameraInput][0] == KeyJ,
    "A changed binding must persist before leaving Settings"
  let saved = getConfig(app, "settings.json")
  bindingCapture = true
  frame({KeyEscape})
  doAssert not bindingCapture
  doAssert getConfig(app, "settings.json") == saved

  settingsTab = NetworkingSettings
  frame()
  for (id, value) in [("displayName", "New player"),
      ("preferredServer", "wss://example.test/ws")]:
    let field = textBoxStates[id]
    field.focus(sk, window, id)
    field.selector = 0
    field.cursor = field.runes.len
    doAssert window.onTextInput != nil
    window.onTextInput(value)
    frame()
    let loaded = readPreferences(app)
    if id == "displayName":
      doAssert preferences.name == value and loaded.name == value
    else:
      doAssert preferences.server == value and loaded.server == value
  doAssert readPreferences(app).bindings[CameraInput][0] == KeyJ
  doAssert not readPreferences(app).invertScroll
  doAssert readPreferences(app).scrollStrength == 100
  settingsTab = ControlsSettings
  preferences.invertScroll = true
  preferences.scrollStrength = 225
  preferences.savePreferences(app)
  let savedScroll = readPreferences(app)
  doAssert savedScroll.invertScroll and savedScroll.scrollStrength == 225
  preferences.scrollStrength = 500
  preferences.savePreferences(app)
  doAssert readPreferences(app).scrollStrength == 300
  preferences.scrollStrength = 5
  preferences.savePreferences(app)
  doAssert readPreferences(app).scrollStrength == 25
  echo "Settings edits persist immediately; cancelled binding capture is inert"

testSettingsAutosave()
