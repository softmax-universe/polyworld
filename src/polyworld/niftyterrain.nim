## Per-VM layered terrain, Pathy routes and fixed-step agent navigation.
import std/math
import nifty/scripting
import pathing, terrainreliefs, vmath

const
  Mm = 1000
  Origin = GridTiles div 2
  MaxCells = GridTiles * GridTiles
  MaxAgents = 128
  MaxBlocks = 64
  TerrainModule = staticRead("nifty_terrain.nifty")

type
  Position = tuple[x, z: int]
  Waypoint = tuple[pos: Position, layer: int]
  Blocker = object
    pos: Position
    half, layer: int
  Agent = object
    at, goal, leg, detour: Waypoint
    radius, revision, waiting, retry: int
    moving, hasLeg, avoiding: bool
    route: seq[Waypoint]
    next: int
  ScriptTerrain* = ref object
    geometry*: seq[QuadLayer]
    subdivisions: int # Projected ground only. Pathy operates in cell coordinates.
    palette*: array[4, int]
    ready*: bool
    cells, revision, searchesLeft: int
    blocks: seq[Blocker]
    agents: seq[Agent]
    query: seq[Waypoint]

proc checked(n: int64, lo, hi: int): int =
  if n < lo or n > hi: raise newException(ValueError, "Terrain argument outside supported range")
  n.int

proc position(x, z: int64): Position =
  (checked(x, -Origin * Mm, Origin * Mm), checked(z, -Origin * Mm, Origin * Mm))

proc activate*(t: ScriptTerrain) =
  if not t.ready: raise newException(ValueError, "Finish terrain before using navigation")
  installImmutableLayers(t.geometry)

proc cellsPerMeter*(t: ScriptTerrain): int {.inline.} = max(1, t.subdivisions)
proc spacing(t: ScriptTerrain): int {.inline.} = Mm div t.cellsPerMeter

proc pickTerrain*(t: ScriptTerrain, origin, ray: Vec3): tuple[hit: bool, position: Vec3] =
  ## Keep heights in metres. Only XZ are subdivided.
  t.activate()
  let scale = vec3(t.cellsPerMeter.float32, 1, t.cellsPerMeter.float32)
  result = pickSurfacePoint(origin * scale, ray * scale)
  result.position = result.position / scale

proc cell(t: ScriptTerrain, p: Waypoint): PathTile =
  let
    l = t.geometry[p.layer]
    x = floorDiv(p.pos.x, t.spacing) + Origin - l.originX
    z = floorDiv(p.pos.z, t.spacing) + Origin - l.originZ
  PathTile(layer: p.layer.int32, x: x.int32, z: z.int32)

proc center(t: ScriptTerrain, c: PathTile): Waypoint =
  let l = t.geometry[c.layer]
  let step = t.spacing
  (((l.originX + c.x.int - Origin) * step + step div 2,
    (l.originZ + c.z.int - Origin) * step + step div 2), c.layer.int)

proc resolve(t: ScriptTerrain, pos: Position, preferred = -1): Waypoint =
  result = (pos, -1)
  var highest = -Inf.float32
  for i, l in t.geometry:
    if l.water: continue
    let c = t.cell((pos, i))
    if not isWalkable(i, c.x, c.z): continue
    if i == preferred: return (pos, i)
    var h: float32
    if layerHeight(i, pos.x.float32 / t.spacing.float32, pos.z.float32 / t.spacing.float32, h) and h > highest:
      highest = h
      result.layer = i

proc precise(t: ScriptTerrain, a, b: Waypoint, walkable: PathWalkable = nil): bool =
  let step = t.spacing
  a.layer >= 0 and b.layer >= 0 and lineClear(t.cell(a), t.cell(b),
    ((a.pos.x + Origin * step).int64, (a.pos.z + Origin * step).int64),
    ((b.pos.x + Origin * step).int64, (b.pos.z + Origin * step).int64), step, walkable)

proc footprint(t: ScriptTerrain, p: Waypoint, radius: int): bool =
  if p.layer < 0: return false
  let first = t.cell(((p.pos.x-radius, p.pos.z-radius), p.layer))
  let last = t.cell(((p.pos.x+radius, p.pos.z+radius), p.layer))
  let l = t.geometry[p.layer]
  for z in first.z..last.z:
    for x in first.x..last.x:
      if not isWalkable(p.layer, x, z): return false
      if t.subdivisions > 1:
        let tile = l.tiles[z.int*l.width+x.int]
        if (x < last.x and not tile.connectedEast) or (z < last.z and not tile.connectedSouth):
          return false
  true

proc terrainClear(t: ScriptTerrain, a, b: Waypoint, radius: int): bool =
  # Pathy's search checks thousands of stationary candidate footprints.
  if t.subdivisions > 1 and a == b: return t.footprint(a,radius)
  if not t.precise(a, b): return false
  if radius == 0: return true
  if t.subdivisions > 1:
    # On fine ground the swept box can span several cells. Trace its
    # perimeter at intervals no wider than one cell so even a thin pier
    # between the corner rays stops a character.
    let segments = (2*radius+t.spacing-1) div t.spacing
    for i in 0..<segments:
      let u = (2*radius*i) div segments - radius
      for offset in [(u,-radius),(radius,u),(-u,radius),(-radius,-u)]:
        let start: Waypoint = ((a.pos.x+offset[0], a.pos.z+offset[1]), a.layer)
        let finish: Waypoint = ((b.pos.x+offset[0], b.pos.z+offset[1]), b.layer)
        if not t.precise(start, finish) or not t.precise(a, start) or not t.precise(b, finish):
          return false
    return true
  for offset in [(-radius, -radius), (radius, -radius), (-radius, radius), (radius, radius)]:
    let
      start = t.resolve((a.pos.x + offset[0], a.pos.z + offset[1]), a.layer)
      finish = t.resolve((b.pos.x + offset[0], b.pos.z + offset[1]), b.layer)
    if not t.precise(a, start) or not t.precise(start, finish) or not t.precise(b, finish):
      return false
  true

proc distance2(a, b: Position): int64 =
  let dx = int64(a.x - b.x)
  let dz = int64(a.z - b.z)
  dx*dx + dz*dz

proc distance(a, b: Position): int = round(sqrt(distance2(a, b).float64)).int

proc toward(a, b: Position, stride: int): Position =
  let length = distance(a, b)
  if length <= stride: return b
  (a.x + (b.x-a.x)*stride div length, a.z + (b.z-a.z)*stride div length)

proc intersects(a, b: Position, left, top, right, bottom: int): bool =
  if left >= right or top >= bottom or max(a.x, b.x) <= left or min(a.x, b.x) >= right or
      max(a.z, b.z) <= top or min(a.z, b.z) >= bottom: return false
  let dx = int64(b.x-a.x)
  let dz = int64(b.z-a.z)
  dx == 0 or dz == 0 or abs((left+right-2*a.x)*dz - (top+bottom-2*a.z)*dx) <
    (right-left)*abs(dz) + (bottom-top)*abs(dx)

proc intersects(box: Blocker, a, b: Position, radius: int): bool =
  let r = box.half + radius
  intersects(a, b, box.pos.x-r, box.pos.z-r, box.pos.x+r, box.pos.z+r)

# Pathy visits the actual floor of each tile along the ray, even when the
# endpoints are both on land and the intervening cells belong to a bridge.
type BlockTrace = object
  layer, originX, originZ, left, top, right, bottom, step: int
  a, b: Position
var trace {.threadvar.}: BlockTrace
proc outsideBlock(layer, x, z: int): bool =
  if layer != trace.layer: return true
  let left = (trace.originX+x-Origin)*trace.step
  let top = (trace.originZ+z-Origin)*trace.step
  not intersects(trace.a, trace.b, max(trace.left, left-1), max(trace.top, top-1),
    min(trace.right, left+trace.step+1), min(trace.bottom, top+trace.step+1))

proc clear(t: ScriptTerrain, a, b: Waypoint, radius: int): bool =
  for box in t.blocks:
    if box.half == 0 or box.layer < 0 or not box.intersects(a.pos, b.pos, radius): continue
    let r = box.half + radius
    let l = t.geometry[box.layer]
    trace = BlockTrace(layer: box.layer, originX: l.originX, originZ: l.originZ, step: t.spacing,
      left: box.pos.x-r, top: box.pos.z-r, right: box.pos.x+r, bottom: box.pos.z+r, a: a.pos, b: b.pos)
    if not t.precise(a, b, outsideBlock): return false
  t.terrainClear(a, b, radius)

proc approach(t: ScriptTerrain, a, b: Waypoint, radius: int): Waypoint =
  for box in t.blocks:
    if box.half == 0 or box.layer != b.layer or not box.intersects(b.pos, b.pos, radius): continue
    let r = box.half + radius
    var nearest = int64.high
    result = a
    for pos in [(box.pos.x-r, b.pos.z), (box.pos.x+r, b.pos.z),
                (b.pos.x, box.pos.z-r), (b.pos.x, box.pos.z+r),
                (box.pos.x-r, box.pos.z-r), (box.pos.x-r, box.pos.z+r),
                (box.pos.x+r, box.pos.z-r), (box.pos.x+r, box.pos.z+r)]:
      let p: Waypoint = (pos, b.layer)
      let d = distance2(a.pos, pos)
      if d < nearest and t.clear(p, p, radius):
        nearest = d
        result = p
    return
  result = b

# Pathy's walkability callback is a nimcall. Bind it only around a synchronous search.
var searchTerrain {.threadvar.}: ScriptTerrain
var searchRadius {.threadvar.}: int
proc openCell(layer, x, z: int): bool =
  let p = searchTerrain.center(PathTile(layer: layer.int32, x: x.int32, z: z.int32))
  searchTerrain.clear(p, p, searchRadius)

proc accessCell(t: ScriptTerrain, p: Waypoint, radius: int, found: var PathTile): bool =
  if p.layer < 0: return false
  let c = t.cell(p)
  var best = int64.high
  for ring in 0..2:
    for dz in -ring..ring:
      for dx in -ring..ring:
        if max(abs(dx), abs(dz)) != ring: continue
        let tile = PathTile(layer: c.layer, x: c.x+dx.int32, z: c.z+dz.int32)
        if not isWalkable(tile.layer, tile.x, tile.z): continue
        let q = t.center(tile)
        let d = distance2(p.pos, q.pos)
        if d < best and t.clear(p, q, radius):
          best = d
          found = tile
    if best < int64.high: return true

proc findRoute(t: ScriptTerrain, a, b: Waypoint, radius: int, route: var seq[Waypoint]) =
  route.setLen(0)
  if t.clear(a, b, radius):
    route.add(b)
    return
  var first, last: PathTile
  if not t.accessCell(a, radius, first) or not t.accessCell(b, radius, last): return
  searchTerrain = t
  searchRadius = radius
  defer: searchTerrain = nil
  var tiles: seq[PathTile]
  let search = fillTilePath(PathQuery(startLayer: first.layer, startX: first.x, startZ: first.z,
    finishLayer: last.layer, finishX: last.x, finishZ: last.z, walkable: openCell), tiles)
  if not search.complete: return
  # Keep the farthest visible cell before each obstruction. Check the agent's
  # swept footprint, including the exact (sub-tile) endpoints.
  var anchor = a
  var previous = a
  for tile in tiles:
    let p = t.center(tile)
    if not t.clear(anchor, p, radius):
      if previous == anchor or not t.clear(previous, p, radius):
        route.setLen(0)
        return
      route.add(previous)
      anchor = previous
    previous = p
  if not t.clear(anchor, b, radius): route.add(previous)
  route.add(b)

proc nearbyGoal(t: ScriptTerrain, origin, requested: Waypoint, radius: int): Waypoint =
  ## Formation slots may clip a bank. Prefer the closest open cell on the
  ## requested floor, breaking ties in favor of the approaching unit.
  result = t.approach(origin, requested, radius)
  if t.clear(result, result, radius): return
  var best = (int64.high, int64.high)
  result = (requested.pos, -1)
  let step = t.spacing
  let bx = floorDiv(requested.pos.x, step)*step + step div 2
  let bz = floorDiv(requested.pos.z, step)*step + step div 2
  for dz in -3..3:
    for dx in -3..3:
      let pos: Position = (bx+dx*step, bz+dz*step)
      let q = if requested.layer < 0: t.resolve(pos) else: (pos, requested.layer)
      let cost = (distance2(pos, requested.pos), distance2(pos, origin.pos))
      if cost < best and t.clear(q, q, radius):
        result = q
        best = cost

proc blockingAgent(t: ScriptTerrain, id: int, a, b: Waypoint): int =
  let
    vx = int64(b.pos.x-a.pos.x)
    vz = int64(b.pos.z-a.pos.z)
    span = vx*vx + vz*vz
  var closest = int64.high
  result = -1
  for i, other in t.agents:
    if i == id or other.radius == 0: continue
    let
      r = t.agents[id].radius + other.radius
      dx = other.at.pos.x - a.pos.x
      dz = other.at.pos.z - a.pos.z
      dot = clamp(dx*vx + dz*vz, 0'i64, span)
      near: Position = if span == 0: a.pos else: (a.pos.x + int(vx*dot div span), a.pos.z + int(
          vz*dot div span))
      d = distance2(a.pos, other.at.pos)
    if distance2(near, other.at.pos) < r*r and d < closest and
        (other.at.layer in [a.layer, b.layer] or t.precise(a, other.at)):
      closest = d
      result = i

proc avoid(t: ScriptTerrain, id, otherId: int, leg: Waypoint): Waypoint =
  let
    self = t.agents[id]
    other = t.agents[otherId]
    r = self.radius + other.radius
    orbit = (r+8)*1083 div 1000
  var best = int.high
  result = self.at
  const directions = [(1000, 0), (707, 707), (0, 1000), (-707, 707),
                      (-1000, 0), (-707, -707), (0, -1000), (707, -707)]
  for (dx, dz) in directions:
    let p = t.resolve((other.at.pos.x + dx * orbit div 1000,
      other.at.pos.z + dz * orbit div 1000), self.at.layer)
    let travel = distance(self.at.pos, p.pos)
    if travel < 40 or not t.clear(self.at, p, self.radius) or t.blockingAgent(id, self.at, p) >= 0: continue
    var cost = travel + distance(p.pos, leg.pos)
    if t.blockingAgent(id, p, leg) == otherId: cost += 2*r + 200
    if cost < best:
      best = cost
      result = p
  if best == int.high:
    let length = max(1, distance(self.at.pos, other.at.pos))
    for stride in [700, -700, 350, -350]:
      let p = t.resolve((self.at.pos.x + (self.at.pos.z-other.at.pos.z)*stride div length,
        self.at.pos.z - (self.at.pos.x-other.at.pos.x)*stride div length), self.at.layer)
      let d = distance(p.pos, leg.pos)
      if d < min(best, distance(self.at.pos, leg.pos)) and t.clear(self.at, p, self.radius) and
          t.blockingAgent(id, self.at, p) < 0:
        best = d
        result = p

proc advance(t: ScriptTerrain, id: int, destination: Waypoint, stride: int,
             charge: proc(n: int64)): bool =
  template u: untyped = t.agents[id]
  if u.radius == 0 or u.at.layer < 0: return false
  let goal = t.nearbyGoal(u.at, destination, u.radius)
  if goal.layer < 0: return false
  if u.at == goal: return true
  if goal != u.goal or u.revision != t.revision:
    u.goal = goal
    u.revision = t.revision
    u.route.setLen(0)
    u.next = 0
    u.hasLeg = false
    u.avoiding = false
    u.retry = 0
  if u.retry > 0:
    dec u.retry
    return false
  # Agents meeting at a corner can end up circling the same intermediate
  # waypoint. Once a detour opens the next leg, leave that corner behind.
  if u.hasLeg and u.next < u.route.len and distance(u.at.pos, u.leg.pos) < Mm and
      t.clear(u.at, u.route[u.next], u.radius):
    u.leg = u.route[u.next]
    inc u.next
    u.avoiding = false
  if not u.hasLeg:
    if u.next >= u.route.len:
      if not t.clear(u.at, goal, u.radius):
        if t.searchesLeft == 0: return false
        dec t.searchesLeft
        charge(t.cells.int64 * 20)
      t.findRoute(u.at, goal, u.radius, u.route)
      u.next = 0
    if u.next >= u.route.len:
      u.retry = 6
      return false
    u.leg = u.route[u.next]
    inc u.next
    u.hasLeg = true
  var aim = if u.avoiding: u.detour else: u.leg
  proc stepToward(a, b: Waypoint, stride: int): Waypoint =
    let pos = toward(a.pos, b.pos, stride)
    if pos == b.pos: b else: t.resolve(pos, a.layer)
  var step = stepToward(u.at, aim, stride)
  var blocker = t.blockingAgent(id, u.at, step)
  if blocker < 0 and not u.avoiding:
    let ahead = stepToward(u.at, aim, 2000)
    let next = t.blockingAgent(id, u.at, ahead)
    if next >= 0 and not t.agents[next].moving: blocker = next
  if blocker >= 0:
    let other = t.agents[blocker]
    let gap = u.radius + other.radius
    if not other.moving and distance(goal.pos, other.at.pos) < gap and distance(u.at.pos,
        goal.pos) <= gap+stride: return true
    # On a narrow projected stair give one mover priority to go round.
    # Otherwise both sidestep together and can repeatedly wait nose to nose.
    let wait = if t.subdivisions == 1: 8 elif id < blocker: 0 else: 3
    if other.moving and u.waiting < wait:
      inc u.waiting
      return false
    aim = t.avoid(id, blocker, u.leg)
    u.detour = aim
    u.avoiding = true
    step = stepToward(u.at, aim, stride)
  if step == u.at or not t.clear(u.at, step, u.radius) or t.blockingAgent(id, u.at, step) >= 0:
    u.avoiding = false
    u.hasLeg = false
    u.route.setLen(0)
    u.retry = 4
    return false
  u.at = step
  u.waiting = 0
  if step == aim: u.avoiding = false
  if step == u.leg: u.hasLeg = false
  step == goal

proc installTerrain*(t: ScriptTerrain, host: var Host, setup: proc(): bool, charge: proc(n: int64)) =
  host.addModule("polyworld_terrain", TerrainModule)
  proc editing() =
    if t.ready or not setup(): raise newException(ValueError, "Edit terrain during setup, before baking")
  proc layerId(n: int64): int = checked(n, 0, t.geometry.high)
  proc agentId(n: int64): int = checked(n, 0, t.agents.high)
  proc endpoint(x, z, layer: int64): Waypoint =
    let pos = position(x, z)
    if layer == -1: return t.resolve(pos)
    (pos, layerId(layer))
  t.palette = [0xbcbcbc, 0xdadada, 0x808080, 0x666666]
  host.addFunction("terrainPalette", 4, proc(a: openArray[int64]): int64 =
    editing()
    for i in 0..3: t.palette[i] = checked(a[i], 0, 0xffffff)
    0)
  host.addFunction("terrainNewLayer", 5, proc(a: openArray[int64]): int64 =
    editing()
    if t.subdivisions > 1: raise newException(ValueError, "Subdivided ground uses a single projected layer")
    let x = checked(a[0], -Origin, Origin-1)
    let z = checked(a[1], -Origin, Origin-1)
    let w = checked(a[2], 1, Origin-x)
    let d = checked(a[3], 1, Origin-z)
    let mode = checked(a[4], 0, 2)
    if t.geometry.len >= 8 or t.cells + w*d > MaxCells: raise newException(ValueError, "Terrain capacity exceeded")
    charge((w*d).int64)
    result = t.geometry.len
    t.geometry.add QuadLayer(originX: x+Origin, originZ: z+Origin, width: w, depth: d,
      slab: mode == 1, water: mode == 2, tiles: newSeq[Tile](w*d))
    t.cells += w*d)
  host.addFunction("terrainProjectedLayer", 5, proc(a: openArray[int64]): int64 =
    # The retained meshes supply the visible surface. Keep ordinary terrain
    # generation and all gameplay coordinates in their original units.
    editing()
    let x = checked(a[0], -Origin, Origin-1)
    let z = checked(a[1], -Origin, Origin-1)
    let n = checked(a[4], 2, 4)
    let w = checked(a[2], 1, Origin-x)*n
    let d = checked(a[3], 1, Origin-z)*n
    if n notin [2,4] or t.geometry.len != 0 or w*d > 4*MaxCells:
      raise newException(ValueError, "Invalid projected ground size")
    charge((w*d).int64)
    t.subdivisions = n
    t.geometry.add QuadLayer(originX: x*n+Origin, originZ: z*n+Origin, width: w, depth: d,
      tiles: newSeq[Tile](w*d))
    t.cells = w*d
    0)
  host.addFunction("terrainRect", 8, proc(a: openArray[int64]): int64 =
    editing()
    let l = t.geometry[layerId(a[0])]
    let x = checked(a[1], 0, l.width)
    let z = checked(a[2], 0, l.depth)
    let w = checked(a[3], 0, l.width-x)
    let d = checked(a[4], 0, l.depth-z)
    let h = checked(a[5], -256, 256).int16
    let thick = checked(a[6], 0, 256).int16
    let flags = checked(a[7], 0, 15).uint32
    charge((w*d).int64)
    let tile = Tile(tops: [h, h, h, h], bottoms: [h-thick, h-thick, h-thick, h-thick],
      flags: flags, kind: if l.slab: StoneTile else: GrassTile)
    for row in z..<z+d:
      for col in x..<x+w: l.tiles[row*l.width+col] = tile
    0)
  host.addFunction("terrainCorners", 7, proc(a: openArray[int64]): int64 =
    editing()
    let l = t.geometry[layerId(a[0])]
    let x = checked(a[1], 0, l.width-1)
    let z = checked(a[2], 0, l.depth-1)
    for i in 0..3:
      let h = checked(a[3+i], -256, 256).int16
      var tile = addr l.tiles[z*l.width+x]
      tile.bottoms[i] += h-tile.tops[i]
      tile.tops[i] = h
    0)
  host.addFunction("terrainPerlin", 4, proc(a: openArray[int64]): int64 =
    editing()
    let l = t.geometry[layerId(a[0])]
    let seed = checked(a[1], -1_000_000, 1_000_000)
    let amplitude = checked(a[2], 0, 2000).float32 / Mm
    let spacing = checked(a[3], 1000, 32000).float32 / Mm
    charge(l.tiles.len.int64 * 64)
    var natural = newSeq[bool](l.tiles.len)
    for i, tile in l.tiles: natural[i] = tile.exists
    let relief = buildRelief(l, natural, seed, amplitude, spacing)
    for i, tile in l.tiles.mpairs:
      for k in 0..3:
        let offset = round(relief[i][k]*HeightSteps).int
        let height = clamp(tile.tops[k].int+offset, -256, 256).int16
        tile.bottoms[k] += height-tile.tops[k]
        tile.tops[k] = height
    0)
  host.addFunction("terrainBake", 0, proc(a: openArray[int64]): int64 =
    editing()
    if t.geometry.len == 0 or t.geometry[0].water or t.geometry[0].slab:
      raise newException(ValueError, "The first terrain layer must be ground")
    charge(t.cells.int64 * 64)
    t.ready = true
    t.searchesLeft = 3
    t.activate()
    0)
  host.addQuery("terrainSurface", 3, proc(a: openArray[int64]): int64 =
    t.activate()
    if a[0] notin -Origin*Mm .. Origin*Mm or a[1] notin -Origin*Mm .. Origin*Mm: return 0
    let x = a[0].float32 / t.spacing.float32
    let z = a[1].float32 / t.spacing.float32
    var height: float32
    if a[2] < 0: height = surfaceHeight(x, z, includeWater = a[2] == -2)
    else: discard layerHeight(layerId(a[2]), x, z, height)
    round(height*Mm).int64, workUnits = 16)
  host.addQuery("terrainLayerAt", 2, proc(a: openArray[int64]): int64 =
    t.activate()
    t.resolve(position(a[0], a[1])).layer.int64, workUnits = 16)
  host.addQuery("terrainFootprint", 4, proc(a: openArray[int64]): int64 =
    t.activate()
    let p = endpoint(a[0], a[1], a[3])
    let r = checked(a[2], 0, 8000)
    # Check every cell under the footprint; corners alone miss interior holes.
    t.footprint(p,r).int64, workUnits = 300)
  host.addQuery("terrainLine", 7, proc(a: openArray[int64]): int64 =
    t.activate()
    t.clear(endpoint(a[0], a[1], a[2]), endpoint(a[3], a[4], a[5]), checked(a[6], 0, 2000)).int64,
    workUnits = 2048)
  host.addFunction("terrainRoute", 7, proc(a: openArray[int64]): int64 =
    t.activate()
    charge(t.cells.int64*20)
    t.findRoute(endpoint(a[0], a[1], a[2]), endpoint(a[3], a[4], a[5]), checked(a[6], 0, 2000), t.query)
    t.query.len.int64)
  host.addQuery("terrainWaypoint", 2, proc(a: openArray[int64]): int64 =
    let p = t.query[checked(a[0], 0, t.query.high)]
    case checked(a[1], 0, 2)
    of 0: p.pos.x
    of 1: p.pos.z
    else: p.layer)
  host.addFunction("navReset", 0, proc(a: openArray[int64]): int64 =
    t.agents.setLen(0)
    t.blocks.setLen(0)
    t.searchesLeft = 3
    inc t.revision
    0)
  host.addFunction("navBeginTick", 0, proc(a: openArray[int64]): int64 =
    t.searchesLeft = 3
    0)
  host.addFunction("navBlock", 5, proc(a: openArray[int64]): int64 =
    t.activate()
    let i = checked(a[0], 0, MaxBlocks-1)
    let p = endpoint(a[1], a[2], a[3])
    let box = Blocker(pos: p.pos, layer: p.layer, half: checked(a[4], 0, 8000))
    if i >= t.blocks.len: t.blocks.setLen(i+1)
    if box != t.blocks[i]:
      t.blocks[i] = box
      inc t.revision
    0)
  host.addFunction("navPlace", 6, proc(a: openArray[int64]): int64 =
    t.activate()
    let i = checked(a[0], 0, MaxAgents-1)
    if i >= t.agents.len: t.agents.setLen(i+1)
    let radius = checked(a[4], 0, 2000)
    let pos = position(a[1], a[2])
    if t.agents[i].radius != radius or t.agents[i].at.pos != pos or
        (a[3] >= 0 and a[3] != t.agents[i].at.layer):
      t.agents[i] = Agent(at: endpoint(a[1], a[2], a[3]), radius: radius, revision: -1)
    t.agents[i].moving = a[5] != 0
    0)
  host.addFunction("navMove", 5, proc(a: openArray[int64]): int64 =
    t.activate()
    t.advance(agentId(a[0]), endpoint(a[1], a[2], a[3]), checked(a[4], 1, 2000), charge).int64,
    workUnits = 2048)
  host.addQuery("navPosition", 2, proc(a: openArray[int64]): int64 =
    let p = t.agents[agentId(a[0])].at
    case checked(a[1], 0, 2)
    of 0: p.pos.x
    of 1: p.pos.z
    else: p.layer)
