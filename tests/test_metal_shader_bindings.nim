## Exercises reflected names shared by stages with different fields and slots.

import std/strutils, pixie, vmath, windy
import polyworld/backends/metal/common

const
  Size = 32
  VertexSource = """
#include <metal_stdlib>
using namespace metal;
struct ShadyUniforms {
  float offset;
  float4 sharedColor;
  float2 sampleUv;
};
struct VertexInput {
  float2 position [[attribute(0)]];
};
struct StageOutput {
  float4 position [[position]];
  float4 sampledColor [[user(locn0)]];
};
vertex StageOutput vertexMain(
  VertexInput input [[stage_in]],
  constant ShadyUniforms& uniforms [[buffer(0)]],
  texture2d<float> sharedImage [[texture(3)]],
  sampler sharedImageSampler [[sampler(5)]]
) {
  StageOutput output;
  output.position = float4(input.position + float2(uniforms.offset, 0), 0, 1);
  output.sampledColor = sharedImage.sample(sharedImageSampler,
    uniforms.sampleUv, level(0)) * uniforms.sharedColor;
  return output;
}
"""
  FragmentSource = """
#include <metal_stdlib>
using namespace metal;
struct ShadyUniforms {
  float4 sharedColor;
  float2 sampleUv;
  float gain;
};
struct StageOutput {
  float4 position [[position]];
  float4 sampledColor [[user(locn0)]];
};
fragment float4 fragmentMain(
  StageOutput input [[stage_in]],
  constant ShadyUniforms& uniforms [[buffer(1)]],
  texture2d<float> sharedImage [[texture(1)]],
  sampler sharedImageSampler [[sampler(7)]]
) {
  return input.sampledColor * sharedImage.sample(sharedImageSampler,
    uniforms.sampleUv) * uniforms.sharedColor * uniforms.gain;
}
"""

proc rectangle(left, right: float32): array[6, Vec2] =
  [vec2(left, -1), vec2(right, -1), vec2(right, 1),
    vec2(left, -1), vec2(right, 1), vec2(left, 1)]

proc expect(image: Image, x: int, color: ColorRGBX) =
  let pixel = image[x, Size div 2]
  doAssert abs(pixel.r.int - color.r.int) <= 1 and
    abs(pixel.g.int - color.g.int) <= 1 and
    abs(pixel.b.int - color.b.int) <= 1 and
    abs(pixel.a.int - color.a.int) <= 1,
    "Expected " & $color & ", got " & $pixel

proc main() =
  let window = newWindow("Metal shader bindings", ivec2(Size), visible = false)
  initMetal(window)
  defer:
    shutdownMetal()
    window.close()
  let
    program = newProgram(VertexSource, FragmentSource,
      VertexLayout(stride: sizeof(Vec2), attributes: @[
        VertexAttribute(name: "position", format: Float2)
      ]))
    full = newBuffer(rectangle(-1, 1))
    left = newBuffer(rectangle(-1, 0))
    right = newBuffer(rectangle(0, 1))
    whiteImage = newImage(1, 1)
    redImage = newImage(1, 1)
    greenImage = newImage(1, 1)
    gridImage = newImage(2, 2)
  whiteImage.fill(color(1, 1, 1, 1))
  redImage.fill(color(1, 0, 0, 1))
  greenImage.fill(color(0, 1, 0, 1))
  gridImage[0, 0] = rgbx(255, 0, 0, 255)
  gridImage[1, 0] = rgbx(0, 255, 0, 255)
  gridImage[0, 1] = rgbx(0, 0, 255, 255)
  gridImage[1, 1] = rgbx(255, 255, 255, 255)
  let
    white = newTexture(whiteImage)
    red = newTexture(redImage)
    green = newTexture(greenImage)
    grid = newTexture(gridImage, linear = false)
  program.setUniform("offset", 0.0'f)
  program.setUniform("gain", 1.0'f)
  program.setUniform("sampleUv", vec2(0.5))
  program.setUniform("sharedColor", vec4(0.5, 0.5, 1, 1))
  program.setUniform("absent", 7.0'f)
  program.bindTexture("absent", white)

  beginFrame(Size, Size, color(0, 0, 0, 1))
  var rejected = false
  try:
    draw(program, full, 6)
  except PolyworldMetalError as error:
    rejected = "sharedImage" in error.msg
  doAssert rejected, "A declared unbound texture must still be rejected"
  program.bindTexture("sharedImage", white)
  draw(program, full, 6)
  captureImage().expect(Size div 2, rgbx(64, 64, 255, 255))
  endFrame(false)

  # Both stages must receive the new resource without rebuilding the program.
  program.setUniform("sharedColor", vec4(1))
  beginFrame(Size, Size, color(0, 0, 0, 1))
  program.bindTexture("sharedImage", red)
  draw(program, left, 6)
  program.bindTexture("sharedImage", green)
  draw(program, right, 6)
  let rebound = captureImage()
  rebound.expect(Size div 4, rgbx(255, 0, 0, 255))
  rebound.expect(Size * 3 div 4, rgbx(0, 255, 0, 255))
  endFrame(false)

  # The wrapper identity stays fixed while its sampler changes within a pass.
  program.bindTexture("sharedImage", grid)
  beginFrame(Size, Size, color(0, 0, 0, 1))
  draw(program, left, 6)
  grid.setTextureSampling(linearSampler(mipmaps = false))
  draw(program, right, 6)
  let filtered = captureImage()
  filtered.expect(Size div 4, rgbx(255, 255, 255, 255))
  filtered.expect(Size * 3 div 4, rgbx(64, 64, 64, 255))
  endFrame(false)
  echo "Metal shared stage names, resource rebinding, and sampler changes passed"

main()
