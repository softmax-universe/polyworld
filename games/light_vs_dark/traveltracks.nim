## Ground traces from actual unit travel, independent of selection and orders.
import std/[deques, tables]
import chroma, vmath
import polyworld/[pathing, shapes]
import assets, content, orderfeedback

const
  TrackLifetimeTicks* = 7 * TickRate
  MaximumMarks = 6144
  WheelStampSpacing = 0.22'f
  TrackLift = 0.025'f

type
  TravelMark* = object
    position*, forward*: Vec2
    kind: UnitKind
    left: bool
    placedAt*: float32
    quads: seq[array[4, Vec3]]

  TrackCursor = object
    remaining: float32
    left: bool

  TravelTracks* = object
    cursors: Table[int32, TrackCursor]
    marks: Deque[TravelMark]

proc clear*(tracks: var TravelTracks) =
  tracks.cursors.clear()
  tracks.marks.clear()

proc forget*(tracks: var TravelTracks, id: int32) =
  tracks.cursors.del(id)

proc expire*(tracks: var TravelTracks, tick: int32) =
  # Leave one extra tick for interpolation between the last two snapshots.
  while tracks.marks.len > 0 and
      tracks.marks.peekFirst.placedAt <= (tick - TrackLifetimeTicks - 1).float32:
    discard tracks.marks.popFirst()

proc recordTravel*(tracks: var TravelTracks, id: int32, kind: UnitKind,
    first, last: Vec2, stride: float32, tick: int32) =
  let
    delta = last - first
    distance = length(delta)
  if distance > 1'f:
    # Mine exits, obstacle recovery and replay jumps don't leave a trail.
    tracks.forget(id)
    return
  if distance < 0.001'f:
    return
  let
    spacing = case kind
      of CatapultUnit: WheelStampSpacing
      of KnightUnit: 0.36'f
      else: clamp(stride * 0.5'f, 0.24'f, 0.48'f)
    forward = delta / distance
  var cursor = tracks.cursors.getOrDefault(id, TrackCursor(remaining: spacing * 0.5'f))
  while cursor.remaining <= distance:
    let fraction = cursor.remaining / distance
    if tracks.marks.len >= MaximumMarks:
      discard tracks.marks.popFirst()
    tracks.marks.addLast TravelMark(position: first + delta * fraction,
      forward: forward, kind: kind, left: cursor.left,
      placedAt: (tick - 1).float32 + fraction)
    cursor.left = not cursor.left
    cursor.remaining += spacing
  cursor.remaining -= distance
  tracks.cursors[id] = cursor

iterator marks*(tracks: var TravelTracks): var TravelMark =
  for mark in tracks.marks.mitems:
    yield mark

proc trackGround(point: Vec2): Vec3 =
  vec3(point.x, surfaceHeight(point.x, point.y) + TrackLift, point.y)

proc addHoof(mark: var TravelMark, center, forward: Vec2) =
  let across = vec2(-forward.y, forward.x)
  # A horseshoe impression with an open heel.
  const ToeArc = [
    (-0.046'f, -0.048'f), (-0.054'f, 0.010'f), (-0.036'f, 0.056'f),
    (0'f, 0.067'f), (0.036'f, 0.056'f), (0.054'f, 0.010'f),
    (0.046'f, -0.048'f)]
  template point(index: int, scale: float32): Vec3 =
    trackGround(center + across * (ToeArc[index][0] * scale) +
      forward * (ToeArc[index][1] * scale))
  var
    outer = point(0, 1)
    inner = point(0, 0.60'f)
  for i in 1 .. ToeArc.high:
    let
      nextOuter = point(i, 1)
      nextInner = point(i, 0.60'f)
    mark.quads.add [outer, nextOuter, nextInner, inner]
    outer = nextOuter
    inner = nextInner

proc prepareMark(mark: var TravelMark) =
  ## The ground under a print is fixed until the map or replay is reset.
  let
    side = if mark.left: -1'f else: 1'f
    across = vec2(-mark.forward.y, mark.forward.x)
  case mark.kind
  of CatapultUnit:
    # The authored wheels sit 0.92 model units from the chassis centre.
    for sign in [-1'f, 1'f]:
      let center = mark.position - mark.forward * 0.29'f +
        across * (sign * SpecialUnitScale * 0.92'f)
      let
        halfLength = mark.forward * (WheelStampSpacing * 0.5'f)
        halfWidth = across * 0.045'f
      mark.quads.add [trackGround(center - halfLength - halfWidth),
        trackGround(center + halfLength - halfWidth),
        trackGround(center + halfLength + halfWidth),
        trackGround(center - halfLength + halfWidth)]
  of KnightUnit:
    mark.quads = newSeqOfCap[array[4, Vec3]](12)
    mark.addHoof(mark.position + mark.forward * 0.28'f + across * (side * 0.15'f),
      mark.forward)
    mark.addHoof(mark.position - mark.forward * 0.34'f - across * (side * 0.15'f),
      mark.forward)
  else:
    let center = mark.position + across * (side * 0.093'f)
    mark.quads.add footprintQuads(vec3(center.x, 0, center.y), mark.forward,
      mark.left, scale = 0.66'f, groundLift = TrackLift)

proc addTravelMark*(renderer: var ShapeRenderer, mark: var TravelMark, now: float32) =
  let age = now - mark.placedAt
  if age < 0 or age >= TrackLifetimeTicks.float32:
    return
  if mark.quads.len == 0:
    mark.prepareMark()
  let alpha = uint8(120'f * (1'f - age / TrackLifetimeTicks.float32))
  let color = rgbx(40, 27, 18, alpha)
  for quad in mark.quads:
    renderer.addQuad(quad[0], quad[1], quad[2], quad[3], color)
