## GPU terrain, scenery, and water rendering from shared Shady programs.

import
  std/[os, random, strformat, strutils, tables],
  chroma, gltf, pixie, pixie/internal, shady, vmath,
  ../../[assets, common, pathing, profiles, shadows, terrainblends,
    terrainmaps, terrainreliefs, terrainsurfaces, toon]
import ./textures
import ./common as driver
when defined(useDirectX) or defined(useVulkan): import ../../frustums

type
  TerrainVertexArray = VertexBuffer
  TerrainBuffer = VertexBuffer
  TerrainCount = int

include ../../shared/terrainshaders
include ../../shared/terrainstate

var
  terrainProgram, waterProgram, propProgram, treeProgram: ShaderProgram
  texturedPropProgram, texturedInstantProgram: ShaderProgram
  texturedOpaqueProgram, texturedInstantOpaqueProgram, solidWaterProgram: ShaderProgram

include ../../shared/terrainhooks
include ../../shared/terrainmeshes

when defined(useDirectX) or defined(useVulkan):
  var visibilityByGroup: Table[int32, seq[bool]]
  var visibilityRevision: uint64

  proc setPropVisibility*(group: int32, visible: seq[bool]) =
    visibilityByGroup.withValue(group, old):
      if old[] == visible: return
    visibilityByGroup[group] = visible
    inc visibilityRevision

  type SceneProp* = tuple[pack: PropPack, name: string, position: Vec3, facing, scale: float32]

  proc replaceTexturedGroup*(group: int32, props: openArray[SceneProp]) =
    ## Rebuild changed batches when landmark models or transforms change.
    var kept = 0
    for i in 0 ..< propPlacements.len:
      if propPlacements[i].group == group: continue
      if kept != i: swap(propPlacements[kept], propPlacements[i])
      inc kept
    propPlacements.setLen(kept)
    for slot, prop in props:
      # Baked placement yaw uses the opposite sign to vmath's rotateY.
      prop.pack.placeProp(prop.name, prop.position, -prop.facing, prop.scale, group = group)
      propPlacements[^1].slot = slot
    rebuildTexturedBatches()

proc terrainLayout(): VertexLayout =
  ## Describes the packed terrain vertex fields shared with mesh generation.
  VertexLayout(stride: TerrainVertexSize * sizeof(float32), attributes: @[
    VertexAttribute(name: "vertPos", format: Float3, offset: 0),
    VertexAttribute(name: "edgeMask", format: Float1, offset: 12),
    VertexAttribute(name: "normal", format: Float3, offset: 16),
    VertexAttribute(name: "tileColor", format: Float3, offset: 28),
    VertexAttribute(name: "materials", format: Float4, offset: 40),
    VertexAttribute(name: "cornerWeight", format: Float4, offset: 56),
    VertexAttribute(name: "splatRange", format: Float3, offset: 72)
  ])

proc propLayout(): VertexLayout =
  ## Describes colored prop vertices in their shared packed representation.
  VertexLayout(stride: 9 * sizeof(float32), attributes: @[
    VertexAttribute(name: "vertPos", format: Float3, offset: 0),
    VertexAttribute(name: "vertColor", format: Float3, offset: 12),
    VertexAttribute(name: "normal", format: Float3, offset: 24)
  ])

proc treeLayout(): VertexLayout =
  ## Describes textured foliage vertices with independent brightness.
  VertexLayout(stride: TreeVertexSize * sizeof(float32), attributes: @[
    VertexAttribute(name: "vertPos", format: Float3, offset: 0),
    VertexAttribute(name: "vertUv", format: Float3, offset: 12),
    VertexAttribute(name: "normal", format: Float3, offset: 24),
    VertexAttribute(name: "vertBrightness", format: Float1, offset: 36)
  ])

proc texturedLayout(): VertexLayout =
  ## Describes textured prop vertices with their baked material colors.
  VertexLayout(stride: 12 * sizeof(float32), attributes: @[
    VertexAttribute(name: "vertPos", format: Float3, offset: 0),
    VertexAttribute(name: "vertUv", format: Float3, offset: 12),
    VertexAttribute(name: "normal", format: Float3, offset: 24),
    VertexAttribute(name: "vertTint", format: Float3, offset: 36)
  ])

proc waterLayout(): VertexLayout =
  ## Describes the water positions and normals used by override shaders too.
  VertexLayout(stride: 6 * sizeof(float32), attributes: @[
    VertexAttribute(name: "vertPos", format: Float3, offset: 0),
    VertexAttribute(name: "normal", format: Float3, offset: 12)
  ])

proc depthLayout(stride: int, cutout = false): VertexLayout =
  ## Selects position and optional texture coordinates from an existing mesh.
  result = VertexLayout(stride: stride * sizeof(float32), attributes: @[
    VertexAttribute(name: "vertPos", format: Float3, offset: 0)
  ])
  if cutout:
    result.attributes.add VertexAttribute(
      name: "vertUv", format: Float3, offset: 12
    )

proc replaceBuffer[T](buffer: var VertexBuffer, values: seq[T]) =
  ## Uploads a packed mesh, retaining its allocation across ordinary rebakes.
  if values.len == 0:
    return
  if buffer == nil:
    buffer = newBuffer(values)
  else:
    updateBuffer(buffer, values)

proc initTerrainPrograms() =
  ## Compiles all terrain stages directly from their shared Shady procedures.
  terrainProgram = newProgram(
    nativeStage(terrainVert, shaderVertex),
    nativeStage(terrainFrag, shaderFragment), terrainLayout()
  )
  waterProgram =
    if waterShaderOverride.vertex.len > 0:
      newProgram(waterShaderOverride.vertex,
        waterShaderOverride.fragment, waterLayout())
    else:
      newProgram(
        nativeStage(waterVert, shaderVertex),
        nativeStage(waterFrag, shaderFragment), waterLayout()
      )
  solidWaterProgram = newProgram(
    nativeStage(solidWaterVert, shaderVertex),
    nativeStage(solidWaterFrag, shaderFragment),
    VertexLayout(stride: 6 * sizeof(float32), attributes: @[
      VertexAttribute(name: "vertPos", format: Float3, offset: 0)
    ])
  )
  texturedOpaqueProgram = newProgram(
    nativeStage(texturedPropVert, shaderVertex),
    nativeStage(texturedOpaqueFrag, shaderFragment), texturedLayout()
  )
  texturedInstantOpaqueProgram = newProgram(
    nativeStage(texturedPropVert, shaderVertex),
    nativeStage(texturedInstantOpaqueFrag, shaderFragment), texturedLayout()
  )
  propProgram = newProgram(
    nativeStage(propVert, shaderVertex),
    nativeStage(propFrag, shaderFragment), propLayout()
  )
  treeProgram = newProgram(
    nativeStage(treeVert, shaderVertex),
    nativeStage(treeFrag, shaderFragment), treeLayout()
  )
  texturedPropProgram = newProgram(
    nativeStage(texturedPropVert, shaderVertex),
    nativeStage(texturedPropFrag, shaderFragment), texturedLayout()
  )
  texturedInstantProgram = newProgram(
    nativeStage(texturedPropVert, shaderVertex),
    nativeStage(texturedInstantFrag, shaderFragment), texturedLayout()
  )

when defined(useDirectX) or defined(useVulkan):
  var
    casterRevision: uint64
    terrainShadowCache: array[2, tuple[target: RenderTarget, transform: Mat4,
      geometry, textures, visibility: uint64]]
template invalidateTerrainShadows() =
  when defined(useDirectX) or defined(useVulkan): inc casterRevision

proc initTerrainBuffers() =
  ## Defers GPU allocations until the shared geometry is first uploaded.
  meshVertexCount = 0
  waterVertexCount = 0
  treeVertexCount = 0
  propVertexCount = 0
  invalidateTerrainShadows()
  when defined(useDirectX) or defined(useVulkan):
    visibilityByGroup.clear()
    for cached in terrainShadowCache.mitems:
      destroy(cached.target)
      cached.target = nil
  destroy(vertexBuffer)
  destroy(waterVertexBuffer)
  destroy(treeVertexBuffer)
  destroy(propVertexBuffer)
  vertexBuffer = nil
  waterVertexBuffer = nil
  treeVertexBuffer = nil
  propVertexBuffer = nil

proc initTerrainVisibility() =
  ## Initializes the tile visibility texture before the shared visible fill.
  visibilitySize = GridTiles
  visibilityTexture = createR8Texture(
    GridTiles, GridTiles, newSeq[uint8](GridTiles * GridTiles)
  )

proc uploadTerrainMesh() =
  ## Uploads terrain vertices after the shared geometry bake.
  invalidateTerrainShadows()
  replaceBuffer(vertexBuffer, mesh)

proc uploadWaterMesh() =
  ## Uploads surface geometry after the shared water bake.
  waterVertexCount = waterMesh.len div 6
  replaceBuffer(waterVertexBuffer, waterMesh)

proc uploadTreeMesh() =
  ## Uploads the packed foliage geometry.
  treeVertexCount = treeMesh.len div TreeVertexSize
  invalidateTerrainShadows()
  replaceBuffer(treeVertexBuffer, treeMesh)

proc uploadPropMesh() =
  ## Uploads the packed colored scenery geometry.
  propVertexCount = propMesh.len div 9
  invalidateTerrainShadows()
  replaceBuffer(propVertexBuffer, propMesh)

proc updateTerrainMeshRange(offset, count: int) =
  ## Refreshes changed edge overlays from the current complete vertex data.
  invalidateTerrainShadows()
  replaceBuffer(vertexBuffer, mesh)

proc uploadTexturedBatch(batch: var TexturedBatch) =
  ## Uploads only a changed batch while preserving clean scene batches.
  invalidateTerrainShadows()
  when defined(useMetal4) or defined(useDirectX) or defined(useVulkan):
    # Keep the original triangle order and every material seam. Local sharing
    # bounds bake-time memory even for forests with millions of vertices.
    type Vertex = array[12, uint32]
    var unique: seq[Vertex]
    let count = batch.mesh.len div 12
    var indices = newSeq[uint32](count)
    var cache = initTable[Vertex, uint32]()
    for i in 0 ..< count:
      if i mod 3072 == 0: cache.clear()
      var v: Vertex
      copyMem(v.addr, batch.mesh[12 * i].addr, sizeof(Vertex))
      let next = unique.len.uint32
      let index = cache.mgetOrPut(v, next)
      if index == next: unique.add v
      indices[i] = index
    replaceBuffer(batch.vertexBuffer, unique)
    replaceBuffer(batch.indices, indices)
  else:
    replaceBuffer(batch.vertexBuffer, batch.mesh)

proc releaseTexturedBatch(batch: var TexturedBatch) =
  ## Releases a batch's geometry while leaving its shared texture alive.
  invalidateTerrainShadows()
  when defined(useMetal4) or defined(useDirectX) or defined(useVulkan):
    destroy(batch.indices)
  destroy(batch.vertexBuffer)
  batch = TexturedBatch()

proc releasePropModel(model: PropModel) =
  ## Releases both vertex representations owned by a standalone prop model.
  destroy(model.vertexBuffer)
  destroy(model.texturedVertexBuffer)
  model.vertexBuffer = nil
  model.texturedVertexBuffer = nil

proc uploadTerrainData(texture: var Texture, values: seq[float32]): Vec2 =
  ## Packs RGBA data records into a nearest-filtered floating-point texture.
  if values.len == 0 or values.len mod 4 != 0:
    raise newException(
      QuadTerrainError, "Terrain data needs complete RGBA records."
    )
  let
    count = values.len div 4
    width = min(1024, count)
    height = (count + width - 1) div width
  if count > 16_777_215 or height > 16384:
    raise newException(QuadTerrainError, "Terrain data exceeds GPU capacity.")
  var data = newSeq[float32](width * height * 4)
  copyMem(data[0].addr, unsafeAddr values[0], values.len * sizeof(float32))
  updateRgba32fTexture(texture, width, height, data)
  vec2(width.float32, height.float32)

proc uploadTerrainVisibility*(values: openArray[uint8], size = GridTiles) =
  ## Uploads a tile visibility map with arbitrary, tightly packed row widths.
  if visibilityTexture == nil:
    return
  if size <= 0 or values.len != size * size:
    raise newException(
      QuadTerrainError, "Terrain visibility needs one value per world tile."
    )
  updateR8Texture(visibilityTexture, size, size, values)
  visibilitySize = size

proc uploadAmbientOcclusion*(
    values: openArray[uint8], size: int, origin, span: Vec2
) =
  ## Uploads sky visibility at four receiver heights into RGBA channels.
  if size <= 0 or values.len != size * size * 4 or
      span.x <= 0 or span.y <= 0:
    raise newException(QuadTerrainError, "Invalid ambient occlusion field.")
  updateRgba8Texture(ambientTexture, size, size, values)
  ambientOrigin = origin
  ambientSpan = span

proc clearAmbientOcclusion*() =
  ## Releases optional ambient maps and restores unoccluded lighting.
  deleteTexture(ambientTexture)
  deleteTexture(ambientFallbackTexture)

proc uploadGroundMask*(values: openArray[uint8], size: int) =
  ## Uploads the two-channel terrain coverage mask.
  if size <= 0 or values.len != size * size * 2:
    raise newException(QuadTerrainError, "Ground mask needs two bytes per texel.")
  updateRg8Texture(groundMaskTexture, size, size, values)
  groundMaskActive = true

proc setEnvUniforms(program: ShaderProgram) =
  ## Binds the shared environment palette and ambient visibility field.
  let
    highlight = environmentHighlight
    shadow = environmentShadow
  program.setUniform("envHighlight", vec3(highlight.r, highlight.g, highlight.b))
  program.setUniform("envShadow", vec3(shadow.r, shadow.g, shadow.b))
  program.setUniform("envLightDirection", -environmentLight)
  program.setUniform("envLightLevel", lightLevel)
  program.setUniform("ambientEnabled", float32(ambientTexture != nil))
  program.setUniform("ambientBounds", vec4(
    ambientOrigin.x, ambientOrigin.y, ambientSpan.x, ambientSpan.y
  ))
  if ambientTexture != nil:
    program.bindTexture("ambientMap", ambientTexture)
  else:
    if ambientFallbackTexture == nil:
      ambientFallbackTexture = createRgba8Texture(
        1, 1, [255'u8, 255, 255, 255]
      )
    program.bindTexture("ambientMap", ambientFallbackTexture)

proc setShadowUniforms(program: ShaderProgram) =
  ## Binds the two interpolated sun maps with the GPU's receiver orientation.
  program.setUniform("shadowMvp0", sunShadowMvp(0))
  program.setUniform("shadowMvp1", sunShadowMvp(1))
  program.setUniform("shadowStep", sunShadowBlend)
  program.setUniform("shadowsOn", float32(sunShadowsActive()))
  program.setUniform("shadowStrength", sunShadowStrength * lightLevel)
  program.setUniform("shadowBias", sunShadowBias)
  program.setUniform("shadowTexel", SunShadowTexel)
  program.setUniform("shadowSoftness", sunShadowSoftness)
  program.setUniform("shadingStrength", sunShadingStrength)
  program.bindTexture("shadowMapPcf0", sunShadowTextures[0])
  program.bindTexture("shadowMapPcf1", sunShadowTextures[1])

proc setVisibilityUniforms(program: ShaderProgram) =
  ## Uses the same tile visibility coordinates for all terrain materials.
  program.setUniform("visibilityOffset", visibilitySize.float32 / 2)
  program.setUniform("visibilityScale", 1.0'f / visibilitySize.float32)
  program.bindTexture("visibilityTex", visibilityTexture)

proc bindTerrainData() =
  ## Binds material blends and procedural brush records to the terrain shader.
  terrainProgram.setUniform("unboostedMaterial", terrainUnboostedMaterial)
  terrainProgram.setUniform("generatedEnabled", float32(generatedTerrain))
  terrainProgram.setUniform("heightBlendEnabled", float32(terrainHeightBlending))
  terrainProgram.setUniform("splatsEnabled", float32(terrainSplats))
  terrainProgram.setUniform("splatAmount", clamp(terrainSplatAmount, 0.0'f, 1.0'f))
  terrainProgram.setUniform("splatDataSize", splatDimensions)
  terrainProgram.setUniform("blendDataSize", blendDimensions)
  terrainProgram.bindTexture("splatColors", splatColorArray)
  terrainProgram.bindTexture("splatHeights", splatHeightArray)
  terrainProgram.bindTexture("splatData", splatDataTexture)
  terrainProgram.bindTexture("blendData", blendDataTexture)

proc bindGroundMask() =
  ## Binds the optional coverage mask and circular curb controls.
  terrainProgram.setUniform("groundMaskEnabled", float32(groundMaskActive))
  terrainProgram.setUniform("groundLayers", groundLayerIndices)
  terrainProgram.setUniform("groundRing", groundRingValues)
  terrainProgram.setUniform("groundRingShape", groundRingShapeValues)
  if groundMaskTexture == nil:
    groundMaskTexture = createRg8Texture(1, 1, [0'u8, 0])
  terrainProgram.bindTexture("groundMask", groundMaskTexture)

proc drawTerrainRange*(
    viewProjection: Mat4, firstVertex, vertexCount: int, showEdges = false
) =
  ## Draws a contiguous visible subset of the baked terrain.
  if vertexCount <= 0 or vertexBuffer == nil:
    return
  terrainProgram.setEnvUniforms()
  terrainProgram.setShadowUniforms()
  terrainProgram.setVisibilityUniforms()
  terrainProgram.setUniform("mvp", viewProjection)
  terrainProgram.setUniform("borderWidthUniform", borderWidth)
  terrainProgram.setUniform("heightScale", amplitude)
  terrainProgram.setUniform("edgesEnabled", float32(showEdges))
  terrainProgram.setUniform("texScale", terrainTextureScale)
  terrainProgram.setUniform("blendDepth", terrainBlendDepth)
  terrainProgram.setUniform("heightBlend", terrainHeightBlend)
  terrainProgram.bindTexture("terrainTextures", terrainTextureArray)
  bindTerrainData()
  bindGroundMask()
  draw(terrainProgram, vertexBuffer, vertexCount,
    DrawState(depthTest: true, depthWrite: true), first = firstVertex)

proc uploadPropModel(model: PropModel) =
  ## Uploads the original colored model once for immediate prop drawing.
  if model.vertexBuffer == nil:
    model.vertexBuffer = newBuffer(propSource(model).vertices)
    model.vertexCount = propSource(model).vertices.len div 9

proc uploadTexturedPropModel(model: PropModel) =
  ## Uploads the shared model-space textured representation on first use.
  if model.texturedVertexBuffer == nil:
    model.texturedVertexBuffer = newBuffer(texturedPropMesh(model))
    model.vertexCount = propSource(model).vertices.len div 9

proc drawProp*(
    pack: PropPack, name: string, position: Vec3,
    rotation, propScale: float32, viewProjection: Mat4,
    tint = vec4(1, 1, 1, 1)
) =
  ## Draws standalone props with opaque/cutout materials and optional ghost alpha.
  if not pack.hasProp(name):
    return
  let
    model = pack.models[pack.names[name]]
    transform = translate(position) * rotateY(rotation) * scale(vec3(propScale))
  var state = DrawState(depthTest: true, depthWrite: tint.w >= 1.0'f)
  if tint.w < 1.0'f:
    state.blend = StraightAlpha
  template uniforms(program: ShaderProgram) =
    program.setEnvUniforms()
    program.setShadowUniforms()
    program.setVisibilityUniforms()
    program.setUniform("mvp", viewProjection * transform)
    program.setUniform("propModel", transform)
    program.setUniform("propTint", tint)
  if model.textureArray != nil:
    model.uploadTexturedPropModel()
    let opaqueCount = min(propSource(model).opaqueVertexCount, model.vertexCount)
    for opaque in [true, false]:
      let
        first = if opaque: 0 else: opaqueCount
        count = if opaque: opaqueCount else: model.vertexCount - opaqueCount
        program = if opaque: texturedInstantOpaqueProgram else: texturedInstantProgram
      if count <= 0: continue
      uniforms(program)
      program.setUniform("treeAlphaCutoff", TreeAlphaCutoff)
      program.bindTexture("treeTextures", model.textureArray)
      state.cull = if opaque: CullBack else: CullNone
      draw(program, model.texturedVertexBuffer, count, state, first = first)
  else:
    model.uploadPropModel()
    uniforms(propProgram)
    draw(propProgram, model.vertexBuffer, model.vertexCount, state)

type FrustumPlanes* = array[6, Vec4]

proc normalizePlane(p: Vec4): Vec4 {.inline.} =
  let len = sqrt(p.x * p.x + p.y * p.y + p.z * p.z)
  if len > 1e-6'f32: p / len else: p

proc extractFrustumPlanes*(vp: Mat4): FrustumPlanes =
  ## Extracts the six normalized clip-space frustum planes from a VP matrix.
  let
    r0 = vec4(vp[0, 0], vp[1, 0], vp[2, 0], vp[3, 0])
    r1 = vec4(vp[0, 1], vp[1, 1], vp[2, 1], vp[3, 1])
    r2 = vec4(vp[0, 2], vp[1, 2], vp[2, 2], vp[3, 2])
    r3 = vec4(vp[0, 3], vp[1, 3], vp[2, 3], vp[3, 3])
  result[0] = normalizePlane(r3 + r0) # left
  result[1] = normalizePlane(r3 - r0) # right
  result[2] = normalizePlane(r3 + r1) # bottom
  result[3] = normalizePlane(r3 - r1) # top
  result[4] = normalizePlane(r3 + r2) # near
  result[5] = normalizePlane(r3 - r2) # far

proc frustumIntersectsBox*(planes: FrustumPlanes, bMin, bMax: Vec3): bool =
  ## Conservative AABB vs frustum test using each plane's positive vertex.
  for p in planes:
    let
      px = if p.x >= 0.0'f32: bMax.x else: bMin.x
      py = if p.y >= 0.0'f32: bMax.y else: bMin.y
      pz = if p.z >= 0.0'f32: bMax.z else: bMin.z
    if p.x * px + p.y * py + p.z * pz + p.w < 0.0'f32:
      return false
  true

proc frustumIntersectsSphere*(planes: FrustumPlanes, center: Vec3,
    radius: float32): bool =
  ## Conservative sphere vs frustum test in world-space units.
  for p in planes:
    if p.x * center.x + p.y * center.y + p.z * center.z + p.w < -radius:
      return false
  true

when defined(useDirectX) or defined(useVulkan):
  proc drawVisible(batch: TexturedBatch, transform: Mat4, program: ShaderProgram,
      first, count: int, state: DrawState, layout = VertexLayout()) =
    # Retain native per-placement visibility while clipping to the material pass.
    let planes = extractFrustumPlanes(transform)
    var ranges: seq[IndexRange]
    var active: ptr seq[bool]
    visibilityByGroup.withValue(batch.group, slots): active = slots
    for instance in batch.bounds:
      if active != nil and instance.slot < active[].len and not active[][instance.slot]:
        continue
      if not frustumIntersectsBox(planes, instance.box.min, instance.box.max):
        continue
      let
        begin = max(first, instance.first)
        finish = min(first + count, instance.first + instance.count)
      if finish <= begin: continue
      if ranges.len > 0 and ranges[^1].first + ranges[^1].count == begin:
        ranges[^1].count += finish - begin
      else:
        ranges.add (begin, finish - begin)
    if ranges.len > 0:
      draw(program, batch.vertexBuffer, batch.vertexCount, state,
        indices = batch.indices, layout = layout, ranges = ranges)

proc drawTexturedBatches(viewProjection: Mat4) =
  ## Draws visible opaque geometry first, then cutout foliage in shared batches.
  let planes = extractFrustumPlanes(viewProjection)
  for opaque in [true, false]:
    let
      program = if opaque: texturedOpaqueProgram else: texturedPropProgram
      state = DrawState(depthTest: true, depthWrite: true,
        cull: if opaque: CullBack else: CullNone)
    program.setEnvUniforms()
    program.setShadowUniforms()
    program.setVisibilityUniforms()
    program.setUniform("mvp", viewProjection)
    program.setUniform("propModel", mat4())
    program.setUniform("treeAlphaCutoff", TreeAlphaCutoff)
    for batch in texturedBatches:
      let
        first = if opaque: 0 else: batch.opaqueVertexCount
        count = if opaque: batch.opaqueVertexCount else: batch.vertexCount - first
      if count <= 0 or not frustumIntersectsBox(planes, batch.boundsMin, batch.boundsMax):
        continue
      program.bindTexture("treeTextures", batch.textureArray)
      when defined(useDirectX) or defined(useVulkan):
        batch.drawVisible(viewProjection, program, first, count, state)
      elif defined(useMetal4):
        draw(program, batch.vertexBuffer, count, state,
          indices = batch.indices, first = first)
      else:
        draw(program, batch.vertexBuffer, count, state, first = first)

proc drawTerrain*(
    viewProjection: Mat4, showEdges = false,
    drawGround = true, drawProps = true
) {.measure.} =
  ## Draws opaque terrain, colored props, and cutout foliage in scene order.
  preserveDrawState:
    if drawGround:
      drawTerrainRange(viewProjection, 0, meshVertexCount, showEdges)
    if not drawProps:
      return
    let state = DrawState(depthTest: true, depthWrite: true)
    if propVertexCount > 0:
      propProgram.setEnvUniforms()
      propProgram.setShadowUniforms()
      propProgram.setVisibilityUniforms()
      propProgram.setUniform("mvp", viewProjection)
      propProgram.setUniform("propModel", mat4())
      propProgram.setUniform("propTint", vec4(1))
      draw(propProgram, propVertexBuffer, propVertexCount, state)
    if treeVertexCount > 0:
      treeProgram.setEnvUniforms()
      treeProgram.setShadowUniforms()
      treeProgram.setVisibilityUniforms()
      treeProgram.setUniform("mvp", viewProjection)
      treeProgram.setUniform("treeAlphaCutoff", TreeAlphaCutoff)
      treeProgram.bindTexture("treeTextures", treeTextureArray)
      draw(treeProgram, treeVertexBuffer, treeVertexCount, state)
    drawTexturedBatches(viewProjection)

proc waterShaderProgram*(): ShaderProgram =
  ## Returns the active water program for additional override shader inputs.
  waterProgram

proc drawSolidWater*(viewProjection: Mat4, color: Vec3, opacity, lift: float32,
    firstVertex, vertexCount: int, terrainFog: bool) =
  ## Composites simple water from the same baked positions and visibility map.
  if vertexCount <= 0 or waterVertexBuffer == nil:
    return
  solidWaterProgram.setUniform("mvp", viewProjection)
  solidWaterProgram.setUniform("solidWaterColor", vec4(color, clamp(opacity, 0, 1)))
  solidWaterProgram.setUniform("solidWaterLift", lift)
  solidWaterProgram.setUniform("solidWaterFog", float32(terrainFog))
  solidWaterProgram.setVisibilityUniforms()
  draw(solidWaterProgram, waterVertexBuffer, vertexCount,
    DrawState(depthTest: true, depthWrite: false, blend: PremultipliedAlpha),
    first = firstVertex)

proc drawWater*(
    viewProjection: Mat4, cameraEye: Vec3, offset = vec2(0),
    opacity = 0.55'f, highlightOpacity = 0.45'f,
    firstVertex = 0, vertexCount = -1
) =
  ## Draws transparent water after opaque objects, preserving override inputs.
  let count =
    if vertexCount < 0:
      waterVertexCount - firstVertex
    else:
      vertexCount
  if count <= 0 or waterVertexBuffer == nil:
    return
  waterProgram.setEnvUniforms()
  waterProgram.setVisibilityUniforms()
  waterProgram.setUniform("mvp", viewProjection)
  waterProgram.setUniform("cameraPos", cameraEye)
  waterProgram.setUniform("waterOffset", offset)
  waterProgram.setUniform("waterOpacity", opacity)
  waterProgram.setUniform("waterHighlightOpacity", highlightOpacity)
  waterProgram.bindTexture("waterNormals", waterNormalTextureArray)
  let blend =
    if waterPremultipliedAlpha:
      PremultipliedAlpha
    else:
      StraightAlpha
  draw(waterProgram, waterVertexBuffer, count,
    DrawState(depthTest: true, depthWrite: false, blend: blend),
    first = firstVertex)

proc drawDepthMesh(
    buffer: VertexBuffer, count, stride: int,
    transform: Mat4, texture: Texture = nil, first = 0, cull = CullNone,
    indices: VertexBuffer = nil
) =
  ## Reuses the baked vertex buffer in the current sun depth target.
  if count <= 0 or buffer == nil:
    return
  let cutout = texture != nil
  let program =
    if cutout:
      bindSunCutoutDepth(transform, TreeAlphaCutoff)
      sunBindCutoutTexture(texture)
      sunCutoutProgramId()
    else:
      bindSunDepth(transform)
      sunDepthProgramId()
  draw(program, buffer, count,
    DrawState(depthTest: true, depthWrite: true, cull: cull), first = first,
    indices = indices, layout = depthLayout(stride, cutout))

proc drawTerrainSunDepth*(firstVertex = 0, vertexCount = -1) {.measure.} =
  ## Draws baked terrain and all scenery into the active sun depth map.
  preserveDrawState:
    let
      transform = sunDepthPassMvp()
      count =
        if vertexCount < 0:
          meshVertexCount - firstVertex
        else:
          vertexCount
    drawDepthMesh(vertexBuffer, count, TerrainVertexSize, transform,
      first = firstVertex)
    drawDepthMesh(propVertexBuffer, propVertexCount, 9, transform)
    drawDepthMesh(treeVertexBuffer, treeVertexCount,
      TreeVertexSize, transform, treeTextureArray)
    let planes = extractFrustumPlanes(transform)
    for opaque in [true, false]:
      for batch in texturedBatches:
        let
          first = if opaque: 0 else: batch.opaqueVertexCount
          count = if opaque: batch.opaqueVertexCount else: batch.vertexCount - first
          cull = if opaque: CullBack else: CullNone
        if count <= 0 or not frustumIntersectsBox(planes, batch.boundsMin, batch.boundsMax):
          continue
        when defined(useDirectX) or defined(useVulkan):
          let program =
            if opaque:
              bindSunDepth(transform)
              sunDepthProgramId()
            else:
              bindSunCutoutDepth(transform, TreeAlphaCutoff)
              sunBindCutoutTexture(batch.textureArray)
              sunCutoutProgramId()
          batch.drawVisible(transform, program, first, count,
            DrawState(depthTest: true, depthWrite: true, cull: cull),
            depthLayout(12, not opaque))
        elif defined(useMetal4):
          drawDepthMesh(batch.vertexBuffer, count, 12, transform,
            if opaque: nil else: batch.textureArray, first, cull,
            indices = batch.indices)
        else:
          drawDepthMesh(batch.vertexBuffer, count, 12, transform,
            if opaque: nil else: batch.textureArray, first, cull)

when defined(useDirectX) or defined(useVulkan):
  proc drawCachedTerrainSunDepth*(step: int) =
    ## Seed a freshly cleared shadow pass with its stationary terrain casters.
    ## Dynamic actors continue drawing into the live map after the restore.
    let target = gpuRenderer.target
    let cached = addr terrainShadowCache[step]
    if cached.target == nil or cached.target.width != target.width or cached.target.height != target.height:
      destroy(cached.target)
      cached.target = newRenderTarget(target.width, target.height, color = false)
      cached.geometry = uint64.high
    let transform = sunDepthPassMvp()
    if cached.geometry == casterRevision and cached.textures == textureArrayRevision and cached.visibility == visibilityRevision and cached.transform == transform:
      copyTarget(cached.target, target, color = false)
    else:
      drawTerrainSunDepth()
      copyTarget(target, cached.target, color = false)
      cached.transform = transform
      cached.geometry = casterRevision
      cached.textures = textureArrayRevision
      cached.visibility = visibilityRevision

proc drawPropSunDepth*(
    pack: PropPack, name: string, position: Vec3,
    rotation, propScale: float32
) =
  ## Draws one immediate prop as a caster in the active sun depth map.
  if not pack.hasProp(name):
    return
  let
    model = pack.models[pack.names[name]]
    transform = sunDepthPassMvp() * translate(position) *
      rotateY(rotation) * scale(vec3(propScale))
  if model.textureArray != nil:
    model.uploadTexturedPropModel()
    let opaqueCount = min(propSource(model).opaqueVertexCount, model.vertexCount)
    drawDepthMesh(model.texturedVertexBuffer, opaqueCount, 12, transform,
      cull = CullBack)
    drawDepthMesh(model.texturedVertexBuffer, model.vertexCount - opaqueCount,
      12, transform, model.textureArray, first = opaqueCount)
  else:
    model.uploadPropModel()
    drawDepthMesh(model.vertexBuffer, model.vertexCount, 9, transform)
