## Terrain geometry for rendering, with navigation supplied by Pathy.
## Layered integer grids share cliffs, ramps, blockers, and line checks.

import
  std/math,
  pathy/terrains,
  vmath,
  profiles

const
  GridTiles* = 128
  HalfGrid* = GridTiles.float32 / 2.0
  HeightSteps* = 8.0'f  # Heights quantize to eighths of a tile.
  PathUnitsPerTile* = 32'i32

proc pack*(values: array[4, float32]): array[4, int16] =
  ## Quantizes four world-space heights into compact height steps.
  for i in 0 .. 3:
    result[i] = int16(round(values[i] * HeightSteps))

proc unpack*(steps: array[4, int16]): array[4, float32] =
  ## Expands four compact height steps into world-space heights.
  for i in 0 .. 3:
    result[i] = steps[i].float32 / HeightSteps

const
  TileExists* = 1'u32
  TileConnectedEast* = 2'u32   # edge to (x+1, z); clear means a break
  TileConnectedSouth* = 4'u32  # edge to (x, z+1)
  TileImpassable* = 8'u32      # forced, e.g. ground squeezed under a bridge

  GrassTile* = 0'u32
  RoadTile* = 1'u32   # also the fort interior
  RockTile* = 2'u32   # natural rocky ground; boulders scatter here
  MarshTile* = 3'u32
  StoneTile* = 4'u32  # stone construction (bridge, fort walls); no boulders
  TreeTile* = 5'u32   # renders like grass; the tile itself carries a tree

type
  Tile* = object
    ## 24 bytes: corner heights in 1/8-tile integer steps, flag bits, and a
    ## game-specific tile kind (0 grass, 1 road, ...).
    tops*: array[4, int16]     # top corners: [x0z0, x1z0, x0z1, x1z1]
    bottoms*: array[4, int16]  # underside corners; only used by slab layers
    flags*: uint32
    kind*: uint32

  QuadLayer* = ref object
    originX*, originZ*: int  # placement in world tile coordinates
    width*, depth*: int
    slab*: bool   # slab layers close their sides and underside down to
                  # bottoms; the ground layer instead skirts to the floor
    water*: bool  # flat transparent surface; never walkable, never connects
                  # to other layers, and renders in its own blended pass
    tiles*: seq[Tile]

  PathingContext = object
    ready: bool
    layers: seq[QuadLayer]
    layerWalkable: seq[seq[bool]]
    space: TerrainSpace

proc setFlag(tile: var Tile, flag: uint32, on: bool) =
  ## Sets or clears one bit in a tile's flags.
  if on:
    tile.flags = tile.flags or flag
  else:
    tile.flags = tile.flags and not flag

proc exists*(tile: Tile): bool =
  ## Returns whether the tile has renderable geometry.
  (tile.flags and TileExists) != 0

proc `exists=`*(tile: var Tile, on: bool) =
  ## Sets whether the tile has renderable geometry.
  tile.setFlag(TileExists, on)

proc connectedEast*(tile: Tile): bool =
  ## Returns whether the tile geometry connects to its eastern neighbor.
  (tile.flags and TileConnectedEast) != 0

proc `connectedEast=`*(tile: var Tile, on: bool) =
  ## Sets whether the tile geometry connects to its eastern neighbor.
  tile.setFlag(TileConnectedEast, on)

proc connectedSouth*(tile: Tile): bool =
  ## Returns whether the tile geometry connects to its southern neighbor.
  (tile.flags and TileConnectedSouth) != 0

proc `connectedSouth=`*(tile: var Tile, on: bool) =
  ## Sets whether the tile geometry connects to its southern neighbor.
  tile.setFlag(TileConnectedSouth, on)

proc impassable*(tile: Tile): bool =
  ## Returns whether gameplay explicitly blocks this tile.
  (tile.flags and TileImpassable) != 0

proc `impassable=`*(tile: var Tile, on: bool) =
  ## Sets whether gameplay explicitly blocks this tile.
  tile.setFlag(TileImpassable, on)

export
  EdgeLink, PathPoint, PathTile, PathNeighbors, PathTieOrder,
  PathWalkable, PathEnterCost, PathClearance, PathQuery, PathSearch,
  PathAcceleration

var
  layers*: seq[QuadLayer]
  layerWalkable*: seq[seq[bool]]
  terrainSpace*: TerrainSpace
  dormantPathingContext: PathingContext

proc navigableLayerCount(sourceLayers: openArray[QuadLayer]): int =
  result = sourceLayers.len
  while result > 0 and sourceLayers[result - 1].water:
    dec result

proc computeWalkable*() {.measure.} =
  ## Copies edited terrain into Pathy and rebuilds its navigation topology.
  # Trailing water layers are never walkable and cannot be entered from other
  # layers. Omitting them from Pathy keeps single-floor river maps eligible for
  # flat pathing without shifting any earlier layer index.
  let navCount = navigableLayerCount(layers)
  var terrainLayers = newSeq[TerrainLayer](navCount)
  for i in 0 ..< navCount:
    let layer = layers[i]
    terrainLayers[i] = TerrainLayer(
      originX: layer.originX, originZ: layer.originZ,
      width: layer.width, depth: layer.depth, water: layer.water,
      tiles: newSeq[TerrainTile](layer.tiles.len)
    )
    for j, tile in layer.tiles:
      terrainLayers[i].tiles[j] = TerrainTile(
        tops: tile.tops, flags: tile.flags
      )
  terrainSpace = newTerrainSpace(terrainLayers)
  layerWalkable = newSeq[seq[bool]](layers.len)
  for i in 0 ..< navCount:
    layerWalkable[i] = terrainSpace.layerWalkable[i]
  for i in navCount ..< layers.len:
    layerWalkable[i] = newSeq[bool](layers[i].tiles.len)

proc sameLayers(contextLayers: openArray[QuadLayer]): bool =
  ## Returns whether the installed geometry is the requested immutable map.
  if layers.len != contextLayers.len or
      layerWalkable.len != contextLayers.len:
    return false
  for index, layer in contextLayers:
    if cast[pointer](layers[index]) != cast[pointer](layer):
      return false
  true

proc swapPathingContext(context: var PathingContext) =
  ## Swaps cached maps without rebuilding immutable navigation topology.
  swap(layers, context.layers)
  swap(terrainSpace, context.space)
  swap(layerWalkable, context.layerWalkable)

proc installImmutableLayers*(nextLayers: seq[QuadLayer]) =
  ## Installs immutable geometry while retaining one displaced pathing context.
  ## Games that alternate between two maps avoid rebuilding either topology.
  if sameLayers(nextLayers):
    return
  if dormantPathingContext.ready and
      dormantPathingContext.layers.len == nextLayers.len:
    var matches = true
    for index, layer in nextLayers:
      if cast[pointer](dormantPathingContext.layers[index]) !=
          cast[pointer](layer):
        matches = false
        break
    if matches:
      swapPathingContext(dormantPathingContext)
      return
  dormantPathingContext = PathingContext(ready: true)
  swapPathingContext(dormantPathingContext)
  layers = nextLayers
  computeWalkable()

proc inLayer(layerIndex, x, z: int): bool {.inline.} =
  ## Returns whether a layer-local tile coordinate exists.
  layerIndex >= 0 and layerIndex < layers.len and
    x >= 0 and x < layers[layerIndex].width and
    z >= 0 and z < layers[layerIndex].depth

proc isWalkable*(layerIndex, x, z: int): bool =
  ## Safely queries the cached walkability of a layer-local tile.
  inLayer(layerIndex, x, z) and
    layerWalkable[layerIndex][z * layers[layerIndex].width + x]

proc rayTriangle*(origin, dir, a, b, c: Vec3): float32 =
  ## Ray-triangle intersection distance, or -1 when there is no hit.
  let
    edge1 = b - a
    edge2 = c - a
    p = cross(dir, edge2)
    det = dot(edge1, p)
  if abs(det) < 1e-6:
    return -1
  let
    invDet = 1.0'f32 / det
    tv = origin - a
    u = dot(tv, p) * invDet
  if u < 0 or u > 1:
    return -1
  let
    q = cross(tv, edge1)
    v = dot(dir, q) * invDet
  if v < 0 or u + v > 1:
    return -1
  let distance = dot(edge2, q) * invDet
  if distance > 0: distance else: -1

proc tileTopHit(origin, dir: Vec3, layer: QuadLayer, x, z: int): float32 =
  ## Distance to this tile's top triangles, or -1 when they miss.
  let tile = layer.tiles[z * layer.width + x]
  if not tile.exists:
    return -1
  let
    h = tile.tops.unpack
    x0 = (layer.originX + x).float32 - HalfGrid
    z0 = (layer.originZ + z).float32 - HalfGrid
    v00 = vec3(x0, h[0], z0)
    v10 = vec3(x0 + 1, h[1], z0)
    v01 = vec3(x0, h[2], z0 + 1)
    v11 = vec3(x0 + 1, h[3], z0 + 1)
  result = -1
  for distance in [
    rayTriangle(origin, dir, v00, v10, v01),
    rayTriangle(origin, dir, v10, v11, v01)
  ]:
    if distance > 0 and (result < 0 or distance < result):
      result = distance

proc pickTileTop(
    origin, dir: Vec3,
    minLayer, maxLayer: int, includeWater: bool
): tuple[hit: bool, layer, x, z: int, position: Vec3] =
  ## Returns the nearest top triangle the ray hits, including its exact world point.
  if dir.length < 1e-8:
    return
  let
    ray = normalize(dir)
    first = max(minLayer, 0)
    last =
      if maxLayer < 0:
        layers.len - 1
      else:
        min(maxLayer, layers.len - 1)
  var
    best = float32.high
    found = false
    hitLayer, hitX, hitZ = 0
  for li in first .. last:
    let layer = layers[li]
    if layer.water and not includeWater:
      continue
    for z in 0 ..< layer.depth:
      for x in 0 ..< layer.width:
        let distance = tileTopHit(origin, ray, layer, x, z)
        if distance > 0 and distance < best:
          best = distance
          found = true
          hitLayer = li
          hitX = x
          hitZ = z
  if found:
    result = (true, hitLayer, hitX, hitZ, origin + ray * best)

proc pickTile*(
    origin, dir: Vec3,
    minLayer = 0,
    maxLayer = -1
): tuple[hit: bool, layer, x, z: int] =
  ## Returns the nearest solid tile top. Holes can expose a lower ramp.
  let pick = pickTileTop(origin, dir, minLayer, maxLayer, includeWater = false)
  (pick.hit, pick.layer, pick.x, pick.z)

proc pickSurfacePoint*(origin, dir: Vec3): tuple[hit: bool, position: Vec3] =
  ## Resolves a cursor ray against the visible terrain, including water and decks.
  let pick = pickTileTop(origin, dir, 0, -1, includeWater = true)
  (pick.hit, pick.position)

proc pickWalkableTile*(
    origin, dir: Vec3,
    minLayer = 0,
    maxLayer = -1
): tuple[hit: bool, layer, x, z: int] =
  ## Accepts a picked tile only when its top is walkable.
  result = pickTile(origin, dir, minLayer, maxLayer)
  if result.hit and not isWalkable(result.layer, result.x, result.z):
    result = default(typeof(result))

proc worldWalkable*(layerIndex, worldX, worldZ: int): bool =
  ## Walkability at a world tile, converted into that layer's local grid.
  if layerIndex < 0 or layerIndex >= layers.len:
    return false
  isWalkable(
    layerIndex,
    worldX - layers[layerIndex].originX,
    worldZ - layers[layerIndex].originZ
  )

proc layersOpen*(current, dest, x, z: int): bool =
  ## True when this cell is standable on the current layer, or on dest
  ## when the two layers differ. Some other overlapping layer is ignored,
  ## so a bridge deck does not fall through to the ground under it.
  isWalkable(current, x, z) or
    (dest != current and isWalkable(dest, x, z))

proc worldLayersOpen*(current, dest, worldX, worldZ: int): bool =
  ## `layersOpen` in world tile coordinates.
  worldWalkable(current, worldX, worldZ) or
    (dest != current and worldWalkable(dest, worldX, worldZ))

proc preferLayer*(current, dest, x, z: int): int =
  ## Stays on the current layer while that cell is walkable. Switches
  ## only when the current layer has no tile here and dest does.
  if isWalkable(current, x, z):
    current
  elif dest != current and isWalkable(dest, x, z):
    dest
  else:
    current

proc worldPreferLayer*(current, dest, worldX, worldZ: int): int =
  ## `preferLayer` in world tile coordinates.
  if worldWalkable(current, worldX, worldZ):
    current
  elif dest != current and worldWalkable(dest, worldX, worldZ):
    dest
  else:
    current

## Edge links

proc edgeLink*(layerIndex, x, z, direction: int): EdgeLink =
  ## Returns Pathy's cached connection, including cross-layer ramps.
  terrainSpace.edgeLink(layerIndex, x, z, direction)

proc edgeMask*(
    layerIndex, x, z: int,
    blockers: openArray[seq[int32]] = [],
    walkable: PathWalkable = nil
): uint8 =
  ## Returns terrain edge bits restricted by the same runtime occupancy.
  terrainSpace.edgeMask(layerIndex, x, z, blockers, walkable)

proc tileCenter*(layerIndex, x, z: int): Vec3 =
  ## Converts one exact tile center for presentation code.
  let
    layer = layers[layerIndex]
    h = layer.tiles[z * layer.width + x].tops.unpack
  vec3(
    (layer.originX + x).float32 - HalfGrid + 0.5,
    (h[0] + h[1] + h[2] + h[3]) / 4.0,
    (layer.originZ + z).float32 - HalfGrid + 0.5
  )

proc tileTop*(layer: QuadLayer; x, z: int): int32 =
  ## Samples the supplied layer without installing it as global pathing state.
  ## Mean height of a tile's four top corners, in the same 1/8-tile integer
  ## steps that `Tile.tops` stores. Integer throughout, so a simulation can
  ## price a ramp step without ever touching `unpack` and its float32.
  ## Division floors toward negative infinity so the result is stable for
  ## tiles below y = 0 rather than biased toward zero.
  let
    tops = layer.tiles[z * layer.width + x].tops
    total = int32(tops[0]) + int32(tops[1]) + int32(tops[2]) + int32(tops[3])
  if total >= 0:
    total div 4
  else:
    -((-total + 3) div 4)

proc tileTop*(layerIndex, x, z: int): int32 =
  ## Samples an installed layer with the same integer rounding.
  layers[layerIndex].tileTop(x, z)

proc pathPoint*(layerIndex, x, z: int): PathPoint =
  ## Returns one exact integer tile center for authoritative game setup.
  if terrainSpace != nil and layerIndex >= terrainSpace.layers.len and
      inLayer(layerIndex, x, z):
    let
      layer = layers[layerIndex]
      h = layer.tiles[z * layer.width + x].tops
    return PathPoint(
      x: int32(layer.originX + x) * PathUnitsPerTile + PathUnitsPerTile div 2 -
        int32(GridTiles div 2) * PathUnitsPerTile,
      y: int32(h[0]) + int32(h[1]) + int32(h[2]) + int32(h[3]),
      z: int32(layer.originZ + z) * PathUnitsPerTile + PathUnitsPerTile div 2 -
        int32(GridTiles div 2) * PathUnitsPerTile
    )
  result = terrainSpace.pathPoint(layerIndex, x, z)
  result.x -= int32(GridTiles div 2) * PathUnitsPerTile
  result.z -= int32(GridTiles div 2) * PathUnitsPerTile

proc worldToTile*(worldX, worldZ: float32): (int, int) =
  ## World position to ground-layer tile coordinates (unclamped).
  (int(floor(worldX + HalfGrid)), int(floor(worldZ + HalfGrid)))

proc triangleHeight(tile: Tile, offsetX, offsetZ: float32): float32 =
  ## Samples the same v00-v10-v01 / v10-v11-v01 triangles emitted by the
  ## terrain renderer. Bilinear interpolation can visibly bury props on a
  ## non-planar tile because it describes a different surface.
  let h = tile.tops.unpack
  if offsetX + offsetZ <= 1:
    h[0] + (h[1] - h[0]) * offsetX + (h[2] - h[0]) * offsetZ
  else:
    h[1] * (1 - offsetZ) + h[2] * (1 - offsetX) +
      h[3] * (offsetX + offsetZ - 1)

proc layerHeight*(
    layerIndex: int, worldX, worldZ: float32, height: var float32
): bool =
  ## Samples one layer's top surface; false when no tile exists there.
  if layerIndex < 0 or layerIndex >= layers.len: return false
  let
    layer = layers[layerIndex]
    tileX = int(floor(worldX + HalfGrid)) - layer.originX
    tileZ = int(floor(worldZ + HalfGrid)) - layer.originZ
  if tileX < 0 or tileX >= layer.width or tileZ < 0 or tileZ >= layer.depth:
    return false
  let tile = layer.tiles[tileZ * layer.width + tileX]
  if not tile.exists:
    return false
  height = tile.triangleHeight(
    worldX + HalfGrid - (layer.originX + tileX).float32,
    worldZ + HalfGrid - (layer.originZ + tileZ).float32
  )
  true

proc groundHeight*(worldX, worldZ: float32): float32 =
  ## Rendered height of the ground layer at a world position.
  discard layerHeight(0, worldX, worldZ, result)

proc surfaceHeight*(worldX, worldZ: float32, includeWater: bool): float32 =
  ## The highest solid surface, optionally including the visible water surface.
  var found = false
  for layerIndex in 0 ..< layers.len:
    if layers[layerIndex].water and not includeWater:
      continue
    var height: float32
    if layerHeight(layerIndex, worldX, worldZ, height):
      if not found or height > result:
        result = height
      found = true

proc surfaceHeight*(worldX, worldZ: float32): float32 {.inline.} =
  ## Solid surface for units and other callers that follow the riverbed.
  surfaceHeight(worldX, worldZ, includeWater = false)

proc surfaceHeightNear*(
    worldX, worldZ, referenceY: float32
): float32 =
  ## Returns the solid surface closest to a reference height. This selects
  ## the ground under an overhead gate while still selecting an elevated
  ## bridge or rampart when the caller is already following that surface.
  var
    found = false
    bestDistance = float32.high
  for layerIndex in 0 ..< layers.len:
    if layers[layerIndex].water:
      continue
    var height: float32
    if layerHeight(layerIndex, worldX, worldZ, height):
      let distance = abs(height - referenceY)
      if not found or distance < bestDistance or
        (distance == bestDistance and height > result):
          result = height
          bestDistance = distance
          found = true

proc lineClear*(
    a, b: PathTile,
    start, finish: tuple[x, z: int64],
    unitsPerTile: int64,
    walkable: PathWalkable = nil
): bool =
  ## Checks an exact segment using Pathy's layer and cliff traversal.
  terrainSpace.lineClear(a, b, start, finish, unitsPerTile, walkable)

proc lineClear*(a, b: PathTile, walkable: PathWalkable = nil): bool =
  ## Checks cell centers against terrain seams and dynamic blockers.
  terrainSpace.lineClear(a, b, walkable)

proc fillSmoothPath*(
    tiles: openArray[PathTile],
    start: tuple[x, z: int64],
    unitsPerTile: int64,
    output: var seq[PathTile],
    walkable: PathWalkable = nil,
    clearance: PathClearance = nil
) {.measure.} =
  ## Fills clear shortcuts from an exact origin without allocating per search.
  terrainSpace.fillSmoothPath(
    tiles, start, unitsPerTile, output, walkable, clearance
  )

proc smoothPathTiles*(
    tiles: seq[PathTile], walkable: PathWalkable = nil,
    clearance: PathClearance = nil
): seq[PathTile] {.measure.} =
  ## Fills clear diagonal shortcuts while preserving layer transitions.
  terrainSpace.fillSmoothPath(tiles, result, walkable, clearance)

proc fillTilePath*(
    query: PathQuery, tiles: var seq[PathTile]
): PathSearch {.measure.} =
  ## Searches Pathy with caller-owned output and persistent scratch buffers.
  terrainSpace.fillTilePath(query, tiles)

proc flatTerrainReady*(width, depth: int): bool {.inline.} =
  ## Returns whether Pathy holds one navigable floor matching the caller's grid.
  terrainSpace != nil and terrainSpace.layers.len == 1 and
    terrainSpace.layers[0].width == width and
    terrainSpace.layers[0].depth == depth

proc fillFlatTilePath*(
    query: PathQuery,
    passable: openArray[uint8], blockers, occupants: openArray[int32],
    ignoreOccupant, occupiedCost: int32, tiles: var seq[PathTile]
): PathSearch {.measure.} =
  ## Routes on one floor with direct reads of the simulation's tile grids.
  terrainSpace.fillFlatTilePath(query, passable, blockers, occupants,
    ignoreOccupant, occupiedCost, tiles)

type
  FlatApproachScratch = object
    spacePtr: pointer
    width, depth: int
    seams: seq[uint16]
    seen: seq[uint32]
    costs: seq[int64]
    cameFrom: seq[int32]
    priorities: seq[uint64]
    heap: seq[uint64]
    generation: uint32

var flatApproachScratch: FlatApproachScratch

const FlatEightOffsets = [
  (0, -1), (1, -1), (1, 0), (1, 1),
  (0, 1), (-1, 1), (-1, 0), (-1, -1)
]

proc flatHeapPush(heap: var seq[uint64], value: uint64) {.inline.} =
  var i = heap.len
  heap.add value
  while i > 0:
    let parent = (i - 1) shr 1
    if heap[parent] <= value:
      break
    heap[i] = heap[parent]
    i = parent
  heap[i] = value

proc flatHeapPop(heap: var seq[uint64]): uint64 {.inline.} =
  result = heap[0]
  let last = heap.pop()
  if heap.len == 0:
    return
  var i = 0
  let n = heap.len
  while true:
    let left = (i shl 1) + 1
    if left >= n:
      break
    let right = left + 1
    let smallest = if right < n and heap[right] < heap[left]: right else: left
    if last <= heap[smallest]:
      break
    heap[i] = heap[smallest]
    i = smallest
  heap[i] = last

proc flatAdjacentConnected(x, z, dx, dz: int): bool {.inline.} =
  let
    dirX = if dx > 0: 0 else: 2
    dirZ = if dz > 0: 1 else: 3
  if dx == 0:
    let link = edgeLink(0, x, z, dirZ)
    return link.open and link.layer == 0 and link.x == x and link.z == z + dz
  if dz == 0:
    let link = edgeLink(0, x, z, dirX)
    return link.open and link.layer == 0 and link.x == x + dx and link.z == z
  let
    viaX = edgeLink(0, x, z, dirX)
    viaZ = edgeLink(0, x, z, dirZ)
  if not (viaX.open and viaX.layer == 0 and viaZ.open and viaZ.layer == 0):
    return false
  let
    viaXZ = edgeLink(0, viaX.x, viaX.z, dirZ)
    viaZX = edgeLink(0, viaZ.x, viaZ.z, dirX)
  viaXZ.open and viaXZ.layer == 0 and viaXZ.x == x + dx and viaXZ.z == z + dz and
    viaZX.open and viaZX.layer == 0 and viaZX.x == x + dx and viaZX.z == z + dz

proc flatApproachSeamMask(index, x, z, width, depth: int): uint16 {.inline.} =
  result = flatApproachScratch.seams[index]
  if result != 0:
    return
  result = 256'u16
  for direction, offset in FlatEightOffsets:
    let
      (dx, dz) = offset
      nextX = x + dx
      nextZ = z + dz
    if nextX >= 0 and nextX < width and nextZ >= 0 and nextZ < depth and
        flatAdjacentConnected(x, z, dx, dz):
      result = result or (1'u16 shl direction)
  flatApproachScratch.seams[index] = result

proc fillFlatApproachTilePath*(
    query: PathQuery,
    passable: openArray[uint8], blockers, occupants: openArray[int32],
    ignoreOccupant, occupiedCost: int32,
    approachX0, approachZ0, approachX1, approachZ1: int,
    tiles: var seq[PathTile]
): PathSearch {.measure.} =
  ## Fast flat-floor A* into a virtualized rectangular footprint, matching
  ## `fillTilePath` with approach walkability and clearance callbacks bit-for-bit.
  let
    layer = layers[0]
    width = layer.width
    depth = layer.depth
    cells = width * depth
    spacePtr = cast[pointer](terrainSpace)
  if query.startX < 0 or query.startX >= width or
      query.startZ < 0 or query.startZ >= depth or
      query.finishX < 0 or query.finishX >= width or
      query.finishZ < 0 or query.finishZ >= depth:
    tiles.setLen(0)
    return
  if flatApproachScratch.spacePtr != spacePtr or
      flatApproachScratch.width != width or flatApproachScratch.depth != depth:
    flatApproachScratch.spacePtr = spacePtr
    flatApproachScratch.width = width
    flatApproachScratch.depth = depth
    flatApproachScratch.seams = newSeq[uint16](cells)
    flatApproachScratch.seen = newSeq[uint32](cells)
    flatApproachScratch.costs = newSeq[int64](cells)
    flatApproachScratch.cameFrom = newSeq[int32](cells)
    flatApproachScratch.priorities = newSeq[uint64](cells)
    flatApproachScratch.generation = 0
  let
    walkable = addr layerWalkable[0]
    startKey = query.startZ * width + query.startX
    goalKey = query.finishZ * width + query.finishX
    goalX = query.finishX
    goalZ = query.finishZ
    orthogonalCost =
      if query.orthogonalCost > 0: query.orthogonalCost
      else: PathUnitsPerTile
    diagonalCost =
      if query.diagonalCost > 0: query.diagonalCost
      else: int32((int64(orthogonalCost) * 181) div 128)
    diagHeuristic = min(int64(diagonalCost), 2 * int64(orthogonalCost))
    orthHeuristic = int64(orthogonalCost)
  template inApproach(x, z: int): bool =
    x >= approachX0 and x < approachX1 and z >= approachZ0 and z < approachZ1
  template tileOpen(key: int): bool =
    passable[key] == 1'u8 and blockers[key] == 0'i32
  template octile(x, z: int): int64 =
    let
      ax = abs(x - goalX)
      az = abs(z - goalZ)
    diagHeuristic * min(ax, az) + orthHeuristic * (max(ax, az) - min(ax, az))
  let startOpen = walkable[][startKey] and
    (inApproach(query.startX, query.startZ) or tileOpen(startKey))
  if not startOpen:
    tiles.setLen(0)
    return
  if startKey == goalKey:
    result.complete = true
    tiles.setLen(1)
    tiles[0] = PathTile(layer: 0, x: query.startX.int32, z: query.startZ.int32)
    return
  if flatApproachScratch.generation == uint32.high:
    for stamp in flatApproachScratch.seen.mitems:
      stamp = 0
    flatApproachScratch.generation = 1
  else:
    inc flatApproachScratch.generation
  let
    generation = flatApproachScratch.generation
    offsets = [-width, 1 - width, 1, width + 1, width, width - 1, -1,
      -width - 1]
    seenArr = addr flatApproachScratch.seen
    costsArr = addr flatApproachScratch.costs
    cameFromArr = addr flatApproachScratch.cameFrom
    prioArr = addr flatApproachScratch.priorities
  flatApproachScratch.heap.setLen(0)
  var
    expansions = 0
    found = false
    bestKey = startKey
    bestHeuristic = octile(query.startX, query.startZ)
  seenArr[][startKey] = generation
  costsArr[][startKey] = 0
  cameFromArr[][startKey] = -1'i32
  let startEntry = (bestHeuristic.uint64 shl 32) or startKey.uint64
  prioArr[][startKey] = startEntry
  flatApproachScratch.heap.flatHeapPush(startEntry)
  while flatApproachScratch.heap.len > 0 and
      (query.maxExpansions == 0 or expansions < query.maxExpansions):
    let
      entry = flatApproachScratch.heap.flatHeapPop()
      index = int(uint32(entry and 0xffffffff'u64))
    if entry != prioArr[][index]:
      continue
    inc expansions
    if index == goalKey:
      found = true
      break
    let
      x = index mod width
      z = index div width
      seams = flatApproachSeamMask(index, x, z, width, depth)
      currentCost = costsArr[][index]
      fromApproach = inApproach(x, z)
    for direction in 0 ..< 8:
      if (seams and (1'u16 shl direction)) == 0:
        continue
      let
        (dx, dz) = FlatEightOffsets[direction]
        diagonal = dx != 0 and dz != 0
        stepCost = if diagonal: diagonalCost else: orthogonalCost
        nextKey = index + offsets[direction]
        seen = seenArr[][nextKey] == generation
        baseCost = currentCost + int64(stepCost)
      if seen and costsArr[][nextKey] <= baseCost:
        continue
      let
        nextX = x + dx
        nextZ = z + dz
        entering = inApproach(nextX, nextZ)
      if fromApproach and not entering:
        continue
      if not walkable[][nextKey] or (not entering and not tileOpen(nextKey)):
        continue
      if diagonal:
        let
          keyX = index + dx
          keyZ = index + dz * width
        if not walkable[][keyX] or not walkable[][keyZ]:
          continue
        if entering:
          if (not inApproach(nextX, z) and not tileOpen(keyX)) or
              (not inApproach(x, nextZ) and not tileOpen(keyZ)):
            continue
        else:
          if not tileOpen(keyX) or not tileOpen(keyZ):
            continue
      var nextCost = baseCost
      let occupant = occupants[nextKey]
      if occupant != 0 and occupant != ignoreOccupant:
        nextCost += occupiedCost
        if seen and costsArr[][nextKey] <= nextCost:
          continue
      seenArr[][nextKey] = generation
      costsArr[][nextKey] = nextCost
      cameFromArr[][nextKey] = index.int32
      let guess = octile(nextX, nextZ)
      if query.partial and (guess < bestHeuristic or
          (guess == bestHeuristic and nextKey < bestKey)):
        bestHeuristic = guess
        bestKey = nextKey
      let nextEntry = ((nextCost + guess).uint64 shl 32) or nextKey.uint64
      prioArr[][nextKey] = nextEntry
      flatApproachScratch.heap.flatHeapPush(nextEntry)
  result.expansions = expansions
  result.complete = found
  if not found and not query.partial:
    tiles.setLen(0)
    return
  var cursor = if found: goalKey else: bestKey
  tiles.setLen(0)
  while cursor >= 0:
    tiles.add PathTile(
      layer: 0,
      x: int32(cursor mod width),
      z: int32(cursor div width)
    )
    cursor = int(cameFromArr[][cursor])
  var left = 0
  var right = tiles.len - 1
  while left < right:
    swap(tiles[left], tiles[right])
    inc left
    dec right

proc findTilePath*(query: PathQuery): PathSearch =
  ## Finds a route with the requested costs, occupancy, and expansion budget.
  terrainSpace.findTilePath(query)

proc findTilePath*(
    startLayer, startX, startZ, finishLayer, finishX, finishZ: int
): seq[PathTile] =
  ## Returns adjacent edge-linked cells, including cross-layer ramps.
  terrainSpace.findTilePath(
    startLayer, startX, startZ, finishLayer, finishX, finishZ
  )

proc fillPathPoints*(
    startLayer, startX, startZ, finishLayer, finishX, finishZ: int,
    points: var seq[PathPoint],
    neighbors = EdgeNeighbors,
    smooth = false
) {.measure.} =
  ## Fills exact terrain centers through Pathy's reusable search buffers.
  discard terrainSpace.fillPathPoints(PathQuery(
    startLayer: startLayer, startX: startX, startZ: startZ,
    finishLayer: finishLayer, finishX: finishX, finishZ: finishZ,
    neighbors: neighbors
  ), points, smooth)
  for point in points.mitems:
    point.x -= int32(GridTiles div 2) * PathUnitsPerTile
    point.z -= int32(GridTiles div 2) * PathUnitsPerTile

proc findPathPoints*(
    startLayer, startX, startZ, finishLayer, finishX, finishZ: int,
    smooth = false
): seq[PathPoint] =
  ## Returns a route in exact simulation coordinates.
  fillPathPoints(
    startLayer, startX, startZ, finishLayer, finishX, finishZ, result,
    smooth = smooth
  )

proc findPath*(
    startLayer, startX, startZ, finishLayer, finishX, finishZ: int
): seq[Vec3] =
  ## Converts an exact integer path into presentation coordinates.
  for point in findPathPoints(
    startLayer, startX, startZ, finishLayer, finishX, finishZ
  ):
    result.add vec3(
      point.x.float32 / PathUnitsPerTile.float32,
      point.y.float32 / PathUnitsPerTile.float32,
      point.z.float32 / PathUnitsPerTile.float32
    )
