## Match the fixed-step WebGPU captures. Each preset is selected by the game.
import std/[math, os, strutils, tempfiles]
import opengl, vmath, windy, pixie
import polyworld/[niftypack, niftyvm, oceans, renderer, viewers]
import polyworld/backends/opengl/oceanrenderer

proc main() =
  createDir("tmp/livetest")
  let game = createTempDir("poseidon_", "", "tmp/livetest")
  defer: removeDir(game)
  copyDir("examples/nifty_poseidon/game", game)
  let vm = initNiftyVm(game)
  defer: vm.close()
  doAssert vm.bundle.shaders.stages.len == 8
  let size = ivec2(1600,900)
  let window = newGameWindow("Ocean rendering", size, vsync=false, visible=false, openglVersion=OpenGL4Dot3)
  defer: window.close()
  var target = newFrameTarget(size.x,size.y)
  var ocean: OceanRenderer
  defer:
    ocean.close()
    target.destroyFrameTarget()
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

  # Exercise the same live shader path as the player, including rollback.
  let path = game / "shaders.nifty"
  let source = readFile(path)
  let start = source.find("shader oceanResolve:")
  let stop = source.find("shader oceanSpectrum:")
  doAssert start >= 0 and stop > start
  let red = source[0 ..< start] & """
shader oceanResolve:
  include fullscreen
  proc fragment(hdr: Uniform[Sampler2DMS], color: var Vec4) =
    color = vec4(1.0, 0.0, 0.0, 1.0)

""" & source[stop .. ^1]
  let runtime = vm.mainRuntime
  let state = vm.ocean
  let time = state.time
  proc edit(text: string): ReloadResult =
    writeFile(path, text)
    result = vm.reload(linkShaders = proc(shaders: GameShaders) = ocean.linkShaders(shaders))
    doAssert vm.mainRuntime == runtime and vm.ocean == state and vm.ocean.time == time
  proc isRed(): bool =
    render({}, 0, size)
    let img = readFrameImage(size.x, size.y)
    let p = img.data[img.data.len div 2 + size.x div 2]
    p.r == 255 and p.g == 0 and p.b == 0
  let loaded = edit(red)
  doAssert loaded.ok and loaded.reusedRuntime, loaded.error
  doAssert isRed()
  let active = vm.mainProgram
  # The GPU removes unused fields. Check the Nifty declaration even when
  # OpenGL reports no location, and keep the previous GPU and VM together.
  let wrongType = edit(red.replace("hdr: Uniform[Sampler2DMS]", "hdr: Uniform[float32]"))
  doAssert not wrongType.ok and "oceanResolve.hdr" in wrongType.error, wrongType.error
  doAssert vm.mainProgram == active and isRed()
  let missing = edit(red.replace("hdr: Uniform[Sampler2DMS], ", ""))
  doAssert not missing.ok and "oceanResolve.hdr" in missing.error, missing.error
  doAssert vm.mainProgram == active and isRed()
  let extra = edit(red.replace("hdr: Uniform[Sampler2DMS]", "hdr: Uniform[Sampler2DMS], tint: Uniform[Vec3]"))
  doAssert not extra.ok and "oceanResolve.tint" in extra.error, extra.error
  doAssert vm.mainProgram == active and isRed()
  # Restore the resolve pass but break a later compute pass. The staged
  # replacement must be discarded, leaving the red pass live.
  let failed = edit(source.replace("shader oceanWaves:", "shader missingWaves:"))
  doAssert not failed.ok and "oceanWaves" in failed.error
  doAssert vm.mainProgram == active and isRed()

  # This interface is valid Nifty but exceeds the device's output limit.
  var limit: GLint
  glGetIntegerv(GL_MAX_DRAW_BUFFERS, limit.addr)
  var arguments, writes: string
  for i in 0 .. limit.int:
    let name = "channel" & $i
    arguments.add name & ": var Vec4, "
    writes.add "    " & name & " = vec4(1.0)\n"
  let bad = source[0 ..< start] & "shader oceanResolve:\n  include fullscreen\n" &
    "  proc fragment(hdr: Uniform[Sampler2DMS], " & arguments & ") =\n" & writes & source[stop .. ^1]
  let rejected = edit(bad)
  doAssert not rejected.ok and "Nifty shader oceanResolve: OpenGL" in rejected.error, rejected.error
  doAssert vm.mainProgram == active and isRed()
  let restored = edit(source)
  doAssert restored.ok and restored.reusedRuntime, restored.error
  doAssert not isRed()
  echo "Live shader edit, failed edit and recovery passed"
main()
