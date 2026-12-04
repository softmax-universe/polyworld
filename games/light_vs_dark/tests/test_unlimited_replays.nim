## Unlimited matches retain bounded replay files and finite recorded playback.
import
  polyworld/tapes,
  ../[bots, content, controls, game, multiplayer, presets, replays, sim]

proc rejects(data: ReplayData) =
  ## Requires malformed or mismatched replay data to fail validation.
  var rejected = false
  try:
    data.validate()
  except ReplayError:
    rejected = true
  doAssert rejected

block genericValidationRequiresOptIn:
  var config = GameConfig(maxTicks: 0, players: unnamedPlayers(2))
  var rejected = false
  try:
    config.validateConfig(2)
  except ReplayError:
    rejected = true
  doAssert rejected, "Other games retain positive-duration validation"
  config.validateConfig(2, allowUnlimited = true)
  config.maxTicks = -1
  rejected = false
  try:
    config.validateConfig(2, allowUnlimited = true)
  except ReplayError:
    rejected = true
  doAssert rejected, "Unlimited is zero, never a negative duration"
echo "PASS unlimited replay configuration requires explicit game opt-in"

block commandsAndMessagesBeyondFiniteCeilings:
  let
    late = MaxMatchTicks + TickRate.uint32
    setup = Setup(mapSeed: DefaultSeed, tickRate: TickRate.uint16,
      gridTiles: DefaultMapSize.uint16, decisionTicks: DecisionTicks.uint16,
      maximumTicks: 0, mapHash: 1, contentHash: contentHash(),
      players: @[
        ReplayPlayerSetup(id: 0, startX: 10, startY: 10),
        ReplayPlayerSetup(id: 1, startX: 60, startY: 60)])
    recorder = initReplayRecorder(setup)
  for tick in 1'u32 .. late:
    recorder.recordHash(tick.uint64)
  for action in [
      ReplayAction(kind: ActionMove, tick: late, playerId: 0,
        entityId: FirstUnitId, first: 20, second: 20),
      ReplayAction(kind: ActionChat, tick: late, playerId: 0,
        target: -2, text: "Still playing"),
      ReplayAction(kind: ActionPing, tick: late, playerId: 0,
        first: 20, second: 20, third: 1)]:
    action.validateAction(setup)
    recorder.record(action)
  let decoded = decodeReplay(encodeReplay(recorder.data))
  doAssert decoded.config.maxTicks == 0
  doAssert decoded.header.setup.maximumTicks == 0
  doAssert decoded.hashes == recorder.data.hashes
  doAssert decoded.actions == recorder.data.actions
  doAssert decoded.hashes.len > DefaultDurationTicks
  doAssert decoded.hashes.len > MaxMatchTicks.int
  var invalid = decoded
  invalid.actions[^1].tick += 1
  invalid.rejects()
  invalid = decoded
  invalid.header.setup.maximumTicks = DefaultDurationTicks.uint32
  invalid.config.maxTicks = DefaultDurationTicks
  invalid.rejects()
  invalid = decoded
  invalid.header.setup.maximumTicks = MaxMatchTicks + 1
  invalid.config.maxTicks = int32(MaxMatchTicks + 1)
  invalid.rejects()
echo "PASS unlimited command, chat, ping and hash tapes exceed finite limits"

block realRecordingHasFinitePlayback:
  let previous = run
  defer:
    run = previous
    clearPlayerCommands()
  var config = defaultConfig(2)
  config.maxTicks = 0
  config.mapSettings = MapSettings(layout: RandomLayout, size: 90,
    expansions: 0)
  run = newLocalMatch(config, ["", ""])
  let live = run
  for tick in 1 .. 12:
    if tick == 3:
      let unit = run.world.units[0]
      queueHoldPosition(unit.owner, unit.id, true)
      doAssert run.sendChat(0, -2, "Unlimited game") > 0
    advanceGame()
    doAssert not run.world.over
  let
    data = decodeReplay(encodeReplay(recordingData()))
    finalHash = run.stateHash()
  doAssert data.config.maxTicks == 0 and data.hashes.len == 12
  initializeReplayMatch(data)
  doAssert run.replayMode and run.historyPlayback
  doAssert run.world.maximumTicks == 0
  doAssert run.maximumTicks == 12
  while run.world.tick < run.maximumTicks and not run.world.over:
    advanceGame()
  doAssert run.world.tick == 12 and not run.world.over
  doAssert run.stateHash() == finalHash
  doAssert run.hashCheck.mismatches == 0
  doAssert run.recorder == nil
  doAssert live.world.tick == 12
echo "PASS saved unlimited games replay exactly their recorded tick count"
