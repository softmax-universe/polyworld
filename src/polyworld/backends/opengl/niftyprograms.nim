## Compile-time uniform setters and transactional linking for Nifty passes.
import std/[macros, tables]
import nifty/glsltypes
import vmath, passapi, ../../niftypack

type
  LinkedPass = ref object
    gpu: ShaderProgram
    locations: seq[GLint]
  Uniforms[Name: static[string]] = object
    linked: LinkedPass
  NiftyPass*[Name: static[string]] = object
    uniforms*: Uniforms[Name]
  PassSlot* = object
    name: string
    compute: bool
    fields: seq[ShaderUniform]
    dest: LinkedPass
  TextureBinding* = object
    unit: int
    texture: GLuint
    bindTexture: bool

proc program*(p: NiftyPass): ShaderProgram {.inline.} =
  if p.uniforms.linked != nil: result = p.uniforms.linked.gpu

proc handle*(p: NiftyPass): GLuint {.inline.} = p.program.handle

proc samplerUnit*(unit: int): TextureBinding =
  ## The pass binds its own textures, e.g. ping-pong simulation inputs.
  TextureBinding(unit: unit)

proc sampler*(unit: int, texture: GLuint): TextureBinding =
  TextureBinding(unit: unit, texture: texture, bindTexture: true)

proc upload(loc: GLint, v: TextureBinding, target: GLenum) {.inline.} =
  if v.bindTexture:
    glActiveTexture((GL_TEXTURE0.uint32 + v.unit.uint32).GLenum)
    glBindSampler(v.unit.GLuint, 0)
    glBindTexture(target, v.texture)
  if loc >= 0: glUniform1i(loc, v.unit.GLint)

proc upload(loc: GLint, v: bool) {.inline.} = glUniform1i(loc, v.GLint)
proc upload(loc: GLint, v: int) {.inline.} = glUniform1i(loc, v.GLint)
proc upload(loc: GLint, v: float32) {.inline.} = glUniform1f(loc, v)
proc upload(loc: GLint, v: Vec2) {.inline.} = glUniform2f(loc, v.x, v.y)
proc upload(loc: GLint, v: Vec3) {.inline.} = glUniform3f(loc, v.x, v.y, v.z)
proc upload(loc: GLint, v: Vec4) {.inline.} = glUniform4f(loc, v.x, v.y, v.z, v.w)
proc upload(loc: GLint, v: Mat4) {.inline.} =
  glUniformMatrix4fv(loc, 1, GL_FALSE, cast[ptr GLfloat](v.addr))
proc upload[N: static int](loc: GLint, v: array[N, Vec3]) {.inline.} =
  static: doAssert sizeof(Vec3) == 3 * sizeof(GLfloat)
  glUniform3fv(loc, N.GLsizei, cast[ptr GLfloat](v[0].addr))

func field(name: string, kind: GType, arrayLen = 0, binding = -1): ShaderUniform =
  ShaderUniform(name: name, kind: kind, arrayLen: arrayLen, binding: binding)

macro definePass(alias: untyped, name: static[string], compute: static[bool],
    fields: static[seq[ShaderUniform]]): untyped =
  ## Only the link descriptor retains names. Each setter has a constant index.
  let declarations = newLit(fields)
  result = quote do:
    type `alias`* = NiftyPass[`name`]
    proc slot*(pass: var `alias`): PassSlot =
      if pass.uniforms.linked == nil: pass.uniforms.linked = LinkedPass()
      PassSlot(name: `name`, compute: `compute`, fields: `declarations`,
        dest: pass.uniforms.linked)
  for i, u in fields:
    if u.kind in Images: continue # Image bindings are explicit in GLSL.
    let setter = ident(u.name & "=")
    var target: NimNode
    var typ = case u.kind
      of gFloat: bindSym"float32"
      of gBool: bindSym"bool"
      of gInt: bindSym"int"
      of gVec2: bindSym"Vec2"
      of gVec3: bindSym"Vec3"
      of gVec4: bindSym"Vec4"
      of gMat4: bindSym"Mat4"
      of gSampler2D..gMultiTex:
        target = case u.kind
          of gSampler2D, gShadow: bindSym"GL_TEXTURE_2D"
          of gSamplerCube: bindSym"GL_TEXTURE_CUBE_MAP"
          of gSampler3D: bindSym"GL_TEXTURE_3D"
          of gMultiTex: bindSym"GL_TEXTURE_2D_MULTISAMPLE"
          else: bindSym"GL_TEXTURE_2D_ARRAY"
        bindSym"TextureBinding"
      else: error("Unsupported Nifty uniform " & name & "." & u.name & ": " & $u.kind); nil
    if u.arrayLen > 0:
      typ = nnkBracketExpr.newTree(bindSym"array", newLit(u.arrayLen), typ)
    if target != nil:
      result.add quote do:
        proc `setter`*(u: Uniforms[`name`], value: `typ`) {.inline.} =
          upload(u.linked.locations[`i`], value, `target`)
    else:
      result.add quote do:
        proc `setter`*(u: Uniforms[`name`], value: `typ`) {.inline.} =
          let location = u.linked.locations[`i`]
          if location >= 0: upload(location, value)

include niftybindings

type Stages = array[ShaderStage, string]

proc describe(u: ShaderUniform): string =
  result = $u.kind
  if u.arrayLen > 0: result.add "[" & $u.arrayLen & "]"
  if u.binding >= 0: result.add " at binding " & $u.binding

proc find(sources: GameShaders, pass: PassSlot): Stages =
  var id: int64
  var declared: Table[string, ShaderUniform]
  let name = pass.name
  if sources != nil:
    for stage in sources.stages:
      if stage.name != name: continue
      if id != 0 and id != stage.id:
        raise newException(NiftyPackError, "Ambiguous Nifty shader " & name)
      result[stage.stage] = stage.source
      id = stage.id
      for u in stage.uniforms: declared[u.name] = u
  if (pass.compute and result[shaderCompute].len == 0) or
      (not pass.compute and (result[shaderVertex].len == 0 or result[shaderFragment].len == 0)):
    raise newException(NiftyPackError, "Missing Nifty shader stage for " & name)
  for expected in pass.fields:
    var actual: ShaderUniform
    let label = "Nifty uniform " & name & "." & expected.name
    if not declared.pop(expected.name, actual):
      raise newException(NiftyPackError, label & " is missing")
    if actual != expected:
      raise newException(NiftyPackError, label & " expected " & expected.describe &
        ", got " & actual.describe)
  for key in declared.keys:
    raise newException(NiftyPackError, "New Nifty uniform " & name & "." & key &
      " requires regenerated native bindings")

proc link(pass: PassSlot, stages: Stages): LinkedPass =
  try:
    let gpu = if pass.compute: newComputeProgram(stages[shaderCompute])
      else: newProgram(stages[shaderVertex], stages[shaderFragment])
    result = LinkedPass(gpu: gpu)
    for u in pass.fields:
      # Inactive declarations are legal and get a no-op location.
      result.locations.add gpu.uniforms.getOrDefault(u.name, -1)
  except GpuError as e:
    raise newException(NiftyPackError, "Nifty shader " & pass.name & ": " & e.msg)

proc linkPasses*(current: var GameShaders, next: GameShaders, passes: openArray[PassSlot]) =
  ## Build every replacement and its location table before committing any of them.
  if current != nil and current == next: return
  var changes: seq[tuple[dest: LinkedPass, replacement: LinkedPass]]
  try:
    for i in 0 ..< passes.len:
      let pass = passes[i]
      let stages = next.find(pass)
      if pass.dest.gpu != nil and stages == current.find(pass): continue
      changes.add (pass.dest, pass.link(stages))
  except CatchableError:
    for change in changes: change.replacement.gpu.destroy()
    raise
  for (dest, replacement) in changes:
    dest.gpu.destroy()
    dest.gpu = replacement.gpu
    dest.locations = move(replacement.locations)
  current = next
