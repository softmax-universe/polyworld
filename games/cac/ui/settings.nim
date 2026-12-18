## CaC's Settings presentation. Preferences and input bindings still use the
## shared Polyworld implementation; this screen owns only its controls/state.
import std/[math, strutils, tables]
import bumpy, pixie, silky, vmath, windy
import polyworld/[chrome, displays, homes, inputs, menus, recordingcontrols,
  rtscameras, sounds, webfields]
import amethyst, controls, navigation

const CacSettingsSize* = vec2(768, 600)
const BodyTop = 142'f32
const RowHeight = 48'f32
const FieldLeft = 252'f32
const FieldWidth = 468'f32

type
  SettingsPage* = enum
    SettingsDisplay = "Display"
    SettingsSound = "Sound"
    SettingsControls = "Controls"
    SettingsNetworking = "Networking"
  CacSettings* = object
    page*: SettingsPage
    dropdown, pickedDropdown: string
    dropdownArea: Rect
    options: seq[string]
    optionIndex, pickedIndex: int
    dragging, focus: string
    order, nextOrder: seq[string]
    captureAction: InputAction
    captureSlot: int
    capturing: bool
    captureGuard: bool
    capturedKey: Button

proc dismiss*(state: var CacSettings) =
  state.dropdown = ""
  state.dragging = ""
  state.capturing = false
  state.captureGuard = false
  bindingCapture = false

proc consumeEscape*(state: var CacSettings, window: Window): bool =
  ## Escape first cancels a dropdown or a binding capture, then leaves Settings.
  if state.capturing and not window.buttonPressed[KeyEscape]:
    return false
  if window.actionPressed(MenuInput) or window.buttonPressed[KeyEscape]:
    if state.capturing or state.dropdown.len > 0:
      state.dismiss()
      playSound(CancelSound)
      return true

proc ownsEscape*(state: CacSettings): bool =
  state.capturing or state.dropdown.len > 0

proc beginCacSettings*(sk: Silky, window: Window): Vec2 =
  sk.uiScale = window.menuUiScale(CacSettingsSize + vec2(48))
  sk.beginPixelUi(window)
  sk.drawHomeBackground(window)
  (window.size.vec2 / sk.uiScale - CacSettingsSize) * 0.5'f32

proc blocked(state: CacSettings): bool =
  state.capturing or state.captureGuard or state.dropdown.len > 0

proc label(sk: Silky, value: string, area: Rect, muted = false,
    align = LeftAlign) =
  sk.drawAmethystLabel(value, area, font = "AmethystHelper", textScale = 0.74,
    color = if muted: AmethystMuted else: AmethystIvory, align = align)

proc interact(state: var CacSettings, sk: Silky, window: Window,
    id: string, area: Rect, enabled = true): Interaction =
  if enabled:
    state.nextOrder.add id
  result = sk.interact(area, enabled)
  if result == Pressed:
    state.focus = id

proc activated(state: CacSettings, window: Window, id: string,
    interaction: Interaction): bool =
  interaction.isReleased(window) or (state.focus == id and
    interaction != Disabled and
    (window.buttonReleased[KeyEnter] or window.buttonReleased[KeySpace]))

proc button(state: var CacSettings, sk: Silky, window: Window,
    id, caption: string, area: Rect, enabled = true): bool =
  let interaction = state.interact(sk, window, id, area,
    enabled and not state.blocked)
  sk.paintAmethystButton(area, caption,
    if not enabled: Disabled elif state.blocked: None else: interaction,
    AmethystSecondary,
    focused = state.focus == id, textScale = 0.48, scale = 0.6)
  result = state.activated(window, id, interaction)
  if result:
    playSound(ClickSound)

proc checkbox(state: var CacSettings, sk: Silky, window: Window,
    id, caption: string, value: var bool, area: Rect) =
  let
    interaction = state.interact(sk, window, id, area, not state.blocked)
    icon = rect(area.x + FieldLeft, area.y + 8, 28, 28)
  sk.label(caption, rect(area.xy, vec2(FieldLeft - 16, area.h)))
  sk.drawAmethystIconPlate(icon,
    hovered = interaction in {Hovered, Released},
    pressed = interaction in {Pressed, Held}, focused = state.focus == id)
  if value:
    sk.drawAmethystGlyph("check-selected", rect(icon.xy + vec2(5), icon.wh - vec2(10)))
  if state.activated(window, id, interaction):
    value = not value
    playSound(ClickSound)

proc radio(state: var CacSettings, sk: Silky, window: Window,
    id, caption: string, selected: bool, area: Rect): bool =
  let
    interaction = state.interact(sk, window, id, area, not state.blocked)
    icon = rect(area.x, area.y + (area.h - 24) * 0.5'f32, 24, 24)
  if state.focus == id:
    sk.drawSprite("amethyst/settings/radio-focus", icon.xy - vec2(3),
      icon.wh + vec2(6), amethystTint(AmethystEdge, 0.7))
  sk.drawSprite("amethyst/settings/radio-ring", icon.xy, icon.wh,
    amethystTint(rgbx(255, 255, 255, 255),
      if selected or interaction in {Hovered, Pressed, Held}: 1'f32 else: 0.65'f32))
  if selected:
    sk.drawSprite("amethyst/settings/radio-dot", icon.xy + vec2(6), vec2(12))
  sk.label(caption, rect(area.x + 32, area.y, area.w - 32, area.h))
  result = state.activated(window, id, interaction)
  if result:
    playSound(ClickSound)

proc dropdown[T](state: var CacSettings, sk: Silky, window: Window,
    id: string, value: var T, options: openArray[T], area: Rect) =
  if state.pickedDropdown == id:
    if state.pickedIndex in 0 ..< options.len:
      value = options[state.pickedIndex]
    state.pickedDropdown = ""
  let interaction = state.interact(sk, window, id, area,
    not state.capturing and not state.captureGuard and
      (state.dropdown.len == 0 or state.dropdown == id))
  sk.drawAmethystSkin("combo-open", area, scale = 0.55)
  if state.focus == id:
    sk.drawAmethystFocus(area, scale = 0.55)
  sk.label($value, rect(area.x + 16, area.y, area.w - 58, area.h))
  sk.drawAmethystGlyph(if state.dropdown == id: "chevron-up" else: "chevron-down",
    rect(area.x + area.w - 35, area.y + 10, 22, area.h - 20))
  if interaction.isReleased(window) or
      (state.dropdown.len == 0 and state.activated(window, id, interaction)):
    if state.dropdown == id:
      state.dropdown = ""
    else:
      state.dropdown = id
      state.dropdownArea = area
      state.options.setLen(0)
      for i, option in options:
        state.options.add $option
        if option == value:
          state.optionIndex = i
    sk.resetInteractions()
    playSound(ClickSound)

proc slider(state: var CacSettings, sk: Silky, window: Window,
    id: string, value: var int, area: Rect, minimum = 0, maximum = 100,
    scaleStops = false) =
  let
    interaction = state.interact(sk, window, id, area, not state.blocked)
    left = area.x + 10
    width = area.w - 20
  if interaction == Pressed:
    state.dragging = id
  if state.dragging == id:
    value = clamp(int(round(minimum.float32 +
      clamp((sk.mousePos.x - left) / width, 0, 1) * (maximum - minimum).float32)),
      minimum, maximum)
  if state.focus == id and not state.blocked:
    let step = if scaleStops: 10 else: 1
    if window.buttonPressed[KeyLeft]: value = max(minimum, value - step)
    if window.buttonPressed[KeyRight]: value = min(maximum, value + step)
    if window.buttonPressed[KeyHome]: value = minimum
    if window.buttonPressed[KeyEnd]: value = maximum
  if scaleStops:
    value = snapUiScalePercent(value)
  let
    fraction = clamp((value - minimum).float32 / (maximum - minimum).float32, 0, 1)
    center = vec2(left + width * fraction, area.y + area.h * 0.5'f32)
    track = rect(left, center.y - 4, width, 8)
  sk.draw9Patch("amethyst/settings/slider-track", 3, 6, 3, 6, track.xy, track.wh)
  if fraction > 0:
    let fill = vec2(max(3'f32, width * fraction), 8)
    sk.draw9Patch("amethyst/settings/slider-fill", 3, 6, 3, 6, track.xy, fill)
  if state.focus == id:
    sk.drawSprite("amethyst/settings/radio-focus", center - vec2(15), vec2(30),
      amethystTint(AmethystEdge, 0.65))
  sk.drawSprite("amethyst/settings/slider-thumb", center - vec2(12), vec2(24),
    amethystTint(rgbx(255, 255, 255, 255),
      if state.dragging == id or interaction in {Hovered, Pressed, Held}: 1'f32
      else: 0.85'f32))
  if state.dragging == id:
    let bubble = rect(center - vec2(33, 46), vec2(66, 28))
    sk.drawAmethystHintPanel(bubble)
    sk.label($value & "%", bubble, align = CenterAlign)

proc field(state: var CacSettings, sk: Silky, window: Window,
    id: string, value: var string, area: Rect) =
  discard state.interact(sk, window, id, area, not state.blocked)
  sk.drawAmethystSkin("combo-open", area, scale = 0.55)
  if window.buttonPressed[KeyTab] and state.focus != id and id in textBoxStates:
    textBoxStates[id].focused = false
  if id in textBoxStates and textBoxStates[id].focused:
    state.focus = id
    sk.drawAmethystFocus(area, scale = 0.55)
  if state.blocked:
    sk.label(value, rect(area.x + 14, area.y, area.w - 28, area.h))
  else:
    sk.amethystNameField(window, id, value,
      rect(area.x + 14, area.y, area.w - 28, area.h), font = "MenuDefault")
    if state.focus == id and window.buttonPressed[KeyTab] and id in textBoxStates:
      textBoxStates[id].focus(sk, window, id)

proc drawPopup(state: var CacSettings, sk: Silky, window: Window) =
  if state.dropdown.len == 0:
    return
  popupOpen()
  sk.pushLayer(PopupsLayer)
  sk.pushRawClipRect(rect(vec2(0), sk.rootSize))
  defer:
    sk.popClipRect()
    sk.popLayer()
  let
    view = sk.rootSize
    height = 40'f32 * state.options.len.float32
    field = state.dropdownArea
    below = field.y + field.h + 5
    y = if below + height > view.y - 12: max(12'f32, field.y - height - 5)
      else: below
    area = rect(field.x, y, field.w, height)
  sk.drawAmethystHintPanel(area, solid = true)
  if window.buttonPressed[KeyDown]:
    state.optionIndex = (state.optionIndex + 1) mod state.options.len
  if window.buttonPressed[KeyUp]:
    state.optionIndex = (state.optionIndex + state.options.len - 1) mod state.options.len
  for i, text in state.options:
    let
      row = rect(area.x + 5, area.y + i.float32 * 40 + 2, area.w - 10, 36)
      interaction = sk.interact(row, true)
    if interaction in {Hovered, Pressed, Held}:
      sk.drawAmethystSkin("menu-row-hover", row, scale = 0.5)
    elif i == state.optionIndex:
      sk.drawAmethystSkin("menu-row-selected", row, scale = 0.5)
    sk.label(text, rect(row.x + 12, row.y, row.w - 52, row.h))
    if i == state.optionIndex:
      sk.drawAmethystGlyph("check-selected", rect(row.x + row.w - 30, row.y + 8, 20, 20))
    if interaction.isReleased(window) or
        (i == state.optionIndex and window.buttonReleased[KeyEnter]):
      state.pickedDropdown = state.dropdown
      state.pickedIndex = i
      state.dropdown = ""
      sk.resetInteractions()
      playSound(ClickSound)
  if window.buttonPressed[MouseLeft] and not sk.mousePos.overlaps(area) and
      not sk.mousePos.overlaps(field):
    state.dropdown = ""
    sk.resetInteractions()

proc drawCacSettings*(sk: Silky, window: Window, state: var CacSettings,
    preferences: var Preferences, appName: string, origin: Vec2,
    persist = true): bool =
  let previous = preferences
  when defined(emscripten):
    preferences.fullscreen = window.isFullscreen
  else:
    preferences.windowMode = window.windowMode
  if state.captureGuard and not window.buttonDown[state.capturedKey] and
      not window.buttonPressed[state.capturedKey] and
      not window.buttonReleased[state.capturedKey]:
    state.captureGuard = false
  if state.consumeEscape(window):
    discard
  elif not state.capturing and
      (window.actionPressed(MenuInput) or window.buttonPressed[KeyEscape]):
    state.dismiss()
    playSound(CancelSound)
    return true
  if state.capturing:
    for key in Button:
      if key in {ButtonUnknown, DoubleClick, TripleClick, QuadrupleClick}:
        continue
      if window.buttonPressed[key]:
        if key != KeyEscape:
          preferences.bindings.bindInput(state.captureAction, state.captureSlot,
            if key == KeyBackspace: ButtonUnknown else: key)
          # The captured button's release belongs to capture, not a UI action.
          state.captureGuard = true
          state.capturedKey = key
        state.capturing = false
        bindingCapture = false
        break
  if state.dropdown.len > 0:
    popupOpen()
  if window.buttonPressed[KeyTab] and not state.blocked and state.order.len > 0:
    var index = state.order.find(state.focus)
    let shift = window.buttonDown[KeyLeftShift] or window.buttonDown[KeyRightShift]
    if index < 0 and shift:
      index = 0
    index = (index + (if shift: state.order.len - 1 else: 1)) mod state.order.len
    state.focus = state.order[index]
  state.nextOrder.setLen(0)
  if state.focus.startsWith("tab/") and not state.blocked and
      (window.buttonPressed[KeyRight] or window.buttonPressed[KeyLeft]):
    let direction = if window.buttonPressed[KeyRight]: 1 else: 3
    state.page = SettingsPage((state.page.ord + direction) mod 4)
    state.focus = "tab/" & $state.page
    sk.resetInteractions()
  sk.drawAmethystHintPanel(rect(origin, vec2(CacSettingsSize.x, 530)))
  sk.drawAmethystLabel("Settings", rect(origin + vec2(24, 20), vec2(720, 42)),
    font = "AmethystTitle", textScale = 0.6)
  let
    content = origin + vec2(24, BodyTop)
    tabY = origin.y + 80
    tabWidth = 174'f32
    selectedLeft = origin.x + 24 + state.page.ord.float32 * 182
  # The selected folder tab interrupts the content rail and joins its face.
  if selectedLeft > origin.x + 24:
    sk.drawRect(vec2(origin.x + 24, tabY + 40),
      vec2(selectedLeft - origin.x - 24, 1), amethystTint(AmethystEdge, 0.65))
  sk.drawRect(vec2(selectedLeft + tabWidth, tabY + 40),
    vec2(origin.x + 744 - selectedLeft - tabWidth, 1), amethystTint(AmethystEdge, 0.65))
  for page in SettingsPage:
    let
      selected = page == state.page
      id = "tab/" & $page
      area = rect(origin.x + 24 + page.ord.float32 * 182,
        tabY - (if selected: 6'f32 else: 0), tabWidth,
        40 + (if selected: 6'f32 else: 0))
      interaction = state.interact(sk, window, id, area, not state.blocked)
      key = "amethyst/settings/" & (if selected: "tab-selected" else: "tab-normal")
    if state.focus == id:
      sk.draw9Patch(key, 14, 20, 0, 20, area.xy - vec2(2), area.wh + vec2(4),
        amethystTint(AmethystEdge, 0.65))
    sk.draw9Patch(key, 14, 20, 0, 20, area.xy, area.wh,
      amethystTint(rgbx(255, 255, 255, 255),
        if selected or interaction in {Hovered, Pressed, Held}: 1'f32 else: 0.8'f32))
    sk.drawAmethystLabel($page, area, textScale = 0.48,
      color = if selected: AmethystIvory else: AmethystMuted)
    if state.activated(window, id, interaction):
      state.page = page
      sk.resetInteractions()
      playSound(ClickSound)
  case state.page
  of SettingsDisplay:
    var y = content.y
    when defined(emscripten):
      state.checkbox(sk, window, "fullscreen", "Fullscreen",
        preferences.fullscreen, rect(content.x, y, 720, 44))
      y += RowHeight
    else:
      sk.label("Window mode", rect(content.x, y, 240, 40))
      state.dropdown(sk, window, "windowMode", preferences.windowMode,
        [Windowed, Fullscreen], rect(content.x + FieldLeft, y, FieldWidth, 40))
      y += RowHeight
      sk.label("Resolution", rect(content.x, y, 240, 40))
      if preferences.windowMode == Fullscreen:
        sk.label("Desktop resolution", rect(content.x + FieldLeft, y, FieldWidth, 40), true)
      else:
        var resolutions = @[CurrentResolution]
        let limit = window.windowSizeLimit
        for resolution in Resolution720 .. Resolution2160:
          let size = resolution.resolutionSize
          if size.x <= limit.x and size.y <= limit.y:
            resolutions.add resolution
        state.dropdown(sk, window, "resolution", preferences.resolution,
          resolutions, rect(content.x + FieldLeft, y, FieldWidth, 40))
      y += RowHeight
    state.checkbox(sk, window, "interpolation", "Visual interpolation",
      preferences.interpolation, rect(content.x, y, 720, 44))
    y += RowHeight
    sk.label("FPS limit", rect(content.x, y, 240, 40))
    for i, fps in [30, 60, 120, 0]:
      if state.radio(sk, window, "fps/" & $fps,
          if fps == 0: "Unlimited" else: $fps, preferences.fps == fps,
          rect(content.x + FieldLeft + i.float32 * 112, y, 120, 40)):
        preferences.fps = fps
    y += RowHeight
    sk.label("Edge scrolling", rect(content.x, y, 240, 40))
    state.dropdown(sk, window, "edgeScrolling", preferences.edgeScrolling,
      [NoEdgeScroll, FullscreenEdgeScroll, AlwaysEdgeScroll],
      rect(content.x + FieldLeft, y, FieldWidth, 40))
    y += RowHeight
    sk.label("UI scaling", rect(content.x, y, 240, 40))
    state.dropdown(sk, window, "uiScaleMode", preferences.uiScaleMode,
      [AutoUiScale, CustomUiScale], rect(content.x + FieldLeft, y, 192, 40))
    var percent = if preferences.uiScaleMode == CustomUiScale:
      preferences.uiScalePercent
      else: int(sk.uiScale / uiScaleReference * 100 + 0.5'f32)
    template custom(value: int) =
      preferences.uiScaleMode = CustomUiScale
      preferences.uiScalePercent = clamp(value, 25, 400)
      preferences.uiScaleInPoints = true
    if state.button(sk, window, "scaleMinus", "-",
        rect(content.x + 462, y, 42, 40), percent > 25):
      custom(percent - 10)
    if state.button(sk, window, "scaleReset", $percent & "%",
        rect(content.x + 514, y, 100, 40)):
      custom(100)
    if state.button(sk, window, "scalePlus", "+",
        rect(content.x + 626, y, 42, 40), percent < 400):
      custom(percent + 10)
    y += RowHeight
    if preferences.uiScaleMode == CustomUiScale:
      preferences.uiScaleInPoints = true
      state.slider(sk, window, "uiScale", preferences.uiScalePercent,
        rect(content.x + FieldLeft, y, 388, 36), 25, 400, true)
      sk.label($preferences.uiScalePercent & "%",
        rect(content.x + 644, y, 76, 36), align = RightAlign)
    else:
      sk.label("Ctrl/Cmd + / - to resize; Ctrl/Cmd 0 for 100%.",
        rect(content.x, y, 720, 36), true)
  of SettingsSound:
    template volume(id, caption: string, value: var int, row: int) =
      block:
        let y = content.y + row.float32 * 62
        sk.label(caption, rect(content.x, y, 240, 40))
        state.slider(sk, window, id, value, rect(content.x + FieldLeft, y, 388, 40))
        sk.label($value & "%", rect(content.x + 644, y, 76, 40), align = RightAlign)
    volume("mainVolume", "Master", preferences.mainVolume, 0)
    volume("musicVolume", "Music", preferences.musicVolume, 1)
    volume("fxVolume", "Sound effects", preferences.fxVolume, 2)
    volume("uiVolume", "UI effects", preferences.uiVolume, 3)
    if state.button(sk, window, "testCombat", "Test combat sound",
        rect(content + vec2(0, 282), vec2(330, 44)),
        preferences.mainVolume > 0 and preferences.fxVolume > 0):
      playSound(SwordSound)
    if state.button(sk, window, "testUi", "Test UI sound",
        rect(content + vec2(376, 282), vec2(344, 44)),
        preferences.mainVolume > 0 and preferences.uiVolume > 0):
      playSound(ClickSound)
  of SettingsControls:
    sk.label(if state.capturing:
        "Press a key or mouse button. Esc cancels; Backspace clears."
      else: "Select a binding to change it.",
      rect(content.x, content.y, 720, 32), true)
    for i, control in CacControlProfile.actions:
      let y = content.y + 54 + i.float32 * 62
      sk.label(control.label, rect(content.x, y, 300, 42))
      for slot in 0 .. 1:
        let
          id = "binding/" & $i & "/" & $slot
          caption = if state.capturing and control.action == state.captureAction and
              slot == state.captureSlot: "Press a button..."
            else: preferences.bindings[control.action][slot].bindingLabel
        if state.button(sk, window, id, caption,
            rect(content.x + 310 + slot.float32 * 210, y, 200, 42)):
          state.captureAction = control.action
          state.captureSlot = slot
          state.capturing = true
          bindingCapture = true
    if state.button(sk, window, "resetBindings", "Reset bindings",
        rect(content + vec2(450, 282), vec2(270, 44))):
      preferences.resetBindings(CacControlProfile)
  of SettingsNetworking:
    sk.label("Display name", rect(content.x, content.y, 240, 40))
    state.field(sk, window, "cac/settings/name", preferences.name,
      rect(content.x + FieldLeft, content.y, FieldWidth, 40))
    sk.label("Server", rect(content.x, content.y + 62, 240, 40))
    state.field(sk, window, "cac/settings/server", preferences.server,
      rect(content.x + FieldLeft, content.y + 62, FieldWidth, 40))
    if recordingControlVisible():
      let row = content + vec2(0, 124)
      if recordingControlLocked():
        sk.label(ReplayUploadLocked, rect(row, vec2(720, 44)), muted = true)
      else:
        let enabled = recordingControlEnabled()
        var upload = enabled
        state.checkbox(sk, window, "replayUploads", ReplayUploadLabel,
          upload, rect(row, vec2(720, 44)))
        if upload != enabled:
          setRecordingControl(upload)
      for i, line in ReplayUploadDetails:
        sk.label(line, rect(row + vec2(0, 50 + i.float32 * 30), vec2(720, 30)),
          muted = true)
      if recordingControlTemporary():
        sk.label(ReplayUploadTemporary, rect(row + vec2(0, 140), vec2(720, 30)),
          muted = true)
  let navigation = sk.navigationLayout(window)
  let backHit = state.interact(sk, window, "back", navigation.back, not state.blocked)
  sk.paintAmethystButton(navigation.back, "Back",
    if state.blocked: None else: backHit, AmethystSecondary,
    focused = state.focus == "back", textScale = navigation.unit,
    scale = AmethystArtScale * navigation.unit)
  if state.activated(window, "back", backHit):
    state.dismiss()
    result = true
  state.drawPopup(sk, window)
  state.order = state.nextOrder
  if window.buttonReleased[MouseLeft] or not window.buttonDown[MouseLeft]:
    state.dragging = ""
  let scaleChanged = chrome.uiScaleMode != preferences.uiScaleMode or
    chrome.uiScalePercent != preferences.uiScalePercent
  if (preferences != previous or scaleChanged) and
      not (scaleChanged and window.buttonDown[MouseLeft]):
    preferences.applyPreferences(window,
      preferences.fullscreen != previous.fullscreen or
      preferences.windowMode != previous.windowMode or
      preferences.resolution != previous.resolution)
    if persist:
      preferences.savePreferences(appName)
