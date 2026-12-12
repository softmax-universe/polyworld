import
  pixie, shady, vmath,
  polyworld/backends/passes/common,
  siegestones

const VertexFloats = 9

type SiegeStoneRenderer* = object
  program: ShaderProgram
  vertexBuffer: VertexBuffer
  sightTexture: GpuImage
  vertices: int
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

proc close*(renderer: var SiegeStoneRenderer) =
  ## Releases the stone's resources through the active graphics backend.
  destroy(renderer.program)
  destroy(renderer.vertexBuffer)
  destroy(renderer.sightTexture)
  renderer = SiegeStoneRenderer()

proc initSiegeStoneRenderer*(stone: SiegeStone): SiegeStoneRenderer =
  ## Uploads the original stone once and initializes a complete sight sampler.
  let vertices = stone.stoneVertices()
  if vertices.len == 0:
    raise newException(SiegeStoneError, "Cannot render an empty siege stone")
  try:
    result.program = newProgram(
      nativeStage(siegeStoneVertex, shaderVertex),
      nativeStage(siegeStoneFragment, shaderFragment),
      VertexLayout(stride: VertexFloats * sizeof(float32), attributes: @[
        VertexAttribute(name: "localPosition", format: Float3, offset: 0),
        VertexAttribute(name: "vertexNormal", format: Float3,
          offset: 3 * sizeof(float32)),
        VertexAttribute(name: "vertexColor", format: Float3,
          offset: 6 * sizeof(float32))
      ])
    )
    result.vertices = vertices.len div VertexFloats
    result.vertexBuffer = newBuffer(vertices)
    let white = newImage(1, 1)
    white.fill(rgba(255, 255, 255, 255))
    result.sightTexture = newTexture(white, linear = false)
  except CatchableError as error:
    result.close()
    raise newException(SiegeStoneError,
      "Unable to create siege stone renderer: " & error.msg)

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
  let image = newImage(width, width)
  for index, value in visibility:
    image.data[index] = rgbx(value, value, value, 255)
  if renderer.sightTexture == nil or renderer.sightTexture.width != width or
      renderer.sightTexture.height != width:
    destroy(renderer.sightTexture)
    renderer.sightTexture = newTexture(image, linear = false)
  else:
    updateTexture(renderer.sightTexture, image)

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
  if renderer.program == nil or
    (clipToSight and renderer.hasSight and not renderer.validSight):
      return
  preserveDrawState:
    let program = renderer.program
    program.setUniform("stoneModel", translate(position) * rotateY(yaw))
    program.setUniform("stoneViewProjection", viewProjection)
    program.bindTexture("stoneSight", renderer.sightTexture)
    program.setUniform("stoneClipSight", int32(clipToSight and renderer.hasSight))
    program.setUniform("stoneSightWidth", max(renderer.sightWidth, 1).float32)
    program.setUniform("stoneSightOrigin", renderer.sightOrigin)
    program.setUniform("stoneLightDirection", lightDirection)
    program.setUniform("stoneHighlight", highlight)
    program.setUniform("stoneShadow", shadow)
    draw(program, renderer.vertexBuffer, renderer.vertices,
      DrawState(depthTest: true, depthWrite: true, depthCompare: Less))
