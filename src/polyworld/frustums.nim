import
  gltf, vmath

proc emptyBounds*(): AABounds =
  ## Creates an empty box for accumulating geometry bounds.
  AABounds(min: vec3(float32.high), max: vec3(-float32.high))

proc extend*(bounds: var AABounds, point: Vec3) =
  ## Includes a point in an axis-aligned box.
  bounds.min = min(bounds.min, point)
  bounds.max = max(bounds.max, point)

proc extend*(bounds: var AABounds, other: AABounds) =
  ## Includes a nonempty box in another box.
  if other.min.x <= other.max.x:
    bounds.extend(other.min)
    bounds.extend(other.max)

proc corner(bounds: AABounds, index: int): Vec3 =
  ## Selects one of a box's eight corners.
  vec3(
    if (index and 1) == 0: bounds.min.x else: bounds.max.x,
    if (index and 2) == 0: bounds.min.y else: bounds.max.y,
    if (index and 4) == 0: bounds.min.z else: bounds.max.z
  )

proc transformed*(bounds: AABounds, transform: Mat4): AABounds =
  ## Each output coordinate is a sum of three independent intervals.
  ## Keep the same addition order as Mat4 * Vec3 at the extreme corners.
  if bounds.min.x > bounds.max.x:
    return emptyBounds()
  for axis in 0 ..< 3:
    let
      x0 = transform[0, axis] * bounds.min.x
      x1 = transform[0, axis] * bounds.max.x
      y0 = transform[1, axis] * bounds.min.y
      y1 = transform[1, axis] * bounds.max.y
      z0 = transform[2, axis] * bounds.min.z
      z1 = transform[2, axis] * bounds.max.z
    result.min[axis] = min(x0, x1) + min(y0, y1) + min(z0, z1) + transform[3, axis]
    result.max[axis] = max(x0, x1) + max(y0, y1) + max(z0, z1) + transform[3, axis]

proc inFrustum*(bounds: AABounds, viewProjection: Mat4): bool =
  ## Rejects a box only when all corners lie outside one clip plane.
  if bounds.min.x > bounds.max.x:
    return false
  var outside = 63
  for i in 0 ..< 8:
    let point = viewProjection * vec4(bounds.corner(i), 1)
    var planes = 0
    if point.x < -point.w:
      planes = planes or 1
    if point.x > point.w:
      planes = planes or 2
    if point.y < -point.w:
      planes = planes or 4
    if point.y > point.w:
      planes = planes or 8
    if point.z < -point.w:
      planes = planes or 16
    if point.z > point.w:
      planes = planes or 32
    outside = outside and planes
    if outside == 0:
      return true
  false
