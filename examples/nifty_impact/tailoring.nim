## Fit the two existing wardrobe shells as a single soccer kit in bind space.
## All measurements are in metres, before the actor's height scale is applied.
import gltf, vmath

const
  Hem* = 0.960'f
  Centre = vec2(0.0002555, -0.030)
  HipLock* = Hem + 0.018'f

func blend(y, lo, hi: float32): float32 =
  let t = clamp((y-lo)/(hi-lo), 0'f, 1'f)
  t*t*(3-2*t)

func waistRadii(weight: float32): Vec2 =
  ## Follow the anime fitter's waist and hip width sliders for this roster.
  vec2(0.138 + 0.045*weight, 0.109 + 0.045*weight)

func jerseyUV*(p: Vec3, back: bool): Vec2 =
  # Only mirror the print. Both sleeves wrap in bands perpendicular to the
  # arm in bind pose, independent of which half of the shirt owns a triangle.
  let
    sleeve = blend(p.y, 1.135, 1.223)
    x = p.x - Centre.x
    across = clamp(x, -0.122'f, 0.122'f)
    u = across + (x - across)*sleeve
    v = 16 + (1.35'f-p.y)*1000
    # Keep the rear number large. Stretch the mapping above the waist to
    # keep the front print clear of the fold when a player leans forward.
    frontV = v + 36*blend(v,143,215)*(1-blend(v,275,385))
  vec2(256 + (if back: u else: -u)*870, if back: max(156'f, v) else: frontV)

func shortsUV*(p: Vec3): Vec2 =
  # Fold the panel around the *outside* of the leg. A straight projection
  # of abs(x) changes stripe width with the shape of the leg and hip.
  let
    waist = blend(p.y, 0.79, Hem)
    depth = abs(p.z + 0.014'f + waist*0.016'f)
    inside = max(0'f, 0.115'f - waist*0.025'f - abs(p.x - Centre.x))
  vec2(max(620'f, 746 - depth*1430 - inside*1400), 399 - (p.y-0.647'f)*980)

proc pinToHip(shell: Primitive, i: int, hips: uint16, amount: float32) =
  # Keep all original spine and chest influences as they take over the
  # twist. If four other joints are present, merge the weakest into hips.
  var slot = 0
  for k in 0..3:
    if shell.jointIds[i][k] == hips:
      slot = k
      break
    if shell.jointWeights[i][k] < shell.jointWeights[i][slot]: slot = k
  shell.jointIds[i][slot] = hips
  shell.jointWeights[i] *= 1-amount
  shell.jointWeights[i][slot] += amount

proc fitWaist*(shell: Primitive, skin: Skin, jersey: bool, weight: float32) =
  # Give the hem and the waistband the same pivot. The upper part of the
  # shorts sits inside the shirt, even in the inverted volley animation.
  func jointId(name: string): uint16 =
    for id, joint in skin.joints:
      if joint.name == name: return id.uint16
    raise newException(ValueError, "Missing kit joint " & name)
  let
    hips = jointId("J_Bip_C_Hips")
    left = jointId("J_Bip_L_UpperLeg")
    right = jointId("J_Bip_R_UpperLeg")
    radii = waistRadii(weight)
  for i, p in shell.points.mpairs:
    if not jersey:
      # Nearest-skin binding jumps from thigh to pelvis at the inseam,
      # turning triangles inside out when one knee rises. Crossfade the
      # legs at the shared seam, leaving the two hems independent.
      let
        leg = 1 - blend(p.y, 0.695, 0.938)
        span = 0.004'f + 0.022'f * blend(p.y, 0.725, 0.847)
        side = blend(p.x-Centre.x, -span, span)
      shell.jointIds[i] = [hips, left, right, 0]
      shell.jointWeights[i] = vec4(1-leg, leg*(1-side), leg*side, 0)
    let influence = if jersey: 1 - blend(p.y, HipLock, 1.053)
                    else: blend(p.y, 0.855, Hem-0.022)
    if influence == 0: continue
    if not jersey and p.y > Hem-0.022:
      # Fold down the concealed elastic. Keep the entire overlap below
      # the first row of the jersey that rotates with the spine.
      p.y = Hem-0.022 + (p.y-(Hem-0.022))*0.43
    let
      ray = normalize((vec2(p.x,p.z) - Centre)/radii)
      depth = p.y - Hem
      scale = if jersey: 1 - depth*1.55
              else: 0.900'f - depth*2.1
      contour = Centre + ray*radii*scale
      n = normalize(vec3(ray.x/radii.x, (if jersey: 1.55'f else: 2.1'f), ray.y/radii.y))
    p.x += (contour.x-p.x)*influence
    p.z += (contour.y-p.z)*influence
    shell.normals[i] = normalize(shell.normals[i]*(1-influence) + n*influence)
    if jersey: shell.pinToHip(i, hips, influence)
