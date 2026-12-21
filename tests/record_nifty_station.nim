## Render a short T-key cycle from the real Nifty VM. Only ffmpeg with
## libtheora is required in addition to the native GL test dependencies.
import std/[math, os, osproc, streams]
import opengl, pixie, vmath, windy
import polyworld/[niftyvm, stations, renderer, viewers]
import polyworld/backends/opengl/stationrenderer

proc ease(t, a, b: float): float =
  let x = clamp((t-a)/(b-a), 0.0, 1.0)
  x*x*(3-2*x)

proc main() =
  const file = "tmp/livetest/transitions.ogv"
  let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"])
  defer: vm.close()
  let size = ivec2(1280, 720)
  vm.graphics.viewport = size
  vm.step(FrameInput(pressed: {KeyEnter}))
  let window = newGameWindow("Kōenji station", size, vsync = false, visible = false)
  defer: window.close()
  var target = newFrameTarget(size.x, size.y)
  var scene: StationRenderer
  defer:
    scene.close()
    target.destroyFrameTarget()
  createDir("tmp/livetest")
  let encoder = startProcess("ffmpeg", args = ["-hide_banner", "-loglevel", "error", "-y",
    "-f", "rawvideo", "-pixel_format", "rgba", "-video_size", "1280x720",
    "-framerate", "30", "-i", "pipe:0", "-an", "-c:v", "libtheora",
    "-pix_fmt", "yuv420p", "-q:v", "9", file], options = {poUsePath, poStdErrToStdOut})
  defer: encoder.close()
  var lastX, lastY: float
  for frame in 0..<660:
    # Let the eclipse guide the camera first. Then walk through the tickets
    # and look back up in time to see the disk collapse.
    let
      t = frame.float/30
      x = 0.52*ease(t,12.5,14.1) - 0.64*ease(t,15.1,16.8) + 0.55*ease(t,19.2,21.5)
      y = -0.34*ease(t,12.5,14.1) + 0.47*ease(t,15.1,16.8) - 0.38*ease(t,19.2,21.5)
      ms = ((frame+1)*1000) div 30
      press = frame in [24, 156, 513]
    vm.step(FrameInput(dtMilli: ms-(frame*1000 div 30), timeMilli: ms, frameIndex: frame,
      pressed: if press: {KeyT} else: {},
      mouseDeltaXMilli: round((lastX-x)/0.00192*1000).int64,
      mouseDeltaYMilli: round((lastY-y)/0.00192*1000).int64,
      keyUp: (t>13.2 and t<15.35).int64))
    lastX = x
    lastY = y
    bindFrameTarget(target.framebuffer)
    scene.drawStation(vm.station, vm.bundle, vm.scene.camera, vm.scene.commands, size, target.framebuffer)
    doAssert glGetError() == GL_NO_ERROR
    let img = readFrameImage(size.x, size.y)
    encoder.inputStream.writeData(img.data[0].addr, img.data.len*4)
    if press: echo "T at ", t, " s, heading to ", vm.station.mode
  doAssert vm.station.transit.source == Sunset and not vm.station.transit.crossing
  encoder.inputStream.close()
  let errors = encoder.outputStream.readAll()
  doAssert encoder.waitForExit() == 0, errors
  echo "Saved ", file

main()
