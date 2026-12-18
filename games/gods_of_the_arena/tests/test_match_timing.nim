import ../[content, matchtiming, sim]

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
