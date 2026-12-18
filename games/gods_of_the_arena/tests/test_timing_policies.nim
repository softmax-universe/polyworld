## Exercise bundled policies with fractional tickRate during real combat.
import polyworld/cli
import ../[bots, content, maps, replays, sim]

for policy in ["base", "black-kite", "red-kite", "puller", "lane_sustain", "cogas", "jev", "khors"]:
  let game = newGame(generateMap(54), ticks(20), 10, false,
    ReplayData(), drafting = false)
  game.loadBots([BotGroup(path: "games/gods_of_the_arena/players/" & policy & ".bas",
    count: 10)])
  for tick in 0 ..< ticks(60):
    game.tickWorld(proc() = game.runBotDecisions())
    for vm in game.heroVms:
      doAssert not vm.failed, policy & ": " & vm.lastError
  echo "PASS 60 seconds of fractional-clock combat: ", policy
