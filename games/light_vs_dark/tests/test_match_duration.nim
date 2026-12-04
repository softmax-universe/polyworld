## Unlimited matches keep normal victory rules while finite AI games keep caps.
import
  trafficfixture,
  ../[controls, game, presets]

block aiDefaultsStayFinite:
  var
    settings = MapSettings()
    diplomacy = DiplomacySettings()
  let options = parseGameOptions(settings, diplomacy, @[])
  doAssert options.maximumTicks == DefaultDurationTicks
  doAssert defaultConfig().maxTicks == DefaultDurationTicks
  doAssert DefaultDurationTicks == 20 * 60 * TickRate
echo "PASS AI defaults retain the twenty-minute limit"

block unlimitedWorldPassesOldLimits:
  let world = trafficFixture(0, "open").world
  world.maximumTicks = 0
  for boundary in [DefaultDurationTicks, TickRate * 60 * 60,
      TickRate * 60 * 120]:
    world.tick = boundary - 1
    let peer = world.clone()
    for step in 0 ..< 3:
      world.tickWorld(nil)
      peer.tickWorld(nil)
      doAssert not world.over and world.winner == -1
      doAssert Game(world: world).stateHash() == Game(world: peer).stateHash()
  doAssert world.applySurrender(1)
  world.tickWorld(nil)
  doAssert world.over and world.winner == 0
echo "PASS unlimited simulation crosses old caps and still resolves victory"

block finiteWorldStillEndsAtItsCap:
  let world = trafficFixture(0, "open").world
  world.maximumTicks = 2
  world.tickWorld(nil)
  doAssert not world.over
  world.tickWorld(nil)
  doAssert world.over and world.tick == 2 and world.winner == -1
echo "PASS finite matches still finish at their configured tick"

block unlimitedLocalRuntimeRecordsWithoutFinishing:
  let previousRun = run
  var config = defaultConfig(2)
  config.maxTicks = 0
  config.mapSettings = MapSettings(layout: RandomLayout, size: 90,
    expansions: 0)
  clearPlayerCommands()
  initializeLocalMatch(config, ["", ""])
  let initialSamples = run.history.frames.len
  for tick in 1 .. 4:
    advanceGame()
    doAssert run.world.tick == tick
    doAssert not run.world.over
    doAssert run.recorder.data.hashes.len == tick
  doAssert run.history.frames.len == initialSamples,
    "Unlimited ticks must not force an end-of-match metric sample every tick"
  queueSurrender(1)
  advanceGame()
  doAssert run.world.over and run.world.winner == 0
  doAssert run.history.frames[^1].tick == run.world.tick
  clearPlayerCommands()
  run = previousRun
echo "PASS unlimited local games record ticks and final metrics normally"

block emptyReplayIsNotAnUnlimitedLiveGame:
  let previousRun = run
  var config = defaultConfig(2)
  config.maxTicks = 0
  config.mapSettings = MapSettings(layout: RandomLayout, size: 90,
    expansions: 0)
  initializeLocalMatch(config, ["", ""])
  let data = recordingData()
  initializeReplayMatch(data)
  doAssert run.replayMode and run.maximumTicks == 0
  runHeadless()
  doAssert run.world.tick == 0
  run = previousRun
echo "PASS an empty replay stops without advancing the simulation"
