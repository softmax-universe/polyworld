import ../[content, maps, replays, matchtiming, matchnotices, sim]

proc fixture(limit: int32): Game =
  result = Game(world: World(phase: Playing))
  result.replayData.config.maxTicks = limit

block configuredCutoff:
  let game = fixture(ticks(367))
  doAssert game.remainingMatchText() == "6:07"
  game.world.tick = ticks(7) + 1
  doAssert game.remainingMatchText() == "6:00", "Round partial seconds up"
  game.world.tick = ticks(367)
  doAssert game.remainingMatchText() == "0:00"
  game.world.tick += ticks(1)
  doAssert game.remainingMatchText() == "0:00"
  game.world.tick = 0
  game.world.gameOver = true
  doAssert game.remainingMatchText() == "0:00"
echo "PASS configured cutoff, minute formatting, partial seconds and game-over clamp"

block preparationAndReplayCutoff:
  let game = fixture(ticks(367))
  game.world.drafting = true
  doAssert game.remainingMatchText() == "6:37"
  game.world.tick = ticks(17)
  game.world.preparationTicks = ticks(17)
  doAssert game.remainingMatchText() == "6:20"
  game.world.tick = PreparationTicks
  game.world.preparationTicks = PreparationTicks
  doAssert game.remainingMatchText() == "6:07"
  game.replayMode = true
  doAssert game.remainingMatchText() == "6:07", "Short recording is not the configured cutoff"

echo "PASS prep/replay cutoff semantics (local notice coverage: test_match_notice_network)"

block unlimitedBattle:
  let game = fixture(0)
  doAssert not game.finished()
  doAssert game.durationTicks() == 0
  doAssert game.remainingMatchText() == "0:00"
  game.world.tick = ticks(1200)
  doAssert not game.finished()
  doAssert game.remainingMatchText() == "20:00"
  game.world.tick = ticks(5400)
  doAssert not game.finished()
  doAssert game.remainingMatchText() == "90:00"
  game.world.drafting = true
  game.world.draftTicks = ticks(90)
  game.world.preparationTicks = PreparationTicks
  game.world.tick += game.world.draftTicks + PreparationTicks
  doAssert game.remainingMatchText() == "90:00"
  game.world.gameOver = true
  doAssert game.finished()

echo "PASS unlimited battle survives 20/90 minutes and finishes on victory"

block realUnlimitedPipeline:
  let game = newGame(generateMap(54), 1000000, 10, false, ReplayData(), drafting = false)
  let w = game.world
  w.spawnTimerTicks = 1000000
  w.heroTurnTicks = 1000000
  doAssert game.config.maxTicks == 0
  for at in [ticks(1200), ticks(5400)]:
    w.tick = at - 1
    game.tickWorld(nil)
    doAssert not game.finished()
    doAssert game.matchNoticeTick() == 0
    when defined(replayEvents):
      for event in w.events: doAssert event.kind != MatchEnded
  w.forts[BlueTeam.ord].hp = 0
  game.tickWorld(nil)
  doAssert game.finished() and w.winner == RedTeam and not w.draw
  doAssert w.outcome() == $RedTeam
  when defined(replayEvents):
    var found = false
    for event in w.events:
      if event.kind == MatchEnded:
        doAssert event.cause == GodDestroyed
        found = true
    doAssert found

echo "PASS real unlimited ticks, absence of timeout notices/events, and ancient victory"
