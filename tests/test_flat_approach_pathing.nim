## Verifies `fillFlatApproachTilePath` matches `fillTilePath` with approach
## walkability, clearance, and occupancy callbacks bit-for-bit.

import
  std/random,
  polyworld/pathing

const
  Side = 24
  OrthogonalCost = 32'i32
  DiagonalCost = 45'i32
  OccupiedCost = 64'i32

var
  testPassable = newSeq[uint8](Side * Side)
  testBlockers = newSeq[int32](Side * Side)
  testOccupants = newSeq[int32](Side * Side)
  testIgnoreId = 1'i32
  testAx0, testAz0, testAx1, testAz1: int

proc inApproach(x, z: int): bool {.inline.} =
  x >= testAx0 and x < testAx1 and z >= testAz0 and z < testAz1

proc tileOpen(x, z: int): bool {.inline.} =
  x >= 0 and x < Side and z >= 0 and z < Side and
    testPassable[z * Side + x] == 1'u8 and testBlockers[z * Side + x] == 0'i32

proc refWalkable(layer, x, z: int): bool {.nimcall.} =
  layer == 0 and (inApproach(x, z) or tileOpen(x, z))

proc refClearance(first, last: PathTile): bool {.nimcall.} =
  let entering = inApproach(last.x.int, last.z.int)
  if inApproach(first.x.int, first.z.int):
    return entering
  if entering or first.x == last.x or first.z == last.z:
    return true
  tileOpen(first.x.int, last.z.int) and tileOpen(last.x.int, first.z.int)

proc refEnterCost(layer, x, z: int): int32 {.nimcall.} =
  if layer != 0 or x < 0 or x >= Side or z < 0 or z >= Side:
    return 0
  let holder = testOccupants[z * Side + x]
  if holder == 0 or holder == testIgnoreId: 0'i32 else: OccupiedCost

# Build a flat 24x24 terrain layer with a few cliffs/holes.
let layer = QuadLayer(width: Side, depth: Side, tiles: newSeq[Tile](Side * Side))
for z in 0 ..< Side:
  for x in 0 ..< Side:
    var t = Tile()
    t.exists = true
    t.connectedEast = x + 1 < Side
    t.connectedSouth = z + 1 < Side
    layer.tiles[z * Side + x] = t
# Carve a small chasm to test seam masks too.
for z in 6 .. 14:
  layer.tiles[z * Side + 11].impassable = true
layers = @[layer]
computeWalkable()
doAssert flatTerrainReady(Side, Side)

var rng = initRand(20261217)
var refTiles, flatTiles: seq[PathTile]

for trial in 0 ..< 80:
  for i in 0 ..< Side * Side:
    testPassable[i] = if rng.rand(9) == 0: 0'u8 else: 1'u8
    testBlockers[i] = if rng.rand(7) == 0: 100'i32 else: 0'i32
    testOccupants[i] =
      if rng.rand(3) == 0: int32(rng.rand(1 .. 6))
      else: 0'i32
  # Place a 3x3 building footprint as the approach target.
  testAx0 = rng.rand(2 .. Side - 6)
  testAz0 = rng.rand(2 .. Side - 6)
  testAx1 = testAx0 + 3
  testAz1 = testAz0 + 3
  for z in testAz0 ..< testAz1:
    for x in testAx0 ..< testAx1:
      testPassable[z * Side + x] = 1'u8
      testBlockers[z * Side + x] = 999'i32
  let
    sx = rng.rand(0 ..< Side)
    sz = rng.rand(0 ..< Side)
    gx = rng.rand(testAx0 ..< testAx1)
    gz = rng.rand(testAz0 ..< testAz1)
    budget = if trial mod 4 == 0: 35 else: 500
    baseQuery = PathQuery(
      startLayer: 0, startX: sx, startZ: sz,
      finishLayer: 0, finishX: gx, finishZ: gz,
      neighbors: EightNeighbors,
      maxExpansions: budget,
      orthogonalCost: OrthogonalCost,
      diagonalCost: DiagonalCost,
      partial: true
    )
  var refQuery = baseQuery
  refQuery.walkable = refWalkable
  refQuery.clearance = refClearance
  refQuery.enterCost = refEnterCost
  let
    refResult = fillTilePath(refQuery, refTiles)
    flatResult = fillFlatApproachTilePath(
      baseQuery, testPassable, testBlockers, testOccupants,
      testIgnoreId, OccupiedCost,
      testAx0, testAz0, testAx1, testAz1, flatTiles
    )
  doAssert flatResult.complete == refResult.complete,
    "trial " & $trial & ": complete mismatch"
  doAssert flatResult.expansions == refResult.expansions,
    "trial " & $trial & ": expansions mismatch: " &
    $flatResult.expansions & " vs " & $refResult.expansions
  doAssert flatTiles == refTiles,
    "trial " & $trial & ": path mismatch"

echo "Flat approach pathfinding matches generic Pathy bit-for-bit across 80 trials"
