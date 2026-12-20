## Exercise the Nifty camera presets and free flight for a short native reel.
import std/[os, osproc, streams]
import opengl, vmath, windy, pixie
import polyworld/[niftyvm, renderer, viewers]
import polyworld/backends/opengl/oceanrenderer

proc main() =
  let vm = initNiftyVm("examples/nifty_poseidon/game", [], requireNative=true)
  defer: vm.close()
  let size = ivec2(1280,720)
  let window = newGameWindow("Poseidon",size,vsync=false,visible=false,openglVersion=OpenGL4Dot3)
  defer: window.close()
  var target = newFrameTarget(size.x,size.y)
  var scene: OceanRenderer
  defer:
    scene.close()
    target.destroyFrameTarget()
  const file = "tmp/livetest/poseidon.ogv"
  createDir("tmp/livetest")
  let encoder = startProcess("ffmpeg",args=["-hide_banner","-loglevel","error","-y",
    "-f","rawvideo","-pixel_format","rgba","-video_size","1280x720",
    "-framerate","30","-i","pipe:0","-an","-c:v","libtheora","-pix_fmt","yuv420p","-q:v","9",file],
    options={poUsePath,poStdErrToStdOut})
  defer: encoder.close()
  for frame in 0..<600:
    var keys: set[Button]
    case frame
    of 120: keys = {Key3,KeyP,KeyT}
    of 240: keys = {Key2,KeyT}
    of 360: keys = {Key5,KeyP}
    of 510: keys = {Key1,KeyT}
    else: discard
    let ms = (frame+1)*1000 div 30
    vm.step(FrameInput(frameIndex: frame,timeMilli: ms,dtMilli: ms-frame*1000 div 30,
      keyUp: (frame in 120..239).int64,pressed: keys))
    bindFrameTarget(target.framebuffer)
    scene.drawOcean(vm.ocean, vm.bundle, vm.scene.camera, vm.scene.commands[0], size, target.framebuffer)
    doAssert glGetError()==GL_NO_ERROR
    let img = readFrameImage(size.x,size.y)
    encoder.inputStream.writeData(img.data[0].addr,img.data.len*4)
  encoder.inputStream.close()
  let errors = encoder.outputStream.readAll()
  doAssert encoder.waitForExit()==0, errors
  echo "Saved ",file

main()
