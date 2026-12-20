import std/[os, unittest]
import vmath
import polyworld/[niftyvm, stations, niftypack]
from windy/common import Button

suite "Ground-level walking":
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
      vm.step(FrameInput(pressed: {MouseLeft}, dtMilli: 16))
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
      check vm.reload().ok
      vm.step(FrameInput(dtMilli: 0))
      check vm.station.fps.position == before
      check vm.station.mode == Summer
      check vm.reload(preserveState = false).ok
      vm.step(FrameInput(dtMilli: 0))
      check vm.station.fps.position == start
      check vm.station.mode == Sunset
