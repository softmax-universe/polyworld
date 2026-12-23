import gameviews
import
  std/[math, strutils],
  bumpy, chroma, pixie, silky, vmath, windy,
  assets, chrome, homes, menus, rooms, sounds, webfields

const
  LobbyCanvas = vec2(1514, 970)
  LobbyPanelHeight = 712.0'f
  LobbyGreen* = rgbx(110, 230, 125, 255)
  LobbyRed* = rgbx(244, 108, 104, 255)
  LobbyBlue* = rgbx(96, 184, 244, 255)
  LobbyMuted* = rgbx(170, 175, 181, 255)

type
  LobbyBotMenu* = object
    open*: bool
    pressed: bool
    pressedOption: int = -1
    scroll: float32
  LobbyLayout* = object
    origin*, left*, right*, footer*, primary*: Vec2
    leftWidth*, rightWidth*, panelHeight*: float32
    compact*: bool
  LobbyUi* = object of RootObj
    scroll*: float32
    search*: string
    participantPage*: int
    roomScroll*: FrameState
    roomListOverflow*: bool
    selectedSeat*: int = -1
    selectedBot*: string = "Base bot"
    selectedSeatBot*: string = "Base bot"
    fillBotMenu*, seatBotMenu*: LobbyBotMenu
    configPage*: int
  SlotChoice* = object
    chosen*: bool
    human*, clear*, file*: bool
    bot*: int
    driver*: LocalDriver

proc readinessColor*(ready: bool): ColorRGBX =
  ## Keeps the ready button's status pip explicit in either readiness state.
  if ready: LobbyGreen else: LobbyRed

func roomVersionLabel*(identity: GameIdentity, replayFormat: uint16): string =
  ## Shows the room compatibility versions and the replay file format.
  "Game v" & $identity.gameplay & " / Replay format v" & $replayFormat &
    " / Net v" & $identity.protocol

proc addLobbyFonts*(builder: AtlasBuilder | AtlasSources) =
  ## Uses the mockup's three sizes with the existing Rubik typefaces.
  builder.addFont(BoldFontPath, "LobbyTitle", 48)
  builder.addFont(BoldFontPath, "LobbyHeading", 28)
  builder.addFont(DefaultFontPath, "LobbyBody", 20)
  builder.addFont(BoldFontPath, "LobbyBold", 20)

proc lobbyLabel*(
    sk: Silky, text: string, at: Vec2, width: float32,
    font = "LobbyBody", tint = rgbx(240, 237, 225, 255)
) =
  ## Draws clipped text using only the lobby's three font sizes.
  sk.drawLabel(
    text,
    at,
    vec2(width, if font == "LobbyTitle": 60.0'f else: 40.0'f),
    tint,
    font
  )

proc lobbyIcon*(
    sk: Silky, name: string, at: Vec2, size = 28.0'f,
    tint = rgbx(240, 237, 225, 255)
) =
  ## Draws a shared neutral icon with an optional team tint.
  let variant = name & "." & $size.int
  if size == size.int.float32 and variant in sk.atlas.entries:
    sk.drawImage(variant, at, tint)
  else:
    sk.drawSprite(name, at, vec2(size), tint)

proc lobbyTitle*(sk: Silky, title, icon: string, center: Vec2) =
  ## Centers the icon and measured title together on a shared baseline.
  let
    width = sk.getTextSize("LobbyTitle", title).x
    left = center.x - (width + 80) / 2
  sk.drawSprite("home-shade", center - vec2(470, 170), vec2(940, 340))
  sk.lobbyIcon(icon, vec2(left, center.y - 30), 60)
  sk.drawLabel(
    title,
    vec2(left + 80, center.y - 30),
    vec2(width + 1, 60),
    rgbx(240, 237, 225, 255),
    "LobbyTitle"
  )

proc beginLobbySettings*(sk: Silky, window: Window, useHudScale = false): Vec2 =
  ## Places the matching settings heading above the standard Silky panel.
  result = sk.beginSettings(window, 100, useHudScale)
  sk.drawHomeBackground(window)
  sk.lobbyTitle("SETTINGS", "settings", result + vec2(360, -74))

proc lobbyPanel*(sk: Silky, at, size: Vec2, frame = false) =
  ## Reuses the existing theme's window and inset frame patches.
  sk.draw9Patch(
    if frame: "frame.9patch" else: "window.9patch",
    if frame: sk.theme.framePatch else: sk.theme.windowPatch,
    at,
    size
  )

proc lobbyButton*(
    sk: Silky, text: string, at: Vec2, width: float32,
    icon = "", enabled = true, selected = false, height = 44.0'f,
    tint = rgbx(255, 255, 255, 255), iconTint = rgbx(0, 0, 0, 0)
): bool =
  ## Uses Silky interaction states and theme patches for an icon button.
  ## Transparent icon tint inherits the text ink; disabled icons stay muted.
  let
    size = vec2(width, height)
    interaction = sk.interact(rect(at, size), enabled)
    patch = case interaction
      of Disabled: "button.disabled.9patch"
      of Pressed, Held: "button.down.9patch"
      of Hovered, Released: "button.hover.9patch"
      else:
        if selected: "button.down.9patch" else: "button.9patch"
    ink =
      if enabled: sk.theme.defaultTextColor
      else: sk.theme.disabledTextColor
    inset = if icon.len > 0: 42.0'f else: 10.0'f
  sk.draw9Patch(patch, sk.theme.buttonPatch, at, size, tint)
  if icon.len > 0:
    let iconLeft = if text.len == 0: (width - 26) / 2 else: 10.0'f
    sk.lobbyIcon(icon, at + vec2(iconLeft, (height - 26) / 2), 26,
      if enabled and iconTint.a > 0: iconTint else: ink)
  if text.len > 0:
    sk.drawLabel(
      text,
      at + vec2(inset, 0),
      vec2(width - inset - 10, height),
      ink,
      "LobbyBody",
      CenterAlign
    )
  # Like Silky's isReleased: a touchscreen tap presses and releases in one
  # frame, which interact reports as Pressed.
  result = case interaction
    of Released: true
    of Pressed: sk.buttonReleased[MouseLeft]
    else: false
  if result:
    playSound(ClickSound)

proc playerButton*(
  sk: Silky, window: Window, name: string, enabled = true
): bool =
  ## Opens the player profile from the top-right corner of a menu.
  let
    view = window.viewSize.vec2 / sk.uiScale
    label = if name.len == 0: "Player name" else: name
  sk.lobbyButton(
    sk.fittedLabel(label, 180, "LobbyBody"),
    vec2(view.x - 264, 16),
    240,
    "character",
    enabled = enabled
  )

proc lobbyInput*(
    sk: Silky, window: Window, id: string, value: var string,
    at: Vec2, width: float32
) =
  ## Reuses Silky's themed text field and editing behavior.
  sk.at = at
  sk.webField(window, id, value, vec2(width, 44))
  sk.textBox(window, id, value, width, 44, wrapWords = false, singleLine = true)

proc lobbySelect*[T](
    sk: Silky, window: Window, value: var T, options: openArray[T],
    at: Vec2, width: float32, enabled = true
) =
  ## Places a standard Silky dropdown inside an explicit layout cell.
  if enabled:
    sk.pushLayout(at, vec2(width + sk.theme.padding.float32 * 3, 44))
    dropDown value, options
    sk.popLayout()
  else:
    sk.lobbyLabel($value, at, width, tint = LobbyMuted)

proc lobbyBotPopup*(at, size, view: Vec2, count: int,
    contentWidth = 0.0'f): Rect =
  ## Opens above the selector when needed, widens to fit long names, and stays in view.
  let
    width = min(max(size.x, contentWidth), max(0.0'f, view.x - 16))
    height = min(size.y * count.float32, max(0.0'f, view.y - 16))
    below = at.y + size.y
    top = if below + height <= view.y - 8: below else: at.y - height
  rect(
    clamp(at.x, 8.0'f, max(8.0'f, view.x - width - 8)),
    clamp(top, 8.0'f, max(8.0'f, view.y - height - 8)),
    width,
    height
  )

proc lobbyBotSelect*(
    sk: Silky, window: Window, value: var string, options: openArray[string],
    menu: var LobbyBotMenu, at: Vec2, width: float32, enabled = true
) =
  ## Selects a bot using a themed popup that stays reachable near screen edges.
  if not enabled or options.len == 0:
    menu = LobbyBotMenu()
    sk.lobbyLabel(if options.len == 0: "No bot policies" else: value,
      at, width, tint = LobbyMuted)
    return
  let
    height = sk.atlas.fonts[sk.textStyle].lineHeight +
      sk.theme.padding.float32 * 2
    bounds = rect(at, vec2(width, height))
    interaction = sk.interact(bounds, true)
    # A tap that opens the popup must not also pick a row under the finger.
    wasOpen = menu.open
  if interaction == Pressed:
    menu.pressed = true
  if window.buttonReleased[MouseLeft]:
    if menu.pressed and interaction.isReleased(window):
      menu.open = not menu.open
      menu.scroll = 0
      playSound(ClickSound)
    menu.pressed = false
  if window.buttonPressed[KeyEscape]:
    menu = LobbyBotMenu()
  let tint = if menu.open or interaction in {Pressed, Held, Hovered}:
    sk.theme.dropdownHoverBgColor else: sk.theme.dropdownBgColor
  sk.draw9Patch("dropdown.9patch", sk.theme.dropdownPatch, at,
    bounds.wh, tint)
  let arrowSize = sk.getImageSize("droparrow")
  sk.drawLabel(value, at + vec2(sk.theme.padding.float32, 0),
    vec2(width - arrowSize.x - sk.theme.padding.float32 * 3, height),
    sk.theme.defaultTextColor, sk.textStyle)
  sk.drawImage("droparrow", at + vec2(
    width - arrowSize.x - sk.theme.padding.float32,
    (height - arrowSize.y) / 2
  ))
  if menu.open:
    popupOpen()
    var maxOptionWidth = 0.0'f
    for option in options:
      maxOptionWidth = max(maxOptionWidth, sk.getTextSize(sk.textStyle, option).x)
    let
      contentWidth = maxOptionWidth + sk.theme.padding.float32 * 2 + 12.0'f
      view = window.viewSize.vec2 / sk.uiScale
      popup = lobbyBotPopup(at, bounds.wh, view, options.len, contentWidth)
      scale = sk.uiScale
      inset = max(2.0'f, round(sk.theme.textPadding.float32 * scale)) / scale
    sk.pushLayer(PopupsLayer)
    sk.draw9Patch("dropdown.9patch", sk.theme.dropdownPatch,
      popup.xy, popup.wh, sk.theme.dropdownPopupBgColor)
    # Keep partial rows clear of the rim while scrolling.
    sk.pushRawClipRect(rect(popup.xy + vec2(inset),
      max(vec2(0), popup.wh - vec2(2 * inset))))
    if overlaps(sk.mousePos, popup):
      menu.scroll += window.scrollDelta.y * ScrollSpeed.float32
    menu.scroll = clamp(menu.scroll, 0.0'f,
      max(0.0'f, height * options.len.float32 - popup.h))
    for i, option in options:
      let
        row = rect(popup.xy + vec2(0, i.float32 * height - menu.scroll),
          vec2(popup.w, height))
        interaction = sk.interact(row, true)
      if interaction == Pressed and wasOpen:
        menu.pressedOption = i
      if interaction.isReleased(window) and menu.pressedOption == i:
        value = option
        menu.open = false
        playSound(SelectSound)
      let hovered = interaction in {Pressed, Held, Hovered}
      if hovered or value == option:
        let color =
          if hovered: sk.theme.menuPopupHoverColor
          else: sk.theme.menuPopupSelectedColor
        sk.drawRect(row.xy + vec2(inset), row.wh - vec2(2 * inset), color)
      sk.drawLabel(option, row.xy + vec2(sk.theme.padding.float32, 0),
        row.wh - vec2(sk.theme.padding.float32 * 2, 0),
        sk.theme.defaultTextColor, sk.textStyle)
    if window.buttonPressed[MouseLeft] and
      not overlaps(sk.mousePos, bounds) and not overlaps(sk.mousePos, popup):
        menu.open = false
    sk.popClipRect()
    sk.popLayer()
  if window.buttonReleased[MouseLeft] or not menu.open:
    menu.pressedOption = -1

proc lobbyNumber*[T: SomeNumber](
    sk: Silky, label: string, value: var T, at: Vec2,
    width: float32, minimum, maximum, step: T, enabled = true
) =
  ## Edits a bounded setting using the theme's buttons and input frame.
  sk.lobbyLabel(label, at, 190)
  let
    point = at + vec2(196, 0)
    fieldWidth = width - 196
    text = when T is SomeFloat: formatFloat(value, ffDecimal, 1) else: $value
  sk.lobbyPanel(point, vec2(fieldWidth, 40), true)
  sk.drawLabel(text, point, vec2(fieldWidth, 40),
    sk.theme.defaultTextColor, "LobbyBody", CenterAlign)
  if sk.lobbyButton("", point, 38, "minus", enabled and value > minimum,
    height = 40):
      value = max(minimum, value - step)
  if sk.lobbyButton("", point + vec2(fieldWidth - 38, 0), 38, "cross",
    enabled and value < maximum, height = 40):
      value = min(maximum, value + step)

proc beginLobby*(
    sk: Silky, window: Window, ui: var LobbyUi,
    title: string, multiplayer = false, useHudScale = false,
    nestedOwnsScroll: proc(layout: LobbyLayout, mouse: Vec2): bool = nil
): LobbyLayout =
  ## Fits landscape layouts and stacks panels with scrolling in tall windows.
  let compact = window.viewSize.x.float32 / window.viewSize.y.float32 < 1.3
  let canvas = if compact: vec2(1000, 1722) else: LobbyCanvas
  let reference = if compact: vec2(canvas.x, 1) else: canvas
  sk.uiScale = window.menuUiScale(reference, useHudScale)
  sk.beginPixelUi(window)
  sk.textStyle = "LobbyBody"
  let
    view = window.viewSize.vec2 / sk.uiScale
    height = max(canvas.y, view.y)
    top = if multiplayer: 238.0'f else: 150.0'f
    leftWidth = if compact: 936.0'f else: 930.0'f
    panelHeight = max(
      if multiplayer: 622.0'f else: LobbyPanelHeight,
      if compact: (height - top - 24 - 110) / 2
      else: height - top - 110
    )
    maxScroll = max(0.0'f, canvas.y - view.y)
    wheel = window.scrollDelta.y
  proc layoutAtScroll(scroll: float32): LobbyLayout =
    result = LobbyLayout(compact: compact, leftWidth: leftWidth,
      rightWidth: (if compact: 936.0'f else: 500.0'f), panelHeight: panelHeight)
    result.origin = vec2((view.x - canvas.x) / 2, -scroll)
    result.left = result.origin + vec2(32, top)
    result.right =
      if compact: result.left + vec2(0, panelHeight + 24)
      else: result.origin + vec2(982, top)
    result.footer = vec2(result.left.x, result.right.y + panelHeight + 30)
    result.primary = vec2(result.right.x + result.rightWidth - 250, result.footer.y)

  ui.scroll = clamp(ui.scroll, 0.0'f, maxScroll)
  result = layoutAtScroll(ui.scroll)
  let scrollingRooms = multiplayer and ui.roomListOverflow and
    overlaps(sk.mousePos, rect(result.origin + vec2(54, 444),
      vec2(leftWidth - 44, panelHeight - 268)))
  # Determine which panel owns the wheel before drawing the page.
  if wheel != 0 and not scrollingRooms and not ui.fillBotMenu.open and
      not ui.seatBotMenu.open and
      (nestedOwnsScroll == nil or not nestedOwnsScroll(result, sk.mousePos)):
    ui.scroll = clamp(ui.scroll + wheel * ScrollSpeed.float32, 0.0'f, maxScroll)
    result = layoutAtScroll(ui.scroll)
  sk.drawHomeBackground(window)
  sk.lobbyTitle(title, "battle", result.origin + vec2(canvas.x / 2, 72))

proc rosterPanel*(sk: Silky, layout: LobbyLayout) =
  ## Draws the team headings over the ten-seat grid.
  sk.lobbyPanel(layout.left, vec2(layout.leftWidth, layout.panelHeight))
  sk.lobbyIcon("tower", layout.left + vec2(24, 24), 36, LobbyRed)
  sk.lobbyLabel("RED TEAM", layout.left + vec2(70, 22), 280,
    "LobbyHeading", LobbyRed)
  sk.lobbyIcon("tower", layout.left + vec2(layout.leftWidth / 2 + 24, 24),
    36, LobbyBlue)
  sk.lobbyLabel("BLUE TEAM",
    layout.left + vec2(layout.leftWidth / 2 + 70, 22), 300,
    "LobbyHeading", LobbyBlue)

proc seatBackgroundTint*(team: ColorRGBX, empty: bool): ColorRGBX =
  ## Keep empty slots visibly neutral while occupied seats retain team colors.
  if empty: rgbx(116, 116, 116, 255) else: team

proc seatButton*(
    sk: Silky, layout: LobbyLayout, index: int,
    name, owner: string, human, empty, editable: bool
): bool =
  ## Tints each seat and its icon by team with standard button interaction.
  let
    width = (layout.leftWidth - 60) / 2
    at = layout.left + vec2(20 + float32(index div 5) * (width + 20),
      84 + float32(index mod 5) * 88)
    tint = if index < 5: LobbyRed else: LobbyBlue
    icon = if empty: "cross" elif human: "character" else: "settings"
  result = sk.lobbyButton(
    "",
    at,
    width,
    enabled = editable,
    height = 78,
    tint = seatBackgroundTint(tint, empty)
  )
  sk.lobbyLabel($(index + 1), at + vec2(10, 19), 30, "LobbyBold", tint)
  sk.lobbyIcon(icon, at + vec2(44, 22), 32, if empty: LobbyMuted else: tint)
  sk.lobbyLabel(name, at + vec2(88, 6), width - 130, "LobbyBold",
    if empty: LobbyMuted else: rgbx(240, 237, 225, 255))
  sk.lobbyLabel(owner, at + vec2(88, 37), width - 130,
    tint = LobbyMuted)
  sk.lobbyIcon("chevron_down", at + vec2(width - 34, 25), 22)

proc seatPicker*(
    sk: Silky, window: Window, ui: var LobbyUi, bots: openArray[LocalPolicy],
    drivers: set[LocalDriver] = {}
): SlotChoice =
  ## Offers local human and bot choices in a modal using existing theme art.
  if ui.selectedSeat < 0:
    return
  sk.pushLayer(PopupsLayer)
  let
    view = window.viewSize.vec2 / sk.uiScale
    modalWidth = min(620.0'f, max(520.0'f, view.x - 32.0'f))
    innerWidth = modalWidth - 48.0'f
    halfWidth = (innerWidth - 20.0'f) * 0.5'f
    at = (view - vec2(modalWidth, 480)) * 0.5'f
  discard sk.interact(rect(vec2(0), view), true)
  sk.drawRect(vec2(0), view, rgbx(0, 0, 0, 180))
  sk.lobbyPanel(at, vec2(modalWidth, 480))
  sk.lobbyLabel("PLAYER " & $(ui.selectedSeat + 1), at + vec2(24, 16),
    innerWidth, "LobbyHeading")
  if sk.lobbyButton("Play as you", at + vec2(24, 72), innerWidth, "character"):
    result = SlotChoice(chosen: true, human: true)
  var botNames: seq[string]
  for bot in bots:
    botNames.add bot.name
  if botNames.len > 0 and ui.selectedSeatBot notin botNames:
    ui.selectedSeatBot = botNames[0]
  sk.lobbyLabel("Bot policy", at + vec2(24, 124), innerWidth)
  if sk.lobbyButton("Add bot", at + vec2(24, 220),
    innerWidth, "settings", bots.len > 0):
      for i, bot in bots:
        if bot.name == ui.selectedSeatBot:
          result = SlotChoice(chosen: true, bot: i)
          break
  if AidePlayer in drivers and sk.lobbyButton("AIDE player",
      at + vec2(24, 272), halfWidth, "character", not ui.seatBotMenu.open):
    result = SlotChoice(chosen: true, driver: AidePlayer)
  if ExternalPlayer in drivers and sk.lobbyButton("External player",
      at + vec2(24 + halfWidth + 20, 272), halfWidth, "settings", not ui.seatBotMenu.open):
    result = SlotChoice(chosen: true, driver: ExternalPlayer)
  if sk.lobbyButton("Choose local .bas / .zip...", at + vec2(24, 324),
    innerWidth, "cross"):
      result = SlotChoice(chosen: true, file: true)
  if sk.lobbyButton("Clear slot", at + vec2(24, 376), halfWidth, "minus"):
    result = SlotChoice(chosen: true, clear: true)
  if sk.lobbyButton("Cancel", at + vec2(24 + halfWidth + 20, 376), halfWidth,
      "arrow_left") or
    window.buttonPressed[KeyEscape]:
      ui.selectedSeat = -1
  # Draw last so dropdown rows cover the modal's other controls.
  if bots.len > 0:
    sk.lobbyBotSelect(
      window,
      ui.selectedSeatBot,
      botNames,
      ui.seatBotMenu,
      at + vec2(24, 164),
      innerWidth
    )
  else:
    sk.lobbyLabel("No bundled bots", at + vec2(24, 164),
      innerWidth, tint = LobbyMuted)
  if result.chosen or ui.selectedSeat < 0:
    ui.seatBotMenu = LobbyBotMenu()
  sk.popLayer()
