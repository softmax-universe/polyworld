## Render the manual river map offscreen, adding a formation on each bank.
## From the repository root, use -d:useVulkan or -d:useDirectX:
## nim r -d:frameBench -d:pipelinedBench -d:useDirectX games/light_vs_dark/tests/bench_river.nim 120
## The argument is the number of extra units per side. Pass 0 for the original roster.
when not defined(frameBench):
  {.error: "Build the river benchmark with -d:frameBench".}

import std/[os, strutils]
import vmath, windy
import polyworld/[actioncam, framebench]
import manual_test_map
import ../[content, game, graphics, sim]

proc addFormations(w: World, perSide: int) =
  for owner in 0'i32 .. 1:
    var added = 0
    for row in 0'i32 ..< 23:
      for column in 0'i32 ..< 12:
        if added == perSide: break
        let
          x = if owner == 0: 26 - column else: 38 + column
          y = 21 + row
        if not w.tileFree(x, y): continue
        let
          kind = [SoldierUnit, ArcherUnit, KnightUnit][added mod 3]
          id = w.spawnUnit(owner, kind, tile2(x, y))
        w.units[w.unitIndex(id)].holdPosition = true
        w.players[owner].foodUsed += unitOf(owner, kind).food
        inc added
    doAssert added == perSide
  w.rebuildVision()

let perSide = if paramCount() == 0: 120 else: parseInt(paramStr(1))
if perSide notin 0..200 or paramCount() > 1:
  quit("Expected 0 to 200 extra units per side", 1)
options.playerSlot = 0
options.viewMode = 0
options.soundMuted = true
run = createTestMatch()
run.world.addFormations(perSide)
var trees = 0
for wood in run.world.map.treeWood:
  if wood > 0: inc trees
echo "River units=", run.world.units.len, " trees=", trees
var frame = 0
runGraphics(hidden = true, hooks = GraphicsHooks(
  ready: proc(camera: var ActionCam) =
    doAssert not window.visible and viewMode == 0
    camera.takeManual()
    followSelection = false
    cameraTarget = vec3(0, 0, 0)
    cameraDistance = 67
  ,
  frame: proc(): bool =
    inc frame
    if frame == BenchWarmup or frame == BenchWarmup + BenchFrames:
      echo "River frame=", frame, " tick=", run.world.tick, " units=", run.world.units.len
    false
))
