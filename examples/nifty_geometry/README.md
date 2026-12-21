# Enamel Knot

Run this from the Polyworld root with the desktop OpenGL player.

```sh
./tmp/polyworld_nifty examples/nifty_geometry/game --auto-reload
```

Press **C** to switch between jade and coral. **Space** pauses rotation.
The two keys work independently. Try changing the light direction in
[materials.nifty](game/materials.nifty) while the knot is paused.

[The game](game/main.nifty) builds a 144-ring trefoil and an oversized
triangle for the background. The knot has 3,625 vertices and 6,912
triangles. Duplicate vertices at the two UV seams carry the same position
and normal, so the texture can wrap without a jump in lighting.

## Build a mesh

Import `polyworld_scene` and `polyworld_materials`. During `setupFrame`,
fill the buffers and pass them to `newMesh` with a
[ShaderMaterial](../nifty_materials/README.md).

| Operation | Meaning |
| --- | --- |
| `newBufferGeometry(vertexCount, indexCount)` | Allocate a triangle list. Use zero indices for sequential triangles. |
| `setVertexPosition(geo, i, vec3(x, y, z))` | Required for each vertex. One local unit spans 1,000 mm before the node transform. |
| `setNormal(geo, i, vec3(x, y, z))` | Defaults to (0, 0, 1). |
| `setUV(geo, i, vec2(u, v))` | Defaults to (0, 0). The top-left of an image is (0, 0). |
| `setIndex(geo, i, vertex)` | Set each index of an indexed mesh. All indices are zero-based. |
| `newMesh(geo, paint)` | Check completeness and seal the geometry on first use. Reuse the same handle for more nodes or materials. |

Supply floating-point components for vertex attributes. Use counterclockwise
winding for front faces. The renderer culls back faces and writes depth.
Animate the node or shader after setup. The buffers are immutable and do
not participate in the built-in sun shadow pass.

## Supply a texture

Declare a parameter such as `pattern: Uniform[Sampler2D]` in the shader.
Sample it with `texture(pattern, uv)`. Set `paint.uniforms.pattern` during
setup, then assign any existing `Texture` to that property on a later tick.

- `newTexture(image)` snapshots a Pixie image. Import `pixie` to draw on
  the source. Subsequent drawing leaves the snapshot unchanged.
- `loadTexture(Tile)` reads an 8-bit PNG from the game or a mounted pack.
  Declare a top-level constant such as `const Tile = staticText("tile.png")`
  or `const Tile = staticText("art:tile.png")`.

Textures use straight RGBA, linear filtering and clamped UVs. The example
uses `fract` to tile the print. Each shader's sampler units are resolved
when it links. Switching a texture writes a numeric handle. Shader body
edits keep the uploaded resources. Changes to setup or packed art rebuild
them. A failed setup or shader link leaves the live scene intact.

Each game can allocate up to 1,024 geometries, 262,144 vertices and
1,048,576 indices in total. Up to 128 textures can share 4,194,304 pixels,
with each side at most 2,048 pixels. The VM work budget and Pixie surface
limits also apply.
