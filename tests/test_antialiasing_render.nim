## Verifies live world antialiasing changes and composition on the selected GPU.

import pixie, shady, vmath, windy
import polyworld/[antialiasing, renderer]
import polyworld/backends/passes/common as passes
import fixtures/renderconformance

let window = newWindow("Antialiasing targets", ivec2(FixtureSize),
  visible = false, vsync = false)
initRenderer(window)
let
  program = newProgram(nativeStage(vertex, shaderVertex),
    nativeStage(fragment, shaderFragment), VertexLayout(stride: 8,
      attributes: @[VertexAttribute(name: "position", format: Float2)]))
  triangle = newBuffer(TriangleVertices)
  right = newBuffer(RightVertices)
var aaTarget: MultisampleTarget

for size in [ivec2(64, 64), ivec2(96, 80)]:
  var destination = newFrameTarget(size.x.int, size.y.int)
  let handle =
    when defined(useMetal4) or defined(useDirectX) or defined(useVulkan):
      destination
    else:
      destination.framebuffer
  for requested in [0, 2, 4, 2, 0]:
    aaTarget.bindMultisampleTarget(size, requested, handle)
    renderer.setRenderViewport(size)
    renderer.setMultisampling(aaTarget.sampleCount > 0)
    renderer.clearFrame(color(0, 0, 0, 1))
    doAssert aaTarget.sampleCount in [0, 2, 4]
    doAssert aaTarget.sampleCount <= requested
    doAssert passes.gpuRenderer.target.renderSamples() ==
      max(1, aaTarget.sampleCount)
    program.setUniform("tint", vec4(1, 0, 0, 1))
    draw(program, triangle, 3, DrawState(depthTest: true, depthWrite: true))
    aaTarget.resolveMultisampleTarget(handle)
    doAssert passes.gpuRenderer.target.renderSamples() == 1
    let scene = renderer.readFrameImage(size.x.int, size.y.int)
    scene.verifyPixel(size.x.int div 2, size.y.int div 2,
      rgbx(255, 0, 0, 255))
    scene.verifyPixel(0, 0, rgbx(0, 0, 0, 255))
    var edgePixels = 0
    for pixel in scene.data:
      if pixel.r > 0 and pixel.r < 255:
        inc edgePixels
    if aaTarget.sampleCount > 0:
      doAssert edgePixels > 0, "Multisampling did not smooth triangle edges"
    else:
      doAssert edgePixels == 0, "Antialiasing stayed enabled after switching off"
    # A following HUD-like draw must preserve the resolved scene underneath.
    program.setUniform("tint", vec4(0, 1, 0, 1))
    draw(program, right, 6)
    let composed = renderer.readFrameImage(size.x.int, size.y.int)
    composed.verifyPixel(size.x.int * 7 div 16, size.y.int div 2,
      rgbx(255, 0, 0, 255))
    composed.verifyPixel(size.x.int * 3 div 4, size.y.int div 2,
      rgbx(0, 255, 0, 255))
  bindFrameTarget()
  destination.destroyFrameTarget()

aaTarget.releaseMultisampleTarget()
destroy(program)
destroy(triangle)
destroy(right)
shutdownRenderer()
window.close()
echo "Antialiasing settings, resize, edge coverage and HUD composition passed"
