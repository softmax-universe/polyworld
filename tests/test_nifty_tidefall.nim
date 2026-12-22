## Play Tidefall through real input: landfall, blueprints, pause and speeds.
import std/[strutils, tables]
import vmath
from windy/common import Button, KeyEnter, KeySpace, KeyRightBracket, Key1, Key2, KeyX, MouseLeft
import polyworld/[niftyvm, niftygraph]

proc main(interpreted: bool) =
  let vm = initNiftyVm("examples/tidefall/game", interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280,720)
  vm.graph.pointerX = 640
  vm.graph.pointerY = 330
  var
    texts: seq[(string, int, int)]
    at = vec2(0)
  vm.graph.overlayLabel = proc(font, label: string, x, y: int, r, g, b: uint8) =
    texts.add (label,x,y)
  vm.graph.overlayText = proc(font, label: string, x, y: int) = texts.add (label,x,y)
  vm.graph.pickGround = proc(): GroundHit =
    (true, round(at.x*1000).int64, round(at.y*1000).int64)
  proc step(pressed: set[Button] = {}, down: set[Button] = {}, ms = 50) =
    texts.setLen(0)
    vm.step(FrameInput(dtMilli: ms, pressed: pressed, down: down))
  proc shows(s: string): bool =
    for t in texts:
      if s in t[0]: return true
  proc number(x, y: int): int =
    for t in texts:
      if t[1] == x and t[2] == y: return parseInt(t[0])
    raiseAssert "No number at " & $x & "," & $y
  proc people(): int = number(32,40)
  proc alloy(): int = number(282,40)
  proc waiting(): int = number(270,80)

  step()
  doAssert shows("MAKE LANDFALL")
  step({KeyEnter})
  for i in 0..80: step()
  doAssert not shows("MAKE LANDFALL") and shows("SETTLERS")
  doAssert people() == 6
  let start = people()

  # Time stops on pause, while orders can still be placed.
  step({KeySpace})
  let bank = alloy()
  for i in 0..100: step()
  doAssert alloy() == bank
  step({Key2})
  var spot = vec2(0)
  block search:
    for x in 2..5:
      for z in 1..5:
        at = vec2(x.float32,z.float32)
        step({MouseLeft},{MouseLeft})
        step()
        if waiting() == 1:
          spot = at
          break search
  doAssert spot.x > 0 and alloy() == bank-12
  for i in 0..60: step()
  doAssert waiting() == 1, "drones must wait while paused"

  # Resume. A drone reaches the blueprint and finishes it.
  step({KeySpace})
  for i in 0..400:
    step()
    if waiting() == 0: break
  doAssert waiting() == 0

  # Dragging paints a run of causeway. Reclaiming refunds an unbuilt tile.
  step({KeySpace})
  step({Key1})
  at = vec2(1,2)
  step({MouseLeft},{MouseLeft})
  at = vec2(1,5)
  step({},{MouseLeft})
  step()
  let run = waiting()
  doAssert run >= 3, $run
  let before = alloy()
  step({KeyX})
  at = vec2(1,3)
  step({MouseLeft},{MouseLeft})
  step()
  doAssert waiting() == run-1 and alloy() == before+2

  # Each faster speed runs more days in the same real time.
  step({KeySpace})
  var last = 0
  for speed in 0..3:
    let a = alloy()
    for i in 0..399: step()
    let gain = alloy()-a
    doAssert gain > last, $speed & ": " & $gain
    last = gain
    step({KeyRightBracket})
  for i in 0..2500: step()
  doAssert people() > start and not shows("Studying   Glass labs")
  echo "Tidefall: ", people(), " settlers, ", (if interpreted: "interpreted" else: "native")

main(false)
