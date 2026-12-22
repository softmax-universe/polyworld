## Play Great Circle through real input: orders, launch, warning, pause,
## speeds, reset and the camera.
import std/strutils
import vmath
from windy/common import Button, KeyEnter, KeySpace, KeyF, KeyT, KeyG, KeyN, KeyEscape,
  Key5, KeyRightBracket, KeyLeftBracket, MouseLeft
import polyworld/[niftyvm, niftygraph, niftymaterials, niftypack]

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
proc ready(t: Table, side: int): int = t.number(Panels[side]+14,624)
proc flying(t: Table, side: int): int = t.number(Panels[side]+94,624)
proc hits(t: Table, side: int): int = t.number(Panels[side]+160,624)
proc dead(t: Table, side: int): int = t.number(Panels[side]+14,652)

type Result = object
  hits, dead: array[2, int]
  frames, sorties, work: int

proc play(t: Table): Result =
  ## Run at full speed until both arsenals are spent.
  for i in 0..1: t.step({KeyRightBracket})
  while not t.shows("No launchers left to fire"):
    t.step()
    inc result.frames
    result.work = max(result.work,t.vm.lastWorkUnits.int)
    doAssert result.frames < 9000
  for side in 0..1:
    doAssert t.ready(side) == 0 and t.flying(side) == 0
    result.hits[side] = t.hits(side)
    result.dead[side] = t.dead(side)
  result.sorties = t.number(683,576)
  doAssert result.work < 4_500_000, $result.work

proc main(interpreted: bool) =
  let t = open(interpreted)
  defer: t.vm.close()
  t.step()
  doAssert t.shows("Standing by") and t.shows("East") and t.shows("Mixed") and t.shows("Launch on warning")
  let start = [t.ready(0), t.ready(1)]
  doAssert start == [822,1038], $start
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
  doAssert r.hits[0] > 1000 and r.hits[1] > 1000 and r.dead[0] > 40 and r.dead[1] > 5, $r
  doAssert r.sorties > 1500 and r.sorties <= 822+1038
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
  doAssert mutual.sorties >= warned.sorties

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

proc testAlert() =
  ## The interface is green on standby, red after launch and green on reset.
  let t = open()
  defer: t.vm.close()
  proc alert(): float32 =
    let lib = t.vm.bundle.shaders.materials
    let m = lib.instance(t.vm.graph.hud.material)
    for i, field in lib.definitions[m.definition].fields:
      if field.name == "alert": return m.values[i].numbers[0]
    raiseAssert "missing alert"
  for i in 0..20: t.step()
  doAssert alert() == 0
  t.step({KeyEnter})
  t.step()
  doAssert alert() > 0 and alert() < 1
  for i in 0..20: t.step()
  doAssert alert() == 1
  t.step({KeySpace})
  for i in 0..20: t.step()
  doAssert alert() == 1, "a pause is still a war"
  t.step({KeyN})
  for i in 0..20: t.step()
  doAssert alert() == 0

proc testSteps() =
  ## Frame rate and speed cannot change how a war ends.
  proc run(ms, faster: int): (int, int, int, int, int) =
    let t = open()
    defer: t.vm.close()
    t.step()
    t.step({KeyEnter}, ms = ms)
    for i in 0..<faster: t.step({KeyRightBracket}, ms = ms)
    var frames = 0
    while not t.shows("No launchers left to fire"):
      t.step(ms = ms)
      inc frames
      doAssert frames < 40000
    (t.hits(0), t.hits(1), t.dead(0), t.dead(1), t.number(683,576))
  let a = run(50,2)
  doAssert a == run(16,2) and a == run(33,1) and a == run(90,1), $a

testCamera()
testAlert()
main(false)
main(true)
testSteps()
testOrders()
echo "Great Circle passed"
