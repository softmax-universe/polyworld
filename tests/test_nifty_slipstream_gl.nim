## Check the real Silky draw list on a changing framebuffer. No reference
## screenshots are needed. Optionally build with -d:slipstreamScreenshots.
import std/math, opengl, vmath, windy
import silky except FrameInput
import polyworld/[niftyhud, niftymaterials, niftypack, niftyvm, renderer, viewers]
import polyworld/backends/opengl/niftymeshes
from polyworld/backends/opengl/renderer import readFrameImage
import pixie
when defined(slipstreamScreenshots):
  import std/os

proc checkPixels(sk: Silky) =
  let vertices = sk.drawer.layers[0]
  doAssert vertices.len > 0 and vertices.len mod 6 == 0
  for i in countup(0, vertices.high, 6):
    let
      top = vertices[i]
      bottom = vertices[i+2]
      extent = (bottom.pos - top.pos) * sk.uiScale
      texels = bottom.uv - top.uv
      origin = top.pos * sk.uiScale
    doAssert dist(extent, texels) < 0.002, $extent & " vs " & $texels
    doAssert dist(origin, vec2(round(origin.x),round(origin.y))) < 0.002, $origin

proc main() =
  let
    vm = initNiftyVm("examples/nifty_slipstream/game")
    window = newGameWindow("Slipstream HUD", ivec2(640,480), vsync=false, visible=false)
    design = vm.graph.hud
    sk = newHudUi(window, design.hudSources())
  defer:
    vm.close()
    window.close()
  sk.bindHud(vm.graph)
  var gpu: MaterialRenderer
  defer: gpu.close()
  gpu.linkMaterials(vm.bundle.shaders)

  proc draw(name: string, size: IVec2, zoom: float32, input = FrameInput()) =
    let
      previous = sk.builder
      density = design.fitScale(size, zoom)
    var target = newFrameTarget(size.x, size.y)
    defer: target.destroyFrameTarget()
    bindFrameTarget(target.framebuffer)
    setRenderViewport(size)
    sk.beginHud(window, size, vm.graph, zoom)
    doAssert sk.uiScale == density
    doAssert (sk.builder == previous) == (previous.rasterScale == density)
    for vector in design.vectors:
      let entry = sk.atlas.entries[vector.name]
      doAssert entry.rasterScale == density
      doAssert entry.width.int == round(vector.size.x*density).int
      doAssert entry.height.int == round(vector.size.y*density).int
    for font in ["Bold","Hud"]:
      doAssert sk.atlas.fonts[font].rasterScale == density
    vm.graphics.viewport = sk.size.ivec2
    vm.step(input)
    sk.checkPixels()
    let cam = cameraMatrices(vm.scene.camera, size)
    glClearColor(0,0,0,1)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    for cmd in vm.scene.commands:
      gpu.drawMaterial(cmd, cam.view, cam.projection)
    sk.prepareUi()
    sk.finishUi()
    doAssert glGetError() == GL_NO_ERROR
    when defined(slipstreamScreenshots):
      let outDir = "tmp/livetest/slipstream"
      createDir(outDir)
      readFrameImage(size.x,size.y).writeFile(outDir / (name & ".png"))
    echo name, " ", size, " at ", density

  proc checkShafts() =
    # Draw just the dust pass at launch. Keep the camera, light, noise
    # and time fixed while changing one projected body at a time.
    let
      size = ivec2(640,360)
      sky = vm.scene.commands[0]
      lib = vm.bundle.shaders.materials
      mat = lib.instances[sky.meshMaterial-1]
      cam = cameraMatrices(vm.scene.camera, size)
    var target = newFrameTarget(size.x, size.y)
    defer: target.destroyFrameTarget()
    bindFrameTarget(target.framebuffer)
    setRenderViewport(size)
    proc dust(): Image =
      glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
      gpu.drawMaterial(sky, cam.view, cam.projection)
      return readFrameImage(size.x,size.y)
    let before = dust()
    var checks = 0
    for i, field in lib.definitions[mat.definition].fields:
      if field.name notin ["r0", "heading"]: continue
      let saved = mat.values[i]
      let rock = field.name == "r0"
      if rock: mat.values[i] = MaterialValue()
      else: mat.values[i].numbers = [1'f32,0,0,0]
      let after = dust()
      mat.values[i] = saved
      # Sample the down-sun side, clear of both mesh silhouettes.
      let y0 = if rock: 85 else: 190
      var changed = 0
      for y in y0..<y0+100:
        for x in 100..<260:
          let delta = int(after[x,y].r)-int(before[x,y].r)
          if (if rock: delta else: abs(delta)) > 3: inc changed
      doAssert changed > 100, field.name & " shadow pixels " & $changed
      inc checks
    doAssert checks == 2 and glGetError() == GL_NO_ERROR

  draw("deck-base", ivec2(1280,720), 1)
  draw("deck-half", ivec2(1280,720), 0.5)
  draw("deck-small", ivec2(800,450), 1)
  draw("deck-zoomed-out", ivec2(1280,720), 0.75)
  draw("deck-retina", ivec2(2560,1440), 1)
  draw("deck-4k", ivec2(3840,2160), 1)
  draw("deck-fractional", ivec2(1536,864), 1)
  draw("deck-portrait", ivec2(720,1080), 1)
  draw("deck-combat", ivec2(1536,864), 1, FrameInput(pressed: {KeyEnter}))
  checkShafts()
  draw("deck-far", ivec2(1536,864), 1, FrameInput(mouseScrollMilli: -8000))
  draw("deck-squad", ivec2(1536,864), 1, FrameInput(pressed: {Key5}))
  draw("deck-squad-portrait", ivec2(720,1080), 1)
  draw("deck-resume", ivec2(1536,864), 1, FrameInput(pressed: {KeyEscape}))

main()
