import std/[os, unittest]
import vmath
import polyworld/[niftyvm, stations, niftypack]
from windy/common import Button

suite "Ground-level walking":
  test "the front moves for 3.35 seconds, night holds and the train restarts":
    let s = Station()
    s.spawn(2, 10, 0, 0)
    proc tick(count: int) =
      for i in 0..<count:
        s.advance(0.05, vec2(0), vec2(0), false, false)
    s.mode = Summer
    tick(33)
    check s.transit.crossing
    check abs(s.transit.elapsed-1.65) < 0.0001
    tick(34)
    check not s.transit.crossing
    check s.transit.source == Summer
    s.mode = Night
    tick(67)
    check s.transit.source == Night
    check s.transit.eclipse.y == 1
    check s.transit.eclipse.w == 10
    let train = s.transit.railSeconds
    tick(600)
    check s.transit.motion > 30
    check abs(s.transit.eclipse.z-1) < 0.0001
    check s.transit.railSeconds == train
    s.mode = Sunset
    tick(67)
    check s.transit.railSeconds > train
    check s.transit.source == Sunset
    check s.transit.eclipse.y == 0
    check s.fps.position == vec2(2,10)

  test "the idle glance releases at the current angle on movement or mouse input":
    for input in ["walk", "mouse", "crouch"]:
      let s = Station()
      s.spawn(2, 10, 0, 0)
      s.mode = Night
      for i in 1..45: s.advance(0.05, vec2(0), vec2(0), false, false)
      let angle = vec2(s.fps.yaw, s.fps.pitch)
      check angle.x < -0.1 and angle.y > 0.05
      let walk = if input == "walk": vec2(0,1) else: vec2(0)
      let mouse = if input == "mouse": vec2(5,0) else: vec2(0)
      s.advance(0.05, walk, mouse, false, input == "crouch")
      for i in 1..50: s.advance(0.05, vec2(0), vec2(0), false, false)
      check abs(s.fps.yaw - (angle.x - mouse.x*0.00192)) < 0.0001
      check abs(s.fps.pitch - angle.y) < 0.0001
      check s.transit.source == Night

  test "rapid T taps reverse a partial crossing while walking":
    let s = Station()
    s.spawn(2, 10, 0, 0)
    s.mode = Summer
    for i in 1..8: s.advance(0.05, vec2(0,1), vec2(0), false, false)
    s.mode = Night
    s.advance(0.05, vec2(0,1), vec2(2,0), false, false)
    check abs(s.transit.elapsed - 0.35) < 0.0001
    check s.fps.yaw < 0
    check s.fps.position.y < 10
    for i in 1..80: s.advance(0.05, vec2(0), vec2(0), false, false)
    check s.transit.source == Night
    check not s.transit.crossing

  test "keep the player on the platform, even at sprint speed":
    let s = Station()
    s.spawn(3, -53, 0, 0)
    for i in 0..12:
      s.advance(0.1, vec2(1, 1), vec2(0), true, false)
    check abs(s.fps.position.x-3.433) < 0.0001
    check abs(s.fps.position.y+53.34) < 0.0001

  test "slide along a thin sign and resolve a spawn inside it":
    let s = Station()
    s.model.obstacles.add Obstacle(w: 0.01, d: 1)
    s.spawn(-0.5, 0, 0, 0)
    for i in 0..3:
      s.advance(0.1, vec2(1, 1), vec2(0), true, false)
    check s.fps.position.x < -0.257
    check s.fps.position.y < -0.45
    s.spawn(0, 0, 0, 0)
    check abs(s.fps.position.x) >= 0.257

  test "reject unsupported and oversized texture data":
    expect NiftyPackError:
      discard StationTexture(format: "rgb", w: 2, h: 2, levels: 1).textureBytes()
    expect NiftyPackError:
      discard StationTexture(format: "rgba", w: high(int), h: 2, levels: 1).textureBytes()

  test "native station script and the baked pack":
    if not fileExists("tmp/tokyo_art/station.json"):
      skip()
    else:
      let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"], requireNative = true)
      defer: vm.close()
      check vm.station.model.obstacles.len == 31
      check vm.station.model.scenes[1].len > 50
      vm.step(FrameInput(pressed: {KeyEnter}, dtMilli: 16))
      check vm.graph.captureRequest == StartCapture
      check vm.station.mode == Sunset
      let start = vm.station.fps.position
      vm.step(FrameInput(pressed: {KeyT}, dtMilli: 16))
      check vm.station.mode == Summer
      vm.step(FrameInput(down: {KeyT}, dtMilli: 16))
      check vm.station.mode == Summer
      check vm.station.fps.position == start
      vm.step(FrameInput(pressed: {KeyT}, dtMilli: 16))
      check vm.station.mode == Night
      vm.step(FrameInput(pressed: {KeyT}, dtMilli: 16))
      check vm.station.mode == Sunset
      for i in 0..24: vm.step(FrameInput(keyUp: 1, dtMilli: 40))
      check vm.station.fps.position.y < start.y - 1.4
      let moved = vm.station.fps.position
      vm.step(FrameInput(pressed: {KeyT}, mouseDeltaXMilli: 81000, dtMilli: 0))
      check vm.station.fps.position == moved
      vm.step(FrameInput(mouseDeltaXMilli: 81000, dtMilli: 50, down: {KeyC}))
      check vm.station.fps.yaw < 0
      check vm.scene.camera.eyeY < 1.4
      let before = vm.station.fps.position
      let crossing = vm.station.transit
      check vm.reload().ok
      vm.step(FrameInput(dtMilli: 0))
      check vm.station.transit == crossing
      check vm.station.fps.position == before
      check vm.station.mode == Summer
      check vm.reload(preserveState = false).ok
      vm.step(FrameInput(dtMilli: 0))
      check vm.station.fps.position == start
      check vm.station.mode == Sunset
      check vm.graph.captureRequest == EndCapture

  test "the station menu selects a destination without moving the player":
    if not fileExists("tmp/tokyo_art/station.json"):
      skip()
    else:
      let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"], requireNative = true)
      defer: vm.close()
      proc press(key: Button) =
        vm.step(FrameInput(pressed: {key}, dtMilli: 80))
      vm.graphics.viewport = ivec2(1600, 900)
      let start = vm.station.fps.position
      check vm.graph.handlesEscape
      press(MouseLeft) # outside the menu
      check vm.graph.captureRequest == EndCapture
      check vm.graphics.placements.len == 8
      vm.graph.pointerX = 200
      vm.graph.pointerY = 495 # Summer
      vm.step(FrameInput(dtMilli: 50, keyUp: 1))
      # Keyboard focus takes priority over a stationary pointer.
      press(KeyDown)
      check vm.station.mode == Sunset
      check vm.station.fps.position == start
      press(KeyEnter)
      check vm.station.mode == Night
      check vm.station.transit.crossing
      check vm.graph.captureRequest == StartCapture
      check vm.graphics.placements[0].opacity < 255
      vm.step(FrameInput(dtMilli: 90, keyUp: 1))
      check vm.graphics.placements.len == 0
      let moved = vm.station.fps.position
      let yaw = vm.station.fps.yaw
      let elapsed = vm.station.transit.elapsed
      check moved != start
      press(KeyEscape)
      check vm.graph.captureRequest == EndCapture
      vm.step(FrameInput(pressed: {KeyUp}, dtMilli: 80, keyUp: 1, mouseDeltaXMilli: 81000))
      check vm.station.fps.position == moved
      check vm.station.fps.yaw == yaw
      check vm.station.transit.elapsed > elapsed
      press(KeyEscape) # resume without confirming the highlighted ticket
      check vm.station.mode == Night
      check vm.graph.captureRequest == StartCapture
      check vm.station.fps.position == moved
      press(KeyEscape)
      # Resize while open, then click each destination.
      vm.graphics.viewport = ivec2(800, 450)
      vm.graph.pointerX = 100
      for destination in [Sunset, Summer, Night]:
        vm.graph.pointerY = 201 + ord(destination) * 46
        press(MouseLeft)
        check vm.station.mode == destination
        check vm.graph.captureRequest == StartCapture
        check vm.station.fps.position == moved
        press(KeyEscape)
      check not vm.graph.closeRequested
      press(KeyQ)
      check vm.graph.closeRequested
