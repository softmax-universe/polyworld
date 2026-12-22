## Walk Suncroft in both script backends: up the path, in at the door, around
## the feast, and through every viewpoint.
import std/[math, strformat]
import polyworld/[niftyvm, niftypack, niftygraph, niftymaterials]
from windy/common import Button, KeyW, KeyF, Key1, Key7

const Game = "examples/nifty_suncroft/game"

proc eye(vm: NiftyVm): tuple[x, y, z: float32] =
  let c = vm.scene.camera
  (c.eyeX, c.eyeY, c.eyeZ)

for interpreted in [false, true]:
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  var clock = 0'i64
  proc tick(input = FrameInput()) =
    var frame = input
    clock += 16
    frame.dtMilli = 16
    frame.timeMilli = clock
    vm.step(frame)

  proc face(x, z: float32) =
    ## Turn with mouse movement until the camera points at a spot.
    for i in 0 ..< 400:
      let c = vm.scene.camera
      let want = arctan2(x - c.eyeX, -(z - c.eyeZ))
      let have = arctan2(c.targetX - c.eyeX, -(c.targetZ - c.eyeZ))
      let off = arctan2(sin(want - have), cos(want - have))
      if abs(off) < 0.01: return
      tick(FrameInput(captured: true, mouseDeltaXMilli: (off * 1000 * 450 * 0.6).int64))
    doAssert false, "Could not turn toward the target"

  proc walk(x, z: float32, limit = 900): bool =
    for i in 0 ..< limit:
      if i mod 12 == 0: face(x, z)
      let p = vm.eye
      if hypot(p.x - x, p.z - z) < 0.35: return true
      tick(FrameInput(down: {KeyW}))

  tick()
  doAssert vm.scene.commands.len > 60
  doAssert vm.scene.postMaterial != 0
  let lib = vm.bundle.shaders.materials
  doAssert lib.vertexCount > 300_000
  # Tiled art repeats with mipmaps. Packed data maps must not be filtered.
  doAssert true in lib.tiled and false in lib.tiled

  for (x, z) in [(4.0'f32, 21.0'f32), (1.2'f32, 14.0'f32), (-1.6'f32, 9.0'f32), (-4.6'f32, 5.2'f32), (-5.7'f32, 3.2'f32), (-5.7'f32, 0.6'f32)]:
    doAssert walk(x, z), &"Blocked on the way to {x}, {z} at {vm.eye}"
  let inside = vm.eye
  doAssert abs(inside.y - (9.32 + 1.62)) < 0.08, $inside
  doAssert walk(-9.2, 0.4), "The kitchen is closed off " & $vm.eye
  # Walls hold. Walking north from the rug never leaves the house.
  discard walk(-6.0, -20, 500)
  doAssert vm.eye.z > -6.2, "Walked through the back wall"

  # The feast stops people at its edge.
  let again = vm.reload(false)
  doAssert again.ok, again.error
  tick()
  for (x, z) in [(1.2'f32, 14.0'f32), (-1.0'f32, 8.6'f32), (3.0'f32, 2.4'f32), (4.2'f32, -1.0'f32)]:
    doAssert walk(x, z), &"Blocked on the way to {x}, {z} at {vm.eye}"
  discard walk(10.4, -3.2, 500)
  doAssert hypot(vm.eye.x - 10.4, vm.eye.z + 3.2) > 0.9, "Walked through the feast"

  for key in Key1 .. Key7:
    tick(FrameInput(pressed: {key}))
    let start = vm.eye
    # Standing free means at least one direction is open.
    var moved = false
    for i in 0 ..< 30: tick(FrameInput(down: {KeyW}))
    moved = hypot(vm.eye.x - start.x, vm.eye.z - start.z) > 0.1
    doAssert moved, "Stuck at viewpoint " & $key
  tick(FrameInput(pressed: {KeyF}))
  for i in 0 ..< 120: tick(FrameInput(down: {KeyW}))
  echo if interpreted: "interpreted" else: "native", " walk passed"

# A misspelled mesh name fails the reload and leaves the running game alone.
import std/[os, tempfiles, strutils]
createDir("tmp")
let dir = createTempDir("suncroft_", "", "tmp")
copyDir(Game, dir)
let vm = initNiftyVm(dir)
let main = readFile(dir / "main.nifty")
writeFile(dir / "main.nifty", main.replace("staticText(\"brick\")", "staticText(\"brickwork\")"))
let bad = vm.reload()
doAssert not bad.ok and "Missing GLB mesh brickwork" in bad.error, bad.error
vm.step(FrameInput(dtMilli: 16, timeMilli: 16))
vm.close()
removeDir(dir)
echo "missing mesh rejected"
