## Exercise terrain placement and fading without a GPU context.
import std/importutils, vmath, polyworld/[pathing, shapes]
import ../[content, traveltracks]

privateAccess(ShapeRenderer)
privateAccess(TravelMark)

let ground = QuadLayer(originX: GridTiles div 2 - 2, originZ: GridTiles div 2 - 2,
  width: 4, depth: 4, tiles: newSeq[Tile](16))
for tile in ground.tiles.mitems:
  tile.flags = TileExists
  tile.tops = [0'i16, 3, 2, 7]
installImmutableLayers(@[ground])

for kind in [SoldierUnit, KnightUnit, CatapultUnit]:
  var
    tracks: TravelTracks
    shapes: ShapeRenderer
    count = 0
  let quads = case kind
    of KnightUnit: 12
    of CatapultUnit: 2
    else: 3
  tracks.recordTravel(1, kind, vec2(0.1, 0.3), vec2(0.7, 0.8), 0.7, 1)
  for mark in tracks.marks:
    inc count
    shapes.clear()
    shapes.addTravelMark(mark, mark.placedAt - 0.1'f)
    doAssert shapes.vertices.len == 0 and mark.quads.len == 0
    shapes.addTravelMark(mark, mark.placedAt)
    doAssert mark.quads.len == quads
    let
      storage = mark.quads[0].addr
      first = shapes.vertices
    doAssert first.len == quads * 6 * 9
    for quad in mark.quads:
      for point in quad:
        doAssert point.y == surfaceHeight(point.x, point.z) + 0.025'f
    shapes.clear()
    shapes.addTravelMark(mark, mark.placedAt + TrackLifetimeTicks.float32 * 0.5'f)
    doAssert mark.quads[0].addr == storage
    doAssert shapes.vertices.len == first.len
    for i, value in first:
      if i mod 9 == 8:
        doAssert shapes.vertices[i] > 0 and shapes.vertices[i] < value
      else:
        doAssert shapes.vertices[i] == value
    shapes.clear()
    shapes.addTravelMark(mark, mark.placedAt + TrackLifetimeTicks.float32 + 1)
    doAssert shapes.vertices.len == 0
  doAssert count >= 2
  tracks.expire(TrackLifetimeTicks + 2)
  for mark in tracks.marks:
    doAssert false, "Expired prints must leave the queue"
  echo kind, " retains grounded geometry throughout the fade."
