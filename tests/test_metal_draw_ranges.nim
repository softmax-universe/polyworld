## Checks absolute draw ranges, index widths, gaps and instancing on Metal.

when not defined(useMetal4) or not defined(metalProfile):
  {.error: "Run with -d:useMetal4 -d:metalProfile.".}

import pixie, vmath, windy
import polyworld/backends/metal/common

const
  Size = 96
  VertexSource = """
#include <metal_stdlib>
using namespace metal;
struct VertexInput {
  float2 position [[attribute(0)]];
};
vertex float4 vertexMain(VertexInput input [[stage_in]],
  uint instance [[instance_id]]) {
  return float4(input.position + float2(0, float(instance)), 0, 1);
}
"""
  FragmentSource = """
#include <metal_stdlib>
using namespace metal;
struct ShadyUniforms {
  float4 tint;
};
fragment float4 fragmentMain(
  constant ShadyUniforms& uniforms [[buffer(1)]]) {
  return uniforms.tint;
}
"""

proc rectangle(left, right: float32): array[6, Vec2] =
  ## One instance covers the lower half; a second covers the upper half.
  [vec2(left, -1), vec2(right, -1), vec2(right, 0),
    vec2(left, -1), vec2(right, 0), vec2(left, 0)]

proc main() =
  let window = newWindow("Metal draw ranges", ivec2(Size), visible = false)
  initMetal(window)
  defer:
    shutdownMetal()
    window.close()
  var
    positions: seq[Vec2]
    indices16: seq[uint16]
    indices32: seq[uint32]
  for band in 0 ..< 6:
    positions.add rectangle(-1 + band.float32 / 3,
      -1 + (band + 1).float32 / 3)
  # Index order deliberately differs from vertex order and includes gaps.
  for band in [5, 1, 3, 4, 0, 2]:
    for vertex in 0 ..< 6:
      indices16.add uint16(band * 6 + vertex)
      indices32.add uint32(band * 6 + vertex)
  let
    program = newProgram(VertexSource, FragmentSource,
      VertexLayout(stride: sizeof(Vec2), attributes: @[
        VertexAttribute(name: "position", format: Float2)
      ]))
    vertices = newBuffer(positions)
    shortIndices = newBuffer(indices16)
    wideIndices = newBuffer(indices32)
  program.setUniform("tint", vec4(1, 0, 0, 1))

  proc check(indices: MetalBuffer, index32: bool,
      ranges: openArray[IndexRange], expected: set[0 .. 5],
      first, count, instances, commands, uniformBytes: int) =
    beginFrame(Size, Size, color(0, 0, 0, 1))
    resetMetalProfile()
    draw(program, vertices, count, indices = indices, first = first,
      index32 = index32, instanceCount = instances, ranges = ranges)
    let profile = readMetalProfile()
    doAssert profile.drawCalls == commands,
      "Profiling must count only emitted range commands"
    doAssert profile.drawVertices == commands * 6 * instances,
      "Profiling must count the vertices emitted by every instance and range"
    if uniformBytes >= 0:
      doAssert profile.uniformBytes == uniformBytes,
        "All ranges must share one immutable uniform upload"
    let image = captureImage()
    for band in 0 ..< 6:
      for row in [Size div 4, Size * 3 div 4]:
        let
          painted = band in expected and
            (instances == 2 or row > Size div 2)
          wanted = if painted: rgbx(255, 0, 0, 255)
            else: rgbx(0, 0, 0, 255)
          actual = image[(band * 2 + 1) * Size div 12, row]
        doAssert actual == wanted,
          "Unexpected band " & $band & " at row " & $row & ": " & $actual
    endFrame(false)

  # The ordinary first/count path remains unchanged.
  check(nil, true, [], {1}, 6, 6, 1, 1, 16)
  check(wideIndices, true, [], {4}, 18, 6, 2, 1, 16)

  # Ranges are absolute positions, independent of the outer first/count pair.
  let indexed: seq[IndexRange] = @[
    (0, 0), (6, 6), (12, -3), (18, 6), (30, 0)
  ]
  check(shortIndices, false, indexed, {1, 4}, 6, 12, 2, 2, 16)
  check(wideIndices, true, indexed, {1, 4}, 6, 12, 2, 2, 16)
  check(nil, true, [(6, 6), (24, 6)], {1, 4}, 6, 12, 2, 2, 16)
  check(wideIndices, true, [(0, 0), (18, -6)], {}, 6, 12, 2, 0, -1)

  # Empty geometry and zero instances retain the existing early-out behavior.
  check(wideIndices, true, indexed, {}, 6, 0, 2, 0, 0)
  check(wideIndices, true, indexed, {}, 6, 12, 0, 0, 0)
  echo "Metal absolute ranges, index widths, gaps, instancing and counters passed"

main()
