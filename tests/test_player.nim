import
  std/times,
  polyworld/[player, actioncam]

echo "Testing play starts on and pauseOnStart is off by default"
block:
  var p = initPlayer(live = true, durationTicks = 100)
  doAssert p.playing
  doAssert not p.repeating
  doAssert p.speed == 1
  p = initPlayer(
    live = false,
    durationTicks = 100,
    playing = false,
    speed = 4
  )
  doAssert not p.playing
  doAssert p.speed == 4
  doAssert p.speedIndex == 2

echo "Testing recorded replay defaults and explicit overrides"
block:
  let replay = initPlayer(live = false, durationTicks = 100)
  doAssert replay.playing
  doAssert replay.repeating
  doAssert initActionCam().enabled
  let paused = initPlayer(
    live = false,
    durationTicks = 100,
    playing = false,
    repeating = false
  )
  doAssert not paused.playing
  doAssert not paused.repeating

echo "Testing live timeline uses duration until the match ends"
block:
  var p = initPlayer(live = true, durationTicks = 240)
  p.sync(10, 10, false)
  doAssert p.timelineEnd == 240
  doAssert not p.inHistory
  p.sync(10, 80, false)
  doAssert p.inHistory
  p.sync(80, 80, true)
  doAssert p.over
  doAssert p.timelineEnd == 80

echo "Testing seek backward restores and catch-up plays"
block:
  var p = initPlayer(live = true, durationTicks = 240)
  p.sync(50, 50, false)
  p.seekTo(20)
  doAssert p.restoreTick == 20
  doAssert p.targetTick == 20
  doAssert p.playing
  doAssert p.takeRestore() == 20
  doAssert p.restoreTick == -1
  p.sync(20, 50, false)
  p.seekTo(200)
  doAssert p.restoreTick == -1
  doAssert p.targetTick == 200

echo "Testing repeat rewinds at the end"
block:
  var p = initPlayer(live = false, durationTicks = 24)
  doAssert p.repeating
  p.sync(24, 24, true)
  p.startFrame(1.0, 24)
  doAssert not p.shouldTick(0)
  doAssert p.restoreTick == 0
  doAssert p.playing

echo "Testing realtime ticks keep an accumulator across frames"
block:
  var p = initPlayer(live = true, durationTicks = 100)
  p.sync(0, 0, false)
  p.startFrame(0.02, 24)
  doAssert p.takeRestore() == -1
  doAssert p.accumulator > 0
  doAssert not p.shouldTick(0)
  p.startFrame(0.03, 24)
  doAssert p.shouldTick(0)

echo "Testing play/pause stops catch-up"
block:
  var p = initPlayer(live = true, durationTicks = 240)
  p.sync(10, 80, false)
  p.skipToEnd()
  doAssert p.playing
  doAssert p.targetTick == p.timelineEnd
  p.togglePlay()
  doAssert not p.playing
  doAssert p.targetTick == -1
  p.seekTo(40)
  doAssert p.playing
  doAssert p.targetTick == 40
  p.togglePlay()
  doAssert not p.playing
  doAssert p.targetTick == -1

echo "Testing catch-up ignores realtime speed"
block:
  var p = initPlayer(live = true, durationTicks = 240, speed = 1)
  p.sync(10, 10, false)
  p.seekTo(200)
  doAssert p.targetTick == 200
  p.startFrame(0.001, 24)
  doAssert p.shouldTick(epochTime())

echo "Testing step back and forward move exactly one tick"
block:
  var p = initPlayer(live = true, durationTicks = 240)
  p.sync(50, 50, false)
  p.stepBack()
  doAssert not p.playing
  doAssert p.restoreTick == 49
  doAssert p.targetTick == 49
  doAssert p.accumulator == 0
  discard p.takeRestore()
  p.sync(24, 50, false)
  doAssert p.shouldTick(0)
  p.sync(48, 50, false)
  doAssert p.shouldTick(0)
  p.sync(49, 50, false)
  doAssert not p.shouldTick(0)
  p.stepForward()
  doAssert not p.playing
  doAssert p.restoreTick == -1
  doAssert p.targetTick == 50
  doAssert p.shouldTick(0)
  p.sync(50, 50, false)
  doAssert not p.shouldTick(0)

echo "Testing speed buttons clamp to 1, 2, 4, 16"
block:
  doAssert speedIndexOf(1) == 0
  doAssert speedIndexOf(2) == 1
  doAssert speedIndexOf(3) == 1
  doAssert speedIndexOf(8) == 2
  doAssert speedIndexOf(16) == 3
  doAssert speedIndexOf(64) == 3

echo "Testing launch speeds remain exact until a preset is selected"
block:
  for value in [3'i32, 8, 64]:
    var p = initPlayer(live = true, durationTicks = 100, speed = value)
    doAssert p.speed == value
    p.setSpeed(2)
    doAssert p.speed == 4
    p.setPlaybackSpeed(value)
    doAssert p.speed == value
    p.setSpeed(0)
    doAssert p.speed == 1

echo "Testing realtime accumulation scales with the exact speed"
block:
  var p = initPlayer(live = true, durationTicks = 1000, speed = 16)
  p.startFrame(0.025, 24)
  doAssert abs(p.accumulator - 0.4) < 0.00001
  p.setPlaybackSpeed(3)
  p.accumulator = 0
  p.startFrame(0.02, 24)
  doAssert abs(p.accumulator - 0.06) < 0.00001
  doAssert p.shouldTick(0)

echo "Testing large realtime speeds still yield to the next frame"
block:
  var p = initPlayer(live = true, durationTicks = int32.high,
    speed = int32.high)
  p.startFrame(0.1, 24)
  let remaining = p.accumulator
  doAssert not p.shouldTick(epochTime() - 1)
  doAssert p.accumulator == remaining
  doAssert p.shouldTick(epochTime())

echo "Testing empty replay playback stays at tick zero"
block:
  var p = initPlayer(live = false, durationTicks = 100)
  p.sync(0, 0, false)
  p.startFrame(1.0, 24)
  doAssert not p.shouldTick(epochTime())
  doAssert not p.playing

echo "Testing unlimited live playback starts, grows, and resumes at its live edge"
block:
  var p = initPlayer(live = true, durationTicks = 0)
  p.sync(0, 0, false)
  doAssert p.timelineEnd == 0
  p.startFrame(1.0, 24)
  doAssert p.shouldTick(0)
  p.sync(100000, 100000, false)
  doAssert p.timelineEnd == 100000
  doAssert not p.inHistory
  p.pause()
  p.play()
  doAssert p.playing
  doAssert p.restoreTick == -1 and p.targetTick == -1
  p.startFrame(1.0, 24)
  doAssert p.shouldTick(0)

echo "Testing unlimited live history stays seekable and steps create one new tick"
block:
  var p = initPlayer(live = true, durationTicks = 0)
  p.sync(50, 50, false)
  p.stepForward()
  doAssert not p.playing and p.targetTick == 51
  doAssert p.shouldTick(0)
  p.sync(51, 51, false)
  doAssert not p.shouldTick(0)
  p.stepBack()
  doAssert p.takeRestore() == 50
  p.sync(50, 51, false)
  doAssert p.inHistory
  p.stepForward()
  doAssert p.targetTick == 51 and p.shouldTick(0)
  p.sync(51, 51, false)
  p.seekTo(999)
  doAssert p.targetTick == 51
  p.sync(20, 51, false)
  p.skipToEnd()
  doAssert p.targetTick == 51 and p.playing
  p.sync(51, 51, false)
  doAssert p.targetTick == -1 and not p.inHistory
  p.startFrame(1.0, 24)
  doAssert p.shouldTick(0)

echo "Testing unlimited streams wait for received ticks and keep their edge"
block:
  var p = initPlayer(live = true, durationTicks = 0)
  p.streamed = true
  p.sync(50, 50, false)
  p.startFrame(1.0, 24)
  doAssert not p.shouldTick(0)
  doAssert p.playing
  p.stepForward()
  doAssert p.targetTick == 50
  doAssert not p.shouldTick(0)
  p.sync(50, 51, false)
  p.stepForward()
  doAssert p.targetTick == 51 and p.shouldTick(0)
  p.sync(51, 51, false)
  doAssert not p.shouldTick(0)

echo "Testing unlimited matches stop and replay only their recorded extent"
block:
  var p = initPlayer(live = true, durationTicks = 0)
  p.sync(80, 80, true)
  p.startFrame(1.0, 24)
  doAssert not p.shouldTick(0)
  doAssert not p.playing
  doAssert p.timelineEnd == 80
  p.play()
  doAssert p.takeRestore() == 0 and p.targetTick == 0
  p.sync(0, 80, false)
  doAssert p.timelineEnd == 80
  p = initPlayer(live = false, durationTicks = 0, repeating = false)
  p.sync(79, 80, false)
  p.startFrame(1.0, 24)
  doAssert p.shouldTick(0)
  p.sync(80, 80, false)
  doAssert not p.shouldTick(0)
  doAssert not p.playing

echo "Player tests passed"

echo "Testing fractional tick rates do not lose frames to float32 division"
block:
  var p = initPlayer(live = true, durationTicks = 1000)
  var played = 0'i32
  for frame in 0 ..< 100:
    p.startFrame(0.03'f32, 100.0 / 3.0)
    while p.shouldTick(epochTime()):
      inc played
      p.sync(played, 1000, false)
  doAssert played == 100
