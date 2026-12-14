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
  SpectatorScoreWidth* = 510.0'f
  SpectatorScoreRowHeight* = 28.0'f
  SpectatorScoreHeaderHeight* = 28.0'f
  SpectatorScorePadding* = 12.0'f
  SpectatorScoreScrollbarWidth* = 3.0'f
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

  ProductionQueueLayout* = object
    body*: GameUiPanel
    headers*: array[2, array[3, GameUiPanel]]
    columns*, visibleRows*, maxFirstRow*: int
    count: int
    side, rowPitch, itemGap: float32

  ProductionQueueRow* = object
    producer*: GameUiPanel
    items*: array[5, GameUiPanel] # Active item followed by its waiting queue.

  BuildPanels* = object
    contents*: GameUiPanel
    slots*: seq[GameUiPanel]
    footer*: array[5, GameUiPanel]

  SpectatorScoreColumn* = enum
    ScoreGold, ScoreWood, ScoreFood, ScoreKills, ScoreDeaths

  SpectatorScoreLayout* = object
    panel*, header*, body*, nameHeader*: GameUiPanel
    metricHeaders*: array[SpectatorScoreColumn, GameUiPanel]
    contentHeight*, maxScroll*: float32

  SpectatorScoreRow* = object
    panel*, name*, marker*: GameUiPanel
    metrics*: array[SpectatorScoreColumn, GameUiPanel]

const
  SpectatorMetricWidths: array[SpectatorScoreColumn, float32] = [
    58.0'f, 58.0'f, 76.0'f, 48.0'f, 60.0'f
  ]
  SpectatorMetricsWidth = block:
    var total = 0.0'f
    for width in SpectatorMetricWidths: total += width
    total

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
    gutter = if result.maxScroll > 0: SpectatorScoreScrollbarWidth else: 0.0'f
    contentWidth = max(0.0'f, result.header.size.x - gutter)
    metricsWidth = min(SpectatorMetricsWidth,
      max(0.0'f, min(contentWidth * 0.76'f, contentWidth - 26.0'f)))
    metricScale = metricsWidth / SpectatorMetricsWidth
    identityWidth = contentWidth - metricsWidth
  result.nameHeader = GameUiPanel(origin: result.header.origin,
    size: vec2(identityWidth, SpectatorScoreHeaderHeight))
  var x = result.header.origin.x + identityWidth
  for column in SpectatorScoreColumn:
    let columnWidth = SpectatorMetricWidths[column] * metricScale
    result.metricHeaders[column] = GameUiPanel(
      origin: vec2(x, result.header.origin.y),
      size: vec2(columnWidth, SpectatorScoreHeaderHeight))
    x += columnWidth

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
  for column in SpectatorScoreColumn:
    result.metrics[column] = GameUiPanel(
      origin: vec2(layout.metricHeaders[column].origin.x,
        result.panel.origin.y),
      size: vec2(layout.metricHeaders[column].size.x,
        SpectatorScoreRowHeight))

proc spectatorScoreViewAt*(layout: SpectatorScoreLayout, mouse: Vec2,
    scroll = 0.0'f): int32 =
  ## Rows follow seat order. Return the one-based view, or zero outside the list.
  if not layout.body.contains(mouse): return 0
  let offset = mouse - layout.body.origin
  if layout.maxScroll > 0 and
      offset.x >= layout.body.size.x - SpectatorScoreScrollbarWidth:
    return 0
  let y = offset.y + clamp(scroll, 0.0'f, layout.maxScroll)
  if y < layout.contentHeight:
    result = int32(y / SpectatorScoreRowHeight) + 1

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

proc productionQueueLayout*(panel: GameUiPanel, count: int): ProductionQueueLayout =
  ## Show one producer per row. Larger groups use two side-by-side tables.
  const
    Padding = 12'f32
    HeaderHeight = 24'f32
    ColumnGap = 12'f32
    RowGap = 4'f32
    MinimumRowPitch = 22'f32
  let
    width = panel.size.x - 2 * Padding
    height = panel.size.y - 2 * Padding - HeaderHeight
  if count <= 0 or width < 32 or height <= 0: return
  result.count = count
  result.body = GameUiPanel(origin: panel.origin + vec2(Padding, Padding + HeaderHeight),
    size: vec2(width, height))
  let maxRows = max(1, int((height + RowGap) / MinimumRowPitch))
  result.columns = if count > maxRows and width >= 300: 2 else: 1
  let
    columns = result.columns
    rows = (count - 1) div columns + 1
    visible = min(rows, maxRows)
    tableWidth = (width - (columns - 1).float32 * ColumnGap) / columns.float32
    producerWidth = tableWidth * 0.21'f32
    activeWidth = tableWidth * 0.19'f32
    queuedWidth = tableWidth - producerWidth - activeWidth
  result.visibleRows = min(count, visible * columns)
  result.maxFirstRow = (rows - visible) * columns
  result.itemGap = if columns == 1: 4'f32 else: 2'f32
  result.side = min(44'f32, min((height - (visible - 1).float32 * RowGap) /
    visible.float32, (queuedWidth - 3 * result.itemGap) / 4))
  result.rowPitch = result.side + RowGap
  for column in 0 ..< columns:
    let origin = panel.origin + vec2(Padding + column.float32 * (tableWidth + ColumnGap), Padding)
    var header = GameUiPanel(origin: origin, size: vec2(tableWidth, HeaderHeight)).stack(LeftToRight)
    result.headers[column][0] = header.takeColumn(producerWidth)
    result.headers[column][1] = header.takeColumn(activeWidth)
    result.headers[column][2] = header.takeRest()

proc productionQueueRow*(layout: ProductionQueueLayout, index: int,
    firstRow = 0): ProductionQueueRow =
  ## The scroll offset counts producers; keep paired tables aligned when scrolling.
  if index < 0 or index >= layout.count: return
  let
    first = clamp(firstRow, 0, layout.maxFirstRow) div layout.columns * layout.columns
    visibleIndex = index - first
  if visibleIndex < 0 or visibleIndex >= layout.visibleRows: return
  let
    headers = layout.headers[visibleIndex mod layout.columns]
    y = layout.body.origin.y + (visibleIndex div layout.columns).float32 * layout.rowPitch
    size = vec2(layout.side)
  result.producer = GameUiPanel(origin: vec2(headers[0].origin.x, y), size: size)
  result.items[0] = GameUiPanel(origin: vec2(headers[1].origin.x, y), size: size)
  for i in 1 ..< result.items.len:
    let x = headers[2].origin.x + (i - 1).float32 * (layout.side + layout.itemGap)
    result.items[i] = GameUiPanel(origin: vec2(x, y), size: size)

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
