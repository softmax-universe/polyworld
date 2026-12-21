## Exercise the public Nifty API in both VM backends and with a packed PNG.
import std/[os, strutils, tempfiles]
import pixie, zippy/ziparchives
from windy/common import KeySpace, KeyC
import polyworld/[niftyvm, niftypack, niftymaterials]

const
  shaders = """
shader print:
  proc vertex(position: Vec3, normal: Vec3, uv: Vec2, st: var Vec2) =
    st = uv
    gl_Position = vec4(position, 1.0)
  proc fragment(st: Vec2, pattern: Uniform[Sampler2D], color: var Vec4) =
    color = texture(pattern, st)
"""
  game = """
import polyworld_scene
import polyworld_materials
import pixie

const Asset = staticText("tile.png")
var scene: Scene
var camera: PerspectiveCamera
var mat: ShaderMaterial[PrintUniforms]
var tile: Texture
var stamp: Texture

thread main() =
  if setupFrame:
    scene = newScene()
    camera = newPerspectiveCamera(60, 10, 10000)
    let image = newImage(2, 2)
    image.fill(rgba(255, 0, 0, 128))
    stamp = newTexture(image)
    image.fill(rgba(0, 0, 255, 255))
    tile = loadTexture(Asset)
    mat = newPrintMaterial()
    mat.uniforms.pattern = stamp
    let tri = newBufferGeometry(3, 3)
    tri.setVertexPosition(0, vec3(-1.0, -1.0, 0.0))
    tri.setVertexPosition(1, vec3(1.0, -1.0, 0.0))
    tri.setVertexPosition(2, vec3(0.0, 1.0, 0.0))
    tri.setNormal(1, vec3(0.0, 1.0, 0.0))
    tri.setUV(2, vec2(0.5, 1.0))
    tri.setIndex(0, 0)
    tri.setIndex(1, 1)
    tri.setIndex(2, 2)
    let group = newGroup()
    group.position.x = 1250
    scene.root.add(group)
    group.add(newMesh(tri, mat))
    group.add(newMesh(tri, mat))
  else:
    if timeMilli > 10:
      mat.uniforms.pattern = tile
    else:
      mat.uniforms.pattern = stamp
    scene.render(camera)
"""

proc exerciseDemo() =
  let vm = initNiftyVm("examples/nifty_geometry/game")
  defer: vm.close()
  let lib = vm.bundle.shaders.materials
  doAssert lib.geometries.len == 2 and lib.textures.len == 2
  doAssert lib.geometries[0].indices.len == 0
  doAssert lib.geometries[1].indices.len == 144 * 24 * 6
  vm.step(FrameInput(dtMilli: 16))
  let pose = vm.scene.commands[1].matrixWorld
  let paint = lib.instances[vm.scene.commands[1].meshMaterial - 1]
  doAssert paint.values[0].integer == 1
  vm.step(FrameInput(dtMilli: 16, pressed: {KeyC, KeySpace}))
  doAssert paint.values[0].integer == 2
  doAssert vm.scene.commands[1].matrixWorld == pose
  vm.step(FrameInput(dtMilli: 16, pressed: {KeyC, KeySpace}))
  doAssert paint.values[0].integer == 1
  doAssert vm.scene.commands[1].matrixWorld != pose

proc main() =
  exerciseDemo()
  createDir("tmp")
  let dir = createTempDir("nifty_geometry_", "", "tmp")
  let zip = dir & ".zip"
  defer:
    removeDir(dir)
    removeFile(zip)
  writeFile(dir / "game.json", """{"api":"scene"}""")
  let script = dir / "main.nifty"
  let shaderPath = dir / "materials.nifty"
  writeFile(script, game)
  writeFile(shaderPath, shaders)
  let tile = newImage(2, 2)
  tile.fill(rgba(0, 255, 0, 255))
  writeFile(dir / "tile.png", tile.encodeImage(PngFormat))
  createZipArchive(dir & "/", zip)
  for interpreted in [false, true]:
    let vm = initNiftyVm(zip, interpreted = interpreted)
    defer: vm.close()
    vm.step(FrameInput())
    let lib = vm.bundle.shaders.materials
    doAssert lib.textures.len == 2 and lib.geometries.len == 1
    doAssert lib.textures[0].data[0].r == 255 and lib.textures[1].data[0].g == 255
    doAssert lib.textures[0].data[0].a == 128
    doAssert vm.scene.commands.len == 2
    for cmd in vm.scene.commands:
      doAssert cmd.kind == DrawBufferGeometryCmd and cmd.geometryId == 1
      doAssert cmd.matrixWorld[3, 0] == 1.25
    let mesh = lib.geometries[0]
    doAssert mesh.vertices[1].normal.y == 1 and mesh.vertices[2].uv.x == 0.5
    doAssert mesh.indices == @[0'u32, 1, 2]
    doAssert lib.instances[0].values[0].integer == 1
    vm.step(FrameInput(timeMilli: 11))
    doAssert lib.instances[0].values[0].integer == 2
    when defined(nimAllocStats):
      if not interpreted:
        let before = getAllocStats()
        for i in 0..<1000:
          vm.step(FrameInput(timeMilli: (i mod 2) * 20))
        let delta = getAllocStats() - before
        doAssert delta == default(AllocStats), $delta
        echo "1,000 native texture switches and mesh submissions ", delta

  let vm = initNiftyVm(dir)
  defer: vm.close()
  let original = vm.bundle.shaders.materials
  template reject(old, replacement, message: string) =
    writeFile(script, game.replace(old, replacement))
    let bad = vm.reload()
    doAssert not bad.ok and message in bad.error, bad.error
    doAssert vm.bundle.shaders.materials == original
  reject("Geometry(3, 3)", "Geometry(4, 0)", "triangle")
  reject("Geometry(3, 3)", "Geometry(3, 4)", "triangle")
  reject("Geometry(3, 3)", "Geometry(9999999, 3)", "limit")
  reject("tri.setVertexPosition(0, vec3", "tri.setVertexPosition(3, vec3", "vertex")
  reject("tri.setIndex(2, 2)", "tri.setIndex(2, 3)", "index")
  reject("tri.setIndex(2, 2)", "", "index")
  reject("tri.setVertexPosition(1, vec3(1.0", "tri.setVertexPosition(0, vec3(1.0", "position")
  reject("newMesh(tri,", "newMesh(BufferGeometry(-1),", "handle")
  reject("mat.uniforms.pattern = stamp", "mat.uniforms.pattern = Texture(99)", "handle")
  reject("mat.uniforms.pattern = stamp", "mat.uniforms.pattern = 1", "")
  reject("mat.uniforms.pattern = stamp", "discard 0", "pattern")
  reject("    group.add(newMesh(tri, mat))", "    group.add(newMesh(tri, mat))\n    tri.setIndex(0, 1)", "sealed")
  writeFile(script, game)
  writeFile(shaderPath, shaders.replace("texture(pattern, st)", "texture(pattern, st).bgra"))
  let edit = vm.reload()
  doAssert edit.ok and edit.reusedRuntime and vm.bundle.shaders.materials == original, edit.error
  writeFile(dir / "tile.png", "invalid PNG")
  doAssert not vm.reload().ok and vm.bundle.shaders.materials == original
  writeFile(dir / "tile.png", newImage(2049, 1).encodeImage(PngFormat))
  let oversized = vm.reload()
  doAssert not oversized.ok and "Texture storage limit" in oversized.error, oversized.error
  doAssert vm.bundle.shaders.materials == original
  tile.fill(rgba(0, 0, 255, 255))
  writeFile(dir / "tile.png", tile.encodeImage(PngFormat))
  let reload = vm.reload()
  doAssert reload.ok and not reload.reusedRuntime, reload.error
  doAssert vm.bundle.shaders.materials.textures[1].data[0].b == 255
  writeFile(script, game.replace("scene.render(", "discard newBufferGeometry(3, 0)\n    scene.render("))
  let late = vm.reload()
  doAssert late.ok, late.error
  try:
    vm.step(FrameInput())
    doAssert false, "A frame created a new geometry after upload"
  except CatchableError as e:
    doAssert "during scene setup" in e.msg, e.msg
  echo "Typed textures, indexed geometry, pack loading, bounds, sharing and reload passed"

main()
