import
  std/[math, random],
  vmath,
  polyworld/[groves, pathing, quadterrain],
  maps

export groves

const
  SceneryChunkSize = 32
  TreeOffset = 0.25'f32

type GrovePlacement* = object
  kind*: BrushKind
  variant*, tile*: int
  position*: Vec3
  rotation*, scale*: float32

proc placement(kind: BrushKind, tile, seed: int, span = 1'i32): GrovePlacement =
  ## Seeds a stable variant and anchors it to the local ground surface.
  let
    ground = layers[0]
    x = tile mod ground.width
    z = tile div ground.width
    halfSpan = span.float32 * 0.5'f
  var rng = initRand(
    x.int64 * 73_856_093 + z.int64 * 19_349_663 +
      seed.int64 * 83_492_791 + 1
  )
  let roll = rng.rand(99)
  result.kind = kind
  result.tile = tile
  result.variant =
    if kind == LightRock:
      rng.rand(BrushVariants - 1)
    elif roll < 75:
      rng.rand(6)
    elif roll < 95:
      rng.rand(7 .. 8)
    else:
      9
  result.scale =
    if kind == LightTree:
      0.85'f + rng.rand(0.45).float32
    else:
      0.5'f + rng.rand(1.0).float32
  result.rotation = rng.rand(2 * PI).float32
  var
    worldX = (ground.originX + x).float32 - HalfGrid + halfSpan
    worldZ = (ground.originZ + z).float32 - HalfGrid + halfSpan
  if kind == LightTree:
    # Vary the trunk position inside its tile and sample the ground there.
    worldX += (rng.rand(2.0).float32 - 1) * TreeOffset
    worldZ += (rng.rand(2.0).float32 - 1) * TreeOffset
  var base = groundHeight(worldX, worldZ) + groundOffset(worldX, worldZ)
  if kind == LightRock:
    # Keep the open underside beneath the lowest nearby ground corner.
    let edge = halfSpan * 0.9'f
    for dx in [-edge, edge]:
      for dz in [-edge, edge]:
        base = min(
          base,
          groundHeight(worldX + dx, worldZ + dz) +
            groundOffset(worldX + dx, worldZ + dz)
        )
  result.position = vec3(worldX, base - 0.04'f, worldZ)
  if kind == LightRock:
    # Fit the rotated mesh inside the solid footprint, including its widest corners.
    let
      settings = rockSettings(false, result.variant, seed)
      cosine = abs(cos(result.rotation))
      sine = abs(sin(result.rotation))
      width = settings.width * cosine + settings.depth * sine
      depth = settings.width * sine + settings.depth * cosine
    result.scale = span.float32 * 0.9'f / max(width, depth)

proc grovePlacements*(
  treeWood: openArray[int16],
  seed: int,
  forestRocks: openArray[int32] = [],
  boulders: openArray[int32] = []
): seq[GrovePlacement] =
  ## Records trees and solid boulders without decorating walkable ground.
  let ground = layers[0]
  doAssert treeWood.len == ground.tiles.len
  for index, tile in ground.tiles:
    if not tile.exists:
      continue
    if treeWood[index] > 0:
      result.add placement(LightTree, index, seed)
  for index in forestRocks:
    result.add placement(LightRock, index.int, seed)
  for index in boulders:
    result.add placement(LightRock, index.int, seed, BoulderSide)

proc standingTree*(placement: GrovePlacement, treeWood: openArray[int16]): bool =
  placement.kind == LightTree and treeWood[placement.tile] > 0

proc sceneryModel*(placement: GrovePlacement, treeWood: openArray[int16]): string =
  ## The stump inherits the tree's variant and full placement transform.
  if placement.kind == LightTree and not placement.standingTree(treeWood):
    stumpName(placement.kind, placement.variant)
  else:
    modelName(placement.kind, placement.variant)

proc sceneryGroup*(tile, width: int): int32 =
  ## Uses negative chunk IDs so scenery never shares a building's batch.
  let columns = (width + SceneryChunkSize - 1) div SceneryChunkSize
  -1'i32 - int32(
    (tile div width div SceneryChunkSize) * columns +
    tile mod width div SceneryChunkSize
  )

proc plantGrove*(
  grove: Grove,
  placements: openArray[GrovePlacement],
  treeWood: openArray[int16]
) =
  ## Groups generated scenery by location for independent cached updates.
  for placement in placements:
    let pack =
      if placement.kind == LightTree:
        grove.trees
      else:
        grove.rocks
    pack.placeProp(
      placement.sceneryModel(treeWood),
      placement.position,
      placement.rotation,
      placement.scale,
      group = sceneryGroup(placement.tile, layers[0].width)
    )
