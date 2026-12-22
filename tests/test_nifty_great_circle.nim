## Play Great Circle through real input: orders, launch, warning, pause,
## speeds, reset and the camera.
import std/strutils
import vmath
from windy/common import Button, KeyEnter, KeySpace, KeyF, KeyT, KeyG, KeyN, KeyEscape,
  Key5, KeyRightBracket, KeyLeftBracket, MouseLeft
import polyworld/[niftyvm, niftygraph]

type Table = ref object
  vm: NiftyVm
  texts: seq[(string, int, int)]

proc open(interpreted = false): Table =
  let t = Table(vm: initNiftyVm("examples/nifty_great_circle/game", interpreted = interpreted))
  t.vm.graphics.viewport = ivec2(1280,720)
  t.vm.graph.pointerX = 640
  t.vm.graph.pointerY = 300
  t.vm.graph.overlayLabel = proc(font, label: string, x, y: int, r, g, b: uint8) = t.texts.add (label,x,y)
  t.vm.graph.overlayText = proc(font, label: string, x, y: int) = t.texts.add (label,x,y)
  t

proc step(t: Table, pressed: set[Button] = {}, down: set[Button] = {}, ms = 50) =
  t.texts.setLen(0)
  t.vm.step(FrameInput(dtMilli: ms, pressed: pressed, down: down))

proc shows(t: Table, s: string): bool =
  for item in t.texts:
    if item[0] == s: return true

proc number(t: Table, x, y: int): int =
  for item in t.texts:
    if item[1] == x and item[2] == y: return parseInt(item[0])
  raiseAssert "No number at " & $x & "," & $y

const Panels = [20, 1020]
proc ready(t: Table, side: int): int = t.number(Panels[side]+14,622)
proc flying(t: Table, side: int): int = t.number(Panels[side]+84,622)
proc hits(t: Table, side: int): int = t.number(Panels[side]+158,622)
proc dead(t: Table, side: int): int = t.number(Panels[side]+14,652)

type Result = object
  hits, dead: array[2, int]
  frames, tracks: int

proc play(t: Table): Result =
  ## Run at full speed until both arsenals are spent.
  t.step({KeyRightBracket})
  while not t.shows("No launchers left to fire"):
    t.step()
    inc result.frames
    doAssert result.frames < 4000
  for side in 0..1:
    doAssert t.ready(side) == 0 and t.flying(side) == 0
    result.hits[side] = t.hits(side)
    result.dead[side] = t.dead(side)
  result.tracks = t.number(715,574)

proc main(interpreted: bool) =
  let t = open(interpreted)
  defer: t.vm.close()
  t.step()
  doAssert t.shows("Standing by") and t.shows("East") and t.shows("Mixed") and t.shows("Launch on warning")
  let start = [t.ready(0), t.ready(1)]
  doAssert start == [224,300], $start
  for i in 0..100: t.step()
  doAssert [t.ready(0), t.ready(1)] == start, "nothing may fly before the order"

  # The east opens. The west answers only once warning turns into an order.
  t.step({KeyEnter})
  var answered = -1
  for i in 0..400:
    t.step()
    if t.ready(0) < start[0] and answered < 0:
      answered = i*3
      doAssert t.flying(1) > 0
  doAssert answered in 340..700, $answered & " simulated seconds"

  # Time stops on pause.
  t.step({KeySpace})
  let held = [t.ready(0), t.flying(0), t.ready(1), t.flying(1)]
  for i in 0..60: t.step()
  doAssert t.shows("Paused") and [t.ready(0), t.flying(0), t.ready(1), t.flying(1)] == held
  t.step({KeySpace})
  let r = t.play()
  doAssert r.hits[0] > 100 and r.hits[1] > 60 and r.dead[0] > 40 and r.dead[1] > 5, $r
  doAssert r.tracks > r.hits[0]+r.hits[1], "some boosters fail"
  echo "Launch on warning ", r

  t.step({KeyN})
  t.step()
  doAssert t.shows("Standing by") and [t.ready(0), t.ready(1)] == start and t.dead(0) == 0

proc testOrders() =
  ## The opening orders change who strikes, what they hit and who is left.
  proc war(first, targets, answer: int): Result =
    let t = open()
    defer: t.vm.close()
    t.step()
    for i in 0..<first: t.step({KeyF})
    for i in 0..<targets: t.step({KeyT})
    for i in 0..<answer: t.step({KeyG})
    t.step({KeyEnter})
    t.play()
  let
    warned = war(0,0,0)
    ridden = war(0,0,1)
    cities = war(0,1,0)
    forces = war(0,2,0)
    mutual = war(1,0,0)
    western = war(2,0,1)
  echo "Mixed ", warned, "\nRide out ", ridden, "\nCities ", cities, "\nMilitary ", forces,
    "\nBoth ", mutual, "\nWest first, ride out ", western
  doAssert ridden.hits[1] < warned.hits[1], "riding out the attack must cost launchers"
  doAssert forces.dead[0] < warned.dead[0] and warned.dead[0] <= cities.dead[0]
  doAssert western.hits[0] < warned.hits[0]
  doAssert mutual.tracks > warned.tracks

proc testCamera() =
  let t = open()
  defer: t.vm.close()
  for i in 0..60: t.step()
  proc eye(): Vec3 =
    let c = t.vm.scene.camera
    vec3(c.eyeX,c.eyeY,c.eyeZ)
  let before = eye()
  t.step({MouseLeft},{MouseLeft})
  t.vm.graph.pointerX = 840
  t.step({},{MouseLeft})
  let after = eye()
  doAssert angle(normalize(before.xz),normalize(after.xz)) > 0.3
  doAssert abs(before.y-after.y) < 1.5
  t.step({Key5})
  for i in 0..40: t.step()
  doAssert eye().y/eye().length > 0.98, "view 5 looks down on the pole"
  t.step({KeyEscape})
  doAssert t.vm.graph.closeRequested

proc testSteps() =
  ## Frame rate and speed cannot change the outcome.
  proc run(ms: int, slow: bool): (int, int, int) =
    let t = open()
    defer: t.vm.close()
    t.step()
    t.step({KeyEnter},ms = 0)
    if slow: t.step({KeyLeftBracket},ms = 0)
    # Forty simulated minutes.
    let rate = if slow: 15 else: 60
    for i in 0..<2400*1000 div (rate*ms): t.step(ms = ms)
    (t.ready(0), t.hits(0), t.dead(0))
  let a = run(50,false)
  doAssert a == run(20,false) and a == run(80,true), $a

testCamera()
main(false)
main(true)
testSteps()
testOrders()
echo "Great Circle passed"
