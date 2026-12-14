import gameviews
import
  std/[algorithm, os],
  chroma, pixie, silky, vmath, windy,
  actioncam, chrome, gameuis, inputs, metrics, screenshots, renderer

const
  StatsWidth* = 1440.0'f
  RosterWidth* = 560.0'f
  StatsRowHeight* = 64.0'f
  StatsHeaderHeight* = 40.0'f
  StatsBandHeight* = 32.0'f
  StatsKillsHeight* = 56.0'f
  StatsPadding* = 16.0'f
  GoldColor = rgbx(235, 196, 95, 255)
  WoodColor = rgbx(196, 168, 120, 255)
  BlueColor = rgbx(76, 154, 239, 255)
  RedColor = rgbx(232, 93, 96, 255)
  PurpleColor = rgbx(192, 124, 234, 255)
  MutedColor = rgbx(151, 159, 176, 255)

type
  StatsKind* = enum
    GotaStats, RtsStats, AdventureStats
  StatsRow* = object
    slot*: int
    name*, subtitle*, portrait*, outcome*: string
    portraitTint*: ColorRGBX
      ## An unset alpha keeps the default portrait coloring.
    team*: int
    selected*, fallen*: bool
    metrics*: MetricRow
  StatsTable* = object
    kind*: StatsKind
    rows*: seq[StatsRow]
    tick*: int32
    complete*: bool
    winner*: int
    kills*: array[2, int]
  StatsState* = object
    toggled*: bool
    scroll*: float32
    completed: bool
    showingResults*: bool
    automatic*, automaticFinal*: bool
    finalTable: StatsTable
    interactions: Interactor
  StatsOptions* = object
    ## Opt-in presentation; defaults preserve all existing game layouts.
    headline*, headlineSuffix*, statusText*: string
    individualPlayers*: bool
    rosterOnly*: bool
      ## Shows public identities in stable order without metrics or history.
    useHudScale*: bool
    suppressHeldTab*: bool
      ## The game consumed the held Tab press for another action.
    scores*: seq[int64] ## Optional game-owned Score values indexed by stable slot.
    footerHeight*: float32
      ## Optional game-owned actions below the scrollable statistics rows.
  StatsLayout* = object
    panel*, headline*, kills*, status*, header*, body*, footer*: GameUiPanel
    contentHeight*, maxScroll*: float32
  StatsColumnKind = enum
    MetricColumn, ScoreColumn, WoodColumn, PopColumn, UnitsColumn
  StatsColumn = object
    label: string
    kind: StatsColumnKind
    metric: MetricKind
    width: float32
    spark: bool

var
  sparkSamples: seq[SparkSample]
  sparkScratch: seq[Vec2]

proc visible*(state: StatsState, tabHeld: bool): bool =
  ## Combines held-key visibility with the independent button toggle.
  tabHeld or state.toggled or state.automatic

proc toggle*(state: var StatsState) =
  ## Toggles persistent visibility without modifying held-key visibility.
  state.toggled = not state.toggled
  state.showingResults = false

proc sync*(state: var StatsState, complete: bool) =
  ## Opens results once on completion without changing playback.
  if complete and not state.completed:
    state.toggled = true
    state.showingResults = true
  state.completed = complete

proc syncDirector*(state: var StatsState, cam: ActionCam,
    current: StatsTable, tabHeld: bool) =
  ## Keeps automatic coverage separate from held Tab and manual toggles.
  if current.complete:
    state.finalTable = current
  cam.manualPanel = state.toggled or tabHeld
  state.automatic = cam.enabled and
    (cam.director.overview or cam.director.finalResults)
  state.automaticFinal = cam.enabled and cam.director.finalResults
  state.showingResults = false

proc displayedValue*(row: MetricRow, kind: StatsKind,
    metric: MetricKind): int64 =
  ## Combines Adventure gold for values, charts, scales, and rankings.
  result = row.values[metric]
  if kind == AdventureStats and metric == GoldMetric:
    result += row.values[BankedMetric]

proc sortRows(table: var StatsTable, options = StatsOptions()) =
  ## Ranks by gold, preserving Gota factions and breaking ties by seat.
  let kind = table.kind
  table.rows.sort(proc(first, second: StatsRow): int =
    ## Keeps blue before red in Gota, then compares gold and stable seats.
    if options.rosterOnly:
      result = cmp(first.team, second.team)
      if result == 0: result = cmp(first.slot, second.slot)
      if result == 0: result = cmp(first.name, second.name)
      return
    if options.scores.len > 0:
      result = cmp(options.scores[second.slot], options.scores[first.slot])
      if result == 0: result = cmp(first.slot, second.slot)
      if result == 0: result = cmp(first.name, second.name)
      return
    if kind == GotaStats and first.team != second.team:
      return cmp(second.team, first.team)
    result = cmp(
      second.metrics.displayedValue(kind, GoldMetric),
      first.metrics.displayedValue(kind, GoldMetric)
    )
    if result == 0:
      result = cmp(first.slot, second.slot)
  )

proc displayedTable*(state: var StatsState, current: StatsTable,
    transportInput = false, options = StatsOptions()): StatsTable =
  ## Keeps results readable during automatic looping until playback is used.
  if options.rosterOnly:
    state.finalTable = StatsTable()
    state.showingResults = false
    state.automaticFinal = false
    result = StatsTable(kind: current.kind, tick: current.tick, winner: -1)
    for row in current.rows:
      result.rows.add StatsRow(slot: row.slot, name: row.name,
        subtitle: row.subtitle, portrait: row.portrait,
        portraitTint: row.portraitTint, team: row.team, selected: row.selected)
    result.sortRows(options)
    return
  if current.complete:
    state.finalTable = current
  if not state.toggled or transportInput:
    state.showingResults = false
  if (state.showingResults or state.automaticFinal) and
      state.finalTable.complete:
    result = state.finalTable
  else:
    result = current
  result.sortRows(options)

proc tabHeld*(window: Window): bool =
  ## Reads temporary visibility directly from current focused input.
  window.focused and window.buttonDown[KeyTab]

proc columns(kind: StatsKind, compact = false, showScore = false): seq[StatsColumn] =
  ## Selects explicit per-game columns for the shared renderer.
  if compact and showScore:
    if kind == RtsStats:
      return @[
        StatsColumn(label: "SCORE", kind: ScoreColumn, width: 13),
        StatsColumn(label: "GOLD", metric: GoldMetric, width: 14),
        StatsColumn(label: "WOOD", kind: WoodColumn, width: 14),
        StatsColumn(label: "POP", kind: PopColumn, width: 12),
        StatsColumn(label: "UNITS", kind: UnitsColumn, width: 10),
        StatsColumn(label: "KILLS", metric: KillsMetric, width: 10)
      ]
    return @[
      StatsColumn(label: "SCORE", kind: ScoreColumn, width: 18),
      StatsColumn(label: "GOLD", metric: GoldMetric, width: 25),
      StatsColumn(label: "KILLS", metric: KillsMetric, width: 13)
    ]
  if compact:
    if kind == RtsStats:
      return @[
        StatsColumn(label: "GOLD", metric: GoldMetric, width: 16),
        StatsColumn(label: "WOOD", kind: WoodColumn, width: 16),
        StatsColumn(label: "POP", kind: PopColumn, width: 14),
        StatsColumn(label: "UNITS", kind: UnitsColumn, width: 11),
        StatsColumn(label: "KILLS", metric: KillsMetric, width: 11)
      ]
    return @[
      StatsColumn(label: "GOLD", metric: GoldMetric, width: 22),
      StatsColumn(label: "DAMAGE", metric: DamageMetric, width: 22),
      StatsColumn(label: "KILLS", metric: KillsMetric, width: 12)
    ]
  case kind
  of GotaStats:
    result = @[
      StatsColumn(label: "LVL", metric: LevelMetric, width: 5),
      StatsColumn(label: "GOLD EARNED", metric: GoldMetric, width: 20,
        spark: true),
      StatsColumn(label: "KILLS", metric: KillsMetric, width: 17,
        spark: true),
      StatsColumn(label: "DEATHS", metric: LossesMetric, width: 7),
      StatsColumn(label: "ASSISTS", metric: AssistsMetric, width: 8),
      StatsColumn(label: "CPU%", metric: CpuMetric, width: 12),
      StatsColumn(label: "APM", metric: ApmMetric, width: 8)
    ]
  of RtsStats:
    result = @[
      StatsColumn(label: "GOLD", metric: GoldMetric, width: 15,
        spark: true),
      StatsColumn(label: "WOOD", kind: WoodColumn, width: 15,
        spark: true),
      StatsColumn(label: "POP", kind: PopColumn, width: 7),
      StatsColumn(label: "UNITS", kind: UnitsColumn, width: 6),
      StatsColumn(label: "ARMY", metric: ArmyMetric, width: 15,
        spark: true),
      StatsColumn(label: "KILLS", metric: KillsMetric, width: 6),
      StatsColumn(label: "LOSSES", metric: LossesMetric, width: 6),
      StatsColumn(label: "CPU%", metric: CpuMetric, width: 7),
      StatsColumn(label: "APM", metric: ApmMetric, width: 6)
    ]
  of AdventureStats:
    result = @[
      StatsColumn(label: "GOLD", metric: GoldMetric, width: 23,
        spark: true),
      StatsColumn(label: "DAMAGE", metric: DamageMetric, width: 22,
        spark: true),
      StatsColumn(label: "HEALING", metric: HealingMetric, width: 9),
      StatsColumn(label: "KILLS", metric: KillsMetric, width: 6),
      StatsColumn(label: "CPU%", metric: CpuMetric, width: 10),
      StatsColumn(label: "APM", metric: ApmMetric, width: 8)
    ]

  if showScore:
    if kind == RtsStats:
      result[0].width -= 2
      result[1].width -= 2
      result[4].width -= 2
      result[5].width -= 0.5
      result[7].width -= 1
      result[8].width -= 0.5
      result.insert(StatsColumn(label: "SCORE", kind: ScoreColumn, width: 7), 0)
    else:
      result[0].width -= 5
      result[1].width -= 4
      result.insert(StatsColumn(label: "SCORE", kind: ScoreColumn, width: 9), 0)

proc statsLayout*(layout: GameUiLayout, table: StatsTable,
    options = StatsOptions()): StatsLayout =
  ## Fits a centered table to its roster above the existing transport.
  var bands = 0
  if table.kind != AdventureStats and not options.individualPlayers:
    var previous = -1
    for row in table.rows:
      if row.team != previous:
        inc bands
        previous = row.team
  let
    area = layout.gameAreaSize
    headline = if options.headline.len > 0: StatsKillsHeight else: 0.0'f
    killsHeight =
      if table.kind == GotaStats and not options.rosterOnly: StatsKillsHeight
      else: 0.0'f
    statusHeight = if options.statusText.len > 0: StatsHeaderHeight else: 0.0'f
    topHeight = headline + killsHeight + statusHeight
    requestedFooter =
      if options.rosterOnly: 0.0'f else: max(options.footerHeight, 0.0'f)
    content = table.rows.len.float32 * StatsRowHeight +
      bands.float32 * StatsBandHeight
    height = min(content + StatsHeaderHeight + topHeight + requestedFooter +
      StatsPadding * 2,
      max(area.y - layout.margin * 2, 0))
    width = min(if options.rosterOnly: RosterWidth else: StatsWidth,
      max(area.x - layout.margin * 2, 0))
    footerHeight = min(requestedFooter,
      max(height - StatsPadding * 2 - topHeight - StatsHeaderHeight, 0))
  result.panel = layout.panel(GameUiRegion.Center, vec2(width, height))
  result.headline = GameUiPanel(
    origin: result.panel.origin + vec2(StatsPadding),
    size: vec2(max(width - StatsPadding * 2, 0), headline)
  )
  result.kills = GameUiPanel(
    origin: result.headline.origin + vec2(0, headline),
    size: vec2(result.headline.size.x, killsHeight)
  )
  result.status = GameUiPanel(
    origin: result.kills.origin + vec2(0, killsHeight),
    size: vec2(max(width - StatsPadding * 2, 0), statusHeight)
  )
  result.header = GameUiPanel(
    origin: result.status.origin + vec2(0, statusHeight),
    size: vec2(max(width - StatsPadding * 2, 0), StatsHeaderHeight)
  )
  result.body = GameUiPanel(
    origin: result.header.origin + vec2(0, StatsHeaderHeight),
    size: vec2(result.header.size.x,
      max(height - StatsPadding * 2 - topHeight - StatsHeaderHeight -
        footerHeight, 0))
  )
  result.footer = GameUiPanel(
    origin: result.body.origin + vec2(0, result.body.size.y),
    size: vec2(result.body.size.x, footerHeight)
  )
  result.contentHeight = content
  result.maxScroll = max(content - result.body.size.y, 0)

proc statsScale*(hudScale: float32, options = StatsOptions()): float32 =
  ## Games can follow the HUD scale or keep the default readability floor.
  if options.useHudScale: hudScale else: max(hudScale, 0.75'f)

proc statsViewport*(layout: GameUiLayout, hudScale: float32,
    options = StatsOptions()): GameUiLayout =
  ## Preserves physical panel placement at the chosen statistics scale.
  let ratio = hudScale / statsScale(hudScale, options)
  initGameUiLayout(layout.size * ratio, layout.transportHeight * ratio,
    layout.margin * ratio)

proc mouseOverStats*(state: StatsState, window: Window,
    layout: GameUiLayout, table: StatsTable, mouse: Vec2,
    options = StatsOptions()): bool =
  ## Blocks underlying input only within the visible statistics window.
  let
    scale = window.viewSize.x.float32 / max(layout.size.x, 1)
    viewport = statsViewport(layout, scale, options)
  state.visible(not options.suppressHeldTab and window.tabHeld) and
    statsLayout(viewport, table, options).panel.contains(
      mouse * scale / statsScale(scale, options))

proc statsColor(kind: StatsKind, team: int): ColorRGBX =
  ## Selects familiar faction accents for bands and trends.
  case kind
  of GotaStats:
    if team == 1: BlueColor else: RedColor
  of RtsStats:
    if team == 0: BlueColor else: PurpleColor
  of AdventureStats:
    PurpleColor

proc metricText(value: int64, percent = false): string =
  ## Formats integer totals with the existing HUD number helper.
  result.addAmount(int(value))
  if percent:
    result.add '%'

proc fittedStatsHeadline*(sk: Silky, options: StatsOptions, width: float32): string =
  ## Fit the identity while retaining the game-provided result suffix.
  let suffixWidth = sk.getTextSize("H1", options.headlineSuffix).x
  sk.fittedLabel(options.headline, max(width - suffixWidth, 0), "H1") &
    options.headlineSuffix

proc drawStats*(sk: Silky, window: Window, layout: GameUiLayout,
    state: var StatsState, current: StatsTable, history: MetricHistory,
    options = StatsOptions(),
    drawFooter: proc(panel: GameUiPanel) {.closure.} = nil) =
  ## Draws the overlay after the normal world, HUD, and transport pass.
  if captureActive() and existsEnv("SHOW_STATS"):
    state.toggled = true
  let table = state.displayedTable(
    current,
    window.buttonPressed[KeySpace] or
      (window.mousePressed(MouseLeft) and
        layout.transportPanel.contains(sk.mousePos)),
    options
  )
  if not state.visible(not options.suppressHeldTab and window.tabHeld):
    return
  let
    slots = statsLayout(layout, table, options)
    specs =
      if options.rosterOnly: newSeq[StatsColumn]()
      else: columns(table.kind, layout.size.x < 1000, options.scores.len > 0)
    innerWidth = slots.header.size.x
  state.scroll = clamp(state.scroll, 0, slots.maxScroll)
  if slots.panel.contains(sk.mousePos):
    state.scroll = clamp(state.scroll - window.scrollDelta.y * 48,
      0, slots.maxScroll)
  sk.drawPanel(slots.panel)
  if options.headline.len > 0:
    sk.drawLabel(sk.fittedStatsHeadline(options, slots.headline.size.x),
      slots.headline.origin, slots.headline.size, GoldColor, "H1", CenterAlign)
  if options.statusText.len > 0:
    sk.drawLabel(sk.fittedLabel(options.statusText, slots.status.size.x),
      slots.status.origin, slots.status.size, GoldColor, align = CenterAlign)
  if table.kind == GotaStats and not options.rosterOnly:
    let center = slots.kills.origin + vec2(slots.kills.size.x / 2, 0)
    sk.drawLabel($table.kills[1], center - vec2(132, 0), vec2(88, 48),
      BlueColor, "H1", align = RightAlign)
    sk.drawLabel("KILLS", center - vec2(42, 0), vec2(84, 48),
      align = CenterAlign)
    sk.drawLabel($table.kills[0], center + vec2(44, 0), vec2(88, 48),
      RedColor, "H1")
  var identityWidth = 100.0'f
  for spec in specs:
    identityWidth -= spec.width
  identityWidth *= innerWidth / 100
  sk.drawLabel("PLAYERS", slots.header.origin + vec2(8, 0),
    vec2(identityWidth - 8, StatsHeaderHeight))
  var x = slots.header.origin.x + identityWidth
  for spec in specs:
    let width = spec.width * innerWidth / 100
    sk.drawLabel(spec.label, vec2(x + 6, slots.header.origin.y),
      vec2(width - 12, StatsHeaderHeight), align = CenterAlign)
    x += width
  var
    maxima: MetricValues
    woodMax = 0'i64
  for row in table.rows:
    for spec in specs:
      if spec.kind == WoodColumn:
        woodMax = max(woodMax, row.metrics.wood)
      elif spec.kind == MetricColumn:
        maxima[spec.metric] = max(
          maxima[spec.metric],
          row.metrics.displayedValue(table.kind, spec.metric)
        )
  let lastFrame = if options.rosterOnly: -1 else: history.frameIndex(table.tick)
  for i in 0 .. lastFrame:
    for row in history.frames[i].rows:
      for spec in specs:
        if spec.kind == WoodColumn:
          woodMax = max(woodMax, row.wood)
        elif spec.kind == MetricColumn:
          maxima[spec.metric] = max(
            maxima[spec.metric],
            row.displayedValue(table.kind, spec.metric)
          )
  sk.pushClipRect(rect(slots.body.origin, slots.body.size))
  var
    y = slots.body.origin.y - state.scroll
    previousTeam = -1
  for row in table.rows:
    let color =
      if options.individualPlayers and row.portraitTint.a > 0: row.portraitTint
      else: statsColor(table.kind, row.team)
    if not options.individualPlayers and table.kind != AdventureStats and row.team != previousTeam:
      let name =
        case table.kind
        of GotaStats:
          if row.team == 1: "BLUE TEAM" else: "RED TEAM"
        of RtsStats:
          if row.team == 0: "LIGHT" else: "DARK"
        of AdventureStats: ""
      sk.drawRect(vec2(slots.body.origin.x, y),
        vec2(innerWidth, StatsBandHeight), rgbx(32, 35, 47, 255))
      sk.drawLabel(name, vec2(slots.body.origin.x + 8, y),
        vec2(320, StatsBandHeight), color)
      if table.complete:
        let outcome =
          if table.winner < 0: "DRAW"
          elif table.winner == row.team: "VICTORY"
          else: "DEFEAT"
        sk.drawLabel(outcome, vec2(slots.body.origin.x + innerWidth / 2, y),
          vec2(innerWidth / 2 - 8, StatsBandHeight), color)
      y += StatsBandHeight
      previousTeam = row.team
    let rowPanel = GameUiPanel(origin: vec2(slots.body.origin.x, y),
      size: vec2(innerWidth, StatsRowHeight))
    y += StatsRowHeight
    if rowPanel.origin.y + rowPanel.size.y <= slots.body.origin.y or
      rowPanel.origin.y >= slots.body.origin.y + slots.body.size.y:
        continue
    if row.selected:
      sk.drawRect(rowPanel.origin, rowPanel.size, rgbx(32, 61, 88, 230))
      sk.drawRect(rowPanel.origin, vec2(3, StatsRowHeight),
        if options.individualPlayers: color else: BlueColor)
    sk.drawRect(rowPanel.origin + vec2(0, StatsRowHeight - 1),
      vec2(innerWidth, 1), rgbx(66, 64, 65, 255))
    let
      portrait = GameUiPanel(origin: rowPanel.origin,
        size: vec2(StatsRowHeight))
      tint =
        if row.fallen: rgbx(135, 135, 145, 255)
        elif row.portraitTint.a > 0: row.portraitTint
        else: rgbx(255, 255, 255, 255)
      textX = rowPanel.origin.x + StatsRowHeight + 10
      textWidth = max(identityWidth - StatsRowHeight - 18, 0)
    sk.drawWellImage(portrait, row.portrait, tint, selected = row.selected,
      iconSize = 64)
    sk.drawLabel(sk.fittedLabel(row.name, textWidth),
      vec2(textX, rowPanel.origin.y + 3), vec2(textWidth, 29))
    sk.drawLabel(row.subtitle &
      (if row.selected: "  YOU" else: "") &
      (if row.outcome.len > 0: "  " & row.outcome else: ""),
      vec2(textX, rowPanel.origin.y + 32), vec2(textWidth, 24), MutedColor)
    x = rowPanel.origin.x + identityWidth
    for spec in specs:
      let
        width = spec.width * innerWidth / 100
        cell = GameUiPanel(origin: vec2(x + 8, rowPanel.origin.y + 8),
          size: vec2(width - 16, StatsRowHeight - 16))
        value = case spec.kind
          of ScoreColumn: options.scores[row.slot]
          of WoodColumn: row.metrics.wood
          of PopColumn: row.metrics.foodUsed
          of UnitsColumn: row.metrics.unitCount
          of MetricColumn: row.metrics.displayedValue(table.kind, spec.metric)
      x += width
      if spec.kind == MetricColumn and spec.metric == CpuMetric:
        sk.drawLabel(if row.metrics.hasCpu: metricText(value, true) else: "-",
          cell.origin, vec2(cell.size.x, 24), align = CenterAlign)
        if row.metrics.hasCpu:
          let fill =
            if value >= 95: RedColor
            elif value >= 80: GoldColor
            else: BlueColor
          sk.drawBar(cell.origin + vec2(4, 30), vec2(cell.size.x - 8, 12),
            min(value, 100).float32, 100, fill)
      elif spec.spark:
        let
          numberWidth = min(72.0'f, cell.size.x * 0.45'f)
          graph = GameUiPanel(
            origin: cell.origin + vec2(0, 5),
            size: vec2(cell.size.x - numberWidth - 8, cell.size.y - 10)
          )
        sparkSamples.setLen(0)
        for i in 0 .. lastFrame:
          if row.slot < history.frames[i].rows.len:
            let sampleValue =
              if spec.kind == WoodColumn: history.frames[i].rows[row.slot].wood
              else:
                history.frames[i].rows[row.slot].displayedValue(
                  table.kind,
                  spec.metric
                )
            sparkSamples.add SparkSample(
              tick: history.frames[i].tick,
              value: sampleValue
            )
        if sparkSamples.len == 0 or sparkSamples[^1].tick < table.tick:
          sparkSamples.add SparkSample(tick: table.tick, value: value)
        let
          sparkMax = if spec.kind == WoodColumn: woodMax else: maxima[spec.metric]
          sparkColor =
            if spec.kind == WoodColumn: WoodColor
            elif spec.metric == GoldMetric: GoldColor
            else: color
          labelColor =
            if spec.kind == WoodColumn: WoodColor
            elif spec.metric == GoldMetric: GoldColor
            else: LabelColor
        sk.drawSparkline(graph, sparkSamples, 0, max(table.tick, 1),
          0, max(sparkMax, 1), sparkColor,
          sparkScratch, if spec.kind == MetricColumn and spec.metric == KillsMetric: Stepped else: Linear)
        sk.drawLabel(
          metricText(value),
          cell.origin + vec2(graph.size.x + 8, 0),
          vec2(numberWidth, cell.size.y),
          labelColor
        )
      elif spec.kind == PopColumn:
        let text = $row.metrics.foodUsed & " / " & $row.metrics.foodCap
        sk.drawLabel(text, cell.origin, cell.size, align = CenterAlign)
      else:
        let text =
          if spec.kind == MetricColumn and spec.metric == ApmMetric and not row.metrics.hasApm: "-"
          else: metricText(value)
        sk.drawLabel(text, cell.origin, cell.size, align = CenterAlign)
  sk.popClipRect()
  if slots.maxScroll > 0 and slots.body.size.y > 0:
    let
      height = min(slots.body.size.y,
        max(20.0'f, slots.body.size.y * slots.body.size.y / slots.contentHeight))
      offset = state.scroll / slots.maxScroll * (slots.body.size.y - height)
    sk.drawRect(slots.body.origin + vec2(innerWidth - 4, offset),
      vec2(3, height), MutedColor)
  if drawFooter != nil and slots.footer.size.y > 0:
    drawFooter(slots.footer)

proc drawStatsOverlay*(sk: Silky, window: Window, layout: GameUiLayout,
    state: var StatsState, current: StatsTable, history: MetricHistory,
    options = StatsOptions(),
    drawFooter: proc(panel: GameUiPanel) {.closure.} = nil) =
  ## Draws the readable overlay in its own pass after the ordinary HUD.
  if captureActive() and existsEnv("SHOW_STATS"):
    state.toggled = true
  if not state.visible(not options.suppressHeldTab and window.tabHeld):
    state.interactions.resetInteractions()
    return
  let
    scale = sk.uiScale
    mouse = sk.mousePos
  # The HUD has its own UI pass; retain this overlay's previous hit regions.
  swap(sk.interactor, state.interactions)
  defer:
    swap(sk.interactor, state.interactions)
    sk.uiScale = scale
    sk.mousePos = mouse
  sk.uiScale = statsScale(scale, options)
  if options.useHudScale:
    sk.beginPixelUi(window)
  else:
    sk.beginGameUi(window, window.size)
  sk.drawStats(window, statsViewport(layout, scale, options), state, current, history,
    options, drawFooter)
  sk.finishUi()
