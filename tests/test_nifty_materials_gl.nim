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
    add(scene.root, newMesh(BoxGeometry(1000, 1000, 1000), ink))
  else:
    ink.uniforms.tint = vec3(float64(timeMilli) / 1000.0, 0.0, 0.0)
    render(scene, camera)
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
  setVertexPosition(geo, 0, vec3(-1.0, -1.0, 0.0))
  setVertexPosition(geo, 1, vec3(1.0, -1.0, 0.0))
  setVertexPosition(geo, 2, vec3(0.0, 1.0, 0.0))
  for i in 0 ..< 3:
    setUV(geo, i, vec2(0.75, 0.25))
  return geo

thread main() =
  if setupFrame:
    scene = newScene()
    camera = newPerspectiveCamera(60, 10, 10000)
    let image = newImage(2, 2)
    fill(image, rgba(0, 0, 0, 255))
    fillRect(image, rect(1, 0, 1, 1), rgba(255, 0, 0, 255))
    red = newTexture(image)
    fill(image, rgba(0, 0, 255, 255))
    blue = newTexture(image)
    ink = newPaintMaterial()
    ink.uniforms.pattern = red
    ink.uniforms.mask = blue
    let other = newPaintMaterial()
    other.uniforms.pattern = blue
    other.uniforms.mask = red
    let indexed = shape(3)
    setIndex(indexed, 0, 2)
    setIndex(indexed, 1, 0)
    setIndex(indexed, 2, 1)
    add(scene.root, newMesh(indexed, ink))
    add(scene.root, newMesh(shape(0), other))
    add(scene.root, newMesh(BoxGeometry(1000, 1000, 1000), ink))
  else:
    if timeMilli > 0:
      ink.uniforms.pattern = blue
    else:
      ink.uniforms.pattern = red
    render(scene, camera)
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
  writeFile(dir / "main.nifty", script.replace("render(scene", "ink.uniforms.gain = 0.25\n    render(scene"))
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

main()
