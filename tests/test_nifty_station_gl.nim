## Render the actual Nifty game through a T-key cycle in a hidden GL window.
import std/[os, json]
import opengl, pixie, vmath, windy
import silky except FrameInput
import paddy/common
import polyworld/[niftyvm, niftyoverlay, stations, renderer, viewers]
import polyworld/backends/opengl/stationrenderer

proc main() =
  let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"], requireNative = true)
  defer: vm.close()
  vm.step(FrameInput(pressed: {KeyEnter}))
  let size = ivec2(1600, 900)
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
      scene.drawStation(vm.station, vm.bundle, size, target.framebuffer)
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
    let (eye, at, up) = vm.station.lens()
    let view = lookAt(eye, at, up)
    var elements: array[16, float32]
    for i in 0..<16: elements[i] = view[i div 4, i mod 4]
    writeFile("tmp/livetest/" & name & ".json",
      $(%*{"view": elements, "elapsed": vm.station.seconds, "size": [size.x, size.y],
           "fov": stationFov(size.x.float32 / size.y.float32)}))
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

  # Render the actual menu through the same Silky pass as the player.
  doAssert vm.reload(preserveState = false).ok
  let sk = newHudUi(window, newHudSources(newHudArt()))
  var overlay: ImageOverlay
  defer: overlay.release(sk)
  proc menuFrame(name: string, selected: StationMode, pads: seq[Gamepad] = @[]) =
    for i in 1..12:
      sk.beginGameUi(window, size)
      vm.graphics.viewport = sk.size.ivec2
      vm.step(FrameInput(dtMilli: 16, timeMilli: (i*16).int64, gamepads: pads))
      bindFrameTarget(target.framebuffer)
      scene.drawStation(vm.station, vm.bundle, size, target.framebuffer)
      overlay.draw(sk, vm.graphics)
      sk.finishUi()
    doAssert glGetError() == GL_NO_ERROR
    let shot = readFrameImage(size.x, size.y)
    for mode in StationMode:
      # Sample the paper between each pictogram and the station name.
      let pixel = shot[171, 403 + ord(mode)*92]
      if mode == selected: doAssert pixel.r > 230 and pixel.g > 220
      else: doAssert pixel.r < 110
    shot.writeFile("tmp/livetest/" & name & ".png")
    echo "Rendered ", name
  menuFrame("menu", Sunset)
  vm.step(FrameInput(gamepads: @[Gamepad(id: 0, pressed: 1'u64 shl GamepadDown.ord)]))
  menuFrame("menu_gamepad", Summer, @[Gamepad(id: 0)])
  doAssert vm.graphics.placements[^2].h > 60
  vm.step(FrameInput(pressed: {Key3}))
  for i in 1..70: vm.step(FrameInput(dtMilli: 100, timeMilli: i*100))
  doAssert vm.station.transit.source == Night
  vm.step(FrameInput(pressed: {KeyEscape}))
  menuFrame("menu_eclipse", Night)
main()
