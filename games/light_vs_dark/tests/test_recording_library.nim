import
  std/[json, os, strutils, tempfiles],
  polyworld/[recordingevidence, recordings, tapes],
  ../[bots, content, controls, game, multiplayer, presets, recordingexports, replaystores,
    replays, sim]

proc testPrivateExport(directory: string, partial: ReplayData) =
  let
    path = directory / "match.replay"
    target = directory / "export"
    request = RecordingRequest(matchId: "test", startedAtMs: 1_800_000_000_000,
      seats: @[RecordingSeat.Human, RecordingSeat.Basic])
  saveReplay(path, partial)
  let id = exportRecording(path, target, request, verifyLvd)
  doAssert verifyRecording(target, verifyLvd) == id
  doAssert readFile(target / "lvd.replay") == readFile(path)
  let
    manifest = readFile(target / "manifest.json")
    events = readFile(target / "events.ndjson")
    summary = parseJson(manifest)["game"]
  doAssert summary["outcome"].getStr() == "truncated"
  doAssert summary["stateHashCoverage"]["verifiedThroughTick"].getInt() == partial.hashes.len
  for projection in [manifest, events]:
    for player in partial.config.players:
      doAssert player.name notin projection
    for action in partial.actions:
      if action.kind == ActionChat:
        doAssert action.text notin projection

  writeFile(target / "events.ndjson", "")
  var rejected = false
  try:
    discard exportRecording(path, target, request, verifyLvd)
  except ReplayError:
    rejected = true
  doAssert rejected, "A retry must detect a conflicting export."
  doAssert readFile(target / "events.ndjson").len == 0

proc testRecordingLibrary() =
  ## Saves a real match and retains its complete actions and metrics on rewind.
  const DataVariable = "WINDY_FILE_STORE_DIR"
  let
    directory = createTempDir("lvd-recording-library-", "")
    hadData = existsEnv(DataVariable)
    previousData = getEnv(DataVariable)
    previousRun = run
  putEnv(DataVariable, directory / "store")
  defer:
    clearPlayerCommands()
    run = previousRun
    if hadData:
      putEnv(DataVariable, previousData)
    else:
      delEnv(DataVariable)
    removeDir(directory)
  const startingPlayers = @[
    PlayerConfig(name: "Commander 雪"), PlayerConfig(name: "Macromackie (Wave13)")]
  var config = defaultConfig(2)
  config.playerSlot = 1
  config.players = startingPlayers
  config.maxTicks = 60
  config.mapSettings = MapSettings(
    layout: RandomLayout, size: 90, expansions: 0
  )
  run = newLocalMatch(config, ["", ""])
  config.players[0].name = "Renamed after launch"
  let
    live = run
    worker = run.world.units[0]
    opening = run.world.clone()
  doAssert run.sendChat(0, -2, "Opening message") > 0
  queueMove(worker.owner, worker.id, worker.tile.x.int32 + 2,
    worker.tile.y.int32)
  while run.world.tick < 20:
    advanceGame()
  let partialPath = directory / "partial.replay"
  saveRecording(partialPath)
  let partial = loadReplay(partialPath)
  doAssert partial.config.players == startingPlayers
  doAssert partial.hashes.len == 20
  doAssert partial.metrics.frames[^1].tick == 20
  doAssert partial.actions.len >= 2

  while run.world.tick < config.maxTicks and not run.world.over:
    if run.world.tick == 30:
      doAssert run.sendChat(1, -2, "Later message") > 0
      queueCancel(worker.owner, worker.id)
    advanceGame()
  doAssert run.world.tick == config.maxTicks
  let
    completed = recordingData()
    liveHash = run.stateHash()
    id = saveStoredReplay(completed)
    loaded = loadStoredReplay(id)
  doAssert completed.hashes.len == config.maxTicks
  doAssert completed.actions[^1].tick > 20
  doAssert loaded.config.players == startingPlayers
  doAssert loaded.actions == completed.actions
  doAssert loaded.hashes == completed.hashes
  doAssert loaded.metrics == completed.metrics
  doAssert loaded.metrics.frames[^1].tick == config.maxTicks
  let entries = listStoredReplays()
  doAssert entries.len == 1
  doAssert entries[0].path == id and entries[0].playable
  doAssert entries[0].ticks == completed.hashes.len

  run = newLocalMatch(config, ["", ""])
  doAssert run.config.players[0].name == "Renamed after launch"
  initializeReplayMatch(loaded)
  let playback = run
  doAssert playback.config.players == startingPlayers
  for tick in 1 .. loaded.hashes.len:
    advanceGame()
  doAssert playback.hashCheck.mismatches == 0
  doAssert playback.replayPlayer.finished
  doAssert playback.stateHash() == liveHash

  # The uploaded copy must reproduce the game without disclosing local text.
  let evidence = encodeEvidence(Recording(mode: "local", started: 1, human: 0,
    runtime: DefaultRuntime, nonce: recordingNonce()),
    completed, 2, true, encodeReplay)
  for text in [startingPlayers[0].name, startingPlayers[1].name,
      "Opening message", "Later message"]:
    doAssert text notin evidence
  doAssert completed.config.players == startingPlayers
  doAssert completed.actions == loaded.actions
  initializeReplayMatch(decodeReplay(evidence[evidence.find('\n') + 1 .. ^1]))
  for tick in 1 .. completed.hashes.len:
    advanceGame()
  doAssert run.hashCheck.mismatches == 0 and run.stateHash() == liveHash
  var rejected = false
  try:
    discard recordingData()
  except ReplayError:
    rejected = true
  doAssert rejected, "Watching a replay must not create a new recording."

  run = live
  run.world.restore(opening)
  run.historyPlayback = true
  let rewound = recordingData()
  doAssert rewound.config.players == startingPlayers
  doAssert rewound.hashes == completed.hashes
  doAssert rewound.actions == completed.actions
  doAssert rewound.metrics == completed.metrics,
    "Saving while rewound must keep original late-match telemetry."
  let rewoundId = saveStoredReplay(rewound)
  doAssert loadStoredReplay(rewoundId).hashes == completed.hashes
  doAssert listStoredReplays().len == 2

  run.world.tick = config.maxTicks + 1
  rejected = false
  try:
    discard saveStoredReplay(recordingData())
  except ReplayError as error:
    rejected = true
    doAssert "missing the latest simulation tick" in error.msg
  doAssert rejected
  doAssert listStoredReplays().len == 2
  run.recorder = nil
  rejected = false
  try:
    discard recordingData()
  except ReplayError:
    rejected = true
  doAssert rejected, "A missing recorder must be reported before saving."
  run = nil
  rejected = false
  try:
    discard recordingData()
  except ReplayError:
    rejected = true
  doAssert rejected, "An absent match must be reported before saving."
  testPrivateExport(directory, partial)

testRecordingLibrary()
echo "LvD match recording, library playback, rewind retention, and errors passed."
