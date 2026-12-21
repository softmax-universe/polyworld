## End-to-end native material bindings, gameplay updates and shader reload.
import std/[os, strutils, tempfiles]
import zippy/ziparchives
from nifty/scripting import InterpretScript
from windy/common import KeySpace
import polyworld/[niftyvm, niftygraph, niftymaterials, niftypack]

const
  source = """
shader glow:
  proc vertex(position: Vec3, modelViewProjectionMatrix: Uniform[Mat4]) =
    gl_Position = modelViewProjectionMatrix * vec4(position, 1.0)
  proc fragment(tint: Uniform[Vec3], gain: Uniform[float32], enabled: Uniform[bool],
                band: Uniform[int], color: var Vec4) =
    color = vec4(tint * gain, 1.0)
"""
  game = """
import polyworld_scene
import polyworld_materials
var scene: Scene
var camera: PerspectiveCamera
var paint: ShaderMaterial[GlowUniforms]
var other: ShaderMaterial[GlowUniforms]

thread main() =
  if setupFrame:
    scene = newScene()
    camera = newPerspectiveCamera(60, 100, 100000)
    camera.position = Vec3(0, 0, 3000)
    paint = newGlowMaterial()
    other = newGlowMaterial()
    paint.uniforms.tint = vec3(0.25, 0.5, 1.0)
    paint.uniforms.enabled = true
    paint.uniforms.band = 3
    other.uniforms.tint = vec3(1.0, 0.5, 0.25)
    add(scene.root, newMesh(BoxGeometry(1000, 1000, 1000), paint))
    add(scene.root, newMesh(BoxGeometry(500, 500, 500), other))
    add(scene.root, newMesh(BoxGeometry(200, 200, 200), paint))
  else:
    paint.uniforms.gain = float64(timeMilli) / 1000.0
    render(scene, camera)
"""
proc exerciseDemo() =
  let vm = initNiftyVm("examples/nifty_materials/game")
  defer: vm.close()
  vm.step(FrameInput(dtMilli: 16))
  doAssert vm.scene.commands.len == 4
  let lib = vm.bundle.shaders.materials
  doAssert lib.definitions.len == 2 and lib.instances.len == 4
  let center = lib.instances[2]
  let phase = center.values[1].numbers[0]
  doAssert phase > 0
  vm.step(FrameInput(dtMilli: 16, pressed: {KeySpace}))
  doAssert center.values[1].numbers[0] == phase
  vm.step(FrameInput(dtMilli: 16, pressed: {KeySpace}))
  doAssert center.values[1].numbers[0] > phase
  when defined(nimAllocStats):
    let before = getAllocStats()
    for i in 1..1000:
      vm.step(FrameInput(frameIndex: i, dtMilli: 16))
    let delta = getAllocStats() - before
    doAssert delta == default(AllocStats), $delta
    echo "1,000 Contour Lights gameplay ticks ", delta

proc main() =
  exerciseDemo()
  createDir("tmp")
  let dir = createTempDir("material_test_", "", "tmp")
  defer: removeDir(dir)
  writeFile(dir / "game.json", """{"api":"scene","entry":"main.nifty"}""")
  let script = dir / "main.nifty"
  let shaders = dir / "materials.nifty"
  writeFile(script, game)
  writeFile(shaders, source)
  let vm = initNiftyVm(dir)
  defer: vm.close()
  doAssert vm.mainBackend == nativeScriptBackend()
  vm.step(FrameInput(timeMilli: 750))
  let lib = vm.bundle.shaders.materials
  doAssert lib.instances.len == 2
  doAssert vm.scene.commands.len == 3
  for i, id in [1, 2, 1]:
    doAssert vm.scene.commands[i].boxMaterial == id
  let paint = lib.instances[0]
  doAssert paint.values[0].integer == 3
  doAssert paint.values[1].integer == 1
  doAssert paint.values[2].numbers[0] == 0.75
  doAssert paint.values[3].numbers == [0.25'f32, 0.5, 1.0, 0.0]
  doAssert lib.instances[1].values[3].numbers[0] == 1
  let runtime = vm.mainRuntime
  writeFile(shaders, source.replace("tint * gain", "tint * (gain + 0.1)"))
  let body = vm.reload()
  doAssert body.ok and body.reusedRuntime, body.error
  doAssert vm.mainRuntime == runtime and vm.bundle.shaders.materials == lib
  vm.step(FrameInput(timeMilli: 1500))
  doAssert paint.values[2].numbers[0] == 1.5
  writeFile(script, game.replace("uniforms.gain =", "uniforms.missing ="))
  doAssert not vm.reload().ok
  writeFile(script, game.replace("uniforms.enabled = true", "uniforms.enabled = vec3(1.0, 0.0, 0.0)"))
  doAssert not vm.reload().ok
  doAssert vm.mainRuntime == runtime
  writeFile(script, game)
  writeFile(shaders, source.replace("gain: Uniform[float32]", "gain: Uniform[float32], extra: Uniform[Vec2]"))
  let layout = vm.reload()
  doAssert layout.ok and not layout.reusedRuntime, layout.error
  vm.step(FrameInput(timeMilli: 500))
  doAssert vm.bundle.shaders.materials.instances[0].values[3].numbers[0] == 0.5
  # Invalid declarations, forged handles and host file imports cannot
  # replace a working program, even during a complete setup rebuild.
  let stable = vm.mainRuntime
  writeFile(shaders, source.replace("band: Uniform[int]", "band: Uniform[SamplerCube]"))
  let unsupported = vm.reload()
  doAssert not unsupported.ok and "glow.band" in unsupported.error, unsupported.error
  writeFile(shaders, "import outside\n" & source)
  doAssert not vm.reload().ok
  writeFile(shaders, source)
  writeFile(script, game.replace("paint = newGlowMaterial()", "paint = ShaderMaterial[GlowUniforms](GlowUniforms(4097))"))
  let forged = vm.reload()
  doAssert not forged.ok and "handle" in forged.error, forged.error
  doAssert vm.mainRuntime == stable

  let zip = dir & ".zip"
  defer: removeFile(zip)
  writeFile(script, game)
  createZipArchive(dir & "/", zip)
  for interpreted in [false, true]:
    let packed = initNiftyVm(zip, interpreted = interpreted)
    defer: packed.close()
    doAssert packed.mainBackend == (if interpreted: InterpretScript else: nativeScriptBackend())
    packed.step(FrameInput(timeMilli: 1250))
    doAssert packed.bundle.shaders.materials.instances[0].values[2].numbers[0] == 1.25
  echo "Typed material creation, sharing, setters, native updates and reload passed"
main()
