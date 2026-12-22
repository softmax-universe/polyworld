## A bent HUD must show each pixel exactly where the pointer mapper finds it.
import std/[os, tempfiles, strutils]
import opengl, silky, vmath, windy
import polyworld/[niftyvm, niftygraph, niftymaterials, niftyhud, niftyhudmaps, renderer, viewers]
import polyworld/backends/opengl/niftymeshes

const
  shader = """
shader screen:
  proc vertex(position: Vec3, uv: Vec2, st: var Vec2) =
    st = uv
    gl_Position = vec4(position.xy, 0.0, 1.0)
  proc fragment(st: Vec2, hudColor: Uniform[Sampler2D], color: var Vec4) =
    let size = vec2(textureSize(hudColor, 0))
    color = texelFetch(hudColor, ivec2(st*size), 0).bgra
"""
  script = """
import polyworld_scene
import polyworld_materials
var ready: bool
thread main() =
  if setupFrame and not ready:
    ready = true
    let g = newBufferGeometry(81, 384)
    for i in 0 ..< 81:
      let x = float64(i%9)*0.225-0.9
      let y = float64(i/9)*0.225-0.9
      g.setVertexPosition(i, vec3(x, y, 0.0))
      g.setUV(i, vec2(0.5+0.55*x*(1.0+0.12*y*y), 0.5+0.55*y*(1.0+0.12*x*x)))
    for i in 0 ..< 64:
      let v = i/8*9+i%8
      g.setIndex(i*6, v)
      g.setIndex(i*6+1, v+1)
      g.setIndex(i*6+2, v+10)
      g.setIndex(i*6+3, v)
      g.setIndex(i*6+4, v+10)
      g.setIndex(i*6+5, v+9)
    renderHud(g, newScreenMaterial())
"""

proc main() =
  createDir("tmp")
  let dir = createTempDir("nifty_hud_gl_", "", "tmp")
  defer: removeDir(dir)
  writeFile(dir / "game.json", """{"api":"scene"}""")
  writeFile(dir / "main.nifty", script)
  writeFile(dir / "materials.nifty", shader)
  let vm = initNiftyVm(dir)
  defer: vm.close()
  let size = ivec2(240, 160)
  let window = newGameWindow("HUD composite", size, vsync = false, visible = false)
  defer: window.close()
  var
    target = newFrameTarget(size.x, size.y)
    gpu: MaterialRenderer
  defer:
    gpu.close()
    target.destroyFrameTarget()
  gpu.linkMaterials(vm.bundle.shaders)
  let
    hud = vm.graph.hud
    map = newHudMap(vm.bundle.shaders.materials.geometries[hud.mesh-1])
  doAssert hud.material > 0 and hud.mesh > 0

  # Light a rectangle of the HUD, then look for it in the bent picture.
  let (left, bottom, wide, high) = (150, 95, 60, 40)
  bindFrameTarget(target.framebuffer)
  glViewport(0, 0, size.x, size.y)
  glClearColor(0, 0.25, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  gpu.beginHud(size)
  glEnable(GL_SCISSOR_TEST)
  glScissor(left.GLint, bottom.GLint, wide.GLsizei, high.GLsizei)
  glClearColor(1, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  glDisable(GL_SCISSOR_TEST)
  gpu.finishHud(hud.material, hud.mesh)
  var pixels = newSeq[array[4, uint8]](size.x*size.y)
  glReadPixels(0, 0, size.x, size.y, GL_RGBA, GL_UNSIGNED_BYTE, pixels[0].addr)
  doAssert glGetError() == GL_NO_ERROR
  var lit, wrong, untouched: int
  for y in 0..<size.y:
    for x in 0..<size.x:
      let
        at = vec2(x.float32+0.5, size.y.float32-y.float32-0.5)
        found = map.toHud(at, size.vec2)
        u = found.position.x
        v = size.y.float32-found.position.y
        shown = pixels[y*size.x+x][2] > 128
        inside = found.hit and u >= left.float32 and u < float32(left+wide) and
          v >= bottom.float32 and v < float32(bottom+high)
      if shown: inc lit
      if shown != inside: inc wrong
      if not shown and pixels[y*size.x+x][1] in 60'u8..68'u8: inc untouched
  doAssert lit > 1500 and wrong <= 6, $lit & " lit, " & $wrong & " misplaced"
  doAssert untouched == pixels.len-lit, "a transparent HUD must leave the scene alone"

  # Outside the mesh there is nothing to point at. A flat HUD changes nothing.
  doAssert not map.toHud(vec2(2, 2), size.vec2).hit
  doAssert HudMap(nil).toHud(vec2(7, 9), size.vec2) == (true, vec2(7, 9))
  echo "HUD composite: ", lit, " pixels, ", wrong, " on the boundary"

  # The script and Silky's own controls both see the mapped pointer.
  let sk = newHudUi(window, hud.hudSources(), 1)
  let wide2 = newHudMap(BufferGeometry(vertices: @[
    MeshVertex(position: vec3(-1,-1,0), uv: vec2(0.25,0)),
    MeshVertex(position: vec3(3,-1,0), uv: vec2(1.25,0)),
    MeshVertex(position: vec3(-1,3,0), uv: vec2(0.25,1))]))
  proc pointer(map: HudMap): (int, int) =
    sk.beginHud(window, window.size, vm.graph, 1, map)
    doAssert floor(sk.mousePos.x).int == vm.graph.pointerX
    result = (vm.graph.pointerX, vm.graph.pointerY)
    sk.finishUi()
  let raw = pointer(nil)
  let bent = pointer(wide2)
  let at = wide2.toHud(window.mousePos.vec2, window.size.vec2)
  if at.hit: doAssert bent == (floor(at.position.x).int, floor(at.position.y).int), $bent & " from " & $raw
  else: doAssert bent == (-1,-1)
  echo "Pointer ", raw, " maps to ", bent

  # One material cannot read both the scene and the HUD.
  writeFile(dir / "materials.nifty", shader.replace("hudColor: Uniform[Sampler2D],",
    "hudColor: Uniform[Sampler2D], sceneColor: Uniform[Sampler2D],"))
  let bad = vm.reload()
  doAssert not bad.ok and "not both" in bad.error, bad.error

main()
