import polyworld/[recordings, tapes]
import replays as cac, sim as cacSim

proc verifyCac*(bytes: string): VerifiedReplay =
  let
    data = cac.decodeReplay(bytes)
    setup = data.header.setup
  requireRecording(data.config.seed == setup.seed and data.config.maxTicks == setup.maximumTicks.int,
    "CaC configuration disagrees with its native setup.")
  requireRecording(cac.encodeReplay(data) == bytes, "Non-canonical CaC replay bytes.")
  var
    game = cac.newGame(setup)
    cursor = data.initReplayCursor()
    action: cac.ReplayAction
    tick = 0'u32
    hashes: ReplayHashCheck
  let initial = game.stateHash()
  while data.takeReplayAction(cursor, tick, action):
    requireRecording(action.playerId == game.actingPlayer(), "CaC action belongs to another seat.")
    requireRecording(game.applyAction(action), "CaC rejected a recorded action.")
    tick = action.tick
    data.hashes.checkReplayHash(tick, game.stateHash(), hashes)
  hashes.requireReplayComplete(tick, data.hashes.len)
  requireRecording(cursor.actionIndex == data.actions.len, "CaC left actions unconsumed.")
  result = VerifiedReplay(
    appId: "cards-and-casters", shortName: "cac",
    gameVersion: data.header.gameVersion, tapeVersion: data.header.formatVersion,
    seed: setup.seed, maxTicks: setup.maximumTicks,
    seatCount: setup.classes.len, totalTicks: data.hashes.len,
    initialHash: initial, finalHash: game.stateHash(),
    finished: game.gameOver or (setup.maximumTicks > 0 and tick == setup.maximumTicks),
    timedOut: not game.gameOver and setup.maximumTicks > 0 and tick == setup.maximumTicks)
  if game.gameOver and game.winner >= 0: result.winners.add game.winner
  for item in data.actions:
    result.actions.add RecordedAction(tick: item.tick, seat: item.playerId, kind: item.kind)
