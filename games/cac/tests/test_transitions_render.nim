## Verifies GPU screen snapshots and fades through the selected backend.
## Run normally for OpenGL, or with -d:useMetal4 for Metal.

import pixie, shady, vmath, windy
import polyworld/renderer as frames
import polyworld/backends/passes/common as gpu
import polyworld/backends/shaders/screens
import ../ui/transitions

proc patternFragment(uv: Vec2, outputColor: var Vec4) =
  ## Different top and bottom colors expose inverted snapshot sampling.
  outputColor = vec4(uv.y, uv.x, 1.0'f32 - uv.y, 1.0'f32)

proc assertPixel(actual, expected: ColorRGBX) =
  doAssert abs(actual.r.int - expected.r.int) <= 3 and
    abs(actual.g.int - expected.g.int) <= 3 and
    abs(actual.b.int - expected.b.int) <= 3 and
    abs(actual.a.int - expected.a.int) <= 3,
      "Unexpected transition pixel: " & $actual & "; expected " & $expected

proc verify() =
  let window = newWindow("CaC screen fade verification", ivec2(80, 64),
    visible = false)
  frames.initRenderer(window)
  var
    size = ivec2(64, 48)
    target = gpu.newRenderTarget(size.x, size.y, depth = false)
    fade: ScreenFade
  let pattern = gpu.newProgram(
    nativeStage(fullscreenVertex, shaderVertex),
    nativeStage(patternFragment, shaderFragment))
  gpu.pushTarget(target)
  defer:
    fade.close()
    fade.close()
    gpu.destroy(pattern)
    gpu.popTarget()
    gpu.destroy(target)
    frames.shutdownRenderer()
    window.close()

  proc center(): ColorRGBX =
    gpu.captureTargetImage(target)[size.x div 2, size.y div 2]

  doAssert not fade.drawActive(size, 0), "An untouched screen has no fade"
  gpu.clear(color(1, 0, 0, 1), depth = false)
  fade.present(size, "red", 1)
  assertPixel(center(), rgbx(255, 0, 0, 255))

  gpu.clear(color(0, 0, 1, 1), depth = false)
  fade.present(size, "blue", 2)
  assertPixel(center(), rgbx(255, 0, 0, 255))
  doAssert fade.drawActive(size, 2 + UiFadeSeconds * 0.5)
  assertPixel(center(), rgbx(128, 0, 128, 255))
  doAssert not fade.drawActive(size, 2 + UiFadeSeconds + 0.01),
    "A completed fade must release the destination's widgets"

  # Completion promotes the destination snapshot for the following change.
  gpu.clear(color(0, 1, 0, 1), depth = false)
  fade.present(size, "green", 3)
  assertPixel(center(), rgbx(0, 0, 255, 255))
  doAssert fade.drawActive(size, 3 + UiFadeSeconds * 0.5)
  assertPixel(center(), rgbx(0, 128, 128, 255))

  # Resizing cancels an active fade and captures a fresh first frame.
  let resized = ivec2(80, 32)
  doAssert not fade.drawActive(resized, 3.2)
  gpu.popTarget()
  gpu.destroy(target)
  size = resized
  target = gpu.newRenderTarget(size.x, size.y, depth = false)
  gpu.pushTarget(target)
  gpu.clear(color(0, 1, 0, 1), depth = false)
  fade.present(size, "green", 4)
  assertPixel(center(), rgbx(0, 255, 0, 255))
  doAssert not fade.drawActive(size, 4.1)

  # Updating the same screen captures its most recent complete frame. Compare
  # an asymmetric image at several rows so origin errors cannot hide in a
  # center-pixel or flat-color assertion.
  gpu.draw(pattern, nil, 3)
  let expected = gpu.captureTargetImage(target)
  fade.present(size, "green", 5)
  gpu.clear(color(0, 0, 0, 1), depth = false)
  fade.present(size, "black", 6)
  let initial = gpu.captureTargetImage(target)
  doAssert fade.drawActive(size, 6 + UiFadeSeconds * 0.5)
  let middle = gpu.captureTargetImage(target)
  for y in [size.y div 4, size.y * 3 div 4]:
    for x in [size.x div 4, size.x * 3 div 4]:
      let original = expected[x, y]
      assertPixel(initial[x, y], original)
      assertPixel(middle[x, y], rgbx(
        uint8(original.r.int div 2), uint8(original.g.int div 2),
        uint8(original.b.int div 2), 255))
  doAssert not fade.drawActive(size, 6 + UiFadeSeconds + 0.01)

verify()
echo "Screen fade snapshots, blending, completion, resizing and orientation passed"
