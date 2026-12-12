## Resolves shared shader names once, retaining each stage's native bindings.

import std/tables, shadermetadata

type
  ShaderTextureSlot*[T] = object
    stage*: int ## Zero is the vertex stage; one is the fragment stage.
    input*: ShaderTextureBinding
    resource*: T
  ShaderBindings*[T] = object
    textures*: seq[ShaderTextureSlot[T]]
    fields: Table[string, array[2, int]]
    textureIndices: Table[string, seq[int]]

proc initShaderBindings*[T](vertex, fragment: ShaderLayout): ShaderBindings[T] =
  ## Keeps independent field and texture slots for names shared across stages.
  for stage, layout in [vertex, fragment]:
    for i, field in layout.fields:
      result.fields.mgetOrPut(field.name, [-1, -1])[stage] = i
    for input in layout.textures:
      result.textureIndices.mgetOrPut(input.name, @[]).add result.textures.len
      result.textures.add ShaderTextureSlot[T](stage: stage, input: input)

proc uniformFields*[T](bindings: ShaderBindings[T], name: string): array[2, int] =
  ## Finds both stage fields with one lookup; minus one means absent.
  bindings.fields.getOrDefault(name, [-1, -1])

proc bindTexture*[T](bindings: var ShaderBindings[T], name: string, resource: T) =
  ## Updates every matching stage while ignoring unused shader inputs.
  bindings.textureIndices.withValue(name, indices):
    for index in indices[]:
      if bindings.textures[index].resource != resource:
        bindings.textures[index].resource = resource
