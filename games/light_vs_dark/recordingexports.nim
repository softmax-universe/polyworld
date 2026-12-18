import polyworld/[recordings, tapes]
import game as lvdGame, replays as lvd, sim as lvdSim

proc verifyLvd*(bytes: string): VerifiedReplay =
  let
    data = lvd.decodeReplay(bytes)
    setup = data.header.setup
  requireRecording(lvd.encodeReplay(data) == bytes, "Non-canonical LvD replay bytes.")
  # Use the same map, tuning, between-decision chat cursor, and state checks
  # as headless playback. This runner owns its process, never a live game.
  requireRecording(lvdGame.run == nil, "Cannot export during a live game.")
  defer: lvdGame.run = nil
  lvdGame.initializeReplayMatch(data)
  let
    game = lvdGame.run
    initial = lvdSim.stateHash(game)
  while game.world.tick < data.hashes.len and not game.world.over:
    lvdGame.advanceGame(recordMetrics = false)
  game.hashCheck.requireReplayComplete(uint32(game.world.tick), data.hashes.len)
  requireRecording(game.replayPlayer.finished, "LvD left actions unconsumed.")
  result = VerifiedReplay(
    appId: "light-vs-dark", shortName: "lvd",
    gameVersion: data.header.gameVersion, tapeVersion: data.header.formatVersion,
    seed: setup.mapSeed, maxTicks: setup.maximumTicks, tickRate: setup.tickRate,
    seatCount: setup.players.len, totalTicks: data.hashes.len,
    initialHash: initial, finalHash: lvdSim.stateHash(game), finished: game.world.over)
  result.addWinners(lvdSim.scores(game.world))
  for action in data.actions:
    result.actions.add RecordedAction(tick: action.tick, seat: action.playerId, kind: action.kind)
