## Match the fixed-step WebGPU captures. Each preset is selected by the game.
import std/[math, os]
import opengl, vmath, windy, pixie
import polyworld/[niftyvm, oceans, renderer, viewers]
import polyworld/backends/opengl/oceanrenderer

proc main() =
  let vm = initNiftyVm("examples/nifty_poseidon/game", [], requireNative = true)
  defer: vm.close()
  let size = ivec2(1600,900)
  let window = newGameWindow("Ocean rendering", size, vsync=false, visible=false, openglVersion=OpenGL4Dot3)
  defer: window.close()
  var target = newFrameTarget(size.x,size.y)
  var ocean: OceanRenderer
  defer:
    ocean.close()
    target.destroyFrameTarget()
  createDir("tmp/livetest")
  var frame = 0
  proc render(keys: set[Button], dt: int, viewport: IVec2) =
    vm.step(FrameInput(frameIndex: frame, timeMilli: round(vm.ocean.time*1000).int64+dt,
      dtMilli: dt, pressed: keys))
    inc frame
    bindFrameTarget(target.framebuffer)
    doAssert vm.scene.commands.worldPass == OceanPass
    ocean.drawOcean(vm.ocean, vm.bundle, vm.scene.camera, vm.scene.commands[0], viewport, target.framebuffer)
    doAssert glGetError() == GL_NO_ERROR
  var last: Image
  proc capture(name: string, keys: set[Button], dt=0) =
    render(keys,dt,size)
    doAssert abs(vm.ocean.time-(if name=="under": 4.0 else: 8.0))<0.00001
    let img = readFrameImage(size.x,size.y)
    var visible, changed, glints: int
    for i,p in img.data:
      if p.b>20 and p.g>10: inc visible
      if i div size.x > 600 and i mod size.x > 800 and p.r>220: inc glints
      if last != nil and abs(last.data[i].g.int-p.g.int)>10: inc changed
    img.writeFile("tmp/livetest/" & name & ".png")
    echo "Rendered ",name
    doAssert visible > img.data.len div 5, name
    # A broken Z slope leaves the geometry and foam intact but loses the
    # specular highlights across the foreground of the default view.
    if name=="swell": doAssert glints>1000
    if last != nil: doAssert changed > img.data.len div 8, name
    last = img
  for i in 1..99: render({},40,ivec2(0))
  capture("under",{KeyT,Key4},40)
  for i in 1..99: render({},40,ivec2(0))
  capture("swell",{Key1},40)
  capture("sun",{KeyT,Key5})
  capture("deck",{Key2,KeyP})
  capture("aerial",{Key3,KeyT})
  render({Key1},40,ivec2(960,540))
  doAssert vm.ocean.time > 8
main()
