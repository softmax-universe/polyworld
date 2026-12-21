## Project tagged scene meshes onto a regular Polyworld ground layer at setup.
## The retained geometry remains the visible surface. Only Pathy and picking
## need the quantized, corner-sharing approximation.
import std/[math, sequtils]
import nifty/scripting, pixie, vmath
import nifty2d, niftygraph, niftymaterials, niftyterrain, pathing

type Charge = proc(work: int64)

proc project(layer: QuadLayer, commands: seq[DrawCommand], lib: MaterialLibrary,
             density, padding, headroom, maxRise: float32, charge: Charge) =
  let
    w = layer.width
    d = layer.depth
    origin = vec2(layer.originX.float32 - HalfGrid + 0.5, layer.originZ.float32 - HalfGrid + 0.5)
    down = vec3(0, -1, 0)
  var heights = newSeqWith(w*d, -Inf.float32)

  # Bound both the search and the script work charge to the projected rectangle.
  template samples(lo, hi, body: untyped) =
    block:
      let
        a = lo * density - origin
        b = hi * density - origin
      if a.x <= w.float32 and a.y <= d.float32 and b.x >= 0 and b.y >= 0:
        let
          x0 = ceil(max(0'f32, a.x)).int
          z0 = ceil(max(0'f32, a.y)).int
          x1 = floor(min((w-1).float32, b.x)).int
          z1 = floor(min((d-1).float32, b.y)).int
        charge(int64((x1-x0+1)*(z1-z0+1)))
        for z in z0..z1:
          for x in x0..x1:
            let
              pos {.inject.} = (origin + vec2(x.float32, z.float32)) / density
              index {.inject.} = z*w+x
            body

  proc triangle(a, b, c: Vec3) =
    if abs(cross(b-a,c-a).y) < 1e-6: return
    samples(min(a.xz,min(b.xz,c.xz)), max(a.xz,max(b.xz,c.xz))):
      let t = rayTriangle(vec3(pos.x, 33, pos.y), down, a, b, c)
      if t >= 1 and t <= 65: heights[index] = max(heights[index], 33-t)

  for cmd in commands:
    if cmd.terrainRole != TerrainFloor: continue
    if cmd.kind == DrawBoxCmd:
      let half = vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz) * 0.5
      template top(x,z: float32): Vec3 =
        cmd.matrixWorld * (half * vec3(x,1,z))
      let a = top(-1,-1)
      let b = top(1,-1)
      let c = top(1,1)
      let e = top(-1,1)
      triangle(a,b,c)
      triangle(a,c,e)
    else:
      let mesh = lib.geometries[cmd.geometryId-1]
      let n = if mesh.indices.len == 0: mesh.vertices.len else: mesh.indices.len
      charge(n)
      template point(i: int): Vec3 =
        cmd.matrixWorld * mesh.vertices[if mesh.indices.len == 0: i else: mesh.indices[i].int].position
      for i in countup(0,n-3,3): triangle(point(i),point(i+1),point(i+2))

  # Average only the hits connected at a corner. Preserve cliffs while
  # matching both ends of every open edge exactly, as required by Pathy.
  proc corner(x, z, k: int): int16 =
    let
      dx = if k mod 2 == 0: -1 else: 1
      dz = if k < 2: -1 else: 1
      h = heights[z*w+x]
    var total = h
    var count = 1
    let across = x+dx in 0..<w
    let along = z+dz in 0..<d
    let u = if across: heights[z*w+x+dx] else: -Inf.float32
    let v = if along: heights[(z+dz)*w+x] else: -Inf.float32
    let opposite = if across and along: heights[(z+dz)*w+x+dx] else: -Inf.float32
    let diagonal = (abs(u-h) <= maxRise and abs(u-opposite) <= maxRise) or
      (abs(v-h) <= maxRise and abs(v-opposite) <= maxRise)
    if diagonal:
      total += opposite
      inc count
    for side in [u,v]:
      if abs(side-h) <= maxRise or (diagonal and abs(side-opposite) <= maxRise):
        total += side
        inc count
    round(total * HeightSteps / count.float32).int16

  for z in 0..<d:
    for x in 0..<w:
      let i = z*w+x
      let y = heights[i]
      layer.tiles[i] = Tile(kind: StoneTile)
      if y == -Inf.float32: continue
      template tile: untyped = layer.tiles[i]
      tile.exists = true
      tile.connectedEast = x+1 < w and abs(heights[i+1]-y) <= maxRise
      tile.connectedSouth = z+1 < d and abs(heights[i+w]-y) <= maxRise
      for k in 0..3:
        tile.tops[k] = corner(x,z,k)
      tile.bottoms = tile.tops

  # Test a yaw-aligned footprint against the space above the hit. A
  # pillar can close cells, but its capital can never become a destination.
  for cmd in commands:
    if cmd.terrainRole != TerrainObstacle: continue
    let
      basis = rotateY(-cmd.worldYaw)
      local = basis * cmd.matrixWorld
    var low = vec3(Inf.float32)
    var high = vec3(-Inf.float32)
    template includePoint(p: Vec3) =
      let point = local * p
      low = min(low,point)
      high = max(high,point)
    if cmd.kind == DrawBoxCmd:
      let half = vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz) * 0.5
      for i in 0..7:
        includePoint(half * vec3((i and 1).float32*2-1, (i and 2).float32-1,
          (i and 4).float32*0.5-1))
    else:
      let mesh = lib.geometries[cmd.geometryId-1]
      charge(mesh.vertices.len)
      for vertex in mesh.vertices: includePoint(vertex.position)
    let
      half = (high.xz-low.xz)*0.5 + vec2(padding)
      center = (high+low)*0.5
      world = transpose(basis)
      extent = abs(world[0].xz)*half.x + abs(world[2].xz)*half.y
      mid = (world * center).xz
    samples(mid-extent, mid+extent):
      let y = heights[index]
      if high.y > y+0.01 and low.y < y+headroom:
        let delta = abs((basis * vec3(pos.x,0,pos.y)).xz - center.xz)
        if delta.x <= half.x and delta.y <= half.y:
          layer.tiles[index].impassable = true

proc keepRegion(l: QuadLayer, x, z: int) =
  ## Exclude pockets behind walls and outside railings from a single floor.
  let w = l.width
  let start = z*w+x
  if not l.tiles[start].exists or l.tiles[start].impassable:
    raise newException(ValueError, "Expected a walkable region origin")
  var seen = newSeq[bool](l.tiles.len)
  var pending = @[start]
  seen[start] = true
  while pending.len > 0:
    let i = pending.pop()
    for j in [i-1, i+1, i-w, i+w]:
      if j < 0 or j >= seen.len or seen[j] or not l.tiles[j].exists or l.tiles[j].impassable: continue
      let edge = l.tiles[min(i,j)]
      let linked = if i div w == j div w: edge.connectedEast
                   else: abs(j-i) == w and edge.connectedSouth
      if linked:
        seen[j] = true
        pending.add j
  for i, tile in l.tiles.mpairs:
    if tile.exists and not seen[i]: tile.impassable = true

proc installProjection*(host: var Host, graph: SceneGraph, terrain: ScriptTerrain,
    graphics: Graphics2D, setupLibrary: proc(): MaterialLibrary, charge: Charge) =
  proc layer(id: int64): QuadLayer =
    if id < 0 or id >= terrain.geometry.len:
      raise newException(ValueError, "Unknown projection layer")
    terrain.geometry[id]
  host.addFunction("terrainSource", 2, proc(a: openArray[int64]): int64 =
    discard setupLibrary()
    if terrain.ready or a[1] notin 0'i64..2:
      raise newException(ValueError, "Set terrain roles before baking")
    graph.setTerrainRole(a[0], TerrainRole(a[1]))
    0)
  host.addFunction("terrainProject", 5, proc(a: openArray[int64]): int64 =
    let lib = setupLibrary()
    let ground = layer(a[1])
    if terrain.ready or ground.water or ground.slab or a[2] notin 0'i64..2000 or
        a[3] notin 1'i64..32000 or a[4] notin 0'i64..32000:
      raise newException(ValueError, "Invalid ground projection")
    graph.checkScene(a[0])
    charge(MaxSceneNodes + ground.tiles.len * 8)
    var commands: seq[DrawCommand]
    graph.submit(a[0], commands)
    project(ground, commands, lib, terrain.cellsPerMeter.float32, a[2].float32/1000, a[3].float32/1000,
      a[4].float32/1000, charge)
    0)
  host.addFunction("terrainKeepRegion", 3, proc(a: openArray[int64]): int64 =
    discard setupLibrary()
    let l = layer(a[0])
    if terrain.ready or a[1] < 0 or a[1] >= l.width or a[2] < 0 or a[2] >= l.depth:
      raise newException(ValueError, "Invalid terrain region")
    charge(l.tiles.len * 4)
    l.keepRegion(a[1].int,a[2].int)
    0)
  # Snapshot the final Pathy walkability, including blocked and missing tiles.
  host.addFunction("terrainCellCount", 2, proc(a: openArray[int64]): int64 =
    let l = layer(a[0])
    terrain.activate()
    charge(l.tiles.len)
    for i, tile in l.tiles:
      if tile.exists and isWalkable(a[0].int, i mod l.width, i div l.width) == (a[1] != 0):
        inc result)
  host.addFunction("terrainMask", 2, proc(a: openArray[int64]): int64 =
    discard setupLibrary()
    let l = layer(a[0])
    let img = graphics.surfaceImage(a[1])
    if img.width != l.width or img.height != l.depth:
      raise newException(ValueError, "Terrain mask dimensions must match the layer")
    terrain.activate()
    charge(l.tiles.len)
    for i, tile in l.tiles:
      let walk = isWalkable(a[0].int, i mod l.width, i div l.width)
      img.data[i] = rgbx(if walk: 255 else: 0, if tile.exists: 255 else: 0,
        clamp(128 + tile.tops[0].int, 0, 255).uint8, 255)
    0)
