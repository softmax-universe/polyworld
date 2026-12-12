## Requires desktop OpenGL and LvD building assets for texture comparisons.

include ../../../src/polyworld/backends/passes/quadterrain
import
  windy,
  ../assets as lvdAssets,
  ../factions

proc texturePixels(texture: Texture): seq[uint8] =
  ## Reads the uploaded atlas, including the neutral material layer.
  glBindTexture(GL_TEXTURE_2D_ARRAY, texture.handle)
  var width, height, depth: GLint
  glGetTexLevelParameteriv(GL_TEXTURE_2D_ARRAY, 0, GL_TEXTURE_WIDTH, width.addr)
  glGetTexLevelParameteriv(
    GL_TEXTURE_2D_ARRAY,
    0,
    GL_TEXTURE_HEIGHT,
    height.addr
  )
  glGetTexLevelParameteriv(GL_TEXTURE_2D_ARRAY, 0, GL_TEXTURE_DEPTH, depth.addr)
  result.setLen(width.int * height.int * depth.int * 4)
  glGetTexImage(
    GL_TEXTURE_2D_ARRAY,
    0,
    GL_RGBA,
    GL_UNSIGNED_BYTE,
    result[0].addr
  )

block:
  let window = newWindow(
    "Building cache verification", ivec2(128, 128), visible = false
  )
  defer:
    window.close()
  window.makeContextCurrent()
  loadExtensions()
  let source = loadPropPack(
    lvdAssets.buildingModelPaths(),
    unitHeight = false,
    textured = true,
    textureSize = 512,
    mergeNodes = true,
    materialColors = true
  )
  var originalUvs: seq[seq[float32]]
  for model in source.models:
    originalUvs.add model.uvs
  for faction in [Emerald, WetAsphalt]:
    let
      image = readImage(factionTexturePath(faction))
      cached = source.retexturePropPack(image, whiteLayer = 0)
      fresh = loadPropPack(
        lvdAssets.buildingModelPaths(),
        unitHeight = false,
        textured = true,
        textureSize = 512,
        mergeNodes = true,
        materialColors = true,
        textureOverride = image
      )
    doAssert cached.names == fresh.names
    doAssert cached.models.len == fresh.models.len
    for i, model in cached.models:
      let src = propSource(model)
      doAssert src.vertices == fresh.models[i].vertices
      doAssert src.uvs.len == fresh.models[i].uvs.len
      for j in countup(0, src.uvs.high, 3):
        doAssert src.uvs[j] == fresh.models[i].uvs[j]
        doAssert src.uvs[j + 1] == fresh.models[i].uvs[j + 1]
        doAssert propUvLayer(model, src.uvs[j + 2]) == fresh.models[i].uvs[j + 2]
      doAssert model.height == fresh.models[i].height
      doAssert source.models[i].uvs == originalUvs[i]
    doAssert texturePixels(cached.textureArray) ==
      texturePixels(fresh.textureArray)
    echo faction, ": reused geometry and uploaded texture match fresh loading"
  doAssert glGetError() == GL_NO_ERROR

block:
  let window = newWindow(
    "Building trim and terrain atlas verification",
    ivec2(128, 128), visible = false
  )
  defer:
    window.close()
  window.makeContextCurrent()
  loadExtensions()
  let
    source = loadPropPack(
      lvdAssets.buildingModelPaths(),
      unitHeight = false,
      textured = true,
      textureSize = 512,
      mergeNodes = true,
      materialColors = true
    )
    original = texturePixels(source.textureArray)
    buildingAtlas = readImage(
      DataRoot / "terrain/lvd_buildings/textures/buildings-atlas.png"
    )
    stoneAtlas = readImage(DataRoot / "terrain/rockgen/rock-trim-atlas.png")
    earthAtlas = readImage(DataRoot / "terrain/tiles/dirt-road-1.rgb.png")
  echo "Building atlas layers: ", source.textureImages.len
  var stoneLayers, earthLayers: seq[int]
  for layer, image in source.textureImages:
    if image.width == stoneAtlas.width and
        image.height == stoneAtlas.height and image.data == stoneAtlas.data:
      stoneLayers.add layer
    if image.width == earthAtlas.width and
        image.height == earthAtlas.height and image.data == earthAtlas.data:
      earthLayers.add layer
  doAssert stoneLayers.len > 0, "RockGen atlas must be part of building art."
  doAssert earthLayers.len > 0, "Lizard Den must load its original earth tile."
  var stoneVertices, earthVertices = 0
  for model in source.models:
    if model.name == "stone_circle":
      for i in countup(2, model.uvs.high, 3):
        if model.uvs[i].int in stoneLayers:
          inc stoneVertices
    if model.name == "lizard_den":
      for i in countup(2, model.uvs.high, 3):
        if model.uvs[i].int in earthLayers:
          inc earthVertices
  doAssert stoneVertices > 0, "Stone Circle must use the preserved rock layer."
  doAssert earthVertices > 0, "Lizard Den must use the preserved earth layer."
  for faction in [Emerald, WetAsphalt]:
    let
      image = readImage(factionTexturePath(faction))
      recolored = source.retexturePropPack(image, sourceImage = buildingAtlas)
      actual = texturePixels(recolored.textureArray)
    doAssert actual.len == original.len
    var changedLayers, preservedStoneLayers, preservedEarthLayers = 0
    for layer, atlas in source.textureImages:
      let replaces = layer == source.sourceMatchLayer or (atlas != nil and
        atlas.width == buildingAtlas.width and
        atlas.height == buildingAtlas.height and atlas.data == buildingAtlas.data)
      let offset = layer * 512 * 512 * 4
      if replaces:
        inc changedLayers
        var different = false
        for i, pixel in image.data:
          let target = offset + i * 4
          doAssert actual[target] == pixel.r
          doAssert actual[target + 1] == pixel.g
          doAssert actual[target + 2] == pixel.b
          doAssert actual[target + 3] == pixel.a
          if actual[target] != original[target] or
              actual[target + 1] != original[target + 1] or
              actual[target + 2] != original[target + 2] or
              actual[target + 3] != original[target + 3]:
            different = true
        doAssert different, "Faction atlas must visibly replace original paint."
      else:
        doAssert actual[offset ..< offset + 512 * 512 * 4] ==
          original[offset ..< offset + 512 * 512 * 4]
        if layer in stoneLayers:
          inc preservedStoneLayers
        if layer in earthLayers:
          inc preservedEarthLayers
    doAssert changedLayers > 0 and preservedStoneLayers == stoneLayers.len
    doAssert preservedEarthLayers == earthLayers.len
    for i, model in recolored.models:
      doAssert propSource(model).vertices == source.models[i].vertices
      doAssert propSource(model).uvs == source.models[i].uvs
    doAssert texturePixels(source.textureArray) == original
    echo faction, ": changed team trim, preserved rocks, earth, geometry and UVs"
  doAssert glGetError() == GL_NO_ERROR
