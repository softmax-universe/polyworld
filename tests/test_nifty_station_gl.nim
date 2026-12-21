## Render the actual Nifty game through a T-key cycle in a hidden GL window.
import std/[os, json, strutils, tables]
import opengl, pixie, vmath, windy
import silky except FrameInput
import paddy/common
import polyworld/[niftyoverlay, niftyhud]
import polyworld/[niftypack, niftyvm, stations, renderer, viewers]
import polyworld/backends/opengl/[niftyprograms, stationrenderer]
from polyworld/backends/opengl/passapi import destroy
from nifty/loader import compileShaders

proc checkUniformSlots() =
  # Keep the same interface, reorder its declarations and activate a uniform
  # that was optimized out. Neither pass may consult the name table at draw time.
  const source = """
shader stationCrossing:
  proc vertex() =
    gl_Position = vec4(0, 0, 0, 1)
  proc fragment(age: Uniform[float32], time: Uniform[float32],
                present: Uniform[Sampler2D], ruins: Uniform[Sampler2D],
                erosion: Uniform[Sampler2D], color: var Vec4) =
    color = vec4(age)
"""
  let changed = source.replace("age: Uniform[float32], time: Uniform[float32]",
    "time: Uniform[float32], age: Uniform[float32]").replace("vec4(age)", "vec4(age + time)")
  var pass: StationCrossingPass
  var active: GameShaders
  defer:
    glUseProgram(0)
    pass.program.destroy()
  for i, text in [source, changed]:
    active.linkPasses(GameShaders(stages: compileShaders(text)), [pass.slot])
    glUseProgram(pass.handle)
    let age = glGetUniformLocation(pass.handle, "age")
    let time = glGetUniformLocation(pass.handle, "time")
    doAssert age >= 0 and (time >= 0) == (i == 1)
    pass.program.uniforms.clear()
    when defined(nimAllocStats):
      let before = getAllocStats()
    for j in 1..10_000:
      pass.uniforms.age = j.float32
      pass.uniforms.time = -j.float32
    when defined(nimAllocStats):
      let delta = getAllocStats() - before
      doAssert delta == default(AllocStats), $delta
      echo "20,000 uniform assignments ", delta
    var value: GLfloat
    glGetUniformfv(pass.handle, age, value.addr)
    doAssert value == 10_000
    if time >= 0:
      glGetUniformfv(pass.handle, time, value.addr)
      doAssert value == -10_000
    doAssert glGetError() == GL_NO_ERROR

proc main() =
  let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"])
  defer: vm.close()
  doAssert vm.bundle.shaders.stages.len == 24
  let size = ivec2(1600, 900)
  vm.graphics.viewport = size
  vm.step(FrameInput(pressed: {KeyEnter}))
  let window = newGameWindow("Station test", size, vsync = false, visible = false)
  defer: window.close()
  checkUniformSlots()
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
    if name.len == 0 or "--check-only" in commandLineParams(): return
    shot.writeFile("tmp/livetest/" & name & ".png")
    let view = vm.scene.camera.cameraMatrices(size).view
    var elements: array[16, float32]
    for i in 0..<16: elements[i] = view[i div 4, i mod 4]
    writeFile("tmp/livetest/" & name & ".json",
      $(%*{"view": elements, "elapsed": vm.station.seconds, "size": [size.x, size.y],
           "fov": vm.scene.camera.fov}))
    echo "Rendered ", name

  proc checkDebugViews() =
    # Freeze the camera, motion and train so differences come from the controls.
    let s = vm.station
    let saved = s.rendering
    defer: s.rendering = saved
    proc draw(settings: StationRendering): Image =
      s.rendering = settings
      bindFrameTarget(target.framebuffer)
      scene.drawStation(s, vm.bundle, vm.scene.camera, vm.scene.commands, size, target.framebuffer)
      var polygon: array[2, GLint]
      glGetIntegerv(GL_POLYGON_MODE, polygon[0].addr)
      doAssert polygon[0] == GL_FILL.GLint and glIsEnabled(GL_POLYGON_OFFSET_LINE) == GL_FALSE
      doAssert glGetError() == GL_NO_ERROR
      readFrameImage(size.x, size.y)

    proc changed(a, b: Image): int =
      for i, p in a.data:
        let q = b.data[i]
        if abs(p.r.int-q.r.int) + abs(p.g.int-q.g.int) + abs(p.b.int-q.b.int) > 3:
          inc result

    var base = DefaultStationRendering
    base.taa = false
    let full = draw(base)
    template verify(field: untyped, setting: untyped) =
      block:
        var options = base
        options.field = setting
        let count = changed(full, draw(options))
        doAssert count > full.data.len div 1000, astToStr(field) & " changed " & $count & " pixels"
    verify(shadows, false)
    verify(ao, false)
    verify(effects, false)
    verify(normalMaps, false)
    verify(taa, true)
    if s.mode == Summer: verify(water, false)
    verify(view, LightingOnly)
    var options = base
    options.view = WorldNormals
    let normals = draw(options)
    var unitNormals, lines, background: int
    for p in normals.data:
      let x = p.r.int * 2 - 255
      let y = p.g.int * 2 - 255
      let z = p.b.int * 2 - 255
      if abs(x*x + y*y + z*z - 255*255) < 2000: inc unitNormals
    doAssert unitNormals > normals.data.len div 3, $unitNormals
    options.view = Wireframe
    let wire = draw(options)
    for p in wire.data:
      if p.r < 110 and p.g > 200 and p.b > 200: inc lines
      if p.r < 12 and p.g < 20 and p.b < 30: inc background
    doAssert lines > 1000 and background > wire.data.len div 4, $[lines, background]
    doAssert changed(full, draw(base)) == 0, "Debug state leaked into the regular render"
    # Re-enable TAA after a raw view. Its first sample must start fresh.
    let first = draw(saved)
    discard draw(saved)
    discard draw(options)
    doAssert changed(first, draw(saved)) == 0, "Old TAA samples survived a view change"
    echo "Station debug views and switches passed in ", s.mode

  proc idle(name: string) =
    vm.station.fps = initial
    for i in 1..12: step(i, render = true)
    checkFrame(name)

  idle("sunset")
  checkDebugViews()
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
      if mode == Summer: checkDebugViews()

  # Render the actual menu through the same Silky pass as the player.
  doAssert vm.reload(preserveState = false).ok
  let sk = newHudUi(window, vm.graph.hud.hudSources())
  var overlay: ImageOverlay
  defer: overlay.release(sk)
  proc menuFrame(name: string, selected: StationMode, pads: seq[Gamepad] = @[]) =
    for i in 1..12:
      sk.beginHud(window, size, vm.graph, 1)
      vm.graphics.viewport = sk.size.ivec2
      vm.step(FrameInput(dtMilli: 16, timeMilli: (i*16).int64, gamepads: pads))
      bindFrameTarget(target.framebuffer)
      scene.drawStation(vm.station, vm.bundle, vm.scene.camera, vm.scene.commands, size, target.framebuffer)
      overlay.draw(sk, vm.graphics)
      sk.finishUi()
    doAssert glGetError() == GL_NO_ERROR
    let shot = readFrameImage(size.x, size.y)
    for mode in StationMode:
      # Sample the paper between each pictogram and the station name.
      let pixel = shot[171, 403 + ord(mode)*92]
      if mode == selected: doAssert pixel.r > 230 and pixel.g > 220
      else: doAssert pixel.r < 110
    if "--check-only" in commandLineParams(): return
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
