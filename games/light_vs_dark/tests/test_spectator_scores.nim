## The corner scoreboard belongs to viewers and never captures player terrain.
import
  chroma, vmath, windy,
  polyworld/[gameuis, metrics],
  networkfixtures, ../[game, sim, ui, layouts]

proc startHumanMatch() =
  ## Starts a real match with a human seat and neutral input presentation state.
  var config = defaultLobbyConfig(4)
  config.playerSlot = 1
  config.mapSettings = MapSettings(layout: RandomLayout, size: 90,
    expansions: 0)
  initializeLocalMatch(config, ["", "", "", ""])
  hudNetwork = nil
  hudResultsNetwork = nil
  resetMatchStats()
  resetHumanCommunication()
  resetHudTooltips()

proc main() =
  ## Checks the same role policy and hit regions used by battlefield input.
  let window = newWindow("LvD spectator scoreboard policy", ivec2(1600, 1000),
    visible = false)
  defer:
    window.close()
    run = nil
    hudNetwork = nil
    hudResultsNetwork = nil
    options.playerSlot = 0
  for count in [4, 8, 64]:
    run = Game(world: World(players: newSeq[sim.Player](count),
      stats: newCombatStats(count), winner: -1))
    run.replayData.config.players = unnamedPlayers(count)
    options.playerSlot = 0
    var colors: seq[ColorRGBX]
    for slot in 0 ..< count:
      run.replayData.config.players[slot].name = "Commander " & $slot
      run.world.stats.values[slot][KillsMetric] = (count - slot).int64
      run.world.players[slot].gold = (1200 + 203 * slot).int32
      run.world.players[slot].wood = (431 + 123 * slot).int32
      run.world.players[slot].foodUsed = (17 + slot mod 8).int32
      run.world.players[slot].foodCap = (30 + slot mod 12).int32
      run.world.players[slot].unitsLost = (slot + 2).int32
      colors.add rgbx((slot + 20).uint8, (slot + 80).uint8,
        (slot + 120).uint8, 255)
    let rows = spectatorScoreRows(colors)
    doAssert rows.len == count, "Every seat must have a scoreboard entry"
    for slot, row in rows:
      doAssert row.player == slot.int32
      doAssert row.name == "P" & $(slot + 1) & ": Commander " & $slot
      doAssert row.color == colors[slot]
      doAssert row.gold == 1200 + 203 * slot
      doAssert row.wood == 431 + 123 * slot
      doAssert row.foodUsed == 17 + slot mod 8
      doAssert row.foodCap == 30 + slot mod 12
      doAssert row.kills == count - slot
      doAssert row.deaths == slot + 2
    let fallbackRows = spectatorScoreRows()
    doAssert fallbackRows.len == count
    for slot, entry in fallbackRows:
      var row = entry
      doAssert row.color.a > 0
      row.color = colors[slot]
      doAssert row == rows[slot]
    options.playerSlot = count.int32
    doAssert spectatorScoreRows(colors).len == 0
    run.replayMode = true
    doAssert spectatorScoreRows(colors) == rows
  echo "PASS spectator and replay rows show exact resources, food, kills and deaths"

  startHumanMatch()
  let corner = vec2(50, 70)
  doAssert not spectatorScoresVisible()
  doAssert not mouseOverUi(window, corner),
    "Hidden scores must not leave a blocked top-left battlefield region"
  let layout = currentLayout(window)
  let first = layout.spectatorScoreLayout(4).spectatorScoreRow(0).name
  let click = first.origin + first.size / 2
  var view = 0'i32
  window.selectSpectatorScore(click, view)
  doAssert view == 0
  for panel in [layout.resourcePanel(),
      layout.panel(GameUiRegion.TopRight, PanelMinimap),
      layout.panel(GameUiRegion.BottomLeft, PanelSelection),
      layout.buildCommandPanel()]:
    doAssert mouseOverUi(window, panel.origin + panel.size / 2),
      "Hiding scores must preserve other HUD input regions"
  run.historyPlayback = true
  doAssert not spectatorScoresVisible()
  doAssert not mouseOverUi(window, corner)
  run.historyPlayback = false
  run.world.players[0].defeated = true
  run.world.players[0].surrendered = true
  doAssert not spectatorScoresVisible()
  doAssert not mouseOverUi(window, corner)
  run.world.over = true
  doAssert not spectatorScoresVisible(),
    "The corner panel stays hidden for a player even when final stats open"
  run.world.over = false
  run.world.players[0].defeated = false
  run.world.players[0].surrendered = false
  echo "PASS players have no corner scores or invisible battlefield obstruction"

  options.playerSlot = 0
  doAssert spectatorScoresVisible()
  doAssert mouseOverUi(window, corner),
    "The visible spectator scoreboard must protect its input region"
  run.replayMode = true
  options.playerSlot = 3
  doAssert spectatorScoresVisible(),
    "Recorded playback is a viewer even with an original human slot"
  doAssert mouseOverUi(window, corner)
  window.selectSpectatorScore(click, view)
  doAssert view == 1
  window.selectSpectatorScore(click, view)
  doAssert view == 0
  run.replayMode = false
  doAssert not spectatorScoresVisible()
  doAssert not mouseOverUi(window, corner)
  echo "PASS spectators and replays display scores regardless of viewed side"

  let network = newFixture(2)
  network.begin()
  run = network.sessions[0].game
  hudNetwork = network.sessions[0]
  options.playerSlot = 0
  resetMatchStats()
  doAssert hudNetwork.humanPlayerFor(hudNetwork.client.participant) == 0
  doAssert not spectatorScoresVisible(),
    "Applied human ownership overrides a stale spectator presentation slot"
  doAssert not mouseOverUi(window, corner)
  window.selectSpectatorScore(click, view)
  doAssert view == 0
  hudNetwork.client.snapshot.seats = @[]
  doAssert not spectatorScoresVisible(),
    "A speculative lobby roster cannot override applied human ownership"
  hudNetwork.client.snapshot.phase = rooms.Ended
  doAssert not spectatorScoresVisible()
  hudNetwork.client.snapshot.phase = rooms.Playing
  let participant = hudNetwork.client.participant
  hudNetwork.client.participant = participant + 1000
  doAssert hudNetwork.humanPlayerFor(hudNetwork.client.participant) == -1
  doAssert spectatorScoresVisible()
  doAssert mouseOverUi(window, corner)
  window.selectSpectatorScore(click, view)
  doAssert view == 1
  hudNetwork.client.participant = participant
  run.replayMode = true
  doAssert spectatorScoresVisible()
  echo "PASS authoritative multiplayer roles control corner-score visibility"

main()
