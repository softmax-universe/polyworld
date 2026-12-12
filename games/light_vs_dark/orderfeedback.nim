## Game-owned order colors; never change the shared games' gold click effect.
import chroma, vmath
import polyworld/[clickmarks, fxmeshes, pathing, shapes]

proc orderFeedbackColor*(attack: bool): ColorRGBX =
  ## Same semantic tint for the curve, its destination slots and committed marks.
  if attack: rgbx(255, 72, 65, 210)
  else: rgbx(80, 245, 145, 210)

proc orderMarkSettings*(attack: bool): FxSettings =
  result = clickMarkSettings()
  result.radius *= 0.5'f32
  result.height *= 0.5'f32
  let color = orderFeedbackColor(attack)
  let tint = vec3(color.r.float32, color.g.float32, color.b.float32) / 255'f32
  result.startColor = vec4(tint, 0.95)
  result.endColor = vec4(tint * 0.85'f32, 0)
  result.edgeColor = vec4(tint, 1)

proc footprintQuads*(at: Vec3, forward: Vec2, left: bool,
    scale = 1'f, groundLift = 0'f): array[3, array[4, Vec3]] =
  ## A boot's broad toe and separate heel, mirrored for the other foot.
  let across = vec2(-forward.y, forward.x) * (if left: -1'f else: 1'f)
  template point(lateral, ahead: float32): Vec3 =
    block:
      let
        offset = (across * lateral + forward * ahead) * scale
        x = at.x + offset.x
        z = at.z + offset.y
        y = if groundLift > 0: surfaceHeight(x, z) + groundLift else: at.y
      vec3(x, y, z)
  let
    a = point(-0.062, -0.04)
    b = point(0.060, -0.04)
    c = point(0.094, 0.077)
    d = point(0.063, 0.157)
    e = point(-0.040, 0.172)
    f = point(-0.081, 0.103)
  result[0] = [a, b, c, d]
  result[1] = [a, d, e, f]
  result[2] = [point(-0.049, -0.083), point(0.053, -0.083),
    point(0.045, -0.166), point(-0.035, -0.173)]

proc addOrderFootprint*(renderer: var ShapeRenderer, at: Vec3, forward: Vec2,
    left: bool, color: ColorRGBX, scale = 1'f, groundLift = 0'f) =
  for quad in footprintQuads(at, forward, left, scale, groundLift):
    renderer.addQuad(quad[0], quad[1], quad[2], quad[3], color)
