## User-authored ShaderMaterial passes for the standard scene.
import std/[tables, strutils]
import vmath, passapi
from chroma import color
from nifty/glsltypes import ShaderStage, ShaderSource, GType
import ../../[niftymaterials, niftypack, niftygraph]
from ../passes/meshes import ModelLayout

type
  MeshBuffers = object
    vertices, indices: VertexBuffer
    count: int
  MeshResources = object
    meshes: seq[MeshBuffers]
    textures: seq[GpuImage]
  MeshPass = ref object
    gpu: ShaderProgram
    vertex, fragment: string
    matrices: array[MatrixNames.len, GLint]
    sceneUnit, depthUnit, hudUnit: int
    locations: seq[GLint]
  MaterialRenderer* = object
    shaders: GameShaders
    passes: seq[MeshPass]
    box: MeshBuffers
    screen: MeshBuffers
    world, hud: RenderTarget
    resources: MeshResources

proc destroy(mesh: MeshBuffers) =
  mesh.vertices.destroy()
  mesh.indices.destroy()

proc destroy(resources: MeshResources) =
  for mesh in resources.meshes: mesh.destroy()
  for image in resources.textures: image.destroy()

proc upload(resources: var MeshResources, lib: MaterialLibrary) =
  if lib == nil: return
  resources.meshes.setLen(lib.geometries.len)
  for i, geo in lib.geometries:
    if not geo.sealed: continue
    let mesh = addr resources.meshes[i]
    mesh.vertices = newBuffer(geo.vertices)
    mesh.count = geo.vertices.len
    if geo.indices.len > 0:
      mesh.indices = newIndexBuffer(geo.indices)
      mesh.count = geo.indices.len
  for image in lib.textures:
    resources.textures.add newTexture(image)

proc close*(r: var MaterialRenderer) =
  for p in r.passes: p.gpu.destroy()
  r.box.destroy()
  r.screen.destroy()
  r.world.destroy()
  r.hud.destroy()
  r.resources.destroy()
  r = MaterialRenderer()

proc hasBox*(r: MaterialRenderer): bool =
  r.box.vertices != nil

proc uploadBox*(r: var MaterialRenderer, positions, normals: openArray[Vec3],
                uvs: openArray[Vec2], indices: openArray[uint16]) =
  if r.hasBox: return
  var vertices = newSeq[MeshVertex](positions.len)
  for i, p in positions:
    vertices[i] = MeshVertex(position: p, normal: normals[i], uv: uvs[i])
  r.box.vertices = newBuffer(vertices)
  r.box.indices = newIndexBuffer(indices)
  r.box.count = indices.len

proc link(d: MaterialDef, vertex, fragment: string): MeshPass =
  let layout = VertexLayout(stride: sizeof(MeshVertex), attributes: @[
    VertexAttribute(name: "position", format: Float3, offset: offsetOf(MeshVertex, position)),
    VertexAttribute(name: "normal", format: Float3, offset: offsetOf(MeshVertex, normal)),
    VertexAttribute(name: "uv", format: Float2, offset: offsetOf(MeshVertex, uv))])
  try:
    let inputs = if d.character: ModelLayout else: layout
    let gpu = newProgram(vertex, fragment, inputs)
    result = MeshPass(gpu: gpu, vertex: vertex, fragment: fragment)
    result.sceneUnit = gpu.samplerUnits.getOrDefault("sceneColor", -1)
    result.depthUnit = gpu.samplerUnits.getOrDefault("sceneDepth", -1)
    result.hudUnit = gpu.samplerUnits.getOrDefault("hudColor", -1)
    for name in gpu.attributes.keys:
      var known = name.startsWith("gl_")
      for attr in inputs.attributes:
        if attr.name == name: known = true
      if not known:
        gpu.destroy()
        raise newException(NiftyPackError, d.name & ": unsupported geometry input " & name)
    for i, name in MatrixNames:
      result.matrices[i] = gpu.uniforms.getOrDefault(name, -1)
    for field in d.fields:
      # For textures cache the unit index into the program's sampler array.
      if field.kind == glsltypes.gSampler2D:
        result.locations.add gpu.samplerUnits.getOrDefault(field.name, -1).GLint
      else:
        result.locations.add gpu.uniforms.getOrDefault(field.name, -1)
  except GpuError as error:
    raise newException(NiftyPackError, "ShaderMaterial " & d.name & ": " & error.msg)

proc linkMaterials*(r: var MaterialRenderer, shaders: GameShaders) =
  ## A bad edit must leave the previous programs and numeric slot tables live.
  if r.shaders == shaders: return
  let replaceResources = r.shaders == nil or r.shaders.materials != shaders.materials
  var staged: MeshResources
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
    if replaceResources: staged.upload(shaders.materials)
  except CatchableError:
    staged.destroy()
    for p in created: p.gpu.destroy()
    raise
  for i, old in r.passes:
    if i >= next.len or old != next[i]: old.gpu.destroy()
  if replaceResources:
    r.resources.destroy()
    r.resources = move(staged)
  r.passes = move(next)
  r.shaders = shaders

proc matrix(loc: GLint, v: Mat4) {.inline.} =
  glUniformMatrix4fv(loc, 1, GL_FALSE, cast[ptr GLfloat](v.addr))

proc characterProgram*(r: MaterialRenderer, token: int): ShaderProgram =
  ## The regular model draw fills in the pose and material of each glTF
  ## primitive. Supply the script's scene uniforms on the same program.
  let m = r.shaders.materials.instance(token)
  let definition = r.shaders.materials.definitions[m.definition]
  doAssert definition.character
  result = r.passes[m.definition].gpu
  for i, field in definition.fields:
    let v = m.values[i]
    let n = v.numbers
    case field.kind
    of glsltypes.gSampler2D: result.bindTexture(field.name, r.resources.textures[v.integer-1])
    of glsltypes.gInt, glsltypes.gBool: result.setUniform(field.name, v.integer)
    of glsltypes.gFloat: result.setUniform(field.name, n[0])
    of glsltypes.gVec2: result.setUniform(field.name, vec2(n[0],n[1]))
    of glsltypes.gVec3: result.setUniform(field.name, vec3(n[0],n[1],n[2]))
    of glsltypes.gVec4: result.setUniform(field.name, vec4(n[0],n[1],n[2],n[3]))
    else: raiseAssert "unvalidated character material type"

proc drawPass(r: MaterialRenderer, token: int, mesh: MeshBuffers, model, view,
              projection: Mat4, index32, post: bool, hud = false) =
  let m = r.shaders.materials.instance(token)
  let pass = r.passes[m.definition]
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
      of glsltypes.gSampler2D:
        pass.gpu.samplers[loc].image = r.resources.textures[v.integer - 1]
      of glsltypes.gInt, glsltypes.gBool: glUniform1i(loc, v.integer)
      of glsltypes.gFloat: glUniform1f(loc, v.numbers[0])
      of glsltypes.gVec2: glUniform2fv(loc, 1, v.numbers[0].addr)
      of glsltypes.gVec3: glUniform3fv(loc, 1, v.numbers[0].addr)
      of glsltypes.gVec4: glUniform4fv(loc, 1, v.numbers[0].addr)
      else: raiseAssert "unvalidated material type"
    if post and pass.sceneUnit >= 0:
      pass.gpu.samplers[pass.sceneUnit].image = r.world.color
    if post and pass.depthUnit >= 0:
      pass.gpu.samplers[pass.depthUnit].image = r.world.depth
    if hud and pass.hudUnit >= 0:
      pass.gpu.samplers[pass.hudUnit].image = r.hud.color
    let state = if hud: DrawState(blend: PremultipliedAlpha) elif post: DrawState() else: DrawState(depthTest: true, depthWrite: true, cull: CullBack)
    pass.gpu.draw(mesh.vertices, mesh.count, state, indices = mesh.indices, index32 = index32)

proc drawMaterial*(r: MaterialRenderer, cmd: DrawCommand, view, projection: Mat4) =
  if cmd.kind == DrawBufferGeometryCmd:
    r.drawPass(cmd.meshMaterial, r.resources.meshes[cmd.geometryId - 1],
      cmd.matrixWorld, view, projection, true, false)
  else:
    let model = cmd.matrixWorld * scale(vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz))
    r.drawPass(cmd.boxMaterial, r.box, model, view, projection, false, false)

proc prepareScreen(r: var MaterialRenderer) =
  if r.screen.vertices == nil:
    r.screen.vertices = newBuffer([
      MeshVertex(position: vec3(-1,-1,0), uv: vec2(0,0)),
      MeshVertex(position: vec3(3,-1,0), uv: vec2(2,0)),
      MeshVertex(position: vec3(-1,3,0), uv: vec2(0,2))])
    r.screen.count = 3

proc beginPost*(r: var MaterialRenderer, size: IVec2) =
  r.prepareScreen()
  if r.world == nil or r.world.width != size.x or r.world.height != size.y:
    r.world.destroy()
    r.world = newRenderTarget(size.x, size.y, colorFormat = Rgba16f)
  pushTarget(r.world)

proc finishPost*(r: MaterialRenderer, material: int, view, projection: Mat4) =
  popTarget()
  r.drawPass(material, r.screen, mat4(), view, projection, false, true)

proc beginHud*(r: var MaterialRenderer, size: IVec2) =
  ## Collect the overlays in a transparent texture, premultiplied by alpha.
  r.prepareScreen()
  if r.hud == nil or r.hud.width != size.x or r.hud.height != size.y:
    r.hud.destroy()
    r.hud = newRenderTarget(size.x, size.y, depth = false)
  pushTarget(r.hud)
  clear(color(0, 0, 0, 0), depth = false)

proc finishHud*(r: MaterialRenderer, material, mesh: int) =
  ## Composite that texture over the frame, on a mesh when the game has one.
  popTarget()
  r.drawPass(material, if mesh == 0: r.screen else: r.resources.meshes[mesh-1],
    mat4(), mat4(), mat4(), mesh != 0, false, true)
