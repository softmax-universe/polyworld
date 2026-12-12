## Live players receive identities, never hidden economy or combat statistics.
import
  chroma,
  polyworld/[metrics, stats],
  networkfixtures, ../[game, sim, ui]

proc startMatch() =
  ## Creates identifiable opposing teams with a real metrics backing store.
  var config = defaultConfig(4)
  config.maxTicks = 0
  config.playerSlot = 1
  config.teamCount = 2
  config.diplomacySettings.teams = @[0'i32, 1, 0, 1]
  config.mapSettings = MapSettings(layout: RandomLayout, size: 90,
    expansions: 0)
  for slot in 0 ..< config.playerCount:
    config.players[slot].name = "Commander " & $slot
  initializeLocalMatch(config, ["", "", "", ""])
  hudNetwork = nil
  hudResultsNetwork = nil
  resetMatchStats()

proc alterPrivateStatistics(amount: int64) =
  ## Changes hidden totals and telemetry without changing public identities.
  run.world.players[1].goldGathered = amount
  run.world.players[1].woodGathered = amount * 2
  run.world.players[1].unitsLost = amount.int32
  run.world.players[1].gold = amount.int32
  run.world.players[1].wood = amount.int32
  for metric in MetricKind:
    run.world.stats.values[1][metric] = amount
    run.metrics.set(1, metric, amount)
  var historyRow: MetricRow
  for metric in MetricKind:
    historyRow.values[metric] = amount
  historyRow.hasCpu = true
  historyRow.hasApm = true
  historyRow.instructions = amount
  historyRow.budget = amount * 2
  historyRow.commands = amount
  run.history.frames.add MetricFrame(tick: run.world.tick,
    rows: @[historyRow, historyRow, historyRow, historyRow])

proc requireRosterOnly() =
  ## Verifies that all restricted adapters omit private data and statistics UI.
  doAssert not fullStatsVisible()
  let
    table = currentStats()
    presentation = currentStatsOptions()
  doAssert presentation.rosterOnly
  doAssert presentation.scores.len == 0
  doAssert presentation.statusText.len == 0
  doAssert presentation.headline.len == 0
  doAssert presentation.headlineSuffix.len == 0
  doAssert presentation.footerHeight == 0
  for row in table.rows:
    doAssert row.metrics == MetricRow()

block liveRosterHasNoPrivateValuesOrRanking:
  startMatch()
  let colors = [rgbx(220, 30, 20, 255), rgbx(20, 90, 220, 255),
    rgbx(20, 200, 70, 255), rgbx(180, 30, 200, 255)]
  requireRosterOnly()
  let initial = currentStats(colors)
  doAssert initial.rows.len == 4
  for slot, row in initial.rows:
    doAssert row.slot == slot
    doAssert row.name == "Commander " & $slot
    doAssert row.portrait.len > 0
    doAssert row.portraitTint == colors[slot]
    doAssert row.team == slot mod 2
    doAssert row.subtitle.len > 0
    doAssert row.selected == (slot == 0)
  alterPrivateStatistics(900000)
  let sampleCount = run.history.frames.len
  let changed = currentStats(colors)
  doAssert changed == initial,
    "Private totals must not change a live player's roster data"
  doAssert run.history.frames.len == sampleCount,
    "A restricted roster must not sample private statistics"
  var state: StatsState
  var presentation = currentStatsOptions()
  presentation.scores = @[1'i64, 999999, 444444, 222222]
  let shown = state.displayedTable(changed, options = presentation)
  let expectedSlots = [0, 2, 1, 3]
  for slot, row in shown.rows:
    doAssert row.slot == expectedSlots[slot],
      "Roster order must use public teams and seats, never hidden rankings"
    doAssert row.metrics == MetricRow()
echo "PASS live rosters preserve identities and omit all statistics and ranking"

block historyAndIndividualEliminationDoNotUnlockStatistics:
  run.historyPlayback = true
  requireRosterOnly()
  run.historyPlayback = false
  run.world.players[0].defeated = true
  requireRosterOnly()
  run.world.players[0].surrendered = true
  requireRosterOnly()
  run.world.players[0].defeated = false
  run.world.players[0].surrendered = false
echo "PASS live rewinding and individual elimination keep statistics private"

block authorizedViewsRetainFullStatistics:
  options.playerSlot = 0
  doAssert fullStatsVisible()
  doAssert not currentStatsOptions().rosterOnly
  doAssert currentStatsOptions().scores.len == 4
  let spectator = currentStats()
  doAssert spectator.rows[1].metrics.values[GoldMetric] == 900000
  doAssert spectator.rows[1].metrics.values[DamageMetric] == 900000
  options.playerSlot = 1
  run.replayMode = true
  doAssert fullStatsVisible()
  doAssert not currentStatsOptions().rosterOnly
  doAssert currentStats().rows[1].metrics.values[GoldMetric] == 900000
  run.replayMode = false
  run.world.over = true
  run.world.winner = 0
  doAssert fullStatsVisible()
  doAssert not currentStatsOptions().rosterOnly
  doAssert currentStats().rows[1].metrics.values[DamageMetric] == 900000
  run.world.over = false
  run.maximumTicks = 100
  run.world.tick = 100
  doAssert fullStatsVisible(), "A reached time limit must expose final results"
  run.maximumTicks = 0
  hudNetwork = NetworkMatch(client: RoomClient(
    snapshot: RoomMessage(phase: rooms.Ended)))
  doAssert fullStatsVisible(), "An authoritative relay end exposes results"
  hudNetwork.client.snapshot.phase = rooms.Desynced
  doAssert fullStatsVisible(), "Interrupted games expose their final results"
  hudNetwork = nil
  run.world.tick = 0
  requireRosterOnly()
echo "PASS spectators, file replays, and globally ended games retain statistics"

block cachedResultsCannotLeakOnRoleChange:
  options.playerSlot = 0
  run.world.over = true
  let privateTable = currentStats()
  var state = StatsState(toggled: true, showingResults: true,
    automaticFinal: true)
  discard state.displayedTable(privateTable, options = currentStatsOptions())
  run.world.over = false
  options.playerSlot = 1
  let
    current = currentStats()
    shown = state.displayedTable(current, options = currentStatsOptions())
  doAssert not shown.complete
  doAssert shown.rows.len == current.rows.len
  let expectedSlots = [0, 2, 1, 3]
  for slot, row in shown.rows:
    doAssert row.slot == expectedSlots[slot]
    doAssert row.name == current.rows[row.slot].name
    doAssert row.metrics == MetricRow(),
      "A cached full table must not survive a switch to a playing role"
echo "PASS cached full results are hidden when returning to a playing role"

block authoritativeHumanSeatOverridesStaleSpectatorOptions:
  let network = newFixture(2)
  network.begin()
  run = network.sessions[0].game
  hudNetwork = network.sessions[0]
  options.playerSlot = 0
  doAssert hudNetwork.humanPlayerFor(hudNetwork.client.participant) == 0
  requireRosterOnly()
  # The authoritative applied roster, not a speculative lobby snapshot, wins.
  hudNetwork.client.snapshot.seats = @[]
  requireRosterOnly()
  options.playerSlot = 1
  requireRosterOnly()
  # An actual observer owns no human seat in the applied roster.
  options.playerSlot = 0
  let participant = hudNetwork.client.participant
  hudNetwork.client.participant = participant + 1000
  doAssert hudNetwork.humanPlayerFor(hudNetwork.client.participant) == -1
  doAssert fullStatsVisible()
  doAssert not currentStatsOptions().rosterOnly
  hudNetwork.client.participant = participant
  hudNetwork.client.snapshot.phase = rooms.Ended
  doAssert fullStatsVisible()
  hudNetwork = nil
  hudResultsNetwork = nil
  run = nil
  options.playerSlot = 0
echo "PASS applied multiplayer ownership prevents stale spectator access"
