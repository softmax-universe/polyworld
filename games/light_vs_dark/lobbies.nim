## LvD's player, team, and map controls; all menu chrome is shared.
import polyworld/gameviews
import std/strutils
import presets
import polyworld/[rooms, roomclients]

const
  RosterColumns* = 2
  RosterCardHeight = 78.0'f
  RosterGap = 10.0'f
  RosterRowStep = RosterCardHeight + RosterGap

type
  RosterCard* = object
    seat*, column*: int
    offsetY*: float32
  RosterGrid* = object
    cards*: seq[RosterCard]
    headings*: seq[tuple[team: int, offsetY: float32]]
    height*: float32

proc confirmedPlayerName*(name: string): bool =
  ## Legacy placeholder settings are not a chosen identity. Inspect a trimmed
  ## copy only for this sentinel; legitimate names remain opaque UTF-8 bytes.
  name.len <= 64 and name.validName and name.strip.toLowerAscii != "player"

proc defaultGameName*(player: string): string =
  if player.confirmedPlayerName: player & "'s game" else: ""

proc timeLimitLabel*(ticks: int32): string =
  ## Formats the limit without exposing simulation ticks to lobby players.
  if ticks <= 0:
    return "No limit"
  let
    seconds = (ticks.int64 + SharedTickRate - 1) div SharedTickRate
    minutes = seconds div 60
    remaining = seconds mod 60
  if minutes == 0:
    return $seconds & " sec"
  result = $minutes & " min"
  if remaining != 0:
    result.add " " & $remaining & " sec"

proc canEditGameName*(snapshot: RoomMessage, self: uint32): bool =
  self != 0 and snapshot.room.len > 0 and snapshot.phase == Lobby and
    snapshot.participant == self

proc renameGame*(client: RoomClient, name: string): bool =
  if client == nil or not client.connected or not client.welcomed or
      not client.snapshot.canEditGameName(client.participant):
    return false
  if not name.validName:
    client.error = "Game name must contain visible text and no control characters"
    return false
  if name.len > 128:
    client.error = "Game name must be at most 128 UTF-8 bytes"
    return false
  if name == client.snapshot.name: return false
  client.error = ""
  # Reuse the authoritative settings verbatim: local map/roster drafts must
  # never become an accidental settings change when Enter submits the name.
  client.send(RoomMessage(kind: ResizeRoom, name: name,
    payload: client.snapshot.payload, number: uint32(client.snapshot.seats.len),
    tickRate: client.snapshot.tickRate, flag: client.snapshot.flag))
  return true

proc previewMap*(config: LvdConfig): MapData =
  config.validate()
  let layout = config.mapSettings.layout
  var teams: seq[int32]
  if layout.requiresEqualTeams:
    if config.diplomacySettings.enabled:
      raise newException(LvdError, layout.layoutLabel() & " requires two fixed teams.")
    for player in 0 ..< config.playerCount:
      teams.add config.playerTeam(player)
  generateMap(config.seed, config.playerCount, config.mapSettings, teams)

proc rosterColumn*(index: int): int = index mod RosterColumns

proc rosterContentHeight*(count: int): float32 =
  max(0'f, ((count + RosterColumns - 1) div RosterColumns).float32 *
    RosterRowStep - RosterGap)

proc rosterGrid*(config: LvdConfig): RosterGrid =
  ## Groups the visible cards by team while keeping their actual seat numbers.
  let diplomacy = config.diplomacySettings.enabled
  var teams: array[MaxSeats, seq[int]]
  for seat in 0 ..< config.playerCount:
    let team = if diplomacy: 0 else: config.playerTeam(seat).int
    teams[team].add seat
  for team, seats in teams:
    if seats.len == 0: continue
    if result.cards.len > 0: result.height += RosterGap
    if not diplomacy:
      result.headings.add (team, result.height)
      result.height += 32
    for i, seat in seats:
      result.cards.add RosterCard(seat: seat, column: rosterColumn(i),
        offsetY: result.height + (i div RosterColumns).float32 * RosterRowStep)
    result.height += rosterContentHeight(seats.len)

proc humanAfterRemoval*(human, removed: int, count = 1): int =
  if human in removed ..< removed + count: -1
  elif human >= removed + count: human - count
  else: human

when not defined(headless):
  import bumpy, chroma, pixie, silky, vmath, windy
  import polyworld/[chrome, menus, inputs, pathing, uielements]
  import polyworld/lobbies as sharedLobbies
  import content, factions, shortcutsettings, teamlooks
  export sharedLobbies

  type TeamPicker* = object
    seat*: int = -1
    page*: int
    anchor*: Vec2
    fresh: bool

  proc localHumanSeat*(policies: openArray[LocalPolicy], previous: int): int =
    ## Keeps the existing human seat or chooses the first open slot on entry.
    if previous in 0 ..< policies.len and policies[previous].bytes.len == 0:
      return previous
    for i, policy in policies:
      if policy.bytes.len == 0:
        return i
    return -1

  const LvdControlProfile* = block:
    var profile = ControlProfile(defaults: DefaultBindings)
    profile.defaults[SelectInput] = [MouseLeft, ButtonUnknown]
    profile.defaults[AttackMoveInput] = [KeyA, ButtonUnknown]
    profile.defaults[OrderInput] = [MouseRight, KeyD]
    profile.defaults[PanInput] = [MouseMiddle, ButtonUnknown]
    profile.defaults[CameraInput] = [KeyC, ButtonUnknown]
    profile.defaults[StopInput] = [KeyS, ButtonUnknown]
    # F1 through F8 recall camera locations, F9 toggles the Softmax/cogent panel,
    # F10 captures a Fluffy performance trace, and F11 opens the debug panel.
    profile.defaults[DebugInput] = [KeyF11, ButtonUnknown]
    profile.defaults[TraceInput] = [KeyF10, ButtonUnknown]
    profile.defaults[ShadingInput] = [KeyF12, ButtonUnknown]
    profile.defaults[FullscreenInput] = [ButtonUnknown, ButtonUnknown]
    for action in LvdInputActions:
      if action in {AttackMoveInput, StopInput}: continue
      profile.actions.add ControlBinding(action: action, label: $action)
    profile.actions.add ControlBinding(action: AttackMoveInput, label: "Attack move / click destination")
    profile.actions.add ControlBinding(action: StopInput, label: "Stop selected")
    profile

  proc migrateLvdBindings*(bindings: var InputBindings) =
    ## Upgrades old defaults without reclaiming a rebound Build key.
    if bindings[StopInput] in [[KeyX, ButtonUnknown], [KeyS, KeyX]]:
      bindings[StopInput] = LvdControlProfile.defaults[StopInput]
    for (action, previous) in [(ShadingInput, KeyT), (ShadingInput, KeyF5),
        (DebugInput, KeyF1), (DebugInput, KeyF9), (TraceInput, KeyF2),
        (FullscreenInput, KeyF11)]:
      if bindings[action] == [previous, ButtonUnknown]:
        bindings[action] = LvdControlProfile.defaults[action]
    if bindings[PanInput] == [MouseMiddle, KeyS]:
      bindings[PanInput] = LvdControlProfile.defaults[PanInput]
    if bindings[SelectInput] == [MouseLeft, KeyA] and
        bindings[AttackMoveInput] == [KeyA, ButtonUnknown]:
      bindings[SelectInput][1] = ButtonUnknown
    for action in InputAction:
      for slot in 0 .. 1:
        if bindings[action][slot] == KeyX:
          bindings[action][slot] = ButtonUnknown
    if currentShortcuts[BuildMenuShortcut] == "B":
      for action in LvdInputActions:
        var clearedPrefix = false
        for slot in 0 .. 1:
          if bindings[action][slot] == KeyB:
            bindings[action][slot] = ButtonUnknown
            clearedPrefix = true
        if clearedPrefix:
          shortcutSettingsError.add "B opens Build; removed its " &
            $action & " binding. "

  proc readLvdPreferences*(window: Window = nil): Preferences =
    ## Loads bindings and converts a saved pixel zoom on its first display.
    when defined(embedViewer):
      discard window
      currentShortcuts = DefaultShortcuts
      shortcutSettingsError = ""
      result = Preferences(bindings: LvdControlProfile.defaults)
    else:
      loadLvdShortcuts()
      result = readPreferences("Polyworld LvD")
      if getConfig("Polyworld LvD", "settings.json").len == 0:
        result.bindings = LvdControlProfile.defaults
      else:
        result.bindings.migrateLvdBindings()
      shortcutSettingsError.add currentShortcuts.reconcileShortcutInputs(
        result.bindings)
      if window != nil and result.uiScaleMode == CustomUiScale and
          not result.uiScaleInPoints:
        result.uiScalePercent = clamp(
          int(result.uiScalePercent.float32 / window.uiDensity + 0.5'f),
          25, 400)
        result.uiScaleInPoints = true
        result.savePreferences("Polyworld LvD")


  const LvdSettingsHeight = 524.0'f

  proc lvdSettingsPanel*(sk: Silky, window: Window,
      preferences: var Preferences, app: string, origin: Vec2,
      title = "Settings", height = LvdSettingsHeight, frameTimeMs = 0.0'f,
      activeAaSamples = -1): bool =
    sk.settingsPanel(window, preferences, app, origin, title,
      max(height, LvdSettingsHeight),
      LvdControlProfile, lvdShortcutExtension(),
      displayExtension = proc(sk: Silky, preferences: var Preferences,
          at: Vec2) =
        sk.at = at + vec2(208, 0)
        uiToggle("Disable shadows", preferences.disableShadows)
        checkBox "Disable shadows", preferences.disableShadows
        sk.at = at + vec2(400, 0)
        uiToggle("Simple water", preferences.simpleWater)
        checkBox "Simple water", preferences.simpleWater
        if frameTimeMs > 0:
          sk.drawLabel("Frame time " & formatFloat(frameTimeMs, ffDecimal, 1) & " ms",
            at + vec2(552, 0), vec2(168, 36), sk.theme.disabledTextColor)
        let aaRow = at + vec2(0, 228)
        sk.drawLabel("Anti-aliasing", aaRow, vec2(210, 36),
          sk.theme.defaultTextColor)
        let requestedAa = preferences.antiAliasing
        uiSelect("anti_aliasing", preferences.antiAliasing,
          [AaOff, Aa2x, Aa4x])
        for i, mode in [AaOff, Aa2x, Aa4x]:
          sk.at = aaRow + vec2(210 + i.float32 * 96, 0)
          radioButton $mode, preferences.antiAliasing, mode
        if activeAaSamples >= 0 and preferences.antiAliasing == requestedAa and
            activeAaSamples != requestedAa.aaSampleCount:
          let activeLevel = if activeAaSamples < 2: "Off" else: $activeAaSamples & "×"
          sk.drawLabel("Using " & activeLevel, aaRow + vec2(520, 0),
            vec2(200, 36), sk.theme.disabledTextColor)
        let treeRow = at + vec2(0, 270)
        sk.drawLabel("Tree detail", treeRow, vec2(210, 36),
          sk.theme.defaultTextColor)
        uiSelect("tree_detail", preferences.treeLod,
          [TreeLod0, TreeLod1, TreeLod2, TreeLod3, TreeLod4])
        for i, level in [TreeLod0, TreeLod1, TreeLod2, TreeLod3, TreeLod4]:
          sk.at = treeRow + vec2(210 + i.float32 * 96, 0)
          radioButton $level, preferences.treeLod, level
    )

  proc beginLvdMatchMenu*(sk: Silky, window: Window, settings: bool,
      panelHeight = 0.0'f): Vec2 =
    ## The in-match menu uses the same scale as the HUD and lobby screens.
    if settings:
      return sk.beginOverlay(window, vec2(768, LvdSettingsHeight + 48),
        useHudScale = true) + vec2(24)
    let
      defaultHeight = when defined(emscripten) and defined(embedViewer): 488.0'f
        else: 572.0'f
      height = if panelHeight > 0: panelHeight else: defaultHeight
      size = vec2(512, height)
      panel = sk.beginOverlay(window, size, useHudScale = true)
    sk.lobbyPanel(panel, size)
    panel + vec2(24)

  proc lvdRosterPanel*(sk: Silky, layout: LobbyLayout, diplomacy = false) =
    sk.lobbyPanel(layout.left, vec2(layout.leftWidth, layout.panelHeight))
    sk.lobbyIcon("units", layout.left + vec2(24, 24), 36)
    sk.lobbyLabel("PLAYERS", layout.left + vec2(70, 22), 600, "LobbyHeading")
    sk.lobbyLabel(
      if diplomacy: "Each player commands an independent faction."
      else: "Right-click a player card to change its team.",
      layout.left + vec2(24, 76), layout.leftWidth - 48, tint = LobbyMuted
    )

  proc rosterCardSize*(layout: LobbyLayout): Vec2 =
    ## Match GotA's compact two-line seat dimensions.
    vec2((layout.leftWidth - 60) / RosterColumns.float32, RosterCardHeight)

  proc rosterCardPosition*(layout: LobbyLayout, card: RosterCard,
      scroll = 0.0'f): Vec2 =
    layout.left + vec2(20 + card.column.float32 * (rosterCardSize(layout).x + 20),
      132 + card.offsetY - scroll)

  proc rosterCardPosition*(layout: LobbyLayout, index: int, scroll = 0.0'f): Vec2 =
    rosterCardPosition(layout, RosterCard(column: rosterColumn(index),
      offsetY: (index div RosterColumns).float32 * RosterRowStep), scroll)

  proc rosterControlsPosition*(layout: LobbyLayout): Vec2 =
    layout.left + vec2(24, layout.panelHeight - 220)

  proc rosterViewport*(layout: LobbyLayout): Rect =
    ## Leave room for the fixed resize/fill controls and the right scrollbar.
    rect(rosterCardPosition(layout, 0),
      vec2(layout.leftWidth - 24, layout.panelHeight - 364))

  proc rosterCardHit*(layout: LobbyLayout, card: RosterCard, scroll: float32,
      mouse: Vec2): bool =
    ## Right-click picking uses exactly the visible roster clip, not hidden rows.
    let viewport = rosterViewport(layout)
    overlaps(mouse, rect(viewport.xy, viewport.wh - vec2(16, 0))) and
      overlaps(mouse, rect(rosterCardPosition(layout, card, scroll),
        rosterCardSize(layout)))

  proc rosterScrollPosition*(layout: LobbyLayout, height, scroll: float32): float32 =
    clamp(scroll, 0.0'f, max(0.0'f, height - rosterViewport(layout).h))

  proc rosterOwnsScroll*(layout: LobbyLayout, height: float32, mouse: Vec2): bool =
    height > rosterViewport(layout).h and
      overlaps(mouse, rosterViewport(layout))

  proc pushRosterClip*(sk: Silky, layout: LobbyLayout) =
    let viewport = rosterViewport(layout)
    sk.pushClipRect(rect(viewport.xy, viewport.wh - vec2(16, 0)))

  proc beginLvdBattle*(sk: Silky, window: Window, ui: var LobbyUi,
    rosterHeight: float32, contextOpen = false): LobbyLayout =
    ## Keeps wheel input within the roster or active popup.
    let popupActive = contextOpen or ui.selectedSeat != -1
    sk.beginLobby(window, ui, "BATTLE SETUP", useHudScale = true,
      nestedOwnsScroll = proc(layout: LobbyLayout, mouse: Vec2): bool =
        popupActive or rosterOwnsScroll(layout, rosterHeight, mouse))

  proc beginRoster*(sk: Silky, window: Window, layout: LobbyLayout,
    state: FrameState, height: float32, enabled: bool) =
    let viewport = rosterViewport(layout)
    state.scrollPos = vec2(0, rosterScrollPosition(layout, height, state.scrollPos.y))
    if enabled:
      sk.frameScrollbars(window, state, viewport,
        vec2(viewport.w, height), vec2(1))
    sk.pushRosterClip(layout)

  proc rosterColors*(config: LvdConfig): seq[ColorRGBX] =
    ## Resolve default teams before previewing the match's exact seat colors.
    var settings = config.diplomacySettings
    if settings.teams.len == 0:
      for player in 0 ..< config.playerCount:
        settings.teams.add config.playerTeam(player)
    for faction in playerFactions(config.seed, settings, config.playerCount):
      result.add FactionColors[faction]

  proc rosterTeamColor(config: LvdConfig, colors: openArray[ColorRGBX],
      team: int): ColorRGBX =
    for player, color in colors:
      if config.playerTeam(player) == team.int32: return color
    let order = factionOrder(config.seed.int64)
    FactionColors[order[Faction(appearanceSlot(team.int32))]]

  proc drawRosterHeadings*(sk: Silky, layout: LobbyLayout,
      grid: RosterGrid, scroll: float32, config: LvdConfig,
      colors: openArray[ColorRGBX]) =
    ## Labels each team with its lead seat's shade.
    for (team, offsetY) in grid.headings:
      let at = rosterViewport(layout).xy + vec2(0, offsetY - scroll)
      sk.drawLabel("Team " & $(team + 1), at, vec2(layout.leftWidth - 60, 28),
        config.rosterTeamColor(colors, team), "LobbyBold")

  proc seatWellTint*(empty: bool, faction: ColorRGBX): ColorRGBX =
    if empty: rgbx(65, 65, 65, 255) else: faction

  proc teamControlsOrigin*(at: Vec2, gameName = false): Vec2 =
    ## Places team setup immediately below Time limit in the main settings.
    at + vec2(22, (if gameName: 74'f32 else: 22'f32) + 362)

  proc diplomacyControlRect*(at: Vec2, width: float32): Rect =
    ## Fits the mode checkbox to the match settings column.
    rect(at, vec2(width, 40))

  proc teamSliderRect*(at: Vec2, width: float32): Rect =
    ## Keeps the team count and slider together beneath the mode checkbox.
    rect(at + vec2(138, 48), vec2(width - 138, 32))

  proc teamControls*(sk: Silky, window: Window, config: var LvdConfig,
      at: Vec2, width: float32, enabled: bool,
      occupied: openArray[int] = []): bool =
    ## Edits the match mode and balances teams only when the count changes.
    let layout = config.mapSettings.layout
    if layout.requiresEqualTeams:
      sk.lobbyLabel("Two fixed teams", at, width, "LobbyBold")
      let rosterHint = case layout
        of NvnLayout: "Each pair of opposing players adds a lane."
        of ChokepointLayout, WoodlandChokepointLayout, CompactChokepointLayout:
          "The first player on each team guards the entrance."
        of GoldRushLayout, WaterGoldRushLayout:
          "The teams alternate around the central clearing."
        of MeadowLayout, CompactMeadowLayout: "The teams mirror each other across the diagonal."
        else: "Adding two slots gives each team one player."
      sk.lobbyLabel(rosterHint,
        at + vec2(0, 48), width, "Hud", LobbyMuted)
      return
    let
      mode = diplomacyControlRect(at, width)
      ink = if enabled: rgbx(240, 237, 225, 255) else: LobbyMuted
    var diplomacy = config.diplomacySettings.enabled
    uiToggle("Diplomacy mode", diplomacy, enabled)
    if sk.interact(mode, enabled) == Released or
        diplomacy != config.diplomacySettings.enabled:
      config.diplomacySettings.enabled = not config.diplomacySettings.enabled
      if config.diplomacySettings.enabled:
        config.diplomacySettings.neutralStart = true
      result = true
    sk.drawSprite(
      if config.diplomacySettings.enabled: "check.on" else: "check.off",
      mode.xy + vec2(0, 4), vec2(32), ink
    )
    sk.lobbyLabel("Diplomacy mode", mode.xy + vec2(42, 0), mode.w - 42,
      "LobbyBold", ink)
    if "lvdTeamCount" in scrubberStates and
      (not enabled or config.diplomacySettings.enabled or
      not window.buttonDown[MouseLeft]):
        scrubberStates["lvdTeamCount"].dragging = false
    if config.diplomacySettings.enabled:
      sk.lobbyLabel("Players start neutral and can negotiate alliances.",
        at + vec2(0, 48), width, "Hud", LobbyMuted)
      return
    var count = config.resolvedTeamCount()
    sk.lobbyLabel($count & (if count == 1: " team" else: " teams"),
      at + vec2(0, 44), 132, "LobbyBold")
    let slider = teamSliderRect(at, width)
    if enabled and config.playerCount > 1:
      sk.pushLayout(slider.xy,
        vec2(slider.w + sk.theme.padding.float32 * 3, slider.h))
      uiNumber("teams", count, 1, config.playerCount, 1, label = "Teams")
      scrubber("lvdTeamCount", count, 1, config.playerCount)
      sk.popLayout()
      if count != config.resolvedTeamCount():
        config.setTeamCount(count, occupied)
        result = true
    else:
      sk.draw9Patch("scrubber.body.9patch", sk.theme.scrubberPatch,
        slider.xy, slider.wh)
      let fraction = float32(count - 1) / max(1, config.playerCount - 1).float32
      sk.drawSprite("scrubber.handle",
        slider.xy + vec2(fraction * (slider.w - 24), 0), vec2(24, slider.h),
        LobbyMuted)

  proc teamBadgeRect*(layout: LobbyLayout, card: RosterCard, scroll: float32): Rect =
    ## Keeps the numbered team badge separate from the player chooser.
    rect(rosterCardPosition(layout, card, scroll) +
      vec2(rosterCardSize(layout).x - 120, 18), vec2(84, 42))

  proc teamBadgeHit*(layout: LobbyLayout, card: RosterCard, scroll: float32,
      mouse: Vec2): bool =
    ## Rejects clipped or scrolled-away team badges.
    rosterCardHit(layout, card, scroll, mouse) and
      overlaps(mouse, teamBadgeRect(layout, card, scroll))

  proc drawTeamBadge(sk: Silky, area: Rect, team: int, tint: ColorRGBX) =
    ## Pairs the team color with a readable number on a dark inset.
    sk.drawRect(area.xy, area.wh, tint)
    sk.drawRect(area.xy + vec2(2), area.wh - vec2(4), rgbx(27, 32, 41, 255))
    sk.drawLabel("Team " & $(team + 1), area.xy, area.wh,
      rgbx(245, 245, 245, 255), "LobbyBold", CenterAlign)

  proc seatButton*(sk: Silky, layout: LobbyLayout, card: RosterCard, scroll: float32,
    name, owner: string, human, empty, editable: bool, tint: ColorRGBX,
    team = -1): bool =
    let
      size = rosterCardSize(layout)
      at = rosterCardPosition(layout, card, scroll)
      edge = if empty: rgbx(tint.r div 3, tint.g div 3, tint.b div 3, 255) else: tint
      ink = if empty: LobbyMuted else: tint
    result = sk.lobbyButton("", at, size.x, enabled = editable,
      height = size.y, tint = seatWellTint(empty, tint),
      id = "seat_" & $(card.seat + 1))
    # Explicit color edging remains readable even on the disabled theme patch.
    sk.drawRect(at, vec2(size.x, 2), edge)
    sk.drawRect(at + vec2(0, size.y - 2), vec2(size.x, 2), edge)
    sk.drawRect(at, vec2(2, size.y), edge)
    sk.drawRect(at + vec2(size.x - 2, 0), vec2(2, size.y), edge)
    sk.lobbyLabel($(card.seat + 1), at + vec2(10, 19), 30, "LobbyBold", ink)
    sk.lobbyIcon(if empty: "cross" elif human: "character" else: "settings",
      at + vec2(44, 22), 32, ink)
    let nameWidth = size.x - (if team >= 0: 218 else: 130)
    sk.lobbyLabel(name, at + vec2(88, 6), nameWidth, "LobbyBold",
      if empty: LobbyMuted else: rgbx(240, 237, 225, 255))
    sk.lobbyLabel(owner, at + vec2(88, 37), nameWidth, tint = LobbyMuted)
    if team >= 0:
      sk.drawTeamBadge(teamBadgeRect(layout, card, scroll), team, tint)
    sk.lobbyIcon("chevron_down", at + vec2(size.x - 34, 25), 22)

  proc isOpen*(picker: TeamPicker): bool =
    ## Reports whether one player's assignment menu is open.
    picker.seat >= 0

  proc dismiss*(picker: var TeamPicker) =
    ## Clears the target and paging state together.
    picker = TeamPicker()

  proc openTeamPicker*(picker: var TeamPicker, seat: int, anchor: Vec2) =
    ## Opens a new assignment without reusing the previous target.
    picker = TeamPicker(seat: seat, anchor: anchor, fresh: true)

  proc teamPickerColumns(view: Vec2): int =
    ## Fits numbered choices without letting the popup exceed the viewport.
    max(1, min(4, int((view.x - 48) / 140)))

  proc teamPickerPageSize*(view: Vec2, count: int): int =
    ## Bounds even a full 64-team roster to a paged grid.
    let
      columns = teamPickerColumns(view)
      rows = max(1, min(8, int((view.y - 160) / 48)))
    columns * min(rows, max(1, (count + columns - 1) div columns))

  proc teamPickerBounds*(picker: TeamPicker, view: Vec2, count: int): Rect =
    ## Anchors the picker near the clicked badge and inside the screen.
    let
      columns = teamPickerColumns(view)
      rows = teamPickerPageSize(view, count) div columns
      size = vec2(min(620'f, view.x - 24), 126 + rows.float32 * 48)
    rect(vec2(clamp(picker.anchor.x, 12'f, max(12'f, view.x - size.x - 12)),
      clamp(picker.anchor.y, 12'f, max(12'f, view.y - size.y - 12))), size)

  proc teamPickerItemRect*(picker: TeamPicker, view: Vec2, count,
      team: int): Rect =
    ## Resolves one visible team's cell using the production page geometry.
    let
      panel = picker.teamPickerBounds(view, count)
      columns = teamPickerColumns(view)
      local = team mod teamPickerPageSize(view, count)
      width = (panel.w - 32) / columns.float32
    rect(panel.xy + vec2(16 + (local mod columns).float32 * width,
      60 + (local div columns).float32 * 48), vec2(width - 8, 40))

  proc drawTeamPicker*(sk: Silky, window: Window, picker: var TeamPicker,
      config: var LvdConfig): bool =
    ## Changes one assignment, leaving all other teams untouched.
    if not picker.isOpen:
      return
    if picker.seat >= config.playerCount or config.diplomacySettings.enabled:
      picker.dismiss()
      return
    let
      view = window.viewSize.vec2 / sk.uiScale
      count = config.resolvedTeamCount()
      pageSize = teamPickerPageSize(view, count)
      pages = max(1, (count + pageSize - 1) div pageSize)
      panel = picker.teamPickerBounds(view, count)
      colors = config.rosterColors()
    picker.page = clamp(picker.page, 0, pages - 1)
    if not picker.fresh and (window.buttonPressed[KeyEscape] or
      window.buttonPressed[MouseRight] or
      (window.buttonPressed[MouseLeft] and not overlaps(sk.mousePos, panel))):
        picker.dismiss()
        return
    picker.fresh = false
    uiModal()
    pushUiScope("team_picker")
    sk.pushLayer(PopupsLayer)
    defer:
      sk.popLayer()
      popUiScope()
    discard sk.interact(rect(vec2(0), view), true)
    sk.lobbyPanel(panel.xy, panel.wh)
    sk.lobbyLabel("Assign player " & $(picker.seat + 1) & " to team",
      panel.xy + vec2(16, 8), panel.w - 80, "LobbyHeading")
    if sk.lobbyButton("X", panel.xy + vec2(panel.w - 52, 12), 36,
        height = 32, id = "close"):
      picker.dismiss()
      return
    for team in picker.page * pageSize ..< min(count, (picker.page + 1) * pageSize):
      let
        item = picker.teamPickerItemRect(view, count, team)
        tint = config.rosterTeamColor(colors, team)
        selected = config.playerTeam(picker.seat) == team.int32
      if sk.lobbyButton("Team " & $(team + 1), item.xy, item.w,
          selected = selected, height = item.h, tint = tint):
        config.assignTeam(picker.seat, team.int32)
        picker.dismiss()
        return true
    let footer = panel.xy + vec2(16, panel.h - 52)
    if sk.lobbyButton("Previous", footer, 126, enabled = picker.page > 0):
      dec picker.page
    sk.drawLabel($(picker.page + 1) & " / " & $pages,
      footer + vec2(138, 0), vec2(panel.w - 308, 44), LobbyMuted,
      "LobbyBody", CenterAlign)
    if sk.lobbyButton("Next", panel.xy + vec2(panel.w - 150, panel.h - 52),
        134, enabled = picker.page + 1 < pages):
      inc picker.page

  var
    cachedPreview: MapData
    previewSeed: int32
    previewPlayers: int
    previewSettings: MapSettings
    previewDiplomacy: DiplomacySettings
    previewError: string

  proc drawMapPreview(sk: Silky, config: LvdConfig, at: Vec2, width: float32) =
    if (cachedPreview.side == 0 and previewError.len == 0) or
      previewSeed != config.seed or previewPlayers != config.playerCount or
      previewSettings != config.mapSettings or
      (config.mapSettings.layout.requiresEqualTeams and
        previewDiplomacy != config.diplomacySettings):
      previewSeed = config.seed
      previewPlayers = config.playerCount
      previewSettings = config.mapSettings
      previewDiplomacy = config.diplomacySettings
      try:
        cachedPreview = previewMap(config)
        previewError = ""
      except CatchableError as error:
        previewError = error.msg
    if previewError.len > 0:
      sk.lobbyLabel(previewError, at, width, tint = LobbyRed)
      return
    let
      side = cachedPreview.side
      height = cachedPreview.height
      top = cachedPreview.topRow
      step = max(1'i32, side div 64)
      cell = 126.0'f / side.float32
      origin = at + vec2(0, (side - height).float32 * cell / 2)
    for y in countup(top, top + height - 1, step):
      for x in countup(0'i32, side - 1, step):
        let i = int(y * side + x)
        let tint =
          if cachedPreview.treeWood[i] > 0: rgbx(36, 87, 49, 255)
          elif cachedPreview.passable[i] == 0:
            if cachedPreview.kinds[i] == uint8(MarshTile): rgbx(42, 68, 112, 255)
            else: rgbx(77, 75, 83, 255)
          else: rgbx(123, 150, 82, 255)
        sk.drawRect(origin + vec2(x.float32, (y - top).float32) * cell,
          vec2(min(step, side - x).float32, min(step, top + height - y).float32) * cell,
          tint)
    if config.mapSettings.layout.requiresEqualTeams:
      for mine in cachedPreview.mines:
        let point = origin + vec2(mine.origin.x.float32,
          (mine.origin.y.int32 - top).float32) * cell
        sk.drawRect(point, vec2(2), rgbx(235, 188, 70, 255))
    let colors = config.rosterColors()
    for i, origin in cachedPreview.hallOrigin:
      let point = at + vec2(origin.x.float32, origin.y.float32) * cell
      sk.drawRect(point - vec2(2), vec2(5), colors[i])
    sk.lobbyLabel(config.mapSettings.layout.layoutLabel(), at + vec2(142, 8),
      width - 142, "LobbyBold")
    sk.lobbyLabel($side & " x " & $height & " tiles", at + vec2(142, 48), width - 142)
    sk.lobbyLabel(
      if config.mapSettings.layout.requiresEqualTeams:
        let teamSize = config.playerCount div 2
        let versus = $teamSize & "v" & $teamSize
        if config.mapSettings.layout == NvnLayout:
          versus & ", " & $teamSize & (if teamSize == 1: " lane" else: " lanes")
        else:
          versus
      elif config.diplomacySettings.enabled: $config.playerCount & " factions"
      else: $config.resolvedTeamCount() & " fixed teams",
      at + vec2(142, 88), width - 142
    )

  proc settingsFooter*(at: Vec2, height: float32): tuple[map, advanced: Vec2] =
    (at + vec2(22, height - 114), at + vec2(22, height - 66))

  proc timeLimitControl*(sk: Silky, ticks: var int32, at: Vec2,
      width: float32, enabled: bool) =
    ## Steps the limit by minutes, including an explicit unlimited setting.
    uiNumber("time_limit", ticks, 0'i32, TickRate * 3600, TickRate * 60,
      enabled, "Time limit, in ticks of 1/" & $TickRate & " s. 0 is unlimited")
    sk.lobbyLabel("Time limit", at, 190)
    let
      point = at + vec2(196, 0)
      fieldWidth = width - 196
    sk.lobbyPanel(point, vec2(fieldWidth, 40), true)
    sk.drawLabel(ticks.timeLimitLabel(), point, vec2(fieldWidth, 40),
      sk.theme.defaultTextColor, "LobbyBody", CenterAlign)
    if sk.lobbyButton("", point, 38, "minus", enabled and ticks > 0,
        height = 40):
      ticks = max(0'i32, ticks - TickRate * 60)
    if sk.lobbyButton("", point + vec2(fieldWidth - 38, 0), 38, "cross",
        enabled and ticks < TickRate * 3600, height = 40):
      ticks = min(TickRate * 3600, ticks + TickRate * 60)

  proc mapLayoutControl*(sk: Silky, window: Window, config: var LvdConfig,
      at: Vec2, width: float32, enabled: bool, occupied: openArray[int] = [],
      label = "Map") =
    ## Selects the match map layout from the active layout roster.
    sk.lobbyLabel(label, at, 190)
    var selected = config.mapSettings.layout.layoutLabel()
    var labels: seq[string]
    for layout in MapLayout:
      if layout notin {RingLayout, ChokepointLayout, WoodlandChokepointLayout, IslandLayout,
          GoldRushLayout, MeadowLayout} or
          layout == config.mapSettings.layout:
        labels.add layout.layoutLabel()
    sk.lobbySelect(window, selected, labels, at + vec2(196, 0), width - 196,
      enabled, id = "map")
    if selected != config.mapSettings.layout.layoutLabel():
      for layout in MapLayout:
        if layout.layoutLabel() == selected:
          config.useLayout(layout, occupied)
          break

  proc configPanel*(sk: Silky, window: Window, ui: var LobbyUi,
    config: var LvdConfig, at: Vec2, width, height: float32,
    enabled: bool, showControls = true, gameName: ptr string = nil,
    occupied: openArray[int] = []): bool =
    let before = config
    sk.lobbyPanel(at, vec2(width, height))
    let p = at + vec2(22, if gameName != nil: 74 else: 22)
    let w = width - 44
    let page = if showControls: ui.configPage else: 0
    if page != 0 and "lvdTeamCount" in scrubberStates:
      scrubberStates["lvdTeamCount"].dragging = false
    sk.lobbyLabel("MATCH SETTINGS", p, w, "LobbyHeading")
    if gameName != nil:
      if enabled:
        sk.lobbyInput(window, "matchGameName", gameName[], at + vec2(22, 12), w)
      else:
        sk.lobbyLabel(gameName[], at + vec2(22, 12), w)
    if page == 0:
      sk.drawMapPreview(config, p + vec2(0, 64), w)
      if showControls:
        sk.mapLayoutControl(window, config, p + vec2(0, 206), w, enabled, occupied)
        sk.lobbyNumber("Map seed", config.seed, p + vec2(0, 258), w,
          0'i32, int32.high - 1, 1'i32, enabled)
        sk.timeLimitControl(config.maxTicks, p + vec2(0, 310), w, enabled)
      else:
        sk.lobbyLabel("Map: " & config.mapSettings.layout.layoutLabel(),
          p + vec2(0, 206), w)
        sk.lobbyLabel("Map seed: " & $config.seed, p + vec2(0, 258), w)
        sk.lobbyLabel("Time limit: " & config.maxTicks.timeLimitLabel(),
          p + vec2(0, 310), w)
      discard sk.teamControls(window, config,
        teamControlsOrigin(at, gameName != nil), w, enabled, occupied)
    elif page == 1:
      sk.mapLayoutControl(window, config, p + vec2(0, 64), w, enabled, occupied,
        label = "Layout")
      sk.lobbyNumber("Map size", config.mapSettings.size, p + vec2(0, 116), w,
        32'i32, 4096'i32, 2'i32, enabled)
      case config.mapSettings.layout
      of NvnLayout:
        sk.lobbyLabel("Four expansion mines per player, one contested mine per lane",
          p + vec2(0, 168), w, "Hud", LobbyMuted)
      of RingLayout:
        sk.lobbyLabel("One shared expansion between neighboring bases",
          p + vec2(0, 168), w, "Hud", LobbyMuted)
      of IslandLayout, CoastalIslandLayout:
        sk.lobbyLabel("Two mines at each shared expansion",
          p + vec2(0, 168), w, "Hud", LobbyMuted)
      of WoodlandChokepointLayout, CompactChokepointLayout:
        sk.lobbyLabel("One personal expansion each, plus contested field gold",
          p + vec2(0, 168), w, "Hud", LobbyMuted)
      of GoldRushLayout, WaterGoldRushLayout:
        sk.lobbyLabel("One rear expansion per base, plus shared central gold",
          p + vec2(0, 168), w, "Hud", LobbyMuted)
      of MeadowLayout, CompactMeadowLayout:
        sk.lobbyLabel("One personal expansion per player, plus a shared mine",
          p + vec2(0, 168), w, "Hud", LobbyMuted)
      of ChokepointLayout:
        sk.lobbyLabel("One expansion mine per player",
          p + vec2(0, 168), w, "Hud", LobbyMuted)
      else:
        sk.lobbyNumber("Expansions", config.mapSettings.expansions, p + vec2(0, 168), w,
          0'i32, 8'i32, 1'i32, enabled)
      sk.lobbyNumber("Spawn distance", config.mapSettings.minDistance,
        p + vec2(0, 220), w, 1'i32, 4096'i32, 1'i32, enabled)
    else:
      sk.lobbyNumber("War grace (s)", config.diplomacySettings.warGraceSeconds,
        p + vec2(0, 64), w, 1'i32, 300'i32, 1'i32, enabled)
      sk.lobbyNumber("Offer time (s)", config.diplomacySettings.offerSeconds,
        p + vec2(0, 116), w, 1'i32, 600'i32, 5'i32, enabled)
    if showControls:
      if sk.lobbyButton(if page == 1: "Back to match settings" else: "Map generation",
        settingsFooter(at, height).map, w, "terrain", enabled,
        id = "map_generation"):
        ui.configPage = if page == 1: 0 else: 1
      if sk.lobbyButton(if page == 2: "Back to match settings" else: "Advanced settings",
        settingsFooter(at, height).advanced, w, "settings", enabled,
        id = "advanced_settings"):
        ui.configPage = if page == 2: 0 else: 2
    result = config != before
