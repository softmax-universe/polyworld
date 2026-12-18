## Light vs Dark match setup, command line, and the headless runner.
##
## Owns the one live world and decides where each tick's commands come from:
## BASIC overlords in a live match, or recorded commands when replaying.
## Everything else about a tick is identical between the two,
## which is what makes a replay reproduce its match exactly.

import
  std/[os, strformat, strutils, times],
  polyworld/[cli, controllers, metrics, profiles, tapes, timings],
  content,
  maps as mapgen,
  sim,
  controls,
  presets, multiplayer,
  replays

when not defined(embedViewer):
  import bots

when defined(cogent) or defined(agentServer):
  import localagents

export sim.cloneWorldWithoutMap, sim.restoreWorldKeepingMap, sim.hasStrippedVisionCaches

when defined(coworld):
  import jsony, polyworld/coworld

  type HostedMapOptions = object
    mapLayout: string = "spoke"
    mapSize: int32 = DefaultMapSize
    expansions: int32 = 2
    minDistance: int32 = DefaultSpawnDistance
    diplomacyMode: bool = false
    teams: seq[int32]
    warGraceSeconds: int32 = 10
    diplomacyOfferSeconds: int32 = 60
    botCommandDelayTicks: int32 = BotCommandDelayTicks

  proc renameHook(value: var HostedMapOptions, fieldName: var string) =
    ## Accepts the hosted contract's snake case map parameters.
    fieldName = fieldName.replace("_", "").toLowerAscii()
    case fieldName
    of "maplayout": fieldName = "mapLayout"
    of "mapsize": fieldName = "mapSize"
    of "mindistance": fieldName = "minDistance"
    of "diplomacymode": fieldName = "diplomacyMode"
    of "wargraceseconds": fieldName = "warGraceSeconds"
    of "diplomacyofferseconds": fieldName = "diplomacyOfferSeconds"
    of "botcommanddelayticks", "commanddelayticks":
      fieldName = "botCommandDelayTicks"
    else: discard

  proc hostedMapSettings(diplomacy: var DiplomacySettings,
      commandDelay: var int32): MapSettings =
    ## Reads hosted map settings without changing the shared game config.
    var options: HostedMapOptions
    try:
      let bytes = readLocal(getEnv("COGAME_CONFIG_URI"))
      options = bytes.fromJson(HostedMapOptions)
    except JsonError, ValueError:
      raise newException(LvdError,
        "Invalid LvD map configuration: " & getCurrentExceptionMsg())
    case options.mapLayout.toLowerAscii()
    of "spoke", "spokes": result.layout = SpokeLayout
    of "random": result.layout = RandomLayout
    of "battle", "battle map", "nvn": result.layout = NvnLayout
    of "island", "ring", "ring map": result.layout = CoastalIslandLayout
    of "chokepoint", "choke": result.layout = CompactChokepointLayout
    of "gold-rush", "goldrush", "gold rush": result.layout = WaterGoldRushLayout
    of "meadow": result.layout = CompactMeadowLayout
    else:
      raise newException(LvdError,
        "map_layout must be spoke, random, battle, island, chokepoint, gold-rush, or meadow.")
    result.size = options.mapSize
    result.expansions = options.expansions
    result.minDistance = options.minDistance
    diplomacy = DiplomacySettings(
      enabled: options.diplomacyMode,
      teams: options.teams,
      neutralStart: options.diplomacyMode,
      warGraceSeconds: options.warGraceSeconds,
      offerSeconds: options.diplomacyOfferSeconds
    )
    diplomacy.validate()
    if options.botCommandDelayTicks notin 0'i32 .. MaxBotCommandDelayTicks:
      raise newException(LvdError,
        "bot_command_delay_ticks must be between 0 and " & $MaxBotCommandDelayTicks)
    commandDelay = options.botCommandDelayTicks

const SupportedFlags =
  when defined(headless):
    AllCommonFlags - GraphicalFlags - {NameFlag, ServerFlag, RoomFlag}
  else:
    AllCommonFlags - {HeadlessTickRateFlag, LlmModeFlag}

var playerNameOverride*: string

proc usage() =
  ## Prints the command-line and compile-time configuration surface.
  echo "Light vs Dark"
  echo commonUsageFor(SupportedFlags)
  echo """
Bots fill the roster in order around the optional human slot.
The default match lasts 20 minutes and uses seed 2026.

  --map-layout MODE  battle, island, chokepoint, gold-rush, meadow, spoke, or random.
  --map-size N     Baseline map side for two players (default 90 tiles).
  --expansions N   Nearby expansions per player in spoke and random maps (default 2).
  --min-distance N Minimum spawn separation in tiles (default 45).
  --diplomacy      Enable negotiated diplomacy instead of fixed solo teams.
  --war-grace-seconds N  War warning; alliance withdrawal takes 2N (default 10).
  --diplomacy-offer-seconds N  Peace/alliance offer lifetime (default 60).
  --view MODE      Spectator fog: all or player number (light/dark aliases).
  --help           Show this message.

Compile with -d:headless for a command-line match.
Compile with -d:emscripten for the web backend.
Screenshots work in ordinary graphical builds."""

var
  diplomacySettings* = DiplomacySettings()
  mapSettings* = MapSettings()
  botCommandDelayTicks* = BotCommandDelayTicks
  options* = GameOptions(seed: DefaultSeed, maximumTicks: DefaultDurationTicks,
    seconds: DefaultMinutes * 60, speed: 1)
  run*: Game
  optionsInitialized = false

proc parseGameOptions*(
  settings: var MapSettings, diplomacy: var DiplomacySettings,
  arguments = commandLineParams(), battleMapInMenu = false
): GameOptions =
  ## Reads the command line into a validated match description.
  result = GameOptions(
    seconds: DefaultMinutes * 60,
    maximumTicks: DefaultDurationTicks,
    seed: DefaultSeed,
    speed: 1
  )
  var
    index = 0
    layoutSpecified = false
  while index < arguments.len:
    let argument = arguments[index]
    if result.takeCommonFlag(arguments, index, argument):
      discard
    else:
      case argument
      of "--war-grace-seconds":
        diplomacy.warGraceSeconds = parsePositiveInt32(
          arguments.argumentValue(index, argument), argument
        )
      of "--diplomacy":
        diplomacy.enabled = true
        diplomacy.neutralStart = true
      of "--diplomacy-offer-seconds":
        diplomacy.offerSeconds = parsePositiveInt32(
          arguments.argumentValue(index, argument), argument
        )
      of "--map-layout":
        layoutSpecified = true
        case arguments.argumentValue(index, argument).toLowerAscii
        of "spoke", "spokes": settings.layout = SpokeLayout
        of "random": settings.layout = RandomLayout
        of "battle", "battle map", "nvn": settings.layout = NvnLayout
        of "island", "ring", "ring map": settings.layout = CoastalIslandLayout
        of "chokepoint", "choke": settings.layout = CompactChokepointLayout
        of "gold-rush", "goldrush", "gold rush": settings.layout = WaterGoldRushLayout
        of "meadow": settings.layout = CompactMeadowLayout
        else:
          fail("--map-layout must be spoke, random, battle, island, chokepoint, gold-rush, or meadow")
      of "--map-size":
        settings.size = parsePositiveInt32(
          arguments.argumentValue(index, argument), argument
        )
      of "--expansions":
        settings.expansions = parseInt32(
          arguments.argumentValue(index, argument), argument
        )
      of "--min-distance":
        settings.minDistance = parsePositiveInt32(
          arguments.argumentValue(index, argument), argument
        )
      of "--bot-command-delay-ticks", "--command-delay-ticks":
        let parsed = parseInt32(arguments.argumentValue(index, argument), argument)
        if parsed notin 0'i32 .. MaxBotCommandDelayTicks:
          fail(argument & " must be between 0 and " & $MaxBotCommandDelayTicks)
        botCommandDelayTicks = parsed
      of "--view":
        let view = arguments.argumentValue(index, "--view").toLowerAscii
        case view
        of "all": result.viewMode = 0
        of "light": result.viewMode = 1
        of "dark": result.viewMode = 2
        else:
          result.viewMode = parsePositiveInt32(view, "--view")
      of "--help", "-h":
        usage()
        quit(0)
      else:
        fail("unknown argument: " & argument)
    inc index
  result.rejectUnsupportedFlags(SupportedFlags)
  result.resolveGamePaths()
  let count = result.botGroups.botCount + int(result.playerSlot > 0)
  result.validateGameOptions(count, "supply at least one --bot or --player")
  if battleMapInMenu and count == 0 and result.replayPath.len == 0 and not layoutSpecified and
      not diplomacy.enabled:
    settings.layout = NvnLayout
  if result.serverUrl.len > 0 or result.roomCode.len > 0:
    when defined(headless):
      fail("--server and --room require the graphical client")
    else:
      if count > 0 or result.replayPath.len > 0:
        fail("--server and --room use lobby seats; select players and bots in the lobby")
  if result.replayPath.len == 0 and count > 0:
    settings.validate(count)
    diplomacy.validate()
    if result.viewMode > count:
      fail("--view names a player outside the roster")

proc initializeOptions*() =
  ## Menu startup parses options without constructing terrain or policy VMs.
  if optionsInitialized:
    return
  when defined(coworld):
    mapSettings = hostedMapSettings(diplomacySettings, botCommandDelayTicks)
    options = coworldOptions(0, tickLimit = 40 * 60 * TickRate)
  else:
    when defined(headless):
      options = parseGameOptions(mapSettings, diplomacySettings)
    else:
      options = parseGameOptions(mapSettings, diplomacySettings, battleMapInMenu = true)
    playerNameOverride = options.playerName
    if options.verbose:
      echo "LvD launch: ", options.botGroups.botCount, " bots, human slot ",
        options.playerSlot, ", seed ", options.seed, ", ",
        options.maximumTicks, " ticks"
  optionsInitialized = true

proc initializeReplayMatch*(replayData: ReplayData) =
  ## Rebuilds a read-only match from a recorded timeline without a disk round trip.
  clearPlayerCommands()
  startGameProfile()
  var gameMap: MapData
  profileBlock "map":
    gameMap = generateMap(
      replayData.config.seed,
      replayData.header.setup.players.len,
      replayData.header.setup.mapSettings,
      replayData.header.setup.diplomacySettings.teams
    )
  gameMap.validateMap()
  let setup = replayData.header.setup
  if int32(setup.gridTiles) != gameMap.side:
    raise newException(
      ReplayError, "Replay map size does not match its setup."
    )
  for i, player in setup.players:
    if tile2(player.startX, player.startY) != gameMap.hallOrigin[i]:
      raise newException(ReplayError, "Replay spawn does not match its map.")
  if setup.mapHash != gameMap.hash:
    raise newException(ReplayError,
      "this replay was recorded on a different map generator")
  if replayData.header.setup.contentHash != contentHash():
    raise newException(ReplayError,
      "this replay was recorded against different game tuning")
  if options.viewMode > gameMap.hallOrigin.len:
    fail("--view names a player outside the replay roster")
  run = newGame(gameMap, replayData.config.maxTicks, setup.diplomacySettings)
  run.maximumTicks = int32(replayData.hashes.len)
  run.replayMode = true
  run.replayData = replayData
  run.replayPlayer = initReplayPlayer(replayData)
  run.replayPlayer.syncCursor(0)
  run.historyPlayback = true

proc initializeMatch*(savedPlayerName = "") =
  ## CLI and replay worlds are allocated only when explicitly requested.
  if run != nil:
    return
  initializeOptions()
  clearPlayerCommands()
  let count = options.botGroups.botCount + int(options.playerSlot > 0)
  options.validateGameOptions(count, "supply at least one --bot or --player")
  if options.replayPath.len == 0:
    mapSettings.validate(count)
  startGameProfile()
  var
    mapSeed = options.seed
    maximumTicks = options.maximumTicks
  if options.replayPath.len > 0:
    var replayData: ReplayData
    profileBlock "replay":
      replayData = loadReplay(options.replayPath)
    initializeReplayMatch(replayData)
  else:
    let playerCount = options.botGroups.botCount + int(options.playerSlot > 0)
    var gameMap: MapData
    profileBlock "map":
      gameMap = generateMap(mapSeed, playerCount, mapSettings, diplomacySettings.teams)
    gameMap.validateMap()
    run = newGame(gameMap, maximumTicks, diplomacySettings, botCommandDelayTicks)
    let
      kinds = controllerKinds(playerCount, options.playerSlot)
      expanded = options.botGroups.expandBotSources(kinds)
    when not defined(embedViewer):
      loadBots(run, expanded)
    else:
      discard expanded
    var players: seq[ReplayPlayerSetup]
    for i, origin in gameMap.hallOrigin:
      players.add ReplayPlayerSetup(
        id: int32(i), startX: int32(origin.x), startY: int32(origin.y)
      )
    let config =
      when defined(coworld):
        coworld.config
      else:
        localGameConfig(options, playerCount, savedPlayerName)
    run.recorder = initReplayRecorder(Setup(
      mapSeed: mapSeed,
      tickRate: uint16(TickRate),
      gridTiles: uint16(gameMap.side),
      decisionTicks: uint16(DecisionTicks),
      maximumTicks: uint32(maximumTicks),
      mapHash: gameMap.hash,
      contentHash: contentHash(),
      players: players,
      mapSettings: mapSettings,
      diplomacySettings: (if mapSettings.layout.requiresEqualTeams:
        run.world.diplomacy.settings else: diplomacySettings)
    ), config)
    run.replayPlayer = ReplayPlayer(data: run.recorder.data)

proc initializeLocalMatch*(config: LvdConfig, sources: openArray[string]) =
  ## Menu-selected local policies use exactly the same setup as relay games.
  let fresh = newLocalMatch(config, sources)
  run = fresh
  mapSettings = config.mapSettings
  diplomacySettings = config.diplomacySettings
  botCommandDelayTicks = config.botCommandDelayTicks
  options.seed = config.seed
  options.maximumTicks = config.maxTicks
  options.seconds = config.maxTicks div TickRate
  options.playerSlot = config.playerSlot
  options.replayPath = ""
  optionsInitialized = true

proc decide(w: World) =
  ## Supplies one decision tick's commands from whichever source owns them.
  if run.historyPlayback:
    if run.recorder != nil:
      run.replayPlayer.data = run.recorder.data
    var action: ReplayAction
    while run.replayPlayer.takeActionAt(uint32(w.tick), action):
      if action.kind notin {ActionChat, ActionPing} and
        w.applyReplayAction(action):
          run.metrics.command(int(action.playerId), w.tick)
  else:
    flushPlayerCommands(run)
    when defined(cogent) or defined(agentServer):
      applyLocalOrders(run)
    when not defined(embedViewer):
      runBotDecisions(run)

proc verifyTick*(game: Game) =
  ## Compares one tick against its recorded fingerprint.
  let hashes =
    if game.recorder != nil: game.recorder.data.hashes
    else: game.replayPlayer.data.hashes
  hashes.checkReplayHash(
    uint32(game.world.tick),
    game.stateHash(),
    game.hashCheck
  )

proc advanceGame*(verifyHash = true, recordMetrics = true) =
  ## Advances the live world by one tick and verifies it when replaying.
  if run.historyPlayback and run.world.tick == 0:
    # Tick-zero messages are display records and have no simulation effects.
    if run.recorder != nil:
      run.replayPlayer.data = run.recorder.data
    run.replayPlayer.syncCursor(0)
  run.world.tickWorld(decide)
  if run.historyPlayback:
    if run.world.tick mod DecisionTicks != 0:
      # Messages can arrive between decisions and share the same tape cursor.
      decide(run.world)
    if verifyHash:
      run.verifyTick()
  elif run.recorder != nil:
    run.recorder.recordHash(run.stateHash())
  if recordMetrics:
    run.sampleMetrics(run.world.over or
      (run.maximumTicks > 0 and run.world.tick >= run.maximumTicks))
    run.metrics.finishTick(run.world.tick)

proc recordingData*(): ReplayData =
  ## Captures the full recorded timeline, including ticks after a rewind.
  if run == nil or run.recorder == nil or run.replayMode:
    raise newException(ReplayError, "There is no live match replay to save.")
  if run.world.tick > run.recorder.data.hashes.len:
    raise newException(ReplayError,
      "The recording is missing the latest simulation tick.")
  if run.world.tick == run.recorder.data.hashes.len:
    run.sampleMetrics(true)
  result = run.recorder.data
  result.metrics = run.history.replayMetrics()

proc saveRecording*(path = options.recordPath) =
  ## Saves every recorded tick, keeping the original match setup.
  ## Creates the destination directory before writing the tape.
  if run.recorder == nil or path.len == 0:
    return
  let directory = path.parentDir
  if directory.len > 0:
    createDir(directory)
  saveReplay(path, recordingData())

proc describeResult*(): string =
  ## One line naming the outcome and the score behind it.
  if not run.world.over:
    return "match unfinished"
  if run.world.winner < 0:
    return "draw"
  let winner = int(run.world.winner)
  if not run.world.diplomacy.settings.enabled:
    let team = run.world.diplomacy.teamFor(winner.int32)
    var
      members = 0
      total = 0'i64
    for player in 0 ..< run.world.players.len:
      if run.world.diplomacy.teamFor(player.int32) == team:
        inc members
        total += run.world.score(player.int32)
    if members > 1:
      return "Team " & $(team + 1) & " wins (score " & $total & ")"
  run.config.players[winner].displayName(winner) & " wins (score " &
    $run.world.score(int32(winner)) & ")"

proc runHeadless*() =
  ## Runs fixed simulation ticks with optional pacing and request barriers.
  initializeMatch()
  startGameProfile()
  defer:
    finishGameProfile()
  let started = epochTime()
  var
    pacer = initTickPacer(options.headlessTickRate)
    pollers: seq[RequestPoll]
  when not defined(embedViewer):
    if options.waitForLlm and not run.replayMode:
      for vm in run.brains:
        if vm != nil:
          pollers.add vm.pollRequests
  while ((not run.replayMode and run.maximumTicks == 0) or
      run.world.tick < run.maximumTicks) and
      not run.world.over:
    advanceGame()
    waitForRequests(pollers)
    pacer.pace()
    if profileShouldDump(run.world.tick):
      finishGameProfile()
  let
    elapsed = max(epochTime() - started, 0.000001)
    simulated = run.world.tick.float64 / TickRate.float64

  echo &"seed {run.mapSeed}  ticks {run.world.tick}/{run.maximumTicks}  " &
    &"{simulated:.1f}s simulated in {elapsed:.2f}s " &
    &"({simulated / elapsed:.0f}x real time)"
  for player in 0'i32 ..< int32(run.world.players.len):
    let side = run.config.players[player].displayName(int(player))
    echo &"  {side}  gold {run.world.players[player].gold:>6}  " &
      &"wood {run.world.players[player].wood:>6}  " &
      &"food {run.world.players[player].foodUsed:>3}/" &
      &"{run.world.players[player].foodCap:<3}  " &
      &"units {run.world.unitCount(player):>3}  " &
      &"buildings {run.world.buildingCount(player):>2}  " &
      &"gathered {run.world.players[player].goldGathered + run.world.players[player].woodGathered:>7}"
  when not defined(embedViewer):
    if not run.replayMode:
      for player in 0'i32 ..< int32(run.world.players.len):
        let brain = run.brains[player]
        if brain == nil:
          continue
        if brain.failed:
          when not defined(coworld):
            echo &"         script FAILED: {brain.lastError}"
        else:
          echo &"         {brain.decisions} decisions, last used " &
            &"{brain.lastInstructions} instructions and {brain.lastWork} work"
  echo "  ", describeResult()
  echo &"  {pathSearches} path searches, {pathExpansions} expansions"

  if run.replayMode:
    if not run.replayPlayer.finished:
      echo "error: the replay still had commands left to run"
      quit(1)
    run.hashCheck.requireReplayComplete(
      uint32(run.world.tick),
      run.replayData.hashes.len
    )
    echo "  replay verified: every tick matched its recorded hash"
  else:
    saveRecording()
    if options.recordPath.len > 0:
      echo &"  recorded {run.recorder.data.commandCount()} commands to " &
        options.recordPath
