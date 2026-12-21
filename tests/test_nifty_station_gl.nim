## Render the actual Nifty game through a T-key cycle in a hidden GL window.
import std/[os, json]
import opengl, pixie, vmath, windy
import polyworld/[niftyvm, stations, renderer, viewers]
import polyworld/backends/opengl/stationrenderer

proc main() =
  let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"])
  defer: vm.close()
  doAssert vm.bundle.shaders.stages.len == 24
  let size = ivec2(1600, 900)
  vm.graphics.viewport = size
  let window = newGameWindow("Station test", size, vsync = false, visible = false)
  defer: window.close()
  var target = newFrameTarget(size.x, size.y)
  var scene: StationRenderer
  defer:
    scene.close()
    target.destroyFrameTarget()
  createDir("tmp/livetest")
  var frame = 0
  var last: Image
  let initial = vm.station.fps
  proc step(tick: int, press = false, render = false, mouse = 0'i64) =
    vm.step(FrameInput(dtMilli: 16, frameIndex: frame, timeMilli: tick*16,
      mouseDeltaXMilli: mouse, pressed: if press: {KeyT} else: {}))
    inc frame
    if render:
      bindFrameTarget(target.framebuffer)
      doAssert vm.scene.commands.worldPass == StationPass
      scene.drawStation(vm.station, vm.bundle, vm.scene.camera, vm.scene.commands, size, target.framebuffer)
      doAssert glGetError() == GL_NO_ERROR

  proc checkFrame(name: string) =
    let shot = readFrameImage(size.x, size.y)
    var different, visible: int
    for i, pixel in shot.data:
      if pixel.r > 10 and pixel.g > 10 and pixel.b > 10: inc visible
      if last != nil and abs(pixel.g.int-last.data[i].g.int) > 16: inc different
    doAssert visible > shot.data.len div 3, name
    if last != nil: doAssert different > shot.data.len div 5, name
    last = shot
    if name.len == 0: return
    shot.writeFile("tmp/livetest/" & name & ".png")
    let view = vm.scene.camera.cameraMatrices(size).view
    var elements: array[16, float32]
    for i in 0..<16: elements[i] = view[i div 4, i mod 4]
    writeFile("tmp/livetest/" & name & ".json",
      $(%*{"view": elements, "elapsed": vm.station.seconds, "size": [size.x, size.y],
           "fov": vm.scene.camera.fov}))
    echo "Rendered ", name

  proc idle(name: string) =
    vm.station.fps = initial
    for i in 1..12: step(i, render = true)
    checkFrame(name)

  idle("sunset")
  for mode in [Summer, Night, Sunset]:
    vm.station.fps = initial
    let before = vm.station.transit
    for i in 1..210:
      # A pair of cancelling mouse deltas keeps the opening ticket in view.
      let mouse = if mode == Night and i <= 2: (3-2*i).int64 else: 0'i64
      step(i, press = i == 1, render = i in [1, 98, 150, 209], mouse = mouse)
      if i == 98:
        doAssert vm.station.transit.crossing
        checkFrame(if mode == Summer: "wave" else: "")
    doAssert vm.station.mode == mode
    doAssert vm.station.transit.source == mode and not vm.station.transit.crossing
    if mode == Night:
      for i in 211..320: step(i, render = i > 288)
      checkFrame("night")
      # Replay the same transition with no input to exercise the idle glance.
      vm.station.fps = initial
      vm.station.transit = before
      for i in 1..440: step(i, render = i == 98 or i > 408)
      checkFrame("sky")
    else:
      idle(if mode == Summer: "summer" else: "")
main()
