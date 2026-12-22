## Carry window positions back through a HUD mesh. The renderer draws the
## same triangles, so the pointer and the picture always agree.
import std/math
import vmath
import niftymaterials

const Bins = 24

type HudMap* = ref object
  geometry: BufferGeometry
  bins: array[Bins*Bins, seq[int32]]  # First corner of each triangle.

proc corner(geo: BufferGeometry, i: int): MeshVertex =
  geo.vertices[if geo.indices.len == 0: i else: geo.indices[i].int]

proc bin(v: float32): int =
  clamp(floor((v+1)*0.5'f*Bins).int, 0, Bins-1)

proc newHudMap*(geometry: BufferGeometry): HudMap =
  ## Positions are clip space, from (-1,-1) at the bottom left of the window.
  result = HudMap(geometry: geometry)
  let count = if geometry.indices.len == 0: geometry.vertices.len else: geometry.indices.len
  for i in countup(0, count-3, 3):
    let
      a = geometry.corner(i).position.xy
      b = geometry.corner(i+1).position.xy
      c = geometry.corner(i+2).position.xy
      lo = min(a, min(b, c))
      hi = max(a, max(b, c))
    if hi.x < -1 or hi.y < -1 or lo.x > 1 or lo.y > 1: continue
    for y in lo.y.bin .. hi.y.bin:
      for x in lo.x.bin .. hi.x.bin:
        result.bins[y*Bins+x].add i.int32

proc matches*(map: HudMap, geometry: BufferGeometry): bool =
  map != nil and map.geometry == geometry

proc hudAt*(map: HudMap, clip: Vec2): tuple[hit: bool, uv: Vec2] =
  ## Find the HUD texture coordinate shown at a clip-space position. Later
  ## triangles draw on top, so search from the end.
  if clip.x < -1 or clip.x > 1 or clip.y < -1 or clip.y > 1: return
  let list = addr map.bins[clip.y.bin*Bins+clip.x.bin]
  for k in countdown(list[].high, 0):
    let
      i = list[][k].int
      a = map.geometry.corner(i)
      b = map.geometry.corner(i+1)
      c = map.geometry.corner(i+2)
      u = b.position.xy-a.position.xy
      v = c.position.xy-a.position.xy
      p = clip-a.position.xy
      area = u.x*v.y-u.y*v.x
    if abs(area) < 1e-12: continue
    let
      s = (p.x*v.y-p.y*v.x)/area
      t = (u.x*p.y-u.y*p.x)/area
    if s >= -1e-5 and t >= -1e-5 and s+t <= 1.00001:
      return (true, a.uv+(b.uv-a.uv)*s+(c.uv-a.uv)*t)

proc toHud*(map: HudMap, position, size: Vec2): tuple[hit: bool, position: Vec2] =
  ## Map a top-left window position to the HUD position drawn there.
  if map == nil: return (true, position)
  let found = map.hudAt(vec2(position.x/size.x*2-1, 1-position.y/size.y*2))
  (found.hit, vec2(found.uv.x*size.x, (1-found.uv.y)*size.y))
