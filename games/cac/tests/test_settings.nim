## Real Settings widgets and pause-modal Escape routing, without a GL context.
import std/[importutils, os]
import silky/drawers/ogl
import silky/internal/inputs
import windy/internal
import ../app, ../paths, ../ui/cardfaces
include ../ui/settings

privateAccess(Silky)
privateAccess(Window)

setCurrentDir(polyworldRoot())
initCardAssets(artworkRoot() / "cards")
let
  builder = buildUiAtlas(artworkRoot() / "cards")
  testWindow = Window()
  testSk = Silky(window: testWindow, atlas: builder.atlas, drawer: Drawer(),
    inputs: TextInputs(), inFrame: true, uiScale: 1)
testSk.pushLayout(vec2(0), vec2(900, 700))
testSk.pushClipRect(rect(0, 0, 900, 700))

proc input(point = vec2(-100), pressed = false, down = false,
    released = false, key = ButtonUnknown, keyRelease = ButtonUnknown) =
  testWindow.state.perFrame = PerFrame()
  testWindow.state.buttonDown = {}
  testSk.mousePos = point
  if pressed: testWindow.state.perFrame.buttonPressed.incl MouseLeft
  if down: testWindow.state.buttonDown.incl MouseLeft
  if released: testWindow.state.perFrame.buttonReleased.incl MouseLeft
  if key != ButtonUnknown: testWindow.state.perFrame.buttonPressed.incl key
  if keyRelease != ButtonUnknown:
    testWindow.state.perFrame.buttonReleased.incl keyRelease
  testSk.interactor.endInteractions()
  for layer in testSk.drawer.layers.mitems:
    layer.setLen(0)

block:
  var state: CacSettings
  var value = 20
  let area = rect(20, 100, 420, 40)
  input()
  state.slider(testSk, testWindow, "volume", value, area)
  input(vec2(230, 120), pressed = true, down = true)
  state.slider(testSk, testWindow, "volume", value, area)
  doAssert value == 50 and state.dragging == "volume"
  input(vec2(700, 120), down = true)
  state.slider(testSk, testWindow, "volume", value, area)
  doAssert value == 100, "Dragging must continue outside the track and clamp"
  state.dragging = ""
  state.focus = "volume"
  input(key = KeyLeft)
  state.slider(testSk, testWindow, "volume", value, area)
  doAssert value == 99, "Focused sliders must support keyboard adjustment"

block:
  var state = CacSettings(focus: "interpolation")
  var checked = true
  input(keyRelease = KeySpace)
  state.checkbox(testSk, testWindow, "interpolation", "Visual interpolation",
    checked, rect(0, 0, 720, 44))
  doAssert not checked
  state.dropdown = "blockingPopup"
  input(keyRelease = KeySpace)
  state.checkbox(testSk, testWindow, "interpolation", "Visual interpolation",
    checked, rect(0, 0, 720, 44))
  doAssert not checked, "An open popup must block the controls beneath it"

block:
  var state = CacSettings(focus: "edge")
  var value = FullscreenEdgeScroll
  input(keyRelease = KeyEnter)
  state.dropdown(testSk, testWindow, "edge", value,
    [NoEdgeScroll, FullscreenEdgeScroll, AlwaysEdgeScroll], rect(50, 50, 400, 40))
  doAssert state.dropdown == "edge"
  input(key = KeyDown)
  state.drawPopup(testSk, testWindow)
  input(keyRelease = KeyEnter)
  state.dropdown(testSk, testWindow, "edge", value,
    [NoEdgeScroll, FullscreenEdgeScroll, AlwaysEdgeScroll], rect(50, 50, 400, 40))
  state.drawPopup(testSk, testWindow)
  input()
  state.dropdown(testSk, testWindow, "edge", value,
    [NoEdgeScroll, FullscreenEdgeScroll, AlwaysEdgeScroll], rect(50, 50, 400, 40))
  doAssert value == AlwaysEdgeScroll and state.dropdown.len == 0
  state.dropdown = "edge"
  input(key = KeyEscape)
  doAssert state.consumeEscape(testWindow) and not state.ownsEscape

block:
  var state = CacSettings(page: SettingsControls, capturing: true,
    captureAction: SelectInput, captureSlot: 0)
  var preferences = Preferences()
  bindingCapture = true
  input(key = KeyP)
  doAssert not testSk.drawCacSettings(testWindow, state, preferences,
    "CaC settings test", vec2(0), persist = false)
  doAssert preferences.bindings[SelectInput][0] == KeyP and not bindingCapture
  state.capturing = true
  bindingCapture = true
  input(key = KeyEscape)
  doAssert not testSk.drawCacSettings(testWindow, state, preferences,
    "CaC settings test", vec2(0), persist = false),
    "Canceling capture must not also leave Settings"
  doAssert not state.capturing and not bindingCapture
  state.focus = "binding/0/1"
  state.capturing = true
  state.captureAction = SelectInput
  state.captureSlot = 1
  bindingCapture = true
  input(key = KeySpace)
  discard testSk.drawCacSettings(testWindow, state, preferences,
    "CaC settings test", vec2(0), persist = false)
  input(keyRelease = KeySpace)
  discard testSk.drawCacSettings(testWindow, state, preferences,
    "CaC settings test", vec2(0), persist = false)
  doAssert not state.capturing and preferences.bindings[SelectInput][1] == KeySpace,
    "The captured key's release must not start another capture"
  input()
  discard testSk.drawCacSettings(testWindow, state, preferences,
    "CaC settings test", vec2(0), persist = false)
  state.focus = "tab/Controls"
  input(key = KeyRight)
  discard testSk.drawCacSettings(testWindow, state, preferences,
    "CaC settings test", vec2(0), persist = false)
  doAssert state.page == SettingsNetworking,
    "An arrow press must advance exactly one tab"
  state.page = SettingsControls
  input(key = KeyEscape)
  doAssert testSk.drawCacSettings(testWindow, state, preferences,
    "CaC settings test", vec2(0), persist = false)

echo "Settings atlas, slider, dropdown, binding and Escape checks passed"
