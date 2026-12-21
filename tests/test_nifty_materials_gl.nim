## Drive a Nifty material all the way to a pixel. Exercise edits against a live GL context.
import std/[os, strutils, tempfiles]
import opengl, vmath, windy
import polyworld/[niftyvm, niftypack, renderer, viewers]
import polyworld/backends/opengl/niftymeshes

const
  shader = """
shader paint:
  proc vertex(position: Vec3, modelMatrix: Uniform[Mat4]) =
    gl_Position = modelMatrix * vec4(position, 1.0)
  proc fragment(tint: Uniform[Vec3], color: var Vec4) =
    color = vec4(tint, 1.0)
"""
  script = """
import polyworld_scene
import polyworld_materials
var scene: Scene
var camera: PerspectiveCamera
var ink: ShaderMaterial[PaintUniforms]

thread main() =
  if setupFrame:
    scene = newScene()
    camera = newPerspectiveCamera(60, 10, 10000)
    ink = newPaintMaterial()
    scene.root.add(newMesh(BoxGeometry(1000, 1000, 1000), ink))
  else:
    ink.uniforms.tint = vec3(float64(timeMilli) / 1000.0, 0.0, 0.0)
    scene.render(camera)
"""

  textured = """
shader paint:
  proc vertex(position: Vec3, uv: Vec2, st: var Vec2, modelMatrix: Uniform[Mat4]) =
    st = uv
    gl_Position = modelMatrix * vec4(position, 1.0)
  proc fragment(st: Vec2, pattern: Uniform[Sampler2D], mask: Uniform[Sampler2D], color: var Vec4) =
    color = texture(pattern, st) * texture(mask, st).a
"""
  meshes = """
import polyworld_scene
import polyworld_materials
import pixie
import bumpy
var scene: Scene
var camera: PerspectiveCamera
var ink: ShaderMaterial[PaintUniforms]
var red: Texture
var blue: Texture

proc shape(indices: int): BufferGeometry =
  let geo = newBufferGeometry(3, indices)
  geo.setVertexPosition(0, vec3(-1.0, -1.0, 0.0))
  geo.setVertexPosition(1, vec3(1.0, -1.0, 0.0))
  geo.setVertexPosition(2, vec3(0.0, 1.0, 0.0))
  for i in 0 ..< 3:
    geo.setUV(i, vec2(0.75, 0.25))
  return geo

thread main() =
  if setupFrame:
    scene = newScene()
    camera = newPerspectiveCamera(60, 10, 10000)
    let image = newImage(2, 2)
    image.fill(rgba(0, 0, 0, 255))
    image.fillRect(rect(1, 0, 1, 1), rgba(255, 0, 0, 255))
    red = newTexture(image)
    image.fill(rgba(0, 0, 255, 255))
    blue = newTexture(image)
    ink = newPaintMaterial()
    ink.uniforms.pattern = red
    ink.uniforms.mask = blue
    let other = newPaintMaterial()
    other.uniforms.pattern = blue
    other.uniforms.mask = red
    let indexed = shape(3)
    indexed.setIndex(0, 2)
    indexed.setIndex(1, 0)
    indexed.setIndex(2, 1)
    scene.root.add(newMesh(indexed, ink))
    scene.root.add(newMesh(shape(0), other))
    scene.root.add(newMesh(BoxGeometry(1000, 1000, 1000), ink))
  else:
    if timeMilli > 0:
      ink.uniforms.pattern = blue
    else:
      ink.uniforms.pattern = red
    scene.render(camera)
"""

proc main() =
  createDir("tmp")
  let dir = createTempDir("nifty_material_gl_", "", "tmp")
  defer: removeDir(dir)
  writeFile(dir / "game.json", """{"api":"scene"}""")
  writeFile(dir / "main.nifty", script)
  writeFile(dir / "materials.nifty", shader)
  let vm = initNiftyVm(dir)
  defer: vm.close()
  let size = ivec2(64, 64)
  let window = newGameWindow("ShaderMaterial", size, vsync = false, visible = false)
  defer: window.close()
  var target = newFrameTarget(size.x, size.y)
  var renderer: MaterialRenderer
  defer:
    renderer.close()
    target.destroyFrameTarget()
  renderer.uploadBox([vec3(-1,-1,0), vec3(1,-1,0), vec3(0,1,0)],
    default(array[3,Vec3]), default(array[3,Vec2]), [0'u16, 1, 2])
  renderer.linkMaterials(vm.bundle.shaders)
  proc pixel(time: int64, index = 0): array[4,uint8] =
    vm.step(FrameInput(timeMilli: time))
    bindFrameTarget(target.framebuffer)
    glViewport(0, 0, 64, 64)
    glClearColor(0, 0, 0, 0)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    renderer.drawMaterial(vm.scene.commands[index], mat4(), mat4())
    glReadPixels(32, 32, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)
    doAssert glGetError() == GL_NO_ERROR
  proc edit(text: string): ReloadResult =
    writeFile(dir / "materials.nifty", text)
    vm.reload(linkShaders = proc(next: GameShaders) = renderer.linkMaterials(next))

  doAssert pixel(1000) == [255'u8, 0, 0, 255]
  doAssert pixel(500)[0] in 127'u8..128'u8
  let blue = shader.replace("vec4(tint,", "vec4(tint.bgr,")
  let before = vm.mainRuntime
  let live = edit(blue)
  doAssert live.ok and live.reusedRuntime, live.error
  doAssert vm.mainRuntime == before and pixel(1000) == [0'u8, 0, 255, 255]
  let rejected = edit(blue.replace("position", "unsupportedInput"))
  doAssert not rejected.ok and "unsupportedInput" in rejected.error, rejected.error
  doAssert vm.mainRuntime == before and pixel(1000) == [0'u8, 0, 255, 255]
  writeFile(dir / "main.nifty", script.replace("scene.render(", "ink.uniforms.gain = 0.25\n    scene.render("))
  let changed = edit(shader.replace("color: var", "gain: Uniform[float32], color: var")
    .replace("vec4(tint,", "vec4(tint * gain,"))
  doAssert changed.ok and not changed.reusedRuntime, changed.error
  let color = pixel(1000)
  doAssert color[0] in 63'u8..64'u8 and color[2] == 0, $color
  writeFile(dir / "main.nifty", meshes)
  let geometry = edit(textured)
  doAssert geometry.ok and not geometry.reusedRuntime, geometry.error
  doAssert pixel(0) == [255'u8, 0, 0, 255], $pixel(0)
  doAssert pixel(0, 1) == [0'u8, 0, 255, 255]
  doAssert pixel(1) == [0'u8, 0, 255, 255]
  doAssert pixel(1, 2) == [0'u8, 0, 255, 255]
  doAssert pixel(0) == [255'u8, 0, 0, 255]
  when defined(nimAllocStats):
    let beforeDraws = getAllocStats()
    for i in 0..<1000:
      vm.step(FrameInput(timeMilli: i mod 2))
      renderer.drawMaterial(vm.scene.commands[0], mat4(), mat4())
    let delta = getAllocStats() - beforeDraws
    doAssert delta == default(AllocStats), $delta
    doAssert glGetError() == GL_NO_ERROR
    echo "1,000 native texture changes and OpenGL draws ", delta
  let swizzle = textured.replace("texture(pattern, st)", "texture(pattern, st).bgra")
  let swapped = edit(swizzle)
  doAssert swapped.ok and swapped.reusedRuntime, swapped.error
  doAssert pixel(0) == [0'u8, 0, 255, 255]
  doAssert not edit(swizzle.replace("position", "badAttribute")).ok
  doAssert pixel(0, 1) == [255'u8, 0, 0, 255]
  writeFile(dir / "main.nifty", meshes.replace("255, 0, 0, 255", "0, 255, 0, 255"))
  let rebuilt = edit(swizzle)
  doAssert rebuilt.ok and not rebuilt.reusedRuntime, rebuilt.error
  doAssert pixel(0) == [0'u8, 255, 0, 255]
  echo "GPU indexed and non-indexed meshes, UV sampling, texture switching and reload passed"
  echo "GPU uniform writes, shader reload, rollback and interface rebuild passed"

  # A value above one must survive the smaller target. The green channel
  # encodes the actual source width, including after a live resize.
  let post = """
shader finish:
  proc vertex(position: Vec3, uv: Vec2, st: var Vec2) =
    st = uv
    gl_Position = vec4(position, 1.0)
  proc fragment(st: Vec2, sceneColor: Uniform[Sampler2D], sceneDepth: Uniform[Sampler2D], color: var Vec4) =
    let red = texture(sceneColor, st).r
    color = vec4(texture(sceneDepth, st).r, float32(textureSize(sceneColor, 0).x)/64.0, red*0.25, 1.0)
"""
  writeFile(dir / "main.nifty", script
    .replace("thread main", "var finish: ShaderMaterial[FinishUniforms]\nthread main")
    .replace("scene = newScene()", "scene = newScene()\n    finish = newFinishMaterial()")
    .replace("    scene.render(camera)", """    if timeMilli > 0:
      scene.renderPost(camera, finish, 2)
    else:
      scene.render(camera)"""))
  proc drawPost(side: int): array[4, uint8] =
    vm.step(FrameInput(timeMilli: 2000))
    doAssert vm.scene.postDivisor == 2
    bindFrameTarget(target.framebuffer)
    glViewport(0, 0, 64, 64)
    renderer.beginPost(ivec2(side.int32, side.int32))
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    renderer.drawMaterial(vm.scene.commands[0], mat4(), mat4())
    renderer.finishPost(vm.scene.postMaterial, mat4(), mat4())
    glReadPixels(32, 32, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)
    doAssert glGetError() == GL_NO_ERROR

  let withPost = edit(shader & post)
  doAssert withPost.ok, withPost.error
  for side in [32, 16, 32]:
    var p = drawPost(side)
    # The triangle lies at NDC z=0. The corner sees the depth clear value.
    doAssert p[0] in 127'u8..128'u8 and abs(p[1].int - side*4) <= 1 and p[2] in 127'u8..128'u8, $p
    glReadPixels(1, 62, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, p[0].addr)
    doAssert p[0] == 255, $p
  vm.step(FrameInput())
  doAssert vm.scene.postMaterial == 0
  # Each attachment also works alone, without a script setter or VM rebuild.
  let colorOnly = edit(shader & post.replace("sceneDepth: Uniform[Sampler2D], ", "")
    .replace("texture(sceneDepth, st).r", "0.0"))
  doAssert colorOnly.ok and colorOnly.reusedRuntime, colorOnly.error
  let rgb = drawPost(32)
  doAssert rgb[0] == 0 and rgb[2] in 127'u8..128'u8, $rgb
  let depthOnly = edit(shader & post.replace("sceneColor: Uniform[Sampler2D], ", "")
    .replace("sceneColor", "sceneDepth"))
  doAssert depthOnly.ok and depthOnly.reusedRuntime, depthOnly.error
  let depth = drawPost(32)
  doAssert depth[0] in 127'u8..128'u8 and depth[2] == 32, $depth
  for name in ["sceneColor", "sceneDepth"]:
    var bad = post.replace(name & ": Uniform[Sampler2D]", name & ": Uniform[Vec3]")
    if name == "sceneColor":
      bad = bad.replace("texture(sceneColor, st).r", "sceneColor.r")
        .replace("float32(textureSize(sceneColor, 0).x)", "1.0")
    else:
      bad = bad.replace("texture(sceneDepth, st).r", "sceneDepth.r")
    let invalid = edit(shader & bad)
    doAssert not invalid.ok and name in invalid.error, invalid.error
  echo "HDR scene colour, depth sampling, post-process resizing and per-frame selection passed"

main()
