## Check the generated columns, traversal bounds and third-person and flight controls.
from windy/common import Key1, Key2, Key3, Key4, Key5, Key6, Key7, KeyF, KeyW, KeyS, KeyD, KeyA, KeyT,
  KeySpace, KeyQ, KeyLeftShift, KeyRight, KeyUp, KeyDown, KeyEscape, KeyEnter, MouseRight, MouseLeft
from vmath import ivec2
from std/math import hypot
import paddy/common
import polyworld/[niftyvm, niftypack, niftymaterials]
import ../examples/nifty_sunvale/[generate, traveler, menuart]

proc checkCover(island: World, lib: MaterialLibrary) =
  let
    cover = lib.textures[3]
    models = lib.textures[4]
  doAssert cover.width == Size div 2 and cover.height == Size div 2
  doAssert models.width == 24 and models.height == 3 * Variants * 24
  type Habitat = enum Bank, Plain, Upland, Steep
  var
    counts: array[CoverKind, int]
    area, grasses, rocks: array[Habitat, int]
    clustered = 0
  for i, t in island.cover:
    let
      x = i mod Size
      z = i div Size
      p = cover.data[(z div 2) * cover.width + x div 2]
      code = [p.r, p.g, p.b, p.a][(z mod 2) * 2 + x mod 2]
      c = island.columns[i]
      soil = island.surfaces[i].soil
    doAssert code mod 64 == t.model and code div 64 == t.tint
    if t.model > 0:
      doAssert t.model <= 3 * Variants
      doAssert c.ground > Sea and c.wood == 0 and soil notin [2'u8, 4]
      inc counts[t.model.kind]
      if t.model.kind != Rock: doAssert soil >= 16
      if t.model.kind == Grass: doAssert c.crown == 0
    if c.ground <= Sea or c.wood != 0 or c.crown != 0 or soil in [1'u8, 2, 4]: continue
    if min(x,z) < 8 or max(x,z) >= Size - 8: continue
    # Sample the actual water and relief independently of the scatter weights.
    var
      bank = false
      low = c.ground
      high = c.ground
    for d in [-1, 1, -Size, Size]:
      if island.columns[i + d * 8].ground <= Sea: bank = true
      let h = island.columns[i + d * 3].ground
      low = min(low, h)
      high = max(high, h)
    let zone =
      if high - low >= 6: Steep
      elif bank and c.ground <= Sea + 10: Bank
      elif c.ground <= Sea + 20: Plain
      else: Upland
    inc area[zone]
    if t.model == 0: continue
    if t.model.kind == Rock: inc rocks[zone]
    if t.model.kind == Grass:
      inc grasses[zone]
      var near = 0
      for dz in -2..2:
        for dx in -2..2:
          let item = island.cover[i + dz * Size + dx]
          if item.model > 0 and item.model.kind == Grass: inc near
      if near >= 4: inc clustered
  for plant in CoverKind: doAssert counts[plant] > 100
  for zone in Habitat: doAssert area[zone] > 1000
  doAssert clustered > counts[Grass] div 4
  doAssert grasses[Bank] / area[Bank] > grasses[Plain] / area[Plain]
  doAssert grasses[Plain] / area[Plain] > grasses[Upland] / area[Upland]
  doAssert grasses[Upland] / area[Upland] > grasses[Steep] / area[Steep]
  doAssert rocks[Steep] / area[Steep] > rocks[Plain] / area[Plain]
  doAssert rocks[Steep] / area[Steep] < 0.03
  for model in 0..<3 * Variants:
    var solid = 0
    for j in 0..<24*24:
      let
        i = model * 24*24 + j
        p = island.models[i]
        pixel = models.data[i]
      doAssert [pixel.r, pixel.g, pixel.b, pixel.a] == [p.height, p.tint, p.contact, p.shadow]
      if p.height > 0:
        inc solid
        doAssert j mod 24 in 8..15 and j div 24 in 8..15 and p.height <= 8
    doAssert solid > 0
  echo "Ground cover counts ", counts

proc checkDistantTerrain(island: World, lib: MaterialLibrary) =
  const stride = Size div Tile
  let
    columns = lib.textures[5]
    surface = lib.textures[6]
    bounds = lib.textures[2]
  doAssert columns.width == stride and columns.height == stride
  doAssert surface.width == stride and surface.height == stride
  var woods, water = 0
  for i, c in island.farColumns:
    let
      s = island.farSurface[i]
      pixel = columns.data[i]
      look = surface.data[i]
      tile = bounds.data[i]
    doAssert [pixel.r, pixel.g, pixel.b, pixel.a] == [c.ground, c.wood, c.bottom, c.crown]
    doAssert [look.r, look.g, look.b, look.a] == [s.soil, s.leaves, s.day, s.dusk]
    doAssert c.ground > 0 and c.ground mod 8 == 0 and c.wood == 0
    doAssert tile.a == c.ground and tile.r >= max(c.ground, c.crown)
    if c.crown != 0:
      doAssert c.bottom == c.ground and c.crown mod 8 == 0 and c.crown > c.bottom
      doAssert s.leaves > 0 and c.ground > Sea
      inc woods
    # Check the coastline decision against all 64 source columns.
    var dry = 0
    for z in 0..<Tile:
      for x in 0..<Tile:
        let j = (i div stride * Tile + z) * Size + i mod stride * Tile + x
        if island.columns[j].ground > Sea: inc dry
    doAssert (c.ground > Sea) == (dry > 32)
    if c.ground <= Sea: inc water
  doAssert woods > 100 and water > 100

proc checkClouds(island: World, lib: MaterialLibrary) =
  let sky = lib.textures[7]
  doAssert sky.width == SkySize and sky.height == SkySize
  var occupied, stepped = 0
  for i, c in island.clouds:
    let pixel = sky.data[i]
    doAssert [pixel.r, pixel.g, pixel.b] == [c.bottom, c.top, c.distance]
    if c.top > 0:
      doAssert c.distance == 0 and c.bottom < c.top and c.top <= 20
      inc occupied
      if i mod SkySize > 0 and island.clouds[i-1].top > 0 and
          c.bottom != island.clouds[i-1].bottom: inc stepped
    else:
      # Each skip must be safe even across a wrap in either wind direction.
      var nearest = high(int)
      for dz in -1..1:
        for dx in -1..1:
          let
            x = (i mod SkySize + dx + SkySize) mod SkySize
            z = (i div SkySize + dz + SkySize) mod SkySize
          nearest = min(nearest, island.clouds[z * SkySize + x].distance.int)
      doAssert c.bottom == 0 and c.distance.int == nearest + 1
  doAssert occupied in (SkySize * SkySize div 20)..(SkySize * SkySize div 3)
  doAssert stepped > occupied div 10

proc checkCrowns(island: World, lib: MaterialLibrary) =
  # Overlapping and touching lobes share solid voxels. Even a one-block
  # gap must remain empty when the lobes arrive in a different order.
  var lobes = @[
    Crown(bottom: 20, top: 25, palette: 1),
    Crown(bottom: 30, top: 33, palette: 2),
    Crown(bottom: 26, top: 31, palette: 3),
    Crown(bottom: 18, top: 20, palette: 4),
    Crown(bottom: 21, top: 23, palette: 5)]
  mergeCrowns(lobes)
  doAssert lobes == @[Crown(bottom: 26, top: 33, palette: 2),
                      Crown(bottom: 18, top: 25, palette: 1)]
  let
    columns = lib.textures[0]
    crowns = lib.textures[8]
  doAssert crowns.width == 256 and crowns.data.len == island.crowns.len
  var cursor, splits, triples = 0
  for i, c in island.columns:
    let p = columns.data[i]
    doAssert p.r == c.ground and p.g == c.wood
    if p.b < 128:
      doAssert p.b == c.bottom and p.a == c.crown
      continue
    let
      first = (p.b.int - 128) * 256 + p.a.int
      count = crowns.data[first].a.int + 1
    doAssert first == cursor and count in 2..3
    var previous = 256
    for j in 0..<count:
      let
        run = crowns.data[first + j]
        baked = island.crowns[first + j]
      doAssert [run.r, run.g, run.b, run.a] == [baked.bottom, baked.top, baked.palette, baked.more]
      doAssert c.ground < run.r and run.r < run.g and run.g.int < previous
      doAssert run.b > 0 and run.a.int == count - j - 1
      if j == 0:
        doAssert run.r == c.bottom and run.g == c.crown and run.b == island.surfaces[i].leaves
      previous = run.r.int
    cursor += count
    inc splits
    if count == 3: inc triples
  doAssert splits > 0 and triples > 0
  # These two trees on the limestone slope used to fill y=72..94.
  let cliff = columns.data[997 * Size + 831]
  doAssert cliff.b >= 128
  let
    start = (cliff.b.int - 128) * 256 + cliff.a.int
    upper = crowns.data[start]
    lower = crowns.data[start + 1]
  doAssert upper.r == 95 and upper.g == 99 and upper.a == 1
  doAssert lower.r == 68 and lower.g == 72 and lower.b != upper.b
  echo "Separated crowns in ", splits, " columns, including ", triples, " with three layers"

proc checkIsland(vm: NiftyVm) =
  let
    island = generate()
    lib = vm.bundle.shaders.materials
    stride = Size div Tile
  doAssert lib.textures.len == 11
  let
    menu = lib.textures[10]
    sheet = menuArt()
  doAssert menu.width == MenuWidth and menu.data.len == sheet.len
  for i, pixel in menu.data:
    doAssert [pixel.r, pixel.g, pixel.b, pixel.a] == sheet[i]
  let
    atlas = lib.textures[9]
    model = traveler()
    floorMap = vm.graphics.surfaces[0].image
  doAssert atlas.width == AtlasWidth and atlas.data.len == model.len
  for i, pixel in atlas.data:
    doAssert [pixel.r, pixel.g, pixel.b, pixel.a] == model[i]
  doAssert floorMap.width == Size div 2
  for i, c in island.columns:
    let p = floorMap.data[i div 3]
    doAssert [p.r, p.g, p.b][i mod 3] == (if c.wood != 0: 255'u8 else: c.ground)
  checkCrowns(island, lib)
  checkClouds(island, lib)
  checkCover(island, lib)
  checkDistantTerrain(island, lib)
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
      look = surface.data[i]
      s = island.surfaces[i]
      x = i mod Size
      z = i div Size
      tile = bounds.data[z div Tile * stride + x div Tile]
    # Byte-exact lookup matters even for a completely transparent texel.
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

proc checkWalker(vm: NiftyVm) =
  vm.step(FrameInput())
  let
    start = vm.scene.camera
    lib = vm.bundle.shaders.materials
    m = lib.instances[0]
  proc get(name: string, i: int): float32 =
    for j, field in lib.definitions[m.definition].fields:
      if field.name == name: return m.values[j].numbers[i]
    raiseAssert "Missing " & name & " uniform"
  proc actor(i: int): float32 = get("actor", i)
  proc motion(i: int): float32 = get("motion", i)
  proc travel(x, z: float32): float32 =
    hypot(actor(0) - x, actor(2) - z)
  proc checkLand() =
    let c = lib.textures[0].data[actor(2).int * Size + actor(0).int]
    doAssert c.r > Sea and c.g == 0
    doAssert abs(actor(1) - c.r.float32) <= 1.01

  doAssert actor(3) == 1 and motion(2) == 0
  doAssert actor(0) == start.targetX and actor(2) == start.targetZ
  doAssert actor(1) < start.targetY and start.targetY < start.eyeY
  let facing = motion(0)
  vm.step(FrameInput(dtMilli: 50, down: {KeyRight}))
  doAssert vm.scene.camera.eyeX < start.eyeX and motion(0) == facing
  doAssert vm.scene.camera.targetX == start.targetX
  let rotated = vm.scene.camera
  vm.step(FrameInput(mouseScrollMilli: 1000))
  doAssert vm.scene.camera.eyeX > rotated.eyeX and vm.scene.camera.eyeY < rotated.eyeY
  vm.step(FrameInput(pressed: {Key7}))
  doAssert vm.scene.camera == start
  vm.step(FrameInput(dtMilli: 50, down: {KeyW, KeyD}))
  let
    dx = actor(0) - start.targetX
    dz = actor(2) - start.targetZ
  doAssert dx > 0 and dz > 0 and abs(hypot(dx, dz) - 0.45) < 0.002
  doAssert motion(0) != facing and motion(1) > 0 and motion(2) > 0
  let moved = vm.scene.camera
  vm.step(FrameInput(pressed: {KeyF}))
  doAssert actor(3) == 0
  vm.step(FrameInput(pressed: {KeyF}))
  doAssert vm.scene.camera == moved and actor(3) == 1

  # Compare the same 240 ms sprint with short and long frames. The
  # collision substeps should preserve full speed and animation cadence.
  for ms in [10, 30, 60]:
    for sprint in [false, true]:
      vm.step(FrameInput(pressed: {Key7}))
      for i in 0..<240 div ms:
        var input = FrameInput(dtMilli: ms, down: {KeyW})
        if sprint: input.down.incl KeyLeftShift
        vm.step(input)
      let distance = travel(start.targetX, start.targetZ)
      let speed = if sprint: 18 else: 9
      doAssert abs(distance - speed.float32 * 0.24) < 0.035
      doAssert motion(1) in 3.4'f32 .. 5.2'f32

  # Full zoom frames the courier one fifth from the bottom, then eases
  # toward the center as the zoom tightens enough to crop his boots.
  vm.step(FrameInput(pressed: {Key7}))
  doAssert get("frameShift", 0) in 0.57'f32 .. 0.60'f32
  vm.step(FrameInput(mouseScrollMilli: -1000))
  doAssert vm.scene.camera == start
  for i in 0..<14: vm.step(FrameInput(mouseScrollMilli: 1000))
  doAssert get("frameShift", 0) < 0.1

  # An extra press in midair must not restart the jump. Compare B on
  # the controller and Space at different frame rates.
  for ms in [10, 50]:
    vm.step(FrameInput(pressed: {Key7}))
    let floorY = actor(1)
    for i in 0..<1100 div ms:
      var input = FrameInput(dtMilli: ms)
      if i < 450 div ms: input.down = {KeyW}
      if i == 0 and ms == 10:
        input.gamepads = @[Gamepad(id: 0, pressed: 1'u64 shl GamepadB.ord)]
      elif i == 0 or i == 300 div ms:
        input.pressed = {KeySpace}
      vm.step(input)
      if i + 1 == 450 div ms:
        doAssert actor(1) - floorY in 2.38'f32 .. 2.46'f32
        doAssert get("pose", 0) == 1 and get("pose", 1) == 0
        doAssert actor(0) > start.targetX and actor(2) < start.targetZ
    doAssert actor(1) == floorY and get("pose", 0) == 0

  # Run down the bank, wade, paddle over the submerged riverbed, then
  # turn around and climb out without changing modes.
  vm.step(FrameInput(pressed: {Key7}))
  var waded = false
  for i in 0..<420:
    vm.step(FrameInput(dtMilli: 10, down: {KeyW, KeyLeftShift}))
    let bed = lib.textures[0].data[actor(2).int * Size + actor(0).int].r
    if bed > Sea: checkLand()
    if bed == Sea: waded = true
    if i == 20: doAssert motion(2) == 1.5
    doAssert actor(1) >= 23
  doAssert waded and get("pose", 1) == 1
  let deep = actor(0)
  doAssert lib.textures[0].data[actor(2).int * Size + deep.int].r < Sea - 1
  for i in 0..<6: vm.step(FrameInput(dtMilli: 50))
  doAssert actor(1) == 23 and actor(0) == deep and motion(2) == 0
  vm.step(FrameInput(dtMilli: 50, pressed: {KeySpace}))
  doAssert actor(1) == 23 and get("pose", 0) == 0
  for sprint in [false, true]:
    let x = actor(0)
    let z = actor(2)
    var input = FrameInput(dtMilli: 50, down: {KeyW})
    if sprint: input.down.incl KeyLeftShift
    vm.step(input)
    let distance = if sprint: 0.6 else: 0.3
    doAssert abs(travel(x, z) - distance) < 0.003
  for i in 0..<54:
    vm.step(FrameInput(dtMilli: 50, down: {KeyS, KeyLeftShift}))
  checkLand()
  doAssert actor(1) > Sea + 5 and get("pose", 1) == 0

  # Jump from the bank. Crossing the shoreline while airborne should
  # not start a stroke until the courier actually reaches the surface.
  vm.step(FrameInput(pressed: {Key7}))
  for i in 0..<65:
    vm.step(FrameInput(dtMilli: 50, down: {KeyW, KeyLeftShift}))
  var overWater = false
  for i in 0..<32:
    var input = FrameInput(dtMilli: 50, down: {KeyW, KeyLeftShift})
    if i == 0: input.pressed = {KeySpace}
    vm.step(input)
    let bed = lib.textures[0].data[actor(2).int * Size + actor(0).int].r
    if bed < Sea and actor(1) > Sea + 1:
      overWater = true
      doAssert get("pose", 1) == 0
  doAssert overWater and actor(1) == 23 and get("pose", 1) == 1
  for i in 0..<8:
    vm.step(FrameInput(dtMilli: 50, down: {KeyUp}))
    doAssert vm.scene.camera.eyeY > 24.3

  # These bearings point into a trunk west of the meadow and at the
  # foot of a limestone bluff. Check every crossed tile against the
  # renderer's map, including frames where the courier slides along it.
  for turns in [30, 14]:
    vm.step(FrameInput(pressed: {Key7}))
    for i in 0..<turns:
      vm.step(FrameInput(dtMilli: 50, down: {MouseRight}, mouseDeltaXMilli: -40000))
    var prev = actor(1).int
    var blocked = false
    for i in 0..<32:
      let x = actor(0)
      let z = actor(2)
      vm.step(FrameInput(dtMilli: 60, down: {KeyW, KeyLeftShift}))
      checkLand()
      let h = lib.textures[0].data[actor(2).int * Size + actor(0).int].r.int
      doAssert abs(h - prev) <= 1
      prev = h
      if x == actor(0) or z == actor(2): blocked = true
    doAssert blocked
  vm.step(FrameInput(pressed: {Key7}))
  doAssert vm.scene.camera == start
  vm.step(FrameInput(pressed: {Key1}))
  doAssert actor(3) == 0

proc checkFlight(vm: NiftyVm) =
  vm.step(FrameInput())
  doAssert vm.scene.commands.len == 1 and vm.scene.commands[0].kind == DrawBufferGeometryCmd
  let
    initial = vm.scene.camera
    lib = vm.bundle.shaders.materials
    material = lib.instances[0]
  proc uniform(name: string): float32 =
    for i, field in lib.definitions[material.definition].fields:
      if field.name == name: return material.values[i].numbers[0]
    raiseAssert "Missing " & name & " uniform"
  proc dusk(): float32 = uniform("dusk")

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
  vm.step(FrameInput(pressed: {Key6}, timeMilli: 2500))
  doAssert vm.scene.camera.targetY > vm.scene.camera.eyeY and uniform("time") == 2.5
  let startY = vm.scene.camera.eyeY
  vm.step(FrameInput(dtMilli: 50, down: {KeySpace, KeyLeftShift}))
  doAssert abs(vm.scene.camera.eyeY - startY - 3.4) < 0.001
  for i in 0..<100:
    vm.step(FrameInput(dtMilli: 60, down: {KeySpace, KeyLeftShift}))
  doAssert vm.scene.camera.eyeY == 440
  for key in [Key2, Key3, Key5, Key4]:
    vm.step(FrameInput(pressed: {key}))
    doAssert vm.scene.camera != initial and dusk() == 1
  for i in 0..<220:
    vm.step(FrameInput(dtMilli: 100, down: {KeyQ, KeyLeftShift, KeyW}))
  doAssert vm.scene.camera.eyeY == 26.5 and vm.scene.camera.eyeZ == 1
  vm.step(FrameInput(pressed: {Key1, KeyT}))
  doAssert vm.scene.camera == initial and dusk() == 0

proc checkController(vm: NiftyVm) =
  func mask(button: GamepadButton): uint64 = 1'u64 shl button.ord
  template reset() = vm.step(FrameInput(pressed: {Key7}))
  reset()
  let start = vm.scene.camera
  vm.step(FrameInput(dtMilli: 50, down: {KeyW}))
  let walk = vm.scene.camera
  reset()
  vm.step(FrameInput(dtMilli: 50, down: {KeyW, KeyLeftShift}))
  let run = vm.scene.camera
  reset()
  vm.step(FrameInput(dtMilli: 50, down: {KeyW, KeyD}))
  let diagonal = vm.scene.camera

  # Feed the actual Paddy bridge. XInput and DirectInput use opposite
  # signs for Y on Windows, and the first connected slot can be nonzero.
  for id in [0, 5]:
    let up = when defined(windows): (if id < 4: 1'f else: -1'f)
             elif defined(macosx): 1'f
             else: -1'f
    var pad = Gamepad(id: id)
    template step() = vm.step(FrameInput(dtMilli: 50, gamepads: @[pad]))
    reset()
    pad.axes[GamepadLStickX.ord] = 0.09
    pad.axes[GamepadLStickY.ord] = -0.10
    pad.axes[GamepadRStickX.ord] = 0.12
    pad.axes[GamepadRStickY.ord] = -0.12
    step()
    doAssert vm.scene.camera == start

    pad = Gamepad(id: id)
    pad.axes[GamepadLStickY.ord] = up * 0.58
    step()
    let half = vm.scene.camera
    doAssert abs((half.targetX - start.targetX) * 2 - (walk.targetX - start.targetX)) < 0.002
    doAssert abs((half.targetZ - start.targetZ) * 2 - (walk.targetZ - start.targetZ)) < 0.002
    reset()
    pad.axes[GamepadLStickY.ord] = up
    step()
    doAssert vm.scene.camera == walk
    if id == 5:
      reset()
      vm.step(FrameInput(dtMilli: 50, gamepads: @[Gamepad(id: 0), pad]))
      doAssert vm.scene.camera == walk # An idle earlier slot can't block movement.
    vm.step(FrameInput(dtMilli: 50)) # Unplugging stops movement immediately.
    doAssert vm.scene.camera == walk

    reset()
    pad.axes[GamepadLStickX.ord] = 1
    step()
    doAssert vm.scene.camera == diagonal
    reset()
    vm.step(FrameInput(dtMilli: 50, gamepads: @[pad], down: {KeyW}))
    doAssert vm.scene.camera == walk
    pad.axes[GamepadLStickX.ord] = 0
    for button in [GamepadA, GamepadR2]:
      reset()
      pad.buttons = mask(button)
      step()
      doAssert vm.scene.camera == run
    reset()
    pad.buttons = 0
    pad.pressures[GamepadR2.ord] = 0.8
    step()
    doAssert vm.scene.camera == run

    # Orbit while stationary, then walk along the new camera heading.
    reset()
    pad = Gamepad(id: id)
    pad.axes[GamepadRStickX.ord] = 1
    pad.axes[GamepadRStickY.ord] = up
    step()
    let turned = vm.scene.camera
    doAssert turned.eyeX < start.eyeX and turned.eyeY < start.eyeY
    doAssert turned.targetX == start.targetX and turned.targetZ == start.targetZ
    pad = Gamepad(id: id, buttons: mask(GamepadUp))
    step()
    doAssert vm.scene.camera.eyeY < turned.eyeY
    pad.buttons = mask(GamepadDown)
    step()
    doAssert vm.scene.camera == turned
    pad = Gamepad(id: id)
    pad.axes[GamepadLStickY.ord] = up
    step()
    let moved = vm.scene.camera
    doAssert moved.targetX > walk.targetX and moved.targetZ > walk.targetZ

    # Both sticks in one frame should yield the same view as turning
    # first, then moving. Flight also accepts analog forward motion.
    reset()
    pad.axes[GamepadRStickX.ord] = 1
    pad.axes[GamepadRStickY.ord] = up
    step()
    doAssert vm.scene.camera == moved
    pad = Gamepad(id: id, pressed: mask(GamepadY))
    step()
    let flight = vm.scene.camera
    pad = Gamepad(id: id, buttons: mask(GamepadY) or mask(GamepadR1))
    step()
    doAssert vm.scene.camera.eyeY > flight.eyeY
    pad.buttons = mask(GamepadL1)
    step()
    doAssert vm.scene.camera == flight
    pad = Gamepad(id: id)
    pad.axes[GamepadLStickY.ord] = up
    step()
    doAssert vm.scene.camera.eyeX > flight.eyeX and vm.scene.camera.eyeZ < flight.eyeZ
    pad = Gamepad(id: id, pressed: mask(GamepadY))
    step()
    doAssert vm.scene.camera == moved

proc checkMenu(vm: NiftyVm) =
  doAssert vm.bundle.manifest.handlesEscape
  let lib = vm.bundle.shaders.materials
  let m = lib.instances[0]
  proc field(name: string, index = 0): float32 =
    for i, f in lib.definitions[m.definition].fields:
      if f.name == name: return m.values[i].numbers[index]
    raiseAssert "Missing uniform " & name
  template page(): float32 = field("menuState")
  template row(): float32 = field("menuState", 1)
  template press(button: GamepadButton) =
    vm.step(FrameInput(dtMilli: 40, gamepads: @[Gamepad(id: 0),
      Gamepad(id: 5, pressed: 1'u64 shl button.ord)]))
  vm.graphics.viewport = ivec2(960, 540)
  vm.step(FrameInput(pressed: {Key7}))
  let start = vm.scene.camera
  doAssert page() == 0
  vm.step(FrameInput(pressed: {KeyEscape}, captured: true))
  doAssert vm.graph.captureRequest == EndCapture and page() == 1 and row() == 0
  vm.step(FrameInput(dtMilli: 50, down: {KeyW, KeyRight}, pressed: {KeyF, KeyT}, mouseScrollMilli: 1000))
  doAssert vm.scene.camera == start and field("dusk") == 0 and field("actor", 3) == 1
  vm.step(FrameInput(pressed: {KeySpace}, dtMilli: 50))
  doAssert page() == 0 and vm.scene.camera == start and field("pose") == 0

  # Stick held on entry must cross neutral before it can move the cursor.
  var pad = Gamepad(id: 5, pressed: 1'u64 shl GamepadStart.ord)
  pad.axes[GamepadLStickY.ord] = when defined(macosx): -1'f else: 1'f
  template stick() = vm.step(FrameInput(dtMilli: 50, gamepads: @[pad]))
  stick()
  pad.pressed = 0
  stick()
  doAssert page() == 1 and row() == 0 and field("menuState", 3) == 1
  vm.step(FrameInput(gamepads: @[Gamepad(id: 5)]))
  stick()
  stick()
  doAssert row() == 1 and vm.scene.camera == start
  press(GamepadDown)
  press(GamepadA)
  doAssert page() == 1 and field("dusk") == 1 and row() == 2
  press(GamepadDown)
  press(GamepadA)
  doAssert page() == 3
  press(GamepadLeft)
  doAssert page() == 2
  press(GamepadA)
  doAssert page() == 3
  press(GamepadB)
  doAssert page() == 1 and row() == 3
  press(GamepadB)
  doAssert page() == 0 and vm.scene.camera == start and field("pose") == 0

  # Swap travel modes at the same spot. The on-foot view must survive
  # entering the menu from flight and returning to Rook.
  press(GamepadStart)
  press(GamepadDown)
  press(GamepadA)
  doAssert page() == 0 and field("actor", 3) == 0
  vm.step(FrameInput(pressed: {KeyEscape}))
  vm.step(FrameInput(pressed: {KeyDown}))
  vm.step(FrameInput(pressed: {KeyEnter}))
  doAssert page() == 0 and vm.scene.camera == start

  # The hit boxes track resizes, including the centered portrait layout.
  vm.step(FrameInput(pressed: {KeyEscape}))
  vm.graph.pointerX = 200
  vm.graph.pointerY = 314
  vm.step(FrameInput(pressed: {MouseLeft}))
  doAssert page() == 1 and row() == 2 and field("dusk") == 0
  vm.graphics.viewport = ivec2(480, 650)
  vm.graph.pointerX = 240
  vm.graph.pointerY = 415
  vm.step(FrameInput(pressed: {MouseLeft}))
  doAssert page() == 2
  vm.graph.pointerY = 508
  vm.graph.pointerX = 320
  vm.step(FrameInput(pressed: {MouseLeft}))
  doAssert page() == 1 and row() == 3
  vm.step(FrameInput(pressed: {KeyDown}))
  vm.step(FrameInput(pressed: {KeyEnter}))
  doAssert not vm.graph.closeRequested and field("menuState", 2) == 1
  press(GamepadB)
  doAssert page() == 1 and field("menuState", 2) == 0
  press(GamepadA)
  press(GamepadDown)
  doAssert row() == 0 and field("menuState", 2) == 0
  press(GamepadUp)
  press(GamepadA)
  doAssert not vm.graph.closeRequested
  press(GamepadA)
  doAssert vm.graph.closeRequested

for interpreted in [false, true]:
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  if not interpreted: checkIsland(vm)
  checkWalker(vm)
  checkFlight(vm)
  checkController(vm)
  checkMenu(vm)
echo "Sunvale terrain, clouds, lighting, walking, jumping, swimming, flight, Paddy and pause menu passed"
