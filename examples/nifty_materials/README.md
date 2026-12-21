# Contour Lights

From the Polyworld root, run the game with native Nifty and live shader edits.

```sh
./tmp/polyworld_nifty examples/nifty_materials/game --auto-reload
```

Press **Space** to freeze or resume the contours. The three boxes share one
shader program. Each has a different color, band count and animation phase.
The floor uses a second shader. Both live in [materials.nifty](game/materials.nifty).
Try changing the contour function while the player is running.

## Add a material to a game

Use a scene game with `"api": "scene"` in `game.json`. Put self-contained
shader blocks in `materials.nifty` at the game root. This file can contain
`shaderlib` helpers. It cannot import files. A minimal material looks like this.

```nim
shader paint:
  proc vertex(position: Vec3, modelViewProjectionMatrix: Uniform[Mat4]) =
    gl_Position = modelViewProjectionMatrix * vec4(position, 1.0)
  proc fragment(tint: Uniform[Vec3], color: var Vec4) =
    color = vec4(tint, 1.0)
```

Import `polyworld_scene` and `polyworld_materials` in your game. The player
generates `PaintUniforms`, `newPaintMaterial()` and the typed property setters
in memory from the `paint` declaration. No generated file belongs in the game.
[main.nifty](game/main.nifty) shows the full camera and render loop.

```nim
var ink: ShaderMaterial[PaintUniforms]
# During setupFrame, after creating the scene
ink = newPaintMaterial()
ink.uniforms.tint = vec3(0.1, 0.8, 1.0)
add(scene.root, newMesh(BoxGeometry(1000, 1000, 1000), ink))
```

Assign whole uniform values again on any frame before `render(scene, camera)`.
Passing the same material to multiple meshes shares its values. Call the
constructor again during setup for independent values. Keep any values you
need to read in your simulation. The generated properties are write-only.

| Shader declaration | Gameplay assignment |
| --- | --- |
| `Uniform[float32]` | `ink.uniforms.time = float64(timeMilli) / 1000.0` |
| `Uniform[int]` | `ink.uniforms.bands = 5` |
| `Uniform[bool]` | `ink.uniforms.lit = true` |
| `Uniform[Sampler2D]` | `ink.uniforms.pattern = newTexture(image)` or `loadTexture(Tile)` |
| `Uniform[Vec2]`, `Uniform[Vec3]`, `Uniform[Vec4]` | `vec2`, `vec3`, `vec4` with floating-point components |

The host checks that floats are finite and fit in float32 and that integers
fit in a signed 32-bit value. Numeric uniforms default to zero. Assign each
sampler a texture before setup ends. The engine
fills these optional `Uniform[Mat4]` values for each draw.

- `modelMatrix` includes the node hierarchy and box dimensions.
- `viewMatrix` and `projectionMatrix` come from the active camera.
- `modelViewMatrix` and `modelViewProjectionMatrix` combine those matrices.

The desktop OpenGL player draws opaque `BoxGeometry` and `BufferGeometry`
with `position: Vec3`, `normal: Vec3` and `uv: Vec2` vertex inputs. See
[Enamel Knot](../nifty_geometry/README.md) for custom triangles and textures.
Boxes cast shadows using the original cube. Custom buffers skip that pass.
Arrays, custom matrices and compute passes are outside this interface. Use trusted shaders.
CPU work budgets do not limit graphics driver execution.

Shader-body edits retain the scene and material values. A uniform layout
change regenerates the API and reruns setup, so update the script assignments
along with the shader. A failed compilation or link leaves the previous
game running. The player accepts up to 64 material shaders, 64 custom fields
per shader and 4096 instances per game.
