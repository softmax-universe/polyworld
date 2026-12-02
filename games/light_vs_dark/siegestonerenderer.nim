import
  std/strutils,
  gltf, opengl, shady, vmath,
  siegestones

const
  VertexFloats = 9
  ShaderTarget =
    when defined(emscripten): glsl3WebGL
    else: glsl4Desktop
  UniformNames = [
    "stoneModel", "stoneViewProjection", "stoneSight", "stoneSightOrigin",
    "stoneSightWidth", "stoneClipSight", "stoneLightDirection",
    "stoneHighlight", "stoneShadow"
  ]

type
  StoneUniform = enum
    ModelUniform, ViewProjectionUniform, SightUniform, SightOriginUniform,
    SightWidthUniform, ClipSightUniform, LightDirectionUniform,
    HighlightUniform, ShadowUniform
  SiegeStoneRenderer* = object
    program, vertexArray, vertexBuffer, sightTexture: GLuint
    uniforms: array[StoneUniform, GLint]
    vertices: GLsizei
    sightWidth: int
    sightOrigin: Vec2
    hasSight, validSight: bool

var
  stoneModel: Uniform[Mat4]
  stoneViewProjection: Uniform[Mat4]
  stoneSight: Uniform[Sampler2D]
  stoneSightOrigin: Uniform[Vec2]
  stoneSightWidth: Uniform[float32]
  stoneClipSight: Uniform[int32]
  stoneLightDirection: Uniform[Vec3]
  stoneHighlight: Uniform[Vec3]
  stoneShadow: Uniform[Vec3]

proc siegeStoneVertex(
    localPosition, vertexNormal, vertexColor: Vec3,
    gl_Position: var Vec4,
    fragmentWorldXZ: var Vec2,
    fragmentNormal, fragmentColor: var Vec3
) =
  ## Places the original stone and retains world coordinates for sight clips.
  let world = stoneModel * vec4(localPosition, 1)
  gl_Position = stoneViewProjection * world
  fragmentWorldXZ = vec2(world.x, world.z)
  fragmentNormal = (stoneModel * vec4(vertexNormal, 0)).xyz
  fragmentColor = vertexColor

proc siegeStoneFragment(
    fragmentWorldXZ: Vec2,
    fragmentNormal, fragmentColor: Vec3,
    fragColor: var Vec4
) =
  ## Uses the same exact current-sight fragment rule as combat particles.
  if stoneClipSight != 0:
    let cell = floor(fragmentWorldXZ - stoneSightOrigin)
    if cell.x < 0.0'f or cell.y < 0.0'f or
      cell.x >= stoneSightWidth or cell.y >= stoneSightWidth:
        discardFragment()
    if texture(stoneSight, (cell + vec2(0.5'f)) / stoneSightWidth).x < 0.5'f:
      discardFragment()
  let
    lambert = max(dot(normalize(fragmentNormal),
      -normalize(stoneLightDirection)), 0.0'f)
    lighting: Vec3 = mix(stoneShadow, stoneHighlight, lambert)
  fragColor = vec4(fragmentColor * lighting, 1)

proc compileStage(kind: GLenum, source, label: string): GLuint =
  ## Compiles one stone shader with its expanded source in failures.
  result = glCreateShader(kind)
  let sources = allocCStringArray([source])
  defer: deallocCStringArray(sources)
  glShaderSource(result, 1, sources, nil)
  glCompileShader(result)
  var status: GLint
  glGetShaderiv(result, GL_COMPILE_STATUS, status.addr)
  if status == 0:
    var length: GLint
    glGetShaderiv(result, GL_INFO_LOG_LENGTH, length.addr)
    var log = newString(max(length.int, 1))
    glGetShaderInfoLog(result, length, nil, log.cstring)
    glDeleteShader(result)
    raise newException(SiegeStoneError,
      label & " failed:\n" & log.strip(chars = {'\0'}) & "\n" & source)

proc compileProgram(): GLuint =
  ## Links desktop or WebGL shaders for the static stone geometry.
  let
    vertex = compileStage(
      GL_VERTEX_SHADER,
      toShader(siegeStoneVertex, ShaderTarget, shaderVertex).replace(
        "precision highp float;",
        "precision highp float;\nprecision highp int;"
      ),
      "Siege stone vertex shader"
    )
    fragment = compileStage(
      GL_FRAGMENT_SHADER,
      toShader(siegeStoneFragment, ShaderTarget, shaderFragment).replace(
        "precision highp float;",
        "precision highp float;\nprecision highp int;"
      ),
      "Siege stone fragment shader"
    )
  result = glCreateProgram()
  glAttachShader(result, vertex)
  glAttachShader(result, fragment)
  glLinkProgram(result)
  glDeleteShader(vertex)
  glDeleteShader(fragment)
  var status: GLint
  glGetProgramiv(result, GL_LINK_STATUS, status.addr)
  if status == 0:
    var length: GLint
    glGetProgramiv(result, GL_INFO_LOG_LENGTH, length.addr)
    var log = newString(max(length.int, 1))
    glGetProgramInfoLog(result, length, nil, log.cstring)
    glDeleteProgram(result)
    raise newException(SiegeStoneError,
      "Siege stone shaders failed to link:\n" & log.strip(chars = {'\0'}))

proc stoneVertices(stone: SiegeStone): seq[float32] =
  ## Expands the original indexed triangles once, preserving face normals.
  for primitive in stone.node.mesh.primitives:
    let count = primitive.indices16.len + primitive.indices32.len
    for i in 0 ..< count:
      let
        index =
          if primitive.indices32.len > 0: primitive.indices32[i].int
          else: primitive.indices16[i].int
        point = primitive.points[index]
        normal = primitive.normals[index]
        material = primitive.material.baseColorFactor
      var color = vec3(material.r, material.g, material.b)
      if primitive.colors.len == primitive.points.len:
        let vertex = primitive.colors[index]
        color *= vec3(vertex.r.float32, vertex.g.float32,
          vertex.b.float32) / 255'f
      result.add [point.x, point.y, point.z,
        normal.x, normal.y, normal.z, color.x, color.y, color.z]

proc initSiegeStoneRenderer*(stone: SiegeStone): SiegeStoneRenderer =
  ## Uploads the original stone once and initializes a complete sight sampler.
  let vertices = stone.stoneVertices()
  if vertices.len == 0:
    raise newException(SiegeStoneError, "Cannot render an empty siege stone")
  result.program = compileProgram()
  result.vertices = (vertices.len div VertexFloats).GLsizei
  for uniform in StoneUniform:
    result.uniforms[uniform] = glGetUniformLocation(
      result.program, UniformNames[uniform.ord].cstring)
  var oldArray, oldBuffer, oldTexture: GLint
  glGetIntegerv(GL_VERTEX_ARRAY_BINDING, oldArray.addr)
  glGetIntegerv(GL_ARRAY_BUFFER_BINDING, oldBuffer.addr)
  glGetIntegerv(GL_TEXTURE_BINDING_2D, oldTexture.addr)
  glGenVertexArrays(1, result.vertexArray.addr)
  glBindVertexArray(result.vertexArray)
  glGenBuffers(1, result.vertexBuffer.addr)
  glBindBuffer(GL_ARRAY_BUFFER, result.vertexBuffer)
  glBufferData(GL_ARRAY_BUFFER, vertices.len * sizeof(float32),
    vertices[0].unsafeAddr, GL_STATIC_DRAW)
  for attribute in [
    (name: "localPosition", offset: 0),
    (name: "vertexNormal", offset: 3),
    (name: "vertexColor", offset: 6)
  ]:
    let location = glGetAttribLocation(result.program, attribute.name.cstring)
    doAssert location >= 0
    glEnableVertexAttribArray(location.GLuint)
    glVertexAttribPointer(location.GLuint, 3, cGL_FLOAT, GL_FALSE,
      (VertexFloats * sizeof(float32)).GLsizei,
      cast[pointer](attribute.offset * sizeof(float32)))
  glGenTextures(1, result.sightTexture.addr)
  glBindTexture(GL_TEXTURE_2D, result.sightTexture)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE.GLint)
  var white = [255'u8, 255, 255, 255]
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, 1, 1, 0,
    GL_RGBA, GL_UNSIGNED_BYTE, white[0].addr)
  glBindTexture(GL_TEXTURE_2D, oldTexture.GLuint)
  glBindVertexArray(oldArray.GLuint)
  glBindBuffer(GL_ARRAY_BUFFER, oldBuffer.GLuint)

proc updateSight*(
    renderer: var SiegeStoneRenderer,
    visibility: openArray[uint8],
    width: int,
    origin: Vec2
) =
  ## Uploads the current sight grid once for all projectiles in the frame.
  renderer.hasSight = visibility.len > 0
  renderer.validSight = width > 0 and visibility.len == width * width
  renderer.sightWidth = width
  renderer.sightOrigin = origin
  if not renderer.validSight:
    return
  var oldTexture, oldAlignment: GLint
  glGetIntegerv(GL_TEXTURE_BINDING_2D, oldTexture.addr)
  glGetIntegerv(GL_UNPACK_ALIGNMENT, oldAlignment.addr)
  glBindTexture(GL_TEXTURE_2D, renderer.sightTexture)
  glPixelStorei(GL_UNPACK_ALIGNMENT, 1)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_R8.GLint, width.GLsizei,
    width.GLsizei, 0, GL_RED, GL_UNSIGNED_BYTE, visibility[0].unsafeAddr)
  glPixelStorei(GL_UNPACK_ALIGNMENT, oldAlignment)
  glBindTexture(GL_TEXTURE_2D, oldTexture.GLuint)

proc restoreCapability(capability: GLenum, enabled: GLboolean) =
  ## Restores one caller-owned OpenGL capability.
  if enabled == GL_TRUE:
    glEnable(capability)
  else:
    glDisable(capability)

proc drawStone*(
    renderer: SiegeStoneRenderer,
    position: Vec3,
    yaw: float32,
    viewProjection: Mat4,
    clipToSight: bool,
    lightDirection = vec3(0.5'f, -1, 0.4),
    highlight = vec3(1),
    shadow = vec3(0.65'f)
) =
  ## Draws an opaque stone, discarding only enemy fragments outside sight.
  if renderer.program == 0 or
    (clipToSight and renderer.hasSight and not renderer.validSight):
      return
  let
    clip = clipToSight and renderer.hasSight
    oldDepth = glIsEnabled(GL_DEPTH_TEST)
    oldBlend = glIsEnabled(GL_BLEND)
    oldCull = glIsEnabled(GL_CULL_FACE)
  var
    oldProgram, oldArray, oldActive, oldTexture: GLint
    oldDepthMask: GLboolean
    model = translate(position) * rotateY(yaw)
    matrix = viewProjection
  glGetIntegerv(GL_CURRENT_PROGRAM, oldProgram.addr)
  glGetIntegerv(GL_VERTEX_ARRAY_BINDING, oldArray.addr)
  glGetIntegerv(GL_ACTIVE_TEXTURE, oldActive.addr)
  glGetBooleanv(GL_DEPTH_WRITEMASK, oldDepthMask.addr)
  glActiveTexture(GL_TEXTURE0)
  glGetIntegerv(GL_TEXTURE_BINDING_2D, oldTexture.addr)
  glBindTexture(GL_TEXTURE_2D, renderer.sightTexture)
  glEnable(GL_DEPTH_TEST)
  glDepthMask(GL_TRUE)
  glDisable(GL_BLEND)
  glDisable(GL_CULL_FACE)
  glUseProgram(renderer.program)
  glBindVertexArray(renderer.vertexArray)
  template location(uniform: StoneUniform): GLint =
    renderer.uniforms[uniform]
  glUniformMatrix4fv(location(ModelUniform), 1, GL_FALSE,
    cast[ptr float32](model.addr))
  glUniformMatrix4fv(location(ViewProjectionUniform), 1, GL_FALSE,
    cast[ptr float32](matrix.addr))
  glUniform1i(location(SightUniform), 0)
  glUniform1i(location(ClipSightUniform), clip.GLint)
  glUniform1f(location(SightWidthUniform), max(renderer.sightWidth, 1).float32)
  glUniform2f(location(SightOriginUniform),
    renderer.sightOrigin.x, renderer.sightOrigin.y)
  glUniform3f(location(LightDirectionUniform),
    lightDirection.x, lightDirection.y, lightDirection.z)
  glUniform3f(location(HighlightUniform), highlight.x, highlight.y, highlight.z)
  glUniform3f(location(ShadowUniform), shadow.x, shadow.y, shadow.z)
  glDrawArrays(GL_TRIANGLES, 0, renderer.vertices)
  glBindVertexArray(oldArray.GLuint)
  glUseProgram(oldProgram.GLuint)
  glDepthMask(oldDepthMask)
  restoreCapability(GL_DEPTH_TEST, oldDepth)
  restoreCapability(GL_BLEND, oldBlend)
  restoreCapability(GL_CULL_FACE, oldCull)
  glBindTexture(GL_TEXTURE_2D, oldTexture.GLuint)
  glActiveTexture(oldActive.GLenum)

proc close*(renderer: var SiegeStoneRenderer) =
  ## Releases stone buffers and shaders while their graphics context is active.
  glDeleteProgram(renderer.program)
  glDeleteVertexArrays(1, renderer.vertexArray.addr)
  glDeleteBuffers(1, renderer.vertexBuffer.addr)
  glDeleteTextures(1, renderer.sightTexture.addr)
  renderer = SiegeStoneRenderer()
