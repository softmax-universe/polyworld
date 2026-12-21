## Check the generated columns, traversal bounds and live flight controls.
from windy/common import Key1, Key2, Key3, Key4, KeyW, KeyS, KeyD, KeyA, KeyT,
  KeySpace, KeyQ, KeyLeftShift, KeyRight, KeyUp, MouseRight
import polyworld/[niftyvm, niftypack, niftymaterials]
import ../examples/nifty_sunvale/generate

proc checkIsland(vm: NiftyVm) =
  let
    island = generate()
    lib = vm.bundle.shaders.materials
    stride = Size div Tile
  doAssert lib.textures.len == 3
  let
    columns = lib.textures[0]
    surface = lib.textures[1]
    bounds = lib.textures[2]
  doAssert columns.width == Size and columns.height == Size
  doAssert surface.width == Size and surface.height == Size
  doAssert bounds.width == stride and bounds.height == stride
  var river, trees, summits, longShadows = 0
  for i, c in island.columns:
    let
      pixel = columns.data[i]
      look = surface.data[i]
      s = island.surfaces[i]
      x = i mod Size
      z = i div Size
      tile = bounds.data[z div Tile * stride + x div Tile]
    # Byte-exact lookup matters even for a completely transparent texel.
    doAssert [pixel.r, pixel.g, pixel.b, pixel.a] == [c.ground, c.wood, c.bottom, c.crown]
    doAssert [look.r, look.g, look.b, look.a] == [s.soil, s.leaves, s.day, s.dusk]
    doAssert tile.r >= max(c.ground, max(c.wood, c.crown))
    doAssert tile.g >= tile.r and tile.b >= tile.g
    if c.crown != 0:
      doAssert c.ground < c.bottom and c.bottom < c.crown and s.leaves > 0
      if c.wood == 0: inc trees
    if x in 480..720 and z in 300..920 and c.ground <= Sea: inc river
    if s.soil == 4: inc summits
    if s.dusk.int > s.day.int + 10: inc longShadows
  doAssert river > 10000 and trees > 10000 and summits > 1000 and longShadows > 10000
  # The coarser maxima must hold throughout their aligned groups, not
  # just at the specific tile where the tallest column lives.
  for i, p in bounds.data:
    let
      x = i mod stride
      z = i div stride
      mid = (z div 4 * 4) * stride + x div 4 * 4
      far = (z div 16 * 16) * stride + x div 16 * 16
    doAssert p.g == bounds.data[mid].g and p.b == bounds.data[far].b

proc checkFlight(vm: NiftyVm) =
  vm.step(FrameInput())
  doAssert vm.scene.commands.len == 1 and vm.scene.commands[0].kind == DrawBufferGeometryCmd
  let
    initial = vm.scene.camera
    lib = vm.bundle.shaders.materials
    material = lib.instances[0]
  proc dusk(): float32 =
    for i, field in lib.definitions[material.definition].fields:
      if field.name == "dusk": return material.values[i].numbers[0]
    raiseAssert "Missing dusk uniform"

  doAssert dusk() == 0
  vm.step(FrameInput(pressed: {KeyT}))
  doAssert dusk() == 1 and vm.scene.camera == initial
  vm.step(FrameInput(dtMilli: 50, down: {KeyW}))
  let moved = vm.scene.camera
  doAssert moved.eyeZ < initial.eyeZ and moved.eyeY < initial.eyeY
  vm.step(FrameInput(dtMilli: 50, down: {KeyS, KeyLeftShift}))
  doAssert vm.scene.camera.eyeZ > initial.eyeZ
  vm.step(FrameInput(pressed: {Key1}))
  doAssert vm.scene.camera == initial and dusk() == 1
  vm.step(FrameInput(dtMilli: 30, down: {KeySpace, KeyD}))
  doAssert vm.scene.camera.eyeX > initial.eyeX and vm.scene.camera.eyeY > initial.eyeY
  vm.step(FrameInput(dtMilli: 30, down: {KeyQ, KeyA}))
  doAssert vm.scene.camera == initial
  vm.step(FrameInput(dtMilli: 16, down: {KeyRight, KeyUp}))
  doAssert vm.scene.camera.targetX > initial.targetX and vm.scene.camera.targetY > initial.targetY
  vm.step(FrameInput(pressed: {MouseRight}, down: {MouseRight}, mouseDeltaXMilli: -24000))
  doAssert vm.graph.captureRequest == StartCapture and vm.scene.camera.targetX < initial.targetX
  vm.step(FrameInput(captured: true))
  doAssert vm.graph.captureRequest == EndCapture
  for key in [Key2, Key3, Key4]:
    vm.step(FrameInput(pressed: {key}))
    doAssert vm.scene.camera != initial and dusk() == 1
  for i in 0..<220:
    vm.step(FrameInput(dtMilli: 100, down: {KeyQ, KeyLeftShift, KeyW}))
  doAssert vm.scene.camera.eyeY == 26.5 and vm.scene.camera.eyeZ == 1
  vm.step(FrameInput(pressed: {Key1, KeyT}))
  doAssert vm.scene.camera == initial and dusk() == 0

for interpreted in [false, true]:
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  if not interpreted: checkIsland(vm)
  checkFlight(vm)
echo "Sunvale terrain, tile bounds, lighting presets and flight controls passed"
