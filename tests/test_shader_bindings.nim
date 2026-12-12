## Checks shared name resolution without assuming matching stage layouts.

import polyworld/[shadermetadata, shaderbindings]

type Resource = ref object
  handle: int

let
  vertex = ShaderLayout(
    fields: @[
      ShaderField(name: "transform"), ShaderField(name: "shared")
    ],
    textures: @[
      ShaderTextureBinding(name: "sharedImage", index: 3, samplerIndex: 7),
      ShaderTextureBinding(name: "vertexImage", index: 1, samplerIndex: 4)
    ]
  )
  fragment = ShaderLayout(
    fields: @[
      ShaderField(name: "shared"), ShaderField(name: "tint")
    ],
    textures: @[
      ShaderTextureBinding(name: "fragmentImage", index: 0, samplerIndex: 2),
      ShaderTextureBinding(name: "sharedImage", index: 6, samplerIndex: 5,
        comparison: true)
    ]
  )
var bindings = initShaderBindings[Resource](vertex, fragment)
doAssert bindings.uniformFields("transform") == [0, -1]
doAssert bindings.uniformFields("shared") == [1, 0]
doAssert bindings.uniformFields("tint") == [-1, 1]
doAssert bindings.uniformFields("missing") == [-1, -1]
doAssert bindings.textures.len == 4
for i, binding in bindings.textures:
  doAssert binding.resource == nil
  doAssert binding.stage == (if i < 2: 0 else: 1)
  doAssert binding.input == (if i < 2: vertex.textures[i]
    else: fragment.textures[i - 2])

let
  shared = Resource(handle: 11)
  replacement = Resource(handle: 17)
  vertexOnly = Resource(handle: 23)
  fragmentOnly = Resource(handle: 29)
bindings.bindTexture("sharedImage", shared)
bindings.bindTexture("vertexImage", vertexOnly)
bindings.bindTexture("fragmentImage", fragmentOnly)
bindings.bindTexture("missing", replacement)
doAssert bindings.textures[0].resource == shared
doAssert bindings.textures[1].resource == vertexOnly
doAssert bindings.textures[2].resource == fragmentOnly
doAssert bindings.textures[3].resource == shared

# Resources remain live references: their native handle can change in place.
shared.handle = 31
doAssert bindings.textures[0].resource.handle == 31
doAssert bindings.textures[3].resource.handle == 31
bindings.bindTexture("sharedImage", replacement)
doAssert bindings.textures[0].resource == replacement
doAssert bindings.textures[3].resource == replacement
bindings.bindTexture("sharedImage", Resource(nil))
doAssert bindings.textures[0].resource == nil
doAssert bindings.textures[3].resource == nil
doAssert bindings.textures[1].resource == vertexOnly
doAssert bindings.textures[2].resource == fragmentOnly

var empty = initShaderBindings[Resource](ShaderLayout(), ShaderLayout())
doAssert empty.uniformFields("missing") == [-1, -1]
empty.bindTexture("missing", shared)
doAssert empty.textures.len == 0
echo "Shared shader field and texture bindings passed"
