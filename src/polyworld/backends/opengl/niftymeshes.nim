## User-authored ShaderMaterial passes on the standard scene's box geometry.
import std/[tables, strutils]
import vmath, passapi
from nifty/glsltypes import ShaderStage, ShaderSource, GType
import ../../[niftymaterials, niftypack, niftygraph]

type
  BoxVertex = object
    position, normal: Vec3
    uv: Vec2
  MeshPass = ref object
    gpu: ShaderProgram
    vertex, fragment: string
    matrices: array[MatrixNames.len, GLint]
    locations: seq[GLint]
  MaterialRenderer* = object
    shaders: GameShaders
    passes: seq[MeshPass]
    vertices, indices: VertexBuffer
    count: int

proc close*(r: var MaterialRenderer) =
  for p in r.passes: p.gpu.destroy()
  r.vertices.destroy()
  r.indices.destroy()
  r = MaterialRenderer()

proc uploadBox*(r: var MaterialRenderer, positions, normals: openArray[Vec3],
                uvs: openArray[Vec2], indices: openArray[uint16]) =
  if r.vertices != nil: return
  var vertices = newSeq[BoxVertex](positions.len)
  for i, p in positions:
    vertices[i] = BoxVertex(position: p, normal: normals[i], uv: uvs[i])
  r.vertices = newBuffer(vertices)
  r.indices = newIndexBuffer(indices)
  r.count = indices.len

proc link(d: MaterialDef, vertex, fragment: string): MeshPass =
  let layout = VertexLayout(stride: sizeof(BoxVertex), attributes: @[
    VertexAttribute(name: "position", format: Float3, offset: offsetOf(BoxVertex, position)),
    VertexAttribute(name: "normal", format: Float3, offset: offsetOf(BoxVertex, normal)),
    VertexAttribute(name: "uv", format: Float2, offset: offsetOf(BoxVertex, uv))])
  try:
    let gpu = newProgram(vertex, fragment, layout)
    result = MeshPass(gpu: gpu, vertex: vertex, fragment: fragment)
    for name in gpu.attributes.keys:
      if name notin ["position", "normal", "uv"] and not name.startsWith("gl_"):
        gpu.destroy()
        raise newException(NiftyPackError, d.name & ": unsupported BoxGeometry input " & name)
    for i, name in MatrixNames:
      result.matrices[i] = gpu.uniforms.getOrDefault(name, -1)
    for field in d.fields:
      result.locations.add gpu.uniforms.getOrDefault(field.name, -1)
  except GpuError as error:
    raise newException(NiftyPackError, "ShaderMaterial " & d.name & ": " & error.msg)

proc linkMaterials*(r: var MaterialRenderer, shaders: GameShaders) =
  ## A bad edit must leave the previous programs and numeric slot tables live.
  if r.shaders == shaders: return
  var next: seq[MeshPass]
  var created: seq[MeshPass]
  try:
    if shaders.materials != nil:
      for i, d in shaders.materials.definitions:
        var vertex, fragment: string
        for stage in shaders.stages:
          if stage.id == d.id:
            case stage.stage
            of glsltypes.shaderVertex: vertex = stage.source
            of glsltypes.shaderFragment: fragment = stage.source
            else: discard
        if i < r.passes.len and r.passes[i].vertex == vertex and r.passes[i].fragment == fragment:
          next.add r.passes[i]
        else:
          let p = link(d, vertex, fragment)
          created.add p
          next.add p
  except CatchableError:
    for p in created: p.gpu.destroy()
    raise
  for i, old in r.passes:
    if i >= next.len or old != next[i]: old.gpu.destroy()
  r.passes = move(next)
  r.shaders = shaders

proc matrix(loc: GLint, v: Mat4) {.inline.} =
  glUniformMatrix4fv(loc, 1, GL_FALSE, cast[ptr GLfloat](v.addr))

proc drawMaterial*(r: MaterialRenderer, cmd: DrawCommand, view, projection: Mat4) =
  let m = r.shaders.materials.instance(cmd.boxMaterial)
  let pass = r.passes[m.definition]
  let model = cmd.matrixWorld * scale(vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz))
  if gameOwnsDrawState(): beginSceneDraws()
  preserveDrawState:
    glUseProgram(pass.gpu.handle)
    template upload(i: int, expression: untyped) =
      if pass.matrices[i] >= 0: matrix(pass.matrices[i], expression)
    upload(0, model)
    upload(1, view)
    upload(2, projection)
    upload(3, view * model)
    upload(4, projection * view * model)
    for i, loc in pass.locations:
      if loc < 0: continue
      let v = addr m.values[i]
      case r.shaders.materials.definitions[m.definition].fields[i].kind
      of glsltypes.gInt, glsltypes.gBool: glUniform1i(loc, v.integer)
      of glsltypes.gFloat: glUniform1f(loc, v.numbers[0])
      of glsltypes.gVec2: glUniform2fv(loc, 1, v.numbers[0].addr)
      of glsltypes.gVec3: glUniform3fv(loc, 1, v.numbers[0].addr)
      of glsltypes.gVec4: glUniform4fv(loc, 1, v.numbers[0].addr)
      else: raiseAssert "unvalidated material type"
    pass.gpu.draw(r.vertices, r.count, DrawState(depthTest: true, depthWrite: true,
      cull: CullBack), indices = r.indices, index32 = false)
