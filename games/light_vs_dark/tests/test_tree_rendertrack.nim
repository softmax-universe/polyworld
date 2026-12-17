## Replay POVs remember when a team saw a clearing, even across random seeks.
import std/importutils
import trafficfixture, ../rendertrack

block observedTreeTimeline:
  var map = openTrafficMap(4)
  let
    first = map.tileIndex(25, 30)
    second = map.tileIndex(55, 30)
  for index in [first, second]:
    map.treeWood[index] = WoodPerChop.int16
  let
    world = newWorld(map, TickRate * 60, DiplomacySettings(teams: @[0'i32, 0, 1, 2]))
    scoutId = world.spawnUnit(1, PeonUnit, tile2(24, 30))
    scout = world.units[world.unitIndex(scoutId)]
    recorder = initRenderTrackRecorder(world, chunkTicks = 4)
  world.rebuildVision()
  doAssert world.visible(0, 25, 30)
  recorder.recordTick(world)
  world.place(scout, tile2(60, 60))

  proc step() =
    world.tickWorld(nil)
    recorder.recordTick(world)

  proc fell(index: int32): int32 =
    let cutter = world.spawnUnit(2, PeonUnit, tile2(index mod map.side + 1, 30))
    world.rebuildVision()
    doAssert world.applyHarvest(2, cutter, index, 1)
    for tick in 0 ..< ChopSwingTicks + TickRate:
      step()
      if world.treeWood[index] == 0: return world.tick
    doAssert false, "Tree should have been felled on the first swing"

  let
    firstCut = fell(first)
    secondCut = fell(second)
  world.place(scout, tile2(54, 30))
  step()
  let sawSecond = world.tick
  world.place(scout, tile2(24, 30))
  step()
  let sawFirst = world.tick
  world.place(scout, tile2(60, 60))
  step()

  proc checkTrack(track: RenderTrack) =
    doAssert track.knownChoppedCount(-1, firstCut) == 1
    doAssert track.knownChoppedCount(-1, secondCut) == 2
    doAssert track.knownChoppedCount(2, secondCut) == 2
    doAssert track.knownChoppedCount(3, world.tick) == 0
    for seat in [0'i32, 1]:
      doAssert track.knownChoppedCount(seat, world.tick) == 2
      doAssert track.knownChoppedCount(seat, secondCut) == 0
      doAssert track.knownChoppedCount(seat, sawSecond) == 1
      doAssert track.knownChoppedCount(seat, 0) == 0
      doAssert track.knownChoppedTrees(seat) == @[
        ChoppedTreeEvent(tick: sawSecond, tileIdx: second.uint32),
        ChoppedTreeEvent(tick: sawFirst, tileIdx: first.uint32)]

  let current = openRenderTrack(recorder.finishRenderTrack())
  privateAccess(RenderTrack)
  doAssert current.seenChops.len == world.players.len
  checkTrack(current)
  # Older v1 tracks lack the additional seat timelines.
  privateAccess(RenderTrackRecorder)
  recorder.seenChops.setLen(0)
  let legacy = openRenderTrack(recorder.finishRenderTrack())
  doAssert legacy.seenChops.len == 0
  checkTrack(legacy)

echo "Replay tree timelines match each team's scouting history"
