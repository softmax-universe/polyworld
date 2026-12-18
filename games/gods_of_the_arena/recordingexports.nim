import polyworld/[recordings, tapes]
import maps as gotaMaps, replays as gota, sim as gotaSim

proc verifyGota*(bytes: string): VerifiedReplay =
  let
    data = gota.decodeReplay(bytes)
    setup = data.header.setup
  requireRecording(gota.encodeReplay(data) == bytes, "Non-canonical GotA replay bytes.")
  let
    game = gotaSim.newGame(gotaMaps.generateMap(data.config.seed, data.config.mapPreset),
      data.config.spawnIntervalTicks, 0, true, data)
    initial = gotaSim.stateHash(game)
  game.replayPlayer = gota.initReplayPlayer(data)
  game.historyPlayback = true
  for tick in 0 ..< data.hashes.len:
    if game.finished(): break
    gotaSim.tickWorld(game, nil)
  game.hashCheck.requireReplayComplete(uint32(game.world.tick), data.hashes.len)
  requireRecording(game.replayPlayer.finished, "GotA left actions unconsumed.")
  result = VerifiedReplay(
    appId: "gods-of-the-arena", shortName: "gota",
    gameVersion: data.header.gameVersion, tapeVersion: data.header.formatVersion,
    seed: setup.mapSeed, maxTicks: setup.maximumTicks, tickRate: setup.tickRate,
    tickRateDenominator: setup.tickRateDenominator,
    seatCount: setup.heroes.len, totalTicks: data.hashes.len,
    initialHash: initial, finalHash: gotaSim.stateHash(game), finished: game.finished(),
    timedOut: game.finished() and not game.world.gameOver)
  result.addWinners(gotaSim.scores(game.world))
  for action in data.actions:
    var seat = -1'i32
    if action.kind != gota.ActionSystemNotice:
      for index, hero in setup.heroes:
        if hero.id == action.heroId:
          seat = int32(index)
          break
      requireRecording(seat >= 0, "GotA action has no seat.")
    result.actions.add RecordedAction(tick: action.tick, seat: seat, kind: action.kind)
