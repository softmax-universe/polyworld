## Tests for the sandboxed Polyworld Nifty Engine:
## - ZIP path traversal & art-pack isolation
## - Nifty scripting security (no extern/FFI, no OS/network imports, work budgets)
## - Native ARM64/AMD64 compilation and 3rd-person walker gameplay verification

from windy/common import Button
import vmath
from pixie import newImage, encodeImage, PngFormat, rgbx

import
  std/[os, strutils, unittest],
  nifty/scripting,
  paddy/common,
  zippy/ziparchives,
  polyworld/[niftypack, niftyvm, niftyeffects, particleshaders]

when defined(windows):
  import polyworld/niftysteampads

proc buildZipFromFiles(zipPath: string, files: openArray[(string, string)]) =
  let stage = zipPath & "_stage"
  removeDir(stage)
  createDir(stage)
  for (relPath, content) in files:
    let full = stage / relPath
    createDir(full.parentDir)
    writeFile(full, content)
  if fileExists(zipPath):
    removeFile(zipPath)
  createZipArchive(stage & "/", zipPath)
  removeDir(stage)

suite "Polyworld Nifty Engine":
  let tmpDir = "tmp/test_nifty_engine"
  createDir(tmpDir)
  let walkerDir = if fileExists("tmp/nifty_walker/walker_art.zip"): "tmp/nifty_walker"
                  else: "build/nifty_walker"

  when defined(windows):
    test "Steam Controller rear buttons and pad clicks reach Paddy independently of touch":
      for (bit, key) in [(7, GamepadGripR), (8, GamepadGripR2), (17, GamepadGripL),
                         (18, GamepadGripL2), (22, GamepadTouchpad), (26, GamepadTouchpad)]:
        var report: array[54, byte]
        report[0] = 0x47
        report[4] = 0x30 # Right stick and trackpad touch sensors
        report[5] = 0x33 # Left stick, left trackpad and both grips touched
        var pad: Gamepad
        check pad.decodeSteamReport(report)
        check pad.buttons == 0
        report[2 + bit div 8] = report[2 + bit div 8] or (1'u8 shl (bit mod 8))
        check pad.decodeSteamReport(report)
        check pad.buttons == (1'u64 shl key.ord)
        check pad.buttonPressed(key)

  test "Paddy reads sparse controller slots and frame edges across live reload":
    let game = tmpDir / "pads"
    createDir(game)
    writeFile(game / "main.nifty", """
import paddy
thread main() =
  let id = firstGamepad()
  var bits = 0
  if gamepadConnected(4): bits = bits + 1
  if gamepadDown(id, GamepadA): bits = bits + 2
  if gamepadPressed(id, GamepadA): bits = bits + 4
  if gamepadReleased(id, GamepadA): bits = bits + 8
  if gamepadConnected(MaxGamepads) or gamepadDown(id, 64) or gamepadPressed(id, -1): bits = bits + 16
  discard setHudNumber(0, id)
  discard setHudNumber(1, bits)
  discard setHudNumber(2, gamepadAxis(id, GamepadLStickX))
  discard setHudNumber(3, gamepadAxis(id, GamepadRStickY))
  discard setHudNumber(4, gamepadPressure(id, GamepadR2))
  discard setHudNumber(5, gamepadAxis(id, GamepadRTrigger))
  discard setHudNumber(6, gamepadAxis(6, GamepadRStickX))
  discard setHudNumber(7, gamepadAxis(id, -1) + gamepadAxis(id, 8))
""")
    for interpreted in [false, true]:
      let vm = initNiftyVm(game, interpreted = interpreted)
      defer: vm.close()
      let neutral = [-1'i64, 0, 0, 0, 0, 0, 0, 0]
      vm.step(FrameInput())
      check vm.scene.hudNumbers == neutral
      var pad = Gamepad(id: 4, buttons: 1, pressed: 1)
      pad.axes[GamepadLStickX.int] = -0.312'f
      pad.axes[GamepadRStickY.int] = 1.2'f
      pad.pressures[GamepadR2.int] = 0.75'f
      var other = Gamepad(id: 6)
      other.axes[GamepadRStickX.int] = 0.437'f
      vm.step(FrameInput(gamepads: @[pad, other]))
      const down = when defined(macosx): -1000 else: 1000
      check vm.scene.hudNumbers == [4'i64, 7, -312, down, 750, 750, 437, 0]
      require vm.reload().ok
      pad.pressed = 0
      vm.step(FrameInput(gamepads: @[pad]))
      check vm.scene.hudNumbers == [4'i64, 3, -312, down, 750, 750, 0, 0]
      vm.step(FrameInput(gamepads: @[Gamepad(id: 4, released: 1)]))
      check vm.scene.hudNumbers == [4'i64, 9, 0, 0, 0, 0, 0, 0]
      vm.step(FrameInput())
      check vm.scene.hudNumbers == neutral

  test "default startup and reload reject interpreter-only gameplay":
    let game = tmpDir / "native_only"
    createDir(game)
    let entry = game / "main.nifty"
    writeFile(entry, "thread main() =\n  discard setHudNumber(0, 42)\n")
    let vm = initNiftyVm(game)
    defer: vm.close()
    check vm.mainBackend == nativeScriptBackend()

    # Valid Nifty, but the native backend cannot issue string output.
    writeFile(entry, "thread main() =\n  echo \"hello\"\n")
    expect ScriptError:
      discard initNiftyVm(game)
    let attempt = vm.reload()
    check not attempt.ok
    check "native" in attempt.error
    vm.step(FrameInput())
    check vm.scene.hudNumbers[0] == 42

  test "explicit interpreter mode stays active when reloading native-capable scripts":
    let game = tmpDir / "interpreted"
    createDir(game)
    let entry = game / "main.nifty"
    writeFile(game / "init.nifty", "thread main() =\n  discard 0\n")
    writeFile(entry, "thread main() =\n  echo \"hello\"\n  discard setHudNumber(0, 17)\n")
    let vm = initNiftyVm(game, interpreted = true)
    defer: vm.close()
    check vm.initBackend == InterpretScript
    check vm.mainBackend == InterpretScript
    vm.step(FrameInput())
    check vm.scene.hudNumbers[0] == 17
    writeFile(entry, "thread main() =\n  discard setHudNumber(0, 23)\n")
    let attempt = vm.reload()
    require attempt.ok
    check attempt.backend == InterpretScript
    check attempt.reusedRuntime
    check vm.initBackend == InterpretScript
    vm.step(FrameInput())
    check vm.scene.hudNumbers[0] == 23

  test "native scenes compose XYZ, scale, camera rigs, visibility and local reparenting":
    let game = tmpDir / "graph.zip"
    buildZipFromFiles(game, [("game.json", """{"api":"scene"}"""), ("main.nifty", """
import polyworld_scene
var world: Scene
var lens: PerspectiveCamera
var arm: Node
var cube: Node
var inspected: bool
thread main() =
  if setupFrame:
    world = newScene()
    lens = newPerspectiveCamera(68, 50, 900000)
    let rig = newGroup()
    world.root.add(rig)
    rig.position.x = 4000
    rig.add(lens.node)
    lens.position = Vec3(1000, 2000, 3000)
    lens.lookAt(0, 0, 0)
    arm = newGroup()
    world.root.add(arm)
    arm.position = Vec3(1000, 2000, 3000)
    arm.scale = Vec3(2000, 1000, 4000)
    arm.scale.y = 3000
    arm.rotation.x = 1571
    cube = newMesh(BoxGeometry(100, 200, 300), MeshToonMaterial(10, 20, 30))
    cube.position.y = 1000
    cube.rotation = Vec3(0, 0, 1571)
    arm.add(cube)
    arm.add(cube)
    inspected = arm.childCount == 1 and arm.childAt(0).token == cube.token and cube.parent.token == arm.token and not arm.childAt(1).isValid()
    inspected = inspected and lens.position.x == 1000 and cube.position.y == 1000 and arm.visible
  else:
    if frameIndex == 1:
      arm.visible = false
      inspected = not arm.visible and cube.visible
    if frameIndex == 2: world.root.add(cube)
    if frameIndex == 3:
      world.root.remove(cube)
      inspected = arm.childCount == 0 and not cube.parent.isValid()
    world.render(lens)
""")])
    let vm = initNiftyVm(game)
    defer: vm.close()
    vm.step(FrameInput())
    require vm.scene.commands.len == 1
    check vm.mainRuntime.getGlobal("inspected").asBool()
    let c = vm.scene.camera
    check c.eyeX == 5 and c.eyeY == 2 and c.eyeZ == 3
    check c.targetX == 0 and c.targetY == 0 and c.targetZ == 0
    check c.fov == 68 and c.near == 0.05'f32 and c.far == 900
    let m = vm.scene.commands[0].matrixWorld
    check length(m * vec3(0) - vec3(1, 2, 6)) < 0.002
    check length(m * vec3(1, 0, 0) - vec3(1, 2, 9)) < 0.003
    vm.step(FrameInput(frameIndex: 1))
    check vm.scene.commands.len == 0
    check vm.mainRuntime.getGlobal("inspected").asBool()
    vm.step(FrameInput(frameIndex: 2))
    require vm.scene.commands.len == 1
    check vm.scene.commands[0].matrixWorld * vec3(0) == vec3(0, 1, 0)
    vm.step(FrameInput(frameIndex: 3))
    check vm.scene.commands.len == 0
    check vm.mainRuntime.getGlobal("inspected").asBool()

  test "camera rotation properties read lookAt and retain the other axes on edit":
    let game = tmpDir / "camera_properties.zip"
    buildZipFromFiles(game, [("game.json", """{"api":"scene"}"""), ("main.nifty", """
import polyworld_scene
var world: Scene
var camera: PerspectiveCamera
var yaw: int
thread main() =
  if setupFrame:
    world = newScene()
    camera = newPerspectiveCamera(55, 100, 250000)
    world.root.add(camera.node)
  else:
    if frameIndex == 0:
      camera.lookAt(-1000, 0, 0)
    else:
      camera.lookAt(-1000, 0, -1000)
    camera.rotation.z = 250
    yaw = camera.node.rotation.y
    world.render(camera)
""")])
    let vm = initNiftyVm(game)
    defer: vm.close()
    vm.step(FrameInput())
    check vm.mainRuntime.getGlobal("yaw").asInt() == 1571
    check length(vm.scene.camera.direction - vec3(-1, 0, 0)) < 0.001
    vm.step(FrameInput(frameIndex: 1))
    check vm.mainRuntime.getGlobal("yaw").asInt() == 785
    check length(vm.scene.camera.direction - normalize(vec3(-1, 0, -1))) < 0.001
    check vm.scene.camera.up.y < 0.98

  test "node properties preserve exact local values across frames, aliases and reload":
    let game = tmpDir / "properties"
    createDir(game)
    writeFile(game / "game.json", """{"api":"scene"}""")
    let entry = game / "main.nifty"
    let source = """
import polyworld_scene
var item: Node
var ok: bool
var observedZ: int
func getSpawn(n: Node): Vec3 =
  return Vec3(16777217, 99, 211)
proc update() =
  let alias = item
  alias.position.y = -42
  alias.rotation.y = 171
  observedZ = item.position.z
  ok = item.position.x == 16777217 and item.position.y == -42
  ok = ok and item.rotation.x == -101 and item.rotation.y == 171 and item.rotation.z == 212
  ok = ok and item.scale.x == 1000 and item.scale.y == 1000 and item.scale.z == 1000
thread main() =
  if setupFrame:
    item = newGroup()
    item.position = item.spawn
    item.rotation = Vec3(-101, 0, 212)
  else:
    update()
"""
    for interpreted in [false, true]:
      writeFile(entry, source)
      let vm = initNiftyVm(game, interpreted = interpreted)
      defer: vm.close()
      vm.step(FrameInput())
      check vm.mainRuntime.getGlobal("ok").asBool()
      let edited = source.replace("-42", "-56")
      writeFile(entry, edited)
      let change = vm.reload()
      checkpoint change.error
      require change.ok and change.reusedRuntime
      check change.stats.recompiledDefs == 1
      vm.step(FrameInput(frameIndex: 1))
      check vm.mainRuntime.getGlobal("ok").asBool()
      check vm.mainRuntime.getGlobal("observedZ").asInt() == 211
      writeFile(entry, edited.replace("99, 211", "99, 305"))
      let rebuild = vm.reload()
      checkpoint rebuild.error
      require rebuild.ok and not rebuild.reusedRuntime
      vm.step(FrameInput(frameIndex: 2))
      check vm.mainRuntime.getGlobal("observedZ").asInt() == 305

  test "native graph rejects cycles, invalid frusta and forged camera handles":
    for invalid in ["child.add(group)", "discard newPerspectiveCamera(60, 500, 100)",
                    "world.render(PerspectiveCamera(group))", "group.scale.z = 0",
                    "discard Node(0).position", "discard scenePositionAt(group.token, 3)"]:
      let game = tmpDir / "invalid_scene.zip"
      buildZipFromFiles(game, [("game.json", """{"api":"scene"}"""), ("main.nifty", """
import polyworld_scene
thread main() =
  let world = newScene()
  let group = newGroup()
  let child = newGroup()
  world.root.add(group)
  group.add(child)
  """ & invalid & "\n")])
      expect ValueError, ScriptError:
        discard initNiftyVm(game)

  test "only visible submitted nodes select a world pass":
    let game = tmpDir / "passes.zip"
    buildZipFromFiles(game, [("game.json", """{"api":"scene"}"""), ("main.nifty", """
import polyworld_scene
import polyworld_ocean
const Sky = staticText("sky.png")
var world: Scene
var camera: PerspectiveCamera
var group: Node
thread main() =
  if setupFrame:
    world = newScene()
    camera = newPerspectiveCamera(60, 100, 500000)
    group = newGroup()
    let water = newOcean(Sky, Sky)
    group.add(water.node)
    group.position.y = 2500
  else:
    if frameIndex == 1: world.root.add(group)
    if frameIndex == 2: group.visible = false
    world.render(camera)
""")])
    let vm = initNiftyVm(game)
    defer: vm.close()
    vm.step(FrameInput())
    check vm.scene.commands.len == 0
    check vm.scene.commands.worldPass == StandardPass
    vm.step(FrameInput(frameIndex: 1))
    require vm.scene.commands.len == 1
    check vm.scene.commands.worldPass == OceanPass
    check vm.scene.commands[0].matrixWorld * vec3(0) == vec3(0, 2.5, 0)
    vm.step(FrameInput(frameIndex: 2))
    check vm.scene.commands.len == 0
    check vm.scene.commands.worldPass == StandardPass
    expect ValueError:
      discard worldPass([DrawCommand(kind: DrawBoxCmd), DrawCommand(kind: DrawOceanCmd)])

  test "virtual path normalization rejects traversal and host paths":
    check normalizeVirtualPath("art/hero.glb") == "art/hero.glb"
    check normalizeVirtualPath("./art/./hero.glb") == "art/hero.glb"
    expect(NiftyPackError): discard normalizeVirtualPath("../etc/passwd")
    expect(NiftyPackError): discard normalizeVirtualPath("art/../../secret.txt")
    expect(NiftyPackError): discard normalizeVirtualPath("/etc/passwd")
    expect(NiftyPackError): discard normalizeVirtualPath("art\\hero.glb")
    expect(NiftyPackError): discard normalizeVirtualPath("C:hero.glb")
    expect(NiftyPackError): discard normalizeVirtualPath("")

    let parsed = parsePackRef("walker_art:characters/adventurer.glb")
    check parsed.packName == "walker_art"
    check parsed.path == "characters/adventurer.glb"
    expect(NiftyPackError): discard parsePackRef("bad/pack:hero.glb")
    expect(NiftyPackError): discard parsePackRef("walker_art:../escape.glb")

  test "script cannot use extern FFI or import OS/network modules":
    let externZip = tmpDir / "bad_extern.zip"
    buildZipFromFiles(externZip, [
      ("main.nifty", """
extern "libc.dylib":
  proc system(cmd: cstring): int32
thread main() =
  discard clearScene(0, 0, 0)
""")
    ])
    expect(ScriptError):
      let vm = initNiftyVm(externZip)
      vm.close()

    let importZip = tmpDir / "bad_import.zip"
    buildZipFromFiles(importZip, [
      ("main.nifty", """
import std/os
thread main() =
  discard clearScene(0, 0, 0)
""")
    ])
    expect(ScriptError):
      let vm = initNiftyVm(importZip)
      vm.close()

  test "init script cannot read files outside mounted zips":
    let escapeZip = tmpDir / "bad_escape.zip"
    buildZipFromFiles(escapeZip, [
      ("init.nifty", """
thread main() =
  discard loadCharacter("../../polyworld.nimble", 1800)
"""),
      ("main.nifty", """
thread main() =
  discard clearScene(0, 0, 0)
""")
    ])
    expect(NiftyPackError):
      let vm = initNiftyVm(escapeZip)
      vm.close()

  test "VM enforces work budget on runaway loops":
    let budgetZip = tmpDir / "budget_test.zip"
    buildZipFromFiles(budgetZip, [
      ("main.nifty", """
var acc: 0 .. 100000000
thread main() =
  for i in 0 ..< 10000:
    if acc < 50000000:
      acc = acc + i
  discard clearScene(0, 0, 0)
""")
    ])
    var tight = defaultVmLimits()
    tight.maxWork = 200
    let vm = initNiftyVm(budgetZip, limits = tight)
    defer: vm.close()
    expect(ExecutionLimitError):
      vm.step(FrameInput(frameIndex: 0, dtMilli: 16))

  test "Silky resolves vectors inside the game and rejects bad paint before reload":
    let game = tmpDir / "vector_hud"
    createDir(game)
    writeFile(game / "game.json", """{"api":"scene"}""")
    writeFile(game / "main.nifty", """
import silky
const Emblem = staticText("mark.svg")
var mark: HudSvg
thread main() =
  if setupFrame:
    fitHud(960,540,480,800,1000)
    mark = loadHudSvg(Emblem,48,24)
  else:
    hudImage(mark,20,32)
""")
    let svg = """<svg viewBox="0 0 48 24"><path fill="#fff" d="M0 0H48V24Z"/></svg>"""
    writeFile(game / "mark.svg", svg)
    let vm = initNiftyVm(game)
    defer: vm.close()
    let design = vm.graph.hud
    check HudDesign().fitScale(ivec2(1920,1080)) == 1
    check design.fitScale(ivec2(1920,1080)) == 2
    check design.fitScale(ivec2(360,600)) == 0.75'f
    check design.vectors[0].svg == svg
    writeFile(game / "mark.svg", svg.replace("#fff", "url(#missing)"))
    check not vm.reload().ok
    check vm.graph.hud == design
    writeFile(game / "mark.svg", svg.replace("#fff", "#123456"))
    check vm.reload().ok
    check vm.graph.hud != design

  test "2D modules share geometry and render into retained Pixie images on native Nifty":
    let game = tmpDir / "drawing.zip"
    buildZipFromFiles(game, [
      ("game.json", """{"api":"scene"}"""),
      ("main.nifty", """
import vmath
import bumpy
import pixie

var canvas: Image
var stamp: Image
var geometry: bool
var pixel: int
var alpha: int
var line: int
var rectPixel: int

thread main() =
  if setupFrame:
    canvas = newImage(16, 16)
    stamp = newImage(5, 5)
    let a = ivec2(3, 4)
    let b = a.add(a.scale(2))
    let r = rect(1, 2, 4, 5)
    let c = circle(ivec2(0, 0), 5)
    let vectors = a.length() == 5 and a.dist(b) == 10 and a.dot(b) == 75
    let points = c.contains(a) and r.contains(ivec2(5, 7)) and not r.contains(ivec2(6, 7))
    let shapes = r.overlaps(rect(5, 7, 1, 1)) and c.overlaps(circle(ivec2(6, 0), 1))
    geometry = vectors and points and shapes and c.overlapsRect(r)
    canvas.fill(rgba(0, 0, 0, 0))
    canvas.fillRect(r, rgba(255, 0, 0, 128))
    stamp.fillCircle(circle(ivec2(2, 2), 2), rgba(0, 255, 0, 255))
    canvas.blit(stamp, ivec2(8, 8))
    canvas.strokeLine(ivec2(1, 14), ivec2(15, 14), 2, rgba(255, 255, 255, 255))
  else:
    canvas.drawImage(viewportSize().sub(ivec2(20, 20)))
    stamp.drawImage(viewportSize())
    pixel = canvas.getPixel(ivec2(10, 10)).packed
    alpha = canvas.getPixel(ivec2(0, 0)).packed
    rectPixel = canvas.getPixel(ivec2(2, 3)).packed
    line = canvas.getPixel(ivec2(6, 14)).packed
""")])
    let vm = initNiftyVm(game)
    defer: vm.close()
    vm.graphics.viewport = ivec2(100, 80)
    vm.step(FrameInput())
    check vm.mainRuntime.getGlobal("geometry").asBool()
    check vm.mainRuntime.getGlobal("pixel").asInt() == 0x00ff00ff'i64
    check vm.mainRuntime.getGlobal("alpha").asInt() == 0
    check vm.mainRuntime.getGlobal("rectPixel").asInt() == 0xff000080'i64
    check vm.mainRuntime.getGlobal("line").asInt() == 0xffffffff'i64
    check vm.graphics.placements == @[(0, 80, 60, 16, 16, 255'u8)]
    vm.step(FrameInput())
    check vm.graphics.surfaces.len == 2
    check vm.graphics.placements.len == 1

  test "scaled PNG sprites use virtual paths, clipping and the Pixie size limit":
    let game = tmpDir / "sprites.zip"
    proc pack(width: int) =
      buildZipFromFiles(game, [
        ("game.json", """{"api":"scene"}"""),
        ("stamp.png", encodeImage(newImage(width, 4), PngFormat)),
        ("main.nifty", """
import pixie
import bumpy
const StampPath = staticText("stamp.png")
var stamp: Image
thread main() =
  if setupFrame:
    stamp = loadImage(StampPath)
  else:
    drawScaled(stamp, rect(-30, 8, 60, 40), 150)
    drawScaled(stamp, rect(-60, 8, 60, 40), 255)
    drawScaled(stamp, rect(0, 0, 16, 16), 0)
""")])
    pack(6)
    let vm = initNiftyVm(game)
    vm.graphics.viewport = ivec2(100, 80)
    vm.step(FrameInput())
    check vm.graphics.placements == @[(0, -30, 8, 60, 40, 150'u8)]
    vm.close()
    pack(1025)
    expect(ValueError):
      discard initNiftyVm(game)

  test "packed PNG sprites clip, blend and present one pixel frame in both backends":
    let game = tmpDir / "sprite.zip"
    let sheet = newImage(3, 1)
    sheet.data[1] = rgbx(0, 128, 0, 128)
    sheet.data[2] = rgbx(255, 0, 0, 255)
    buildZipFromFiles(game, [("game.json", """{"api":"scene"}"""),
      ("sheet.png", sheet.encodeImage(PngFormat)), ("main.nifty", """
import pixie
import bumpy
import vmath
import host
const Sheet = staticText("sheet.png")
var atlas: Image
var screen: Image
thread main() =
  if setupFrame:
    atlas = loadImage(Sheet)
    screen = newImage(3, 1)
  elif frameIndex == 0:
    screen.fill(rgba(0, 0, 255, 255))
    screen.blitRegion(atlas, rect(1, 0, 2, 1), ivec2(-1, 0))
    screen.blitRegion(atlas, rect(1, 0, 2, 1), ivec2(2, 0))
    if textLength(Sheet) == 9 and textByte(Sheet, 0) == 115:
      screen.presentPixels(4)
  elif frameIndex == 2:
    screen.blitRegion(atlas, rect(1, 0, 3, 1), ivec2(0, 0))
""")])
    for interpreted in [false, true]:
      let vm = initNiftyVm(game, interpreted = interpreted)
      defer: vm.close()
      vm.step(FrameInput())
      check vm.graphics.pixelFrame == (2, 4)
      check vm.graphics.surfaceImage(2).data == @[
        rgbx(255, 0, 0, 255), rgbx(0, 0, 255, 255), rgbx(0, 128, 127, 255)]
      vm.step(FrameInput(frameIndex: 1))
      check vm.graphics.pixelFrame.token == 0
      expect ValueError, ScriptError:
        vm.step(FrameInput(frameIndex: 2))

  test "particle bursts and flights cross the native boundary once in world units":
    let game = tmpDir / "particles.zip"
    buildZipFromFiles(game, [("game.json", """{"api":"scene"}"""), ("main.nifty", """
import polyworld_particles
thread main() =
  if setupFrame: discard emitParticleBurst(CombatSparks, -1000, 250, 1500)
  elif frameIndex == 0: discard emitParticleFlight(MagicBolt, 0, 0, 0, 3000, 1000, 2000, 350)
""")])
    let vm = initNiftyVm(game)
    defer: vm.close()
    for run in 0 .. 1:
      if run == 1:
        require vm.reload().reusedRuntime
        vm.step(FrameInput(frameIndex: 1))
        check vm.effects.requests.len == 0 # A live reload must not replay setup bursts.
        require vm.reload(preserveState = false).ok
      vm.step(FrameInput(frameIndex: 0))
      require vm.effects.requests.len == 2
      let burst = vm.effects.requests[0]
      check burst.op == BurstOp and burst.kind == CombatSparks
      check burst.origin == vec3(-1, 0.25, 1.5)
      let flight = vm.effects.requests[1]
      check flight.op == FlightOp and flight.kind == MagicBolt
      check flight.target == vec3(3, 1, 2)
      check abs(flight.duration - 0.35'f) < 0.0001
      vm.step(FrameInput(frameIndex: 1))
      check vm.effects.requests.len == 0

  test "native terrain routes cross layers, respect bridge blockers and rebuild on reload":
    let game = tmpDir / "layered_navigation.zip"
    buildZipFromFiles(game, [
      ("game.json", """{"api":"scene"}"""),
      ("main.nifty", """
import polyworld_terrain

var mapped: bool
var routed: bool
var closed: bool
var reopened: bool
var underpass: bool

thread main() =
  if setupFrame:
    let land = terrainNewLayer(-3, -2, 6, 4, GroundLayer)
    discard terrainRect(land, 0, 0, 6, 4, 0, 0, OpenTile)
    discard terrainRect(land, 2, 0, 2, 4, 0, 0, MissingTile)
    let deck = terrainNewLayer(-1, 1, 2, 1, SlabLayer)
    discard terrainRect(deck, 0, 0, 2, 1, 0, 2, OpenTile)
    let overhead = terrainNewLayer(-3, -2, 2, 4, SlabLayer)
    discard terrainRect(overhead, 0, 0, 2, 4, 24, 2, OpenTile)
    discard terrainBake()
    mapped = terrainLayerAt(0, -500) == AutoLayer and terrainLayerAt(0, 1500) == deck
    let count = terrainRoute(-1800, -500, land, 1800, -500, land, 100)
    if count > 1:
      let last = routePoint(count - 1)
      routed = last.x == 1800 and last.z == -500 and last.layer == land
    discard navBlock(0, 0, 1500, deck, 750)
    closed = terrainLine(-1800, 1500, land, 1800, 1500, land, 100) == 0 and
      terrainRoute(-1800, -500, land, 1800, -500, land, 100) == 0
    discard navBlock(0, 0, 1500, deck, 0)
    reopened = terrainLine(-1800, 1500, land, 1800, 1500, land, 100) != 0
    discard navBlock(1, -2200, 0, overhead, 500)
    underpass = terrainLine(-2200, -1200, land, -2200, 1200, land, 100) != 0 and
      terrainLine(-2200, -1200, overhead, -2200, 1200, overhead, 100) == 0 and
      terrainHeight(-2200, 0, overhead) == 3000 and terrainHeight(-2200, 0, land) == 0
""")])
    let vm = initNiftyVm(game)
    defer: vm.close()
    for run in 0 .. 1:
      if run == 1: require vm.reload(preserveState = false).ok
      vm.step(FrameInput())
      for name in ["mapped", "routed", "closed", "reopened", "underpass"]:
        checkpoint name
        check vm.mainRuntime.getGlobal(name).asBool()

  test "scene projection follows parent transforms, skips roofs and blocks pillars":
    let game = tmpDir / "projected_navigation"
    createDir(game)
    writeFile(game / "game.json", """{"api":"scene"}""")
    let source = """
import polyworld_scene
import polyworld_terrain

var height: int
var blocked: bool
var open: bool
thread main() =
  if setupFrame:
    let scene = newScene()
    let wing = newGroup()
    scene.root.add(wing)
    wing.position = Vec3(3000,1000,0)
    wing.yaw = 1571
    let deck = box(4000,500,2000,50,50,50)
    deck.walkableFloor()
    wing.add(deck)
    let roof = box(6000,300,3000,50,50,50)
    roof.position = Vec3(0,3000,0)
    wing.add(roof)
    let pier = box(760,3000,760,50,50,50)
    pier.position = Vec3(500,1500,500)
    pier.obstacle()
    wing.add(pier)
    let ground = terrainNewLayer(-5,-5,10,10,GroundLayer)
    scene.projectTerrain(ground,100,1600,500)
    discard terrainBake()
  else:
    let ground = GroundLayer
    height = terrainHeight(2500,1500,ground)
    blocked = terrainLayerAt(3500,-500) < 0 and terrainLayerAt(1500,500) < 0
    open = terrainLayerAt(2500,1500) == ground
"""
    let entry = game / "main.nifty"
    writeFile(entry, source)
    let vm = initNiftyVm(game)
    defer: vm.close()
    for y in [1000,2000]:
      if y == 2000:
        writeFile(entry, source.replace("3000,1000,0", "3000,2000,0"))
        require vm.reload(preserveState = true).ok
      vm.step(FrameInput())
      check vm.mainRuntime.getGlobal("height").asInt() == y+250
      check vm.mainRuntime.getGlobal("blocked").asBool()
      check vm.mainRuntime.getGlobal("open").asBool()

  test "Pixie allocation bills the active native script work budget":
    let game = tmpDir / "image_budget.zip"
    buildZipFromFiles(game, [("main.nifty", """
import pixie
thread main() =
  discard newImage(256, 256)
""")])
    var limits = defaultVmLimits()
    limits.maxWork = 2000
    let vm = initNiftyVm(game, limits = limits)
    defer: vm.close()
    expect(ExecutionLimitError):
      vm.step(FrameInput())
    check vm.graphics.surfaces.len == 0

  test "walker demo compiles to native machine code and runs 3rd-person controls":
    let
      artZip = walkerDir / "walker_art.zip"
      gameZip = tmpDir / "walker_game.zip"
    if fileExists(gameZip): removeFile(gameZip)
    createZipArchive("examples/nifty_walker/game/", gameZip)
    require fileExists(artZip)
    require fileExists(gameZip)

    let vm = initNiftyVm(gameZip, [artZip])
    defer: vm.close()

    check vm.mainBackend.isNativeBackend()
    check vm.graph != nil
    check vm.assets.len == 1
    check vm.assets[0].kind == CharacterAsset

    # Initial frame at rest.
    vm.graphics.viewport = ivec2(1000, 720)
    vm.step(FrameInput(frameIndex: 0, dtMilli: 16, timeMilli: 0))
    check vm.graphics.surfaces.len == 3
    check vm.graphics.placements.len == 8
    let firstMarker = vm.graphics.placements[^1]
    check vm.scene.camera.configured
    check vm.scene.commands.len > 10
    var archPosts = 0
    for cmd in vm.scene.commands:
      if cmd.kind == DrawBoxCmd and abs(cmd.boxZ - 14.5'f32) < 0.001 and abs(abs(cmd.boxX) - 2.8'f32) < 0.001:
        inc archPosts
    check archPosts == 2
    let startZ = vm.mainRuntime.getGlobal("playerZ").asInt()
    let startEyeX = vm.scene.camera.eyeX

    # Walk forward with Up arrow for 40 frames.
    for f in 1 .. 40:
      vm.step(FrameInput(
        frameIndex: f.int64,
        dtMilli: 16,
        timeMilli: f.int64 * 16,
        down: {KeyW}
      ))
    let walkedZ = vm.mainRuntime.getGlobal("playerZ").asInt()
    check walkedZ > startZ + 1500
    check vm.graphics.placements[^1].y < firstMarker.y

    # Orbit 3rd-person camera with mouse look.
    vm.step(FrameInput(
      frameIndex: 41,
      dtMilli: 16,
      timeMilli: 41 * 16,
      mouseDeltaXMilli: 80000
    ))
    check vm.scene.camera.eyeX != startEyeX

    # Jump and verify vertical motion on character draw command.
    vm.step(FrameInput(
      frameIndex: 42,
      dtMilli: 16,
      timeMilli: 42 * 16,
      pressed: {KeySpace}
    ))
    var charY = -1.0'f32
    for cmd in vm.scene.commands:
      if cmd.kind == DrawCharacterCmd:
        charY = cmd.charY
    check charY > 0.05'f32

    # The gold marker disappears on the same frame as the world pickup.
    vm.mainRuntime.setGlobal("playerZ", value(10800))
    vm.mainRuntime.setGlobal("playerX", value(1100))
    vm.step(FrameInput(dtMilli: 16))
    check vm.graphics.placements.len == 8
    vm.mainRuntime.setGlobal("playerX", value(1099))
    vm.step(FrameInput(dtMilli: 16))
    # Two coins occupy this part of the courtyard at different heights.
    check vm.mainRuntime.getGlobal("coinsCollected").asInt() == 2
    check vm.graphics.placements.len == 6

  test "walker uses same-frame Silky edits and rebuilds node references on reload":
    let gameDir = tmpDir / "walker_scene"
    if dirExists(gameDir):
      removeDir(gameDir)
    copyDir("examples/nifty_walker/game", gameDir)
    let art = walkerDir / "walker_art.zip"
    let vm = initNiftyVm(gameDir, [art])
    defer: vm.close()

    var calls = 0
    vm.graph.scrub = proc(label: string, current, lo, hi: int): int =
      inc calls
      if label == "Walk Speed (mm/s)": hi else: current
    vm.step(FrameInput(dtMilli: 100, down: {KeyW}))
    check calls == 4
    check vm.mainRuntime.getGlobal("walkSpeed").asInt() == 6000
    check vm.mainRuntime.getGlobal("playerZ").asInt() == -1400 # Moved 600 mm in the edited frame.
    vm.step(FrameInput(dtMilli: 16, pressed: {KeyF1}))
    check calls == 4
    vm.step(FrameInput(dtMilli: 16, pressed: {MouseLeft}, down: {MouseLeft}, overUi: true))
    check vm.graph.captureRequest == KeepCapture
    vm.step(FrameInput(dtMilli: 16, pressed: {MouseLeft}, down: {MouseLeft}))
    check vm.graph.captureRequest == StartCapture
    vm.step(FrameInput(dtMilli: 16, captured: true))
    check vm.graph.captureRequest == EndCapture
    let before = vm.scene.commands
    let oldGraphics = vm.graphics
    let source = readFile(gameDir / "main.nifty")
    let runtime = vm.mainRuntime
    let graph = vm.graph
    let cameraY = vm.scene.camera.eyeY
    let edited = source.replace("playerY + 1500 + vertDist", "playerY + 1800 + vertDist")
    require edited != source
    writeFile(gameDir / "main.nifty", edited)
    let hot = vm.reload()
    checkpoint hot.error
    require hot.ok and hot.reusedRuntime
    check hot.stats.recompiledDefs == 1
    check hot.stats.nativeCacheMisses == 1
    check hot.stats.nativeCacheHits > 1
    check vm.mainRuntime == runtime
    check vm.graph == graph
    check vm.graphics == oldGraphics
    vm.step(FrameInput(dtMilli: 16))
    check abs(vm.scene.camera.eyeY - cameraY - 0.3) < 0.001
    check vm.mainRuntime.getGlobal("playerZ").asInt() == -1400
    let reordered = source
      .replace("scene = newScene()", "discard newGroup()\n  scene = newScene()")
      .replace("courtyardMap = newMinimap()", "discard newImage(1, 1)\n  courtyardMap = newMinimap()")
    writeFile(gameDir / "main.nifty", reordered)
    let reload = vm.reload()
    checkpoint reload.error
    require reload.ok
    check not reload.reusedRuntime
    check vm.graphics != oldGraphics
    check vm.graphics.surfaces.len == 4
    vm.graphics.viewport = ivec2(1000, 720)
    vm.step(FrameInput(dtMilli: 16))
    check vm.graphics.placements[0].index == 1
    check vm.mainRuntime.getGlobal("walkSpeed").asInt() == 6000
    check not vm.mainRuntime.getGlobal("controlsOpen").asBool()
    check vm.mainRuntime.getGlobal("playerZ").asInt() == -1400
    check vm.scene.commands.len == before.len
    var heroes = 0
    for cmd in vm.scene.commands:
      if cmd.kind == DrawCharacterCmd:
        check abs(cmd.charZ + 1.4'f32) < 0.001
        inc heroes
    check heroes == 1

    writeFile(gameDir / "main.nifty", reordered.replace("adventurer.glb", "missing.glb"))
    let workingGraphics = vm.graphics
    check not vm.reload().ok
    check vm.graphics == workingGraphics
    vm.step(FrameInput(dtMilli: 100, down: {KeyW}))
    check vm.mainRuntime.getGlobal("playerZ").asInt() == -800
    writeFile(gameDir / "main.nifty", reordered)
    let recovered = vm.reload()
    check recovered.ok and recovered.reusedRuntime
    check vm.graphics == workingGraphics
    require vm.reload(preserveState = false).ok
    check vm.mainRuntime.getGlobal("walkSpeed").asInt() == 2519

  test "incremental module edits survive compile failure, revert and layout change":
    let dir = tmpDir / "edit_module"
    createDir(dir)
    let main = dir / "main.nifty"
    let helper = dir / "motion.nifty"
    const source = """
import motion
var ticks: 0 .. 100
thread main() =
  if ticks < 100: ticks = ticks + 1
  discard setHudNumber(0, ticks)
  discard setHudNumber(1, distance(5))
"""
    const routine = "func distance(x: 0 .. 10): 0 .. 100 =\n  return x * 2\n"
    writeFile(main, source)
    writeFile(helper, routine)
    let vm = initNiftyVm(dir)
    defer: vm.close()
    let runtime = vm.mainRuntime
    vm.step(FrameInput())
    check vm.scene.hudNumbers[1] == 10
    let noop = vm.reload()
    check noop.reusedRuntime and noop.stats.changedFiles == 0
    writeFile(helper, routine & "# comment\n")
    let comment = vm.reload()
    check comment.reusedRuntime and comment.stats.changedFiles == 1
    check comment.stats.recompiledDefs == 0 and comment.stats.nativeCacheMisses == 0
    writeFile(helper, routine.replace("* 2", "* 11"))
    check not vm.reload().ok
    check vm.mainRuntime == runtime
    vm.step(FrameInput())
    check vm.scene.hudNumbers[1] == 10
    writeFile(helper, routine.replace("* 2", "* 3"))
    let change = vm.reload()
    checkpoint change.error
    require change.ok and change.reusedRuntime
    check change.stats.checkedFiles == 2 and change.stats.changedFiles == 1
    check change.stats.recompiledDefs == 1 and not change.stats.fullRecompile
    check change.stats.nativeCacheHits > 0 and change.stats.nativeCacheMisses == 1
    vm.step(FrameInput())
    check vm.scene.hudNumbers[0] == 3 and vm.scene.hudNumbers[1] == 15
    writeFile(helper, routine)
    let revert = vm.reload()
    check revert.reusedRuntime and revert.stats.nativeCacheMisses == 0
    check vm.mainRuntime == runtime
    vm.step(FrameInput())
    check vm.scene.hudNumbers[0] == 4 and vm.scene.hudNumbers[1] == 10
    writeFile(main, source.replace("0 .. 100", "0 .. 200"))
    let layout = vm.reload()
    require layout.ok and layout.stats.fullRecompile and not layout.reusedRuntime
    check vm.mainRuntime != runtime
    vm.step(FrameInput())
    check vm.scene.hudNumbers[0] == 5

  test "repacked code-only game keeps native globals and cached functions":
    let game = tmpDir / "editable.zip"
    const source = """
var ticks: 0 .. 100
thread main() =
  if ticks < 100: ticks = ticks + 1
  discard setHudNumber(0, ticks + 10)
"""
    buildZipFromFiles(game, [("main.nifty", source)])
    let vm = initNiftyVm(game)
    defer: vm.close()
    vm.step(FrameInput())
    buildZipFromFiles(game, [("main.nifty", source.replace("+ 10)", "+ 20)"))])
    let edit = vm.reload()
    require edit.ok and edit.reusedRuntime
    check edit.stats.recompiledDefs == 1 and edit.stats.nativeCacheMisses == 1
    vm.step(FrameInput())
    check vm.scene.hudNumbers[0] == 22

  test "hot reload preserves scalar state on live directory edits and survives bad edits":
    let gameDir = tmpDir / "hot_reload_dir"
    removeDir(gameDir)
    createDir(gameDir)
    writeFile(gameDir / "game.json", """{"title": "Hot Reload Test", "entry": "main.nifty"}""")
    writeFile(gameDir / "main.nifty", """
var score: 0 .. 10000
var stepSize: 1 .. 100

thread main() =
  if stepSize == 0:
    stepSize = 1
  if score < 9000:
    score = score + 10
  discard clearScene(100, 120, 140)
  discard setHudNumber(0, score)
  discard setHudNumber(1, 1)
""")

    let vm = initNiftyVm(gameDir)
    defer: vm.close()
    check vm.mainBackend.isNativeBackend()

    # Step 3 times -> score = 30, revision tag = 1
    for i in 0 ..< 3:
      vm.step(FrameInput(frameIndex: i.int64, dtMilli: 16))
    check vm.scene.hudNumbers[0] == 30
    check vm.scene.hudNumbers[1] == 1

    # AI edits main.nifty with a new increment (+100) and revision tag (2).
    writeFile(gameDir / "main.nifty", """
var score: 0 .. 10000
var stepSize: 1 .. 100

thread main() =
  if stepSize == 0:
    stepSize = 1
  if score < 9000:
    score = score + 100
  discard clearScene(100, 120, 140)
  discard setHudNumber(0, score)
  discard setHudNumber(1, 2)
""")
    let r1 = vm.reload(preserveState = true)
    check r1.ok
    check r1.reloadCount == 1
    check r1.preservedGlobals >= 1
    vm.step(FrameInput(frameIndex: 3, dtMilli: 16))
    # Preserved score (30) + new increment (100) = 130!
    check vm.scene.hudNumbers[0] == 130
    check vm.scene.hudNumbers[1] == 2

    # AI writes a broken edit (missing range guard -> Nifty compile error).
    writeFile(gameDir / "main.nifty", """
var score: 0 .. 10000
thread main() =
  score = score + 100
  discard clearScene(100, 120, 140)
""")
    let rBad = vm.reload(preserveState = true)
    check not rBad.ok
    check rBad.error.len > 0
    # Previous working VM keeps running without losing state!
    vm.step(FrameInput(frameIndex: 4, dtMilli: 16))
    check vm.scene.hudNumbers[0] == 230
    check vm.scene.hudNumbers[1] == 2

    # Full reset reload clears state back to 0.
    writeFile(gameDir / "main.nifty", """
var score: 0 .. 10000
thread main() =
  if score < 9000:
    score = score + 5
  discard clearScene(100, 120, 140)
  discard setHudNumber(0, score)
  discard setHudNumber(1, 3)
""")
    let rReset = vm.reload(preserveState = false)
    check rReset.ok
    vm.step(FrameInput(frameIndex: 5, dtMilli: 16))
    check vm.scene.hudNumbers[0] == 5
    check vm.scene.hudNumbers[1] == 3
