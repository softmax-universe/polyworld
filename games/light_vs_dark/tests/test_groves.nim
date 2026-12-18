import
  std/[math, sets],
  vmath,
  polyworld/[pathing, rockgen],
  ../[assets, groves, maps]
import polyworld/treegen as trees

for variant in 0 ..< BrushVariants:
  let settings = treeSettings(false, variant, 2026 + variant)
  var stump: trees.TreeGeometry
  let tree = trees.generateTreeWithStump(settings, stump)
  let ringSize = settings.radialSides + 1
  doAssert tree == trees.generateGeometry(settings)
  doAssert stump.bark.vertices[0 ..< 2 * ringSize] == tree.bark.vertices[0 ..< 2 * ringSize]
  for root in stump.bark.vertices[2 * ringSize .. ^1]:
    doAssert root in tree.bark.vertices
  doAssert stump.cut.indices.len == settings.radialSides * 3
  for i in 0 ..< settings.radialSides:
    doAssert stump.cut.vertices[i + 1].position == tree.bark.vertices[ringSize + i].position
  doAssert stump.foliage.vertices.len == 0

echo "Checking generated scenery placement, harvesting, and restoration"
doAssert sceneryGroup(0, 100) == sceneryGroup(SceneryChunkSize - 1, 100)
doAssert sceneryGroup(0, 100) != sceneryGroup(SceneryChunkSize, 100)
doAssert sceneryGroup(0, 100) != sceneryGroup(SceneryChunkSize * 100, 100)
doAssert sceneryGroup(99 * 100 + 99, 100) < 0
for (seed, layout) in [(2026, SpokeLayout), (42, SpokeLayout),
    (73, SpokeLayout), (2026, NvnLayout)]:
  let
    map = generateMap(seed.int32, (if layout == NvnLayout: 6 else: 2),
      MapSettings(layout: layout))
    tiles = layers[0].tiles
    placements = grovePlacements(map.treeWood, seed, map.forestRocks, map.boulders)
  doAssert placements == grovePlacements(map.treeWood, seed, map.forestRocks, map.boulders)
  doAssert layers[0].tiles == tiles
  var
    treeTiles, rockTiles: HashSet[int]
    wood = newSeq[int16](map.treeWood.len)
    rockGeometry: array[BrushVariants, RockGeometry]
    minOffset, maxOffset: Vec2
  for variant in 0 ..< BrushVariants:
    # Match the mesh seed used by polyworld/groves.generateGrove.
    let modelSeed = int(
      (seed.int64 * 104_729 + LightRock.ord.int64 * 7_919 +
        variant.int64 * 997 + 42) mod 1_000_000_000
    )
    rockGeometry[variant] = generateGeometry(
      rockSettings(false, variant, modelSeed)
    )
  for index, amount in map.treeWood:
    wood[index] = amount
  for placement in placements:
    doAssert placement.variant in 0 ..< BrushVariants
    doAssert placement.scale > 0
    let original = modelName(placement.kind, placement.variant)
    doAssert placement.sceneryModel(wood) == original
    if placement.kind == LightTree:
      doAssert placement.tile notin treeTiles
      treeTiles.incl placement.tile
      let
        ground = layers[0]
        center = vec2((ground.originX + placement.tile mod ground.width).float32,
          (ground.originZ + placement.tile div ground.width).float32) - vec2(HalfGrid - 0.5'f)
        offset = vec2(placement.position.x, placement.position.z) - center
      doAssert abs(offset.x) <= 0.25001'f and abs(offset.y) <= 0.25001'f
      minOffset = min(minOffset, offset)
      maxOffset = max(maxOffset, offset)
      let amount = wood[placement.tile]
      wood[placement.tile] = 0
      doAssert not placement.standingTree(wood)
      doAssert placement.sceneryModel(wood) == stumpName(placement.kind, placement.variant)
      wood[placement.tile] = amount
      doAssert placement.sceneryModel(wood) == original
    else:
      doAssert placement.kind == LightRock
      doAssert placement.tile notin rockTiles
      rockTiles.incl placement.tile
      let
        span = if placement.tile.int32 in map.boulders: BoulderSide else: 1'i32
        halfSpan = span.float32 * 0.5'f
        cosine = cos(placement.rotation)
        sine = sin(placement.rotation)
      for dy in 0 ..< span:
        for dx in 0 ..< span:
          let cell = placement.tile + dy * map.side + dx
          doAssert tiles[cell].kind == RockTile and tiles[cell].impassable
          doAssert map.passable[cell] == 0 and wood[cell] == 0
      for vertex in rockGeometry[placement.variant].mesh.vertices:
        let
          x = (vertex.position.x * cosine + vertex.position.z * sine) *
            placement.scale
          z = (vertex.position.z * cosine - vertex.position.x * sine) *
            placement.scale
        doAssert abs(x) < halfSpan and abs(z) < halfSpan,
          "Rotated boulders must not extend into adjacent walkable tiles"
  for index, amount in map.treeWood:
    doAssert (index in treeTiles) == (amount > 0)
  doAssert treeTiles.len > 0
  doAssert minOffset.x < -0.15'f and minOffset.y < -0.15'f
  doAssert maxOffset.x > 0.15'f and maxOffset.y > 0.15'f
  doAssert rockTiles.len == map.forestRocks.len + map.boulders.len
  if layout == NvnLayout:
    doAssert map.boulders.len > 0
  else:
    doAssert map.forestRocks.len == (treeTiles.len + map.forestRocks.len) div 10
  doAssert wood == map.treeWood
  echo seed, ": ", treeTiles.len, " trees, ", rockTiles.len, " rocks"

echo "Checking the native and browser ground use only generated assets"
doAssert not LvdTerrainAssets.grass and not LvdTerrainAssets.water
doAssert not LvdWebTerrainAssets.grass and not LvdWebTerrainAssets.water

echo "LvD generated scenery passed"
