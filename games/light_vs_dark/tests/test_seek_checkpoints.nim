## Unlimited local seek history stays bounded and restores retained worlds.
import trafficfixture
include ../graphics

block unlimitedHistoryStaysBounded:
  let game = Game(world: World(maximumTicks: 0))
  var checkpoints: seq[SeekCheckpoint]
  for index in 0 .. 4096:
    game.world.tick = index.int32 * SeekCheckpointTicks
    checkpoints.captureSeekCheckpoint(game)
    doAssert checkpoints.len <= MaxUnlimitedSeekCheckpoints
    doAssert checkpoints[0].world.tick == 0
    doAssert checkpoints[^1].world.tick == game.world.tick
    for previous in 0 ..< checkpoints.len - 1:
      doAssert checkpoints[previous].world.tick <
        checkpoints[previous + 1].world.tick
  for recent in 0 ..< MaxUnlimitedSeekCheckpoints div 2:
    doAssert checkpoints[^(recent + 1)].world.tick ==
      game.world.tick - recent.int32 * SeekCheckpointTicks
  let last = checkpoints[^1].world.tick
  for target in [0'i32, SeekCheckpointTicks, last div 3, last - 1, last]:
    let index = checkpoints.seekCheckpointIndex(target)
    doAssert checkpoints[index].world.tick <= target
    if index + 1 < checkpoints.len:
      doAssert checkpoints[index + 1].world.tick > target
  let count = checkpoints.len
  game.world.tick = 0
  checkpoints.captureSeekCheckpoint(game)
  game.world.tick = last + SeekCheckpointTicks - 1
  checkpoints.captureSeekCheckpoint(game)
  doAssert checkpoints.len == count
  game.world.tick = last + SeekCheckpointTicks
  checkpoints.captureSeekCheckpoint(game)
  doAssert checkpoints[^1].world.tick == game.world.tick
echo "PASS unlimited checkpoints retain initial and recent history within a cap"

block finiteAndFileReplayHistoryKeepTheirCadence:
  for replay in [false, true]:
    let game = Game(world: World(maximumTicks:
      (if replay: 0 else: DefaultDurationTicks)), replayMode: replay)
    var checkpoints: seq[SeekCheckpoint]
    for index in 0 .. MaxUnlimitedSeekCheckpoints + 3:
      game.world.tick = index.int32 * SeekCheckpointTicks
      checkpoints.captureSeekCheckpoint(game)
    doAssert checkpoints.len == MaxUnlimitedSeekCheckpoints + 4
    for index, checkpoint in checkpoints:
      doAssert checkpoint.world.tick == index.int32 * SeekCheckpointTicks
echo "PASS finite games and file replays retain their existing checkpoint cadence"

block sparseRestoreReproducesRecordedWorld:
  let world = trafficFixture(1, "open").world
  world.maximumTicks = 0
  let game = Game(world: world)
  var
    checkpoints: seq[SeekCheckpoint]
    hashes: seq[uint64]
  checkpoints.captureSeekCheckpoint(game)
  for tick in 1 .. (MaxUnlimitedSeekCheckpoints + 2) * SeekCheckpointTicks:
    world.tickWorld(nil)
    doAssert not world.over
    hashes.add game.stateHash()
    checkpoints.captureSeekCheckpoint(game)
  doAssert checkpoints.len <= MaxUnlimitedSeekCheckpoints
  for target in [SeekCheckpointTicks * 3 + 17,
      SeekCheckpointTicks * 65 + 1, world.tick - 1]:
    let index = checkpoints.seekCheckpointIndex(target)
    doAssert checkpoints[index].world.map.side == 0,
      "Seek checkpoints must not clone immutable MapData"
    restoreWorldKeepingMap(world, checkpoints[index].world)
    doAssert world.map.side > 0
    while world.tick < target:
      world.tickWorld(nil)
      doAssert game.stateHash() == hashes[world.tick - 1]
    doAssert game.stateHash() == hashes[target - 1]
echo "PASS seeking across coarsened snapshots reproduces every simulation hash"
