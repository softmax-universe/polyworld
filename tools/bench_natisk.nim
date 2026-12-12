## Head-to-head BASIC policy comparison: 20 games, 10 per starting side.
## The duration is always 40 minutes; there is no shorter fallback.
## nim r -d:headless tools/bench_natisk.nim CANDIDATE.bas OPPONENT.bas [RESULT.json]
import
  std/[json, os, strutils],
  crunchy,
  ../games/light_vs_dark/[bots, content, diplomacies, maps, replays, sim]

const MatchTicks = 40 * 60 * TickRate

proc digest(source: string): string =
  for value in sha256(source): result.add value.toHex(2).toLowerAscii()

proc main() =
  if paramCount() notin 2 .. 3:
    quit("Usage: bench_natisk CANDIDATE.bas OPPONENT.bas [RESULT.json]", 1)
  let
    candidate = readFile(paramStr(1))
    opponent = readFile(paramStr(2))
    output = if paramCount() == 3: paramStr(3)
      else: currentSourcePath().parentDir.parentDir / "tmp" / "natisk40" / "results.json"
    teams = @[0'i32, 1]
  var
    games = newJArray()
    wins, losses, draws: int
  for index in 0 ..< 20:
    let
      seed = (20261210 + index div 2).int32
      seat = index mod 2
      settings = DiplomacySettings(teams: teams)
      map = generateMap(seed, 2, MapSettings(layout: NvnLayout), teams)
      game = newGame(map, MatchTicks, settings)
    var sources = newSeq[string](2)
    sources[seat] = candidate
    sources[1 - seat] = opponent
    game.loadBots(sources)
    var peakHalls: int
    while not game.world.over and game.world.tick < MatchTicks:
      game.world.tickWorld(proc(w: World) = game.runBotDecisions())
      for brain in game.brains:
        doAssert not brain.failed, brain.lastError
      # A surrender can transfer the opponent's bases after the game is won.
      # Measure organic base growth before that terminal handover.
      if game.world.over: break
      var halls: int
      for building in game.world.buildings:
        if building.owner == seat and building.state == BuildingComplete and
            building.kind == TownHallBuilding:
          inc halls
      peakHalls = max(peakHalls, halls)
    let outcome =
      if game.world.winner < 0: "draw"
      elif game.world.diplomacy.teamFor(game.world.winner) ==
          game.world.diplomacy.teamFor(seat.int32): "win"
      else: "loss"
    case outcome
    of "win": inc wins
    of "loss": inc losses
    else: inc draws
    games.add(%*{"seed":seed,"candidateSeat":seat,"result":outcome,
      "ticks":game.world.tick,"maximumTicks":MatchTicks,"peakCompletedHalls":peakHalls})
    echo "game ", index + 1, "/20: ", outcome
  let report = %*{
    "candidate":paramStr(1),"opponent":paramStr(2),
    "candidateSha256":digest(candidate),"opponentSha256":digest(opponent),
    "durationMinutes":40,"maximumTicks":MatchTicks,"gameplayVersion":ReplayGameVersion,
    "contentHash": $contentHash(),
    "format":"true two-player battle map, one bot per side; no dummy seats or surrender inheritance",
    "gamesPerPair":20,"gamesPerSide":10,"wins":wins,"losses":losses,"draws":draws,
    "winPercent":wins * 5,"games":games}
  createDir(output.parentDir)
  writeFile(output, pretty(report) & "\n")
  echo wins, "W ", losses, "L ", draws, "D; saved ", output

main()
