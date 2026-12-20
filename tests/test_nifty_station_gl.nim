## Render the actual Nifty game through a T-key cycle in a hidden GL window.
import std/[os, json]
import opengl, pixie, vmath, windy
import polyworld/[niftyvm, stations, renderer, viewers]
import polyworld/backends/opengl/stationrenderer

proc main() =
  let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"], requireNative = true)
  defer: vm.close()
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
  proc draw(keys: set[Button]) =
    vm.step(FrameInput(dtMilli: 16, frameIndex: frame, timeMilli: (frame mod 12+1)*16, pressed: keys))
    bindFrameTarget(target.framebuffer)
    scene.drawStation(vm.station, vm.bundle, size, target.framebuffer)
    doAssert glGetError() == GL_NO_ERROR
    inc frame
  var last: Image
  let initial = vm.station.fps
  for index, name in ["sunset", "summer", "night", "sunset"]:
    # Each browser reference starts from the same idle camera and clock.
    vm.station.fps = initial
    for i in 0..<12:
      draw(if index > 0 and i == 0: {KeyT} else: {})
    doAssert vm.station.mode.ord == index mod 3
    let shot = readFrameImage(size.x, size.y)
    var different, visible: int
    for i, pixel in shot.data:
      if pixel.r > 10 and pixel.g > 10 and pixel.b > 10: inc visible
      if last != nil and abs(pixel.g.int-last.data[i].g.int) > 16: inc different
    doAssert visible > shot.data.len div 3
    if last != nil: doAssert different > shot.data.len div 5
    last = shot
    if index < 3:
      shot.writeFile("tmp/livetest/" & name & ".png")
      let (eye, at, up) = vm.station.lens()
      let view = lookAt(eye, at, up)
      var elements: array[16, float32]
      for i in 0..<16: elements[i] = view[i div 4, i mod 4]
      writeFile("tmp/livetest/" & name & ".json",
        $(%*{"view": elements, "elapsed": vm.station.seconds, "size": [size.x, size.y],
             "fov": stationFov(size.x.float32 / size.y.float32)}))
    echo "Rendered ", name
main()
