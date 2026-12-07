## Current-frame HUD rectangles, composed from fixed rows and columns.

import
  vmath,
  polyworld/[gameuis, rooms, stackpanels]

const
  PanelScore* = vec2(298, 156)
  PanelResources* = vec2(432, 56)
  PanelMinimap* = vec2(282, 320)
  PanelSelection* = vec2(364, 225)
  PanelBuild* = vec2(358, 310)
  SpectatorScoreWidth* = 440.0'f
  SpectatorScoreRowHeight* = 28.0'f
  SpectatorScoreHeaderHeight* = 28.0'f
  SpectatorScorePadding* = 12.0'f
  ControlGroupButtonSize* = 36.0'f
  ControlGroupColumnWidth* = ControlGroupButtonSize + 8
  MaxControlGroupButtons* = 10

type
  MinimapPanels* = object
    map*, sun*, clock*: GameUiPanel
    views*: array[2, GameUiPanel]

  SelectionPanels* = object
    portrait*, hp*, name*, details*, cargo*: GameUiPanel
    units*: array[9, GameUiPanel]

  BuildPanels* = object
    contents*: GameUiPanel
    slots*: seq[GameUiPanel]
    footer*: array[5, GameUiPanel]

  SpectatorScoreLayout* = object
    panel*, header*, body*, nameHeader*: GameUiPanel
    metricHeaders*: array[3, GameUiPanel]
    contentHeight*, maxScroll*: float32

  SpectatorScoreRow* = object
    panel*, name*, marker*: GameUiPanel
    metrics*: array[3, GameUiPanel]

proc showPlaybackControls*(replayMode: bool, playerSlot: int32,
    participant = 0'u32, seats: openArray[Seat] = []): bool =
  ## Recorded replays always have transport. A live human or any owned
  ## network seat (including bots) is a controller, not a watch client.
  if replayMode: return true
  if playerSlot > 0: return false
  if participant != 0:
    for seat in seats:
      if seat.owner == participant: return false
  true

proc resourcePanel*(layout: GameUiLayout): GameUiPanel =
  ## Anchors the resource ribbon just left of the top-right minimap.
  result = layout.panel(GameUiRegion.TopRight, PanelResources)
  result.origin.x -= PanelMinimap.x + 48

proc spectatorScoreLayout*(layout: GameUiLayout,
    playerCount: int): SpectatorScoreLayout =
  ## Fits the full spectator roster between neighboring HUD panels.
  if playerCount <= 0:
    return
  let
    area = layout.gameAreaSize
    resources = layout.resourcePanel()
    minimap = layout.panel(GameUiRegion.TopRight, PanelMinimap)
    selection = layout.panel(GameUiRegion.BottomLeft, PanelSelection)
    left = layout.margin
    gap = 8.0'f
    topWidth = resources.origin.x - left - gap
  var
    top = layout.margin
    width = min(SpectatorScoreWidth, topWidth)
  if width < 300:
    top = max(top, resources.origin.y + resources.size.y + gap)
    width = min(SpectatorScoreWidth, minimap.origin.x - left - gap)
  width = min(width, area.x - left - layout.margin)
  let
    availableHeight = min(selection.origin.y - gap,
      area.y - layout.margin) - top
    fixedHeight = SpectatorScorePadding * 2 + SpectatorScoreHeaderHeight
  if width <= SpectatorScorePadding * 2 or
      availableHeight < fixedHeight + SpectatorScoreRowHeight:
    return
  result.contentHeight = playerCount.float32 * SpectatorScoreRowHeight
  result.panel = GameUiPanel(origin: vec2(left, top),
    size: vec2(width, min(availableHeight,
      fixedHeight + result.contentHeight)))
  result.header = GameUiPanel(
    origin: result.panel.origin + vec2(SpectatorScorePadding),
    size: vec2(width - SpectatorScorePadding * 2,
      SpectatorScoreHeaderHeight))
  result.body = GameUiPanel(
    origin: result.header.origin + vec2(0, SpectatorScoreHeaderHeight),
    size: vec2(result.header.size.x, result.panel.size.y - fixedHeight))
  result.maxScroll = max(0, result.contentHeight - result.body.size.y)
  let
    metricWidth = min(66.0'f, result.header.size.x * 0.18'f)
    identityWidth = result.header.size.x - metricWidth * 3
  result.nameHeader = GameUiPanel(origin: result.header.origin,
    size: vec2(identityWidth, SpectatorScoreHeaderHeight))
  for index in 0 ..< result.metricHeaders.len:
    result.metricHeaders[index] = GameUiPanel(
      origin: result.header.origin +
        vec2(identityWidth + index.float32 * metricWidth, 0),
      size: vec2(metricWidth, SpectatorScoreHeaderHeight))

proc spectatorScoreRow*(layout: SpectatorScoreLayout, index: int,
    scroll = 0.0'f): SpectatorScoreRow =
  ## Aligns one roster row with the shared headers at a clamped scroll offset.
  if index < 0 or layout.body.size.y <= 0 or
      index.float32 * SpectatorScoreRowHeight >= layout.contentHeight:
    return
  result.panel = GameUiPanel(
    origin: layout.body.origin + vec2(0,
      index.float32 * SpectatorScoreRowHeight -
        clamp(scroll, 0.0'f, layout.maxScroll)),
    size: vec2(layout.body.size.x, SpectatorScoreRowHeight))
  result.marker = GameUiPanel(origin: result.panel.origin + vec2(0, 6),
    size: vec2(16))
  result.name = GameUiPanel(origin: result.panel.origin + vec2(22, 0),
    size: vec2(max(0, layout.nameHeader.size.x - 26),
      SpectatorScoreRowHeight))
  for column in 0 ..< result.metrics.len:
    result.metrics[column] = GameUiPanel(
      origin: vec2(layout.metricHeaders[column].origin.x,
        result.panel.origin.y),
      size: vec2(layout.metricHeaders[column].size.x,
        SpectatorScoreRowHeight))

proc resourcePanels*(panel: GameUiPanel): array[3, GameUiPanel] =
  ## Places three equal resource cells across the top ribbon.
  var row = panel.stack(LeftToRight, vec2(12, 14))
  for cell in result.mitems:
    cell = row.take(vec2(130, 28), 9)

proc minimapPanels*(panel: GameUiPanel): MinimapPanels =
  ## Stacks the map above the clock and previous/next view controls.
  var rows = panel.stack(TopToBottom, vec2(13, 12))
  result.map = rows.take(vec2(256), 6)
  var footer = rows.takeRow(32).stack(LeftToRight)
  result.sun = footer.take(vec2(32), 15)
  result.clock = footer.take(vec2(80, 32))
  var buttons = footer.takeRest().stack(RightToLeft)
  for i in countdown(result.views.high, 0):
    result.views[i] = buttons.take(vec2(32), 11)

proc fitMinimap*(panel: GameUiPanel, width, height: int32): GameUiPanel =
  ## Fits a wide battlefield in the standard map well without stretching it.
  result = panel
  result.size.y *= height.float32 / width.float32
  result.origin.y += (panel.size.y - result.size.y) / 2

proc diplomacyButtonPanel*(layout: GameUiLayout): GameUiPanel =
  ## Anchors the diplomacy shortcut just below the minimap's right edge.
  let minimap = layout.panel(GameUiRegion.TopRight, PanelMinimap)
  result.size = vec2(48)
  result.origin = minimap.origin + vec2(minimap.size.x - result.size.x,
    minimap.size.y + 8)

proc buildCommandPanel*(layout: GameUiLayout,
    controlGroups = false): GameUiPanel =
  ## Leaves room at the right edge for saved control-group buttons.
  result = layout.panel(GameUiRegion.BottomRight, PanelBuild)
  if controlGroups:
    result.origin.x = max(0, result.origin.x - ControlGroupColumnWidth)

proc controlGroupPanels*(layout: GameUiLayout,
    count: int): seq[GameUiPanel] =
  ## Stacks saved groups upward, fitting below diplomacy at custom scales.
  let count = clamp(count, 0, MaxControlGroupButtons)
  if count == 0:
    return
  let
    bottom = max(0, layout.gameAreaSize.y - layout.margin)
    diplomacy = layout.diplomacyButtonPanel()
    top = min(bottom, diplomacy.origin.y + diplomacy.size.y + 8)
    available = bottom - top
    gap = min(4.0'f, available / (count.float32 * 2))
    height = min(ControlGroupButtonSize,
      max(0, (available - (count - 1).float32 * gap) / count.float32))
    width = min(ControlGroupButtonSize,
      max(0, layout.size.x - layout.margin * 2))
    right = max(0, layout.size.x - layout.margin - width)
  for index in 0 ..< count:
    result.add GameUiPanel(
      origin: vec2(right, bottom - height - index.float32 * (height + gap)),
      size: vec2(width, height)
    )

proc selectionPanels*(panel: GameUiPanel, workerCargo = false): SelectionPanels =
  ## Separates the main selection column from the three-by-three unit grid.
  var columns = panel.stack(LeftToRight, vec2(14))
  var portrait = columns.takeColumn(136, 12).stack(TopToBottom)
  result.portrait = portrait.takeRow(136, 9)
  portrait.indent = 4
  result.hp = portrait.take(vec2(128, 23), 3)
  result.name = portrait.take(vec2(128, 22))
  result.details = columns.takeRest()
  if workerCargo:
    var rows = result.details.stack(TopToBottom)
    result.cargo = rows.takeRow(52, 5)
    stackGrid(rows.takeRest(), vec2(44), 3, vec2(10, 4), result.units)
  else:
    stackGrid(result.details, vec2(56), 3, vec2(10, 8), result.units)

proc buildPanels*(panel: GameUiPanel, count = 16,
    reserveFooter = false): BuildPanels =
  ## Places regular commands above a fixed bottom row when needed.
  const
    CardSize = 64.0'f
    CardGap = 10.0'f
    FooterGap = 5.0'f
    CompactColumns = 6
    CompactGap = 8.0'f
  var rows = panel.stack(TopToBottom, vec2(20, 12))
  result.contents = rows.takeRest()
  let footer = GameUiPanel(
    origin: result.contents.origin + vec2(0, result.contents.size.y - CardSize),
    size: vec2(result.contents.size.x, CardSize))
  let footerWidth = min(CardSize,
    (footer.size.x - (result.footer.len - 1).float32 * FooterGap) / result.footer.len.float32)
  stackGrid(footer, vec2(footerWidth, CardSize), result.footer.len, vec2(FooterGap),
    result.footer)
  if reserveFooter:
    result.contents.size.y -= CardSize + CardGap
  let regularSlots = if reserveFooter: 12 else: 16
  if count <= regularSlots:
    result.slots.setLen(regularSlots)
    stackGrid(result.contents, vec2(CardSize), 4, vec2(CardGap), result.slots)
  else:
    result.slots.setLen(count)
    let
      rowCount = (count + CompactColumns - 1) div CompactColumns
      width = (result.contents.size.x - (CompactColumns - 1) * CompactGap) /
        CompactColumns
      height = (result.contents.size.y - (rowCount - 1).float32 * CompactGap) /
        rowCount.float32
      side = max(1'f32, min(width, height))
    stackGrid(result.contents, vec2(side), CompactColumns, vec2(CompactGap),
      result.slots)
