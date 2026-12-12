## Exercises the same terrain, scenery, water, and shadow pixels per backend.

include ../src/polyworld/backends/passes/quadterrain
import windy
when not (defined(useMetal4) or defined(useDirectX) or defined(useVulkan)):
  import opengl

const TestSize = 192

var testTarget: RenderTarget

proc coloredPixels(image: Image): int =
  ## Counts pixels drawn over the opaque black test background.
  for pixel in image.data:
    if pixel.r.int + pixel.g.int + pixel.b.int > 24:
      inc result

proc channelTotals(image: Image): array[3, int] =
  ## Measures the material color without depending on exact raster edges.
  for pixel in image.data:
    result[0] += pixel.r.int
    result[1] += pixel.g.int
    result[2] += pixel.b.int

proc darkenedPixels(reference, shadowed: Image): int =
  ## Counts receiver pixels made visibly darker by a shadow caster.
  doAssert reference.width == shadowed.width
  doAssert reference.height == shadowed.height
  for i, pixel in reference.data:
    let
      before = pixel.r.int + pixel.g.int + pixel.b.int
      after = shadowed.data[i].r.int + shadowed.data[i].g.int +
        shadowed.data[i].b.int
    if before > after + 24:
      inc result

proc solidImage(value: ColorRGBX): Image =
  ## Creates a small unambiguous texture-array layer for the pixel checks.
  result = newImage(4, 4)
  result.fill(value)

proc fixturePack(tint: Vec3, texture: Texture = nil): PropPack =
  ## Builds a vertical two-triangle prop with a known material and bounds.
  let model = PropModel(
    name: "card", height: 1.4'f, textureArray: texture, materialColors: true
  )
  for point in [
    vec3(-0.55, 0, 0), vec3(0.55, 0, 0), vec3(-0.55, 1.4, 0),
    vec3(0.55, 0, 0), vec3(0.55, 1.4, 0), vec3(-0.55, 1.4, 0)
  ]:
    model.vertices.add [
      point.x, point.y, point.z, tint.x, tint.y, tint.z,
      0.0'f, 0, 1
    ]
    model.uvs.add [(point.x + 0.55'f) / 1.1'f, point.y / 1.4'f, 1.0'f]
  result = PropPack(models: @[model], textureArray: texture)
  result.names[model.name] = 0

proc installTreeFixture() =
  ## Uploads the foliage layout with its UVs selecting array layer one.
  treeMesh.setLen(0)
  for point in [
    vec3(-0.55, 0, 0), vec3(0.55, 0, 0), vec3(-0.55, 1.4, 0),
    vec3(0.55, 0, 0), vec3(0.55, 1.4, 0), vec3(-0.55, 1.4, 0)
  ]:
    treeMesh.add [
      point.x, point.y, point.z,
      (point.x + 0.55'f) / 1.1'f, point.y / 1.4'f, 1.0'f,
      0.0'f, 0, 1, 1
    ]
  uploadTreeMesh()

template renderImage(body: untyped): Image =
  ## Captures a completed offscreen frame without presenting a window.
  block:
    driver.pushTarget(testTarget)
    driver.clear(color(0, 0, 0, 1), stencil = true)
    body
    let captured = driver.captureTargetImage(testTarget)
    driver.popTarget()
    when defined(useMetal4) or defined(useDirectX) or defined(useVulkan):
      driver.endFrame(present = false)
    captured

proc groundCapture(matrix: Mat4, casters: bool): Image =
  ## Draws ground receiving shadows from only the current scenery fixture.
  renderImage:
    sunDepthPasses(ivec2(TestSize, TestSize)):
      if casters:
        drawTerrainSunDepth(vertexCount = 0)
    drawTerrain(matrix, drawProps = false)

proc assertCasterShadow(
    matrix: Mat4, label: string, cutout: Texture = nil
) =
  ## Proves each vertex layout and cutout shader writes usable shadow depth.
  sunShadowsEnabled = true
  setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.04, 0.04, 0.04),
    -sunDirection)
  let
    unshadowed = groundCapture(matrix, false)
    shadowed = groundCapture(matrix, true)
    changed = darkenedPixels(unshadowed, shadowed)
  doAssert changed > 30,
    label & " must cast a visible terrain shadow, got " & $changed & " pixels."
  if cutout != nil:
    updateTextureArrayLayer(cutout, 1, @[solidImage(rgbx(0, 0, 0, 0))])
    let transparentShadow = groundCapture(matrix, true)
    doAssert darkenedPixels(unshadowed, transparentShadow) == 0,
      label & " transparent fragments must not cast shadows."
  sunShadowsEnabled = false
  setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.8, 0.8, 0.8))
  echo label, " shadow: ", changed, " pixels"

block sharedRendering:
  let window = newWindow(
    "Shared terrain regression", ivec2(TestSize, TestSize),
    visible = false, vsync = false
  )
  defer:
    closeSunShadows()
    driver.destroy(testTarget)
    when defined(useMetal4):
      shutdownMetal()
    elif defined(useDirectX) or defined(useVulkan):
      shutdownNative()
    window.close()
  when not (defined(useMetal4) or defined(useDirectX) or defined(useVulkan)):
    window.makeContextCurrent()
    loadExtensions()
  driver.initNative(window)
  testTarget = driver.newRenderTarget(TestSize, TestSize, stencil = true)
  initSunShadows(lightRadius = 8, lightDistance = 20)
  initTerrain(
    treeStyle = NoTrees,
    terrainStyle = GeneratedTerrain,
    rockStyle = NoRocks,
    settings = TerrainAssets(size: 1024)
  )
  sunAzimuth = 25
  sunElevation = 55
  sunShadowStrength = 1
  sunShadowBias = 0.0005'f
  updateSunMatrix()
  sunShadowsEnabled = false
  setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.8, 0.8, 0.8))
  var layer = QuadLayer(
    originX: GridTiles div 2 - 1, originZ: GridTiles div 2 - 1,
    width: 2, depth: 2, tiles: newSeq[Tile](4)
  )
  for tile in layer.tiles.mitems:
    tile.flags = TileExists or TileConnectedEast or TileConnectedSouth
    tile.kind = GrassTile
  installImmutableLayers(@[layer])
  bakeTerrain()
  let
    center = vec3(0, 0.5, 0)
    cameraEye = center + vec3(3, 4, 6)
    matrix = ortho(-1.8'f, 1.8'f, -1.8'f, 1.8'f, 0.1'f, 40'f) *
      lookAt(cameraEye, center, vec3(0, 1, 0))
    ground = renderImage:
      drawTerrain(matrix, drawProps = false)
  doAssert coloredPixels(ground) > 1000,
    "Generated terrain must produce visible pixels."
  echo "Terrain: ", coloredPixels(ground), " pixels"

  let colored = fixturePack(vec3(1, 0.08, 0.04))
  colored.placeProp("card", vec3(0), 0, 1)
  bakeProps()
  let coloredImage = renderImage:
    drawTerrain(matrix, drawGround = false)
  let coloredChannels = channelTotals(coloredImage)
  doAssert coloredPixels(coloredImage) > 400
  doAssert coloredChannels[0] > coloredChannels[1] * 3
  doAssert coloredChannels[0] > coloredChannels[2] * 3
  assertCasterShadow(matrix, "Colored props")

  clearSceneProps()
  bakeProps()
  let
    green = solidImage(rgbx(20, 220, 35, 255))
    transparent = solidImage(rgbx(0, 0, 0, 0))
    propTexture = createTextureArray(@[
      @[solidImage(rgbx(240, 20, 20, 255))], @[green]
    ], repeat = false)
    textured = fixturePack(vec3(1), propTexture)
  textured.placeProp("card", vec3(0), 0, 1)
  bakeProps()
  let texturedImage = renderImage:
    drawTerrain(matrix, drawGround = false)
  let texturedChannels = channelTotals(texturedImage)
  doAssert coloredPixels(texturedImage) > 400
  doAssert texturedChannels[1] > texturedChannels[0] * 3
  doAssert texturedChannels[1] > texturedChannels[2] * 3,
    "Textured props must sample the selected texture-array layer."
  updateTextureArrayLayer(propTexture, 1, @[transparent])
  let emptyProp = renderImage:
    drawTerrain(matrix, drawGround = false)
  doAssert coloredPixels(emptyProp) == 0,
    "Transparent textured prop fragments must be discarded."
  updateTextureArrayLayer(propTexture, 1, @[green])
  assertCasterShadow(matrix, "Textured props", propTexture)

  updateTextureArrayLayer(propTexture, 1, @[green])

  # New building and ghost rendering must use the same material split on every backend.
  for opaque in [false, true]:
    textured.models[0].opaqueVertexCount = if opaque: 6 else: 0
    let full = renderImage:
      drawProp(textured, "card", vec3(0), 0, 1, matrix)
    let ghost = renderImage:
      drawProp(textured, "card", vec3(0), 0, 1, matrix, vec4(1, 1, 1, 0.35))
    let
      fullChannels = channelTotals(full)
      ghostChannels = channelTotals(ghost)
    doAssert fullChannels[1] > 0
    doAssert ghostChannels[1] < fullChannels[1] * 6 div 10 and
      ghostChannels[1] > fullChannels[1] div 5,
      "Ghost alpha must apply to both opaque and cutout textured props."
  updateTextureArrayLayer(propTexture, 1, @[solidImage(rgbx(20, 220, 35, 64))])
  let opaqueLowAlpha = renderImage:
    drawProp(textured, "card", vec3(0), 0, 1, matrix)
  doAssert coloredPixels(opaqueLowAlpha) > 400,
    "Opaque prop materials must not discard low-alpha texels."
  textured.models[0].opaqueVertexCount = 0
  let cutoutLowAlpha = renderImage:
    drawProp(textured, "card", vec3(0), 0, 1, matrix)
  doAssert coloredPixels(cutoutLowAlpha) == 0,
    "Cutout prop materials must retain their alpha threshold."
  updateTextureArrayLayer(propTexture, 1, @[green])

  # Selective repainting keeps shared model geometry and UV layer indices intact.
  textured.textureImages = @[solidImage(rgbx(240, 20, 20, 255)), green]
  textured.sourceMatchLayer = -1
  for attempt in 0 .. 1:
    let repaint = retexturePropPack(textured, solidImage(rgbx(20, 35, 220, 255)),
      textureSize = 4, sourceImage = green)
    doAssert repaint.models[0].geometrySource == textured.models[0]
    doAssert repaint.models[0].vertices.len == 0
    doAssert repaint.propSize("card") == textured.propSize("card")
    let repainted = renderImage:
      drawProp(repaint, "card", vec3(0), 0, 1, matrix)
    let channels = channelTotals(repainted)
    doAssert channels[2] > channels[0] * 3 and channels[2] > channels[1] * 3,
      "Selective retexturing must replace the requested atlas layer."
    closePropPack(repaint)

  when defined(useMetal4):
    block indexedForestMaterials:
      # Adjacent quads share positions at their seam, but retain different UVs
      # and tint. The opaque prefix and cutout suffix must use index offsets.
      clearSceneProps()
      let
        bark = fixturePack(vec3(1, 0.5, 0.3), propTexture)
        leaves = fixturePack(vec3(0.3, 1, 0.5), propTexture)
        halfCutout = solidImage(rgbx(20, 220, 35, 255))
      for y in 0 ..< halfCutout.height:
        for x in halfCutout.width div 2 ..< halfCutout.width:
          halfCutout[x, y] = rgbx(20, 220, 35, 0)
      updateTextureArrayLayer(propTexture, 1, @[halfCutout])
      bark.models[0].opaqueVertexCount = 6
      bark.placeProp("card", vec3(-0.55'f * 0.8'f, 0, 0), 0, 0.8'f, group = 17)
      leaves.placeProp("card", vec3(0.55'f * 0.8'f, 0, 0), 0, 0.8'f, group = 17)
      bakeProps()
      doAssert texturedBatches.len == 1
      let batch = addr texturedBatches[0]
      doAssert batch.vertexCount == 12 and batch.opaqueVertexCount == 6
      doAssert batch.indices != nil and batch.indices.size == 12 * sizeof(uint32)
      doAssert batch.vertexBuffer.size == 8 * 12 * sizeof(float32),
        "Indexing must retain UV/tint seams while sharing repeated corners"
      let indexedColor = renderImage:
        drawTerrain(matrix, drawGround = false)
      sunShadowsEnabled = true
      setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.04, 0.04, 0.04),
        -sunDirection)
      let indexedShadow = groundCapture(matrix, true)
      let
        originalVertices = batch.vertexBuffer
        originalIndices = batch.indices
        expanded = newBuffer(bakeTexturedBatchMesh(batch[]))
      defer:
        batch.vertexBuffer = originalVertices
        batch.indices = originalIndices
        destroy(expanded)
      batch.vertexBuffer = expanded
      batch.indices = nil
      sunShadowsEnabled = false
      setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.8, 0.8, 0.8))
      let expandedColor = renderImage:
        drawTerrain(matrix, drawGround = false)
      doAssert indexedColor.data == expandedColor.data,
        "Indexed opaque/cutout draws must match the expanded triangle stream"
      sunShadowsEnabled = true
      setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.04, 0.04, 0.04),
        -sunDirection)
      let expandedShadow = groundCapture(matrix, true)
      doAssert indexedShadow.data == expandedShadow.data,
        "Indexed shadow ranges must preserve triangle order and alpha cutouts"
      sunShadowsEnabled = false
      setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.8, 0.8, 0.8))
      echo "Indexed forest material seams and shadow pixels match expanded geometry"

  when defined(useMetal4) or defined(useDirectX) or defined(useVulkan):
    block placementCulling:
      clearSceneProps()
      updateTextureArrayLayer(propTexture, 1, @[green])
      let
        bark = fixturePack(vec3(1, 0.5, 0.3), propTexture)
        leaves = fixturePack(vec3(0.3, 1, 0.5), propTexture)
        frontMatrix = ortho(-1.8'f, 1.8'f, -1.8'f, 1.8'f, 0.1'f, 40'f) *
          lookAt(vec3(0, 4, 6), center, vec3(0, 1, 0))
      bark.models[0].opaqueVertexCount = 6
      # The middle opaque pair and the two surviving cutout placements merge;
      # the first visible opaque placement is separated by a culled placement.
      for position in [vec3(-1, 0, 0), vec3(80, 0, 0),
          vec3(0, 0, 0), vec3(0.7, 0, 0)]:
        bark.placeProp("card", position, scale = 0.6'f, group = 29)
      leaves.placeProp("card", vec3(-80, 0, 0), group = 29)
      leaves.placeProp("card", vec3(2.6, 0, 0), rotation = 0.4'f,
        stretch = vec3(3, 1.2, 1), group = 29)
      leaves.placeProp("card", vec3(-0.8, 0, 0.5), scale = 0.5'f, group = 29)
      bakeProps()
      doAssert texturedBatches.len == 1
      let batch = addr texturedBatches[0]
      doAssert batch.bounds.len == 7 and batch.opaqueVertexCount == 24
      when defined(useMetal4) and defined(metalProfile):
        resetMetalProfile()
      let culled = renderImage:
        drawTerrain(frontMatrix, drawGround = false)
      doAssert coloredPixels(culled) > 400
      when defined(useMetal4) and defined(metalProfile):
        doAssert readMetalProfile().drawCalls == 3,
          "Visible adjacent placements must coalesce within each material pass"
        doAssert readMetalProfile().drawVertices == 30,
          "Culled placements must not submit their indices"
      let savedBounds = batch.bounds
      for bounds in batch.bounds.mitems:
        bounds.box = AABounds(min: vec3(-1000), max: vec3(1000))
      when defined(useMetal4) and defined(metalProfile):
        resetMetalProfile()
      let allPlacements = renderImage:
        drawTerrain(frontMatrix, drawGround = false)
      when defined(useMetal4) and defined(metalProfile):
        doAssert readMetalProfile().drawCalls == 2
        doAssert readMetalProfile().drawVertices == 42
      doAssert culled.data == allPlacements.data,
        "Culling rotated and stretched props must preserve color pixels"
      sunShadowsEnabled = true
      setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.04, 0.04, 0.04),
        -sunDirection)
      let allShadows = groundCapture(frontMatrix, true)
      batch.bounds = savedBounds
      let culledShadows = groundCapture(frontMatrix, true)
      doAssert culledShadows.data == allShadows.data,
        "Light-frustum culling must preserve opaque and cutout shadow pixels"

      # A caster completely outside the camera still shadows visible ground.
      clearSceneProps()
      leaves.placeProp("card", vec3(2.5, 4, 3), group = 31)
      bakeProps()
      let caster = texturedBatches[0].bounds[0].box
      doAssert not frustumIntersectsBox(extractFrustumPlanes(frontMatrix),
        caster.min, caster.max)
      doAssert frustumIntersectsBox(extractFrustumPlanes(sunLightMvp0),
        caster.min, caster.max)
      let
        withoutCaster = groundCapture(frontMatrix, false)
        withCaster = groundCapture(frontMatrix, true)
      doAssert darkenedPixels(withoutCaster, withCaster) > 30,
        "An off-camera prop inside the light frustum must retain its shadow"

      clearSceneProps()
      sunShadowsEnabled = false
      setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.8, 0.8, 0.8))
      var group: seq[SceneProp] = @[
        (bark, "card", vec3(-0.6, 0, 0), 0'f, 0.8'f),
        (leaves, "card", vec3(0.6, 0, 0), 0'f, 0.8'f)
      ]
      replaceTexturedGroup(43, group)
      setPropVisibility(43, @[false, true])
      let masked = renderImage:
        drawTerrain(frontMatrix, drawGround = false)
      doAssert coloredPixels(masked) > 100
      replaceTexturedGroup(43, [group[1]])
      setPropVisibility(43, @[true])
      let onlyVisible = renderImage:
        drawTerrain(frontMatrix, drawGround = false)
      doAssert masked.data == onlyVisible.data,
        "Visibility slots must survive opaque/cutout material partitioning"
      replaceTexturedGroup(43, group)
      setPropVisibility(43, @[false, false])
      let hidden = renderImage:
        drawTerrain(frontMatrix, drawGround = false)
      doAssert coloredPixels(hidden) == 0
      sunShadowsEnabled = true
      setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.04, 0.04, 0.04),
        -sunDirection)
      doAssert groundCapture(frontMatrix, false).data ==
        groundCapture(frontMatrix, true).data,
        "Hidden placement slots must be omitted from shadow passes too"
      sunShadowsEnabled = false
      setEnvironmentPalette(color(0.8, 0.8, 0.8), color(0.8, 0.8, 0.8))
      setPropVisibility(43, @[true])
      let original = group[1]
      group[1].position = vec3(80, 0, 0)
      replaceTexturedGroup(43, [group[1]])
      let movedOutside = renderImage:
        drawTerrain(frontMatrix, drawGround = false)
      doAssert coloredPixels(movedOutside) == 0
      replaceTexturedGroup(43, [original])
      let movedBack = renderImage:
        drawTerrain(frontMatrix, drawGround = false)
      doAssert movedBack.data == onlyVisible.data,
        "Replacing a group must rebuild its placement bounds"
      echo "Placement culling, material ranges, visibility slots and off-camera shadows passed"

  clearSceneProps()
  bakeProps()
  let blue = solidImage(rgbx(20, 35, 220, 255))
  treeTextureArray = createTextureArray(@[
    @[solidImage(rgbx(240, 20, 20, 255))], @[blue]
  ], repeat = false)
  installTreeFixture()
  let treeImage = renderImage:
    drawTerrain(matrix, drawGround = false)
  let treeChannels = channelTotals(treeImage)
  doAssert coloredPixels(treeImage) > 400
  doAssert treeChannels[2] > treeChannels[0] * 3
  doAssert treeChannels[2] > treeChannels[1] * 3,
    "Trees must sample the selected texture-array layer."
  updateTextureArrayLayer(treeTextureArray, 1, @[transparent])
  let emptyTree = renderImage:
    drawTerrain(matrix, drawGround = false)
  doAssert coloredPixels(emptyTree) == 0,
    "Transparent foliage fragments must be discarded."
  updateTextureArrayLayer(treeTextureArray, 1, @[blue])
  assertCasterShadow(matrix, "Trees", treeTextureArray)

  waterMesh.setLen(0)
  for point in [
    vec3(-0.9, 0.2, -0.9), vec3(0.9, 0.2, -0.9), vec3(-0.9, 0.2, 0.9),
    vec3(0.9, 0.2, -0.9), vec3(0.9, 0.2, 0.9), vec3(-0.9, 0.2, 0.9)
  ]:
    waterMesh.add [point.x, point.y, point.z, 0.0'f, 1, 0]
  uploadWaterMesh()
  let waterImage = renderImage:
    drawWater(matrix, cameraEye, opacity = 1, highlightOpacity = 0)
  doAssert coloredPixels(waterImage) > 400,
    "The default water shader must draw visible pixels."
  let transparentWater = renderImage:
    drawWater(matrix, cameraEye, opacity = 0, highlightOpacity = 0)
  doAssert coloredPixels(transparentWater) == 0,
    "Zero-opacity water must leave the target color unchanged."
  let groundAfterWater = renderImage:
    drawWater(matrix, cameraEye, opacity = 1, highlightOpacity = 0)
    drawTerrain(matrix, drawProps = false)
  var hiddenGroundPixels = 0
  for i, pixel in ground.data:
    if pixel.r.int + pixel.g.int + pixel.b.int > 24 and
        groundAfterWater.data[i] != pixel:
      inc hiddenGroundPixels
  doAssert hiddenGroundPixels == 0,
    "Water must not write depth and hide later opaque geometry."
  echo "Default water: ", coloredPixels(waterImage), " pixels"

echo "Shared terrain, scenery, water, texture arrays, and shadows passed"
