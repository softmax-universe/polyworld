## A game can add uniforms to a Shady fragment while reusing shared models.
import gltf, pixie, shady, vmath, windy
import polyworld/[renderer, toon, shadows]
import polyworld/backends/passes/[common, meshes]

var gameTint: Uniform[Vec3]

proc gameFragment(worldPos: Vec3, color: Vec4, normal: Vec3, uv: Vec2,
    lightIntensity: float32, parts: Vec2, emission: Vec4, fragColor: var Vec4) =
  let base = shadeToon(texture(toonBaseColorTexture, uv), vec3(0.0'f),
    vec3(1.0'f), gl_FrontFacing, worldPos, color, normal, uv, lightIntensity, parts, emission)
  fragColor = vec4(base.rgb * gameTint, base.a)

let window = newWindow("Custom toon shaders", ivec2(128), visible = false)
initRenderer(window)
let
  target = newRenderTarget(64, 64)
  shadow = newRenderTarget(64, 64, color = false)
  material = Material(unlit: true, doubleSided: true, alphaMode: OpaqueAlphaMode,
    baseColorFactor: color(1, 1, 1, 1))
  triangle = gltf.Primitive(mode: TrianglesMode, material: material,
    points: @[vec3(-1, -1, 0), vec3(1, -1, 0), vec3(0, 1, 0)])
  model = Node(visible: true, baseVisible: true, rot: quat(), scale: vec3(1),
    baseRot: quat(), baseScale: vec3(1), mesh: Mesh(primitives: @[triangle]))
  ctx = newToonContext()
  program = newProgram(ToonVertSrc, nativeStage(gameFragment, shaderFragment), ModelLayout)
  pixel = newImage(1, 1)
pixel.data[0] = rgbx(255, 0, 0, 255)
let alternate = newTexture(pixel)
ctx.view = mat4()
ctx.proj = mat4()
ctx.setSurfaceProgram(program)
pushTarget(target)
beginSunDepthPass(shadow, mat4())
newDepthContext(newProgram(ToonDepthVertSrc, ToonDepthFragSrc, ModelLayout)).drawSunDepth(model)
endSunDepthPass(window.size)
for i in 0 .. 2:
  clear(color(0, 0, 0, 1))
  modelMeshCache.setBaseColorOverride(material, if i == 1: alternate else: nil)
  program.setUniform("gameTint", if i == 0: vec3(0, 1, 0) else: vec3(1))
  ctx.draw(model)
  let actual = captureTargetImage(target)[32, 32]
  doAssert actual == [rgbx(0, 255, 0, 255), rgbx(255, 0, 0, 255), rgbx(255, 255, 255, 255)][i], $actual
popTarget()
alternate.destroy()
shadow.destroy()
target.destroy()
shutdownRenderer()
window.close()
echo "Custom toon stages and temporary material overrides pass"
