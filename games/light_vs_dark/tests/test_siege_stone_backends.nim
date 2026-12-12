## Verifies stone sight clipping and depth through the selected backend.
import
  gltf, pixie, vmath, windy,
  polyworld/backends/passes/common as gpu,
  ../[siegestones, siegestonerenderer]

when not (defined(useMetal4) or defined(useDirectX) or defined(useVulkan)):
  import opengl

const Size = 64

proc main() =
  let window = newWindow("Siege stone backend visibility", ivec2(Size),
    visible = false)
  when not (defined(useMetal4) or defined(useDirectX) or defined(useVulkan)):
    window.makeContextCurrent()
    loadExtensions()
  gpu.initNative(window)
  let
    target = gpu.newRenderTarget(Size, Size)
    primitive = gltf.Primitive(mode: TrianglesMode,
      material: Material(baseColorFactor: color(1, 1, 1, 1)),
      points: @[vec3(-0.75, 0, -0.75), vec3(0.75, 0, -0.75),
        vec3(0.75, 0, 0.75), vec3(-0.75, 0, 0.75)],
      normals: @[vec3(0, 1, 0), vec3(0, 1, 0), vec3(0, 1, 0), vec3(0, 1, 0)],
      indices16: @[0'u16, 1, 2, 0, 2, 3])
    stone = SiegeStone(node: Node(mesh: Mesh(primitives: @[primitive])))
    matrix = ortho(-1.0'f, 1, -1, 1, 0.1, 10) *
      lookAt(vec3(0, 3, 0), vec3(0), vec3(0, 0, -1))
  gpu.pushTarget(target)
  var renderer = initSiegeStoneRenderer(stone)
  defer:
    renderer.close()
    renderer.close()
    gpu.popTarget()
    gpu.destroy(target)
    when defined(useMetal4): gpu.shutdownMetal()
    elif defined(useDirectX) or defined(useVulkan): gpu.shutdownNative()
    window.close()

  proc capture(sight: openArray[uint8], clip: bool, width = 2,
      origin = vec2(-1), background = false): Image =
    renderer.updateSight(sight, width, origin)
    gpu.clear(color(0, 0, 0, 1))
    renderer.drawStone(vec3(0), 0, matrix, clip,
      highlight = vec3(1, 0, 0), shadow = vec3(1, 0, 0))
    if background:
      # A later surface behind the stone exposes hidden fragments that wrote depth.
      renderer.drawStone(vec3(0, -0.1, 0), 0, matrix, false,
        highlight = vec3(0, 0, 1), shadow = vec3(0, 0, 1))
    gpu.captureTargetImage()

  let
    full = capture([255'u8, 255, 255, 255], true)
    hidden = capture([0'u8, 0, 0, 0], true)
    owned = capture([0'u8, 0, 0, 0], false)
    boundary = capture([255'u8, 0, 255, 0], true, background = true)
  doAssert full[16, 32] == rgbx(255, 0, 0, 255)
  doAssert full[48, 32] == rgbx(255, 0, 0, 255)
  doAssert hidden[16, 32] == rgbx(0, 0, 0, 255)
  doAssert hidden[48, 32] == rgbx(0, 0, 0, 255)
  doAssert owned.data == full.data, "Owned stones stay visible through fog"
  for y in 9 .. 54:
    for x in 9 .. 54:
      let expected = if x < Size div 2: rgbx(255, 0, 0, 255)
        else: rgbx(0, 0, 255, 255)
      doAssert boundary[x, y] == expected,
        "Sight clips color and depth at the exact cell boundary"
  doAssert capture([255'u8], true).data == hidden.data,
    "An invalid sight grid hides enemy stones"
  doAssert capture([], true).data == full.data
  doAssert capture([255'u8, 255, 255, 255], true,
    origin = vec2(2)).data == hidden.data
  doAssert capture([255'u8], true, width = 1,
    origin = vec2(-0.5))[32, 32] == rgbx(255, 0, 0, 255)
  doAssert capture([255'u8, 255, 255, 255], true).data == full.data,
    "Resizing and reusing the sight texture retain visibility"
  echo "Siege stone backend sight, ownership, depth, and resizing passed."

main()
