## Breakline sports swimwear. Paint the fitted garment in bind space so the
## print and trim cross UV seams and follow the original body weights.
import std/math, atelier

const
  Navy = vec3(31, 46, 80)
  Coral = vec3(242, 62, 47)
  Turquoise = vec3(26, 199, 197)
  Petrol = vec3(7, 132, 147)
  Gold = vec3(255, 186, 57)
  Ivory = vec3(255, 244, 218)

func fade(d: float32): float32 =
  let t = clamp(d, 0'f, 1'f)
  t*t*(3-2*t)

func band(d, width: float32): float32 =
  fade((width + 0.001 - abs(d)) / 0.002)

func stripes(base: Vec3, d: float32): Vec3 =
  let c = mix(base, Ivory, band(d - 0.020, 0.015))
  mix(c, Turquoise, band(d + 0.020, 0.015))

proc swimPrint(p: Vec3, sand: bool, crest: Image): ColorRGBX =
  let
    x = p.x
    y = p.y
    ax = abs(x)
    front = fade((p.z + 0.047) / 0.074)
  var
    dye: Vec3
    edge: float32
    seam: float32
  if y > 1.105:
    let
      h = y - 1.165
      # Wide shoulder straps taper towards a central racerback.
      strap = 0.109 - ax -
        0.064 * (1-front) * sin(PI.float32 * fade((h - 0.035) / 0.186))
      side = 0.078 - h + p.z * (if p.z > 0: 0.32'f else: -0.04'f)
      bend = max(0'f, 0.042 - abs(strap-side))
      arm = min(0.164 - ax, max(strap,side) + bend*bend / (4*0.042))
      scoop = 0.146 + 0.112 * pow(ax / 0.093, 2.35'f)
      v = 0.078 + 1.4*ax
      neck = mix(0.192'f + 0.048*(ax/0.074)*(ax/0.074),
        (if sand: v else: scoop), front)
      binding = if sand: Gold else: Navy
      piping = min(arm, (neck-h) / (1 + 1.55*fade(ax/0.072)))
    edge = min(h, piping)
    if edge < -0.002: return
    seam = h - 0.031
    if sand:
      dye = mix(Petrol * 0.80, Petrol, fade((h - 0.014) / 0.120))
    else:
      let angle = if p.z > 0: x+0.021
                  else: -x+0.116 - 0.52*max(0'f,0.083+p.z)
      dye = stripes(Coral, h - angle*0.91)
    dye = mix(binding, dye, fade((piping - (if sand: 0.009'f else: 0.006'f)) / 0.002))
    dye = mix(binding, dye, fade(seam / 0.002 + 0.5))
    if front > 0.99:
      let
        emblemX = if sand: 0.072'f else: -0.070'f
        emblem = vec2(x-emblemX, 1.266-y) / vec2(0.030, 0.027)
      if length(emblem) < 1:
        let pixel = crest[int((emblem.x+1)*63.5), int((emblem.y+1)*63.5)]
        dye = vec3(pixel.r.float32,pixel.g.float32,pixel.b.float32)
  else:
    let
      hip = clamp(ax/0.184, 0'f, 1'f)
      top = 1.036 + 0.023*hip*hip
      leg = 0.868 + 0.101*pow(hip,0.87'f) -
        (1-front) * (0.006 + 0.026*sin(PI.float32*hip))
    edge = min(top-y, y-leg)
    if edge < -0.002: return
    seam = top - y - 0.031
    if sand:
      dye = mix(Gold, Petrol, fade(seam/0.002 + 0.5))
    else:
      # Keep both lines on the wearer's left, changing direction at the side.
      let
        side = fade((x-0.062) / 0.062)
        d = if p.z > 0: 0.089 + 0.68*(y-0.94) - x - side*0.40*max(0'f,0.096-p.z)
            else: x-0.094 + 0.68*(y-0.94) + side*0.48*max(0'f,0.090+p.z)
      dye = stripes(Navy, d*1.33)
      dye = mix(Coral, dye, fade(seam/0.002 + 0.5))
      dye = mix(Navy, dye, fade((y-leg-0.004)/0.002))
  let
    shade = 1 - 0.20 * band(edge-0.002,0.0016) +
      0.07*band(edge-0.005,0.0013) - 0.16*band(seam,0.0015) +
      0.05*band(seam+0.004,0.0012)
    alpha = fade(0.5 + edge / 0.002)
    c = clamp(dye*shade, vec3(0),vec3(255))*alpha
  rgbx(uint8(c.x),uint8(c.y),uint8(c.z),uint8(255*alpha))

proc swimAtlas*(body: Node, sand: bool): Image =
  ## Separate transparent layer. Rasterize each body chart at texel centers.
  let
    tex = body.mesh.primitives[0].material.baseColor
    w = tex.width
    h = tex.height
    crest = badgeImage()
    frame = body.skin.joints[0].mat * body.skin.inverseBindMatrices[0]
  result = newImage(w,h)
  var covered = newSeq[bool](w*h)
  for mesh in body.mesh.primitives:
    template idx(i: int): int =
      (if mesh.indices16.len > 0: int(mesh.indices16[i]) else: int(mesh.indices32[i]))
    template uv(i: int): Vec2 =
      mesh.uvs[i] * vec2(w.float32, h.float32) - vec2(0.5)
    for i in countup(0, mesh.indices16.len + mesh.indices32.len - 3, 3):
      let
        a = idx(i)
        b = idx(i+1)
        c = idx(i+2)
        p = frame*mesh.points[a]
        q = frame*mesh.points[b]
        r = frame*mesh.points[c]
      if max(p.y,max(q.y,r.y)) < 0.8 or min(p.y,min(q.y,r.y)) > 1.43: continue
      let
        base = uv(a)
        ab = uv(b)-base
        ac = uv(c)-base
        low = min(base,min(uv(b),uv(c)))
        high = max(base,max(uv(b),uv(c)))
        det = ab.x*ac.y - ab.y*ac.x
      if abs(det) < 1e-8: continue
      for y in max(0, int(ceil(low.y)))..min(h-1, int(high.y)):
        for x in max(0, int(ceil(low.x)))..min(w-1, int(high.x)):
          let
            v = vec2(x.float32,y.float32) - base
            s = (v.x*ac.y - v.y*ac.x) / det
            t = (ab.x*v.y - ab.y*v.x) / det
          if s >= -1e-5 and t >= -1e-5 and s+t <= 1.00001:
            let j = y*w+x
            covered[j] = true
            result.data[j] = swimPrint(p + s*(q-p) + t*(r-p), sand, crest)
  # Extend each island into unused pixels so filtering doesn't show seams.
  var border: seq[int]
  for i in w+1..<covered.len-w-1:
    if result.data[i].a != 0 and not (
        covered[i-1] and covered[i+1] and covered[i-w] and covered[i+w]):
      border.add i
  for pass in 0..<8:
    var next: seq[int]
    for i in border:
      for j in [i-1,i+1,i-w,i+w]:
        if j >= 0 and j < covered.len and not covered[j]:
          covered[j] = true
          result.data[j] = result.data[i]
          next.add j
    border = move(next)

proc strap(g: Garment, m: Primitive, center, axis, across: Vec3,
           depth, span, thickness: float32, skin: Binding) =
  ## Bevelled outer band, edge rolls and returns into the limb.
  let normal = normalize(cross(axis, across))
  let inner = min(length(across), depth)
  const steps = 28
  for k in 0..7:
    let
      inset = [thickness, 0.0015'f, 0'f, 0'f, 0.0015'f, thickness,
        thickness, thickness][k]
      offset = [-span, -span, -span+0.0015'f, span-0.0015'f, span,
        span, span, -span][k]
      tilt = [-1'f, -0.75'f, 0'f, 0'f, 0.75'f, 1'f, 0'f, 0'f][k]
    for i in 0..<steps:
      let
        a = i.float32*TAU.float32/steps
        spoke = across*cos(a) + normal*depth*sin(a)
        p = center + axis * offset + spoke * (1-inset/inner)
        n = normalize(axis*tilt + normalize(spoke)*
          (if k >= 6: -1'f else: 1-abs(tilt)))
        v = g.vert(m,p,n,skin)
      if k > 0 and k != 6:
        let prev = if i>0: v-1 else: v+steps-1
        m.quad(prev-steps,v-steps,v,prev)

proc hardware(root: Node) =
  let
    g = garment(root,"Tide watch and leash")
    rubber = g.fabric("162944")
    enamel = g.fabric("15CBC9")
    lcd = g.fabric("091329")
    wrist = g.rigid("L_LowerArm")
    ankle = g.rigid("L_LowerLeg")
    ax = vec3(1,0,0)
    up = vec3(0,1,0)
    caseMid = vec3(0.542,1.366,0.010)
  g.strap(rubber, vec3(0.542,1.344,0.010),ax, up*0.022, 0.028,0.013,0.009,wrist)
  g.oval(enamel, caseMid, vec3(0.027,0.008,0.027), wrist, 24,8)
  g.oval(lcd, caseMid + up*0.004, vec3(0.023,0.006,0.023), wrist,24,8)
  g.tube(enamel, [caseMid+vec3(-0.011,0.010,0), caseMid+vec3(0,0.010,0),
    caseMid+vec3(0.008,0.010,0.012)], 0.0015, wrist)
  let cuff = vec3(0.052,0.148,-0.034)
  g.strap(rubber, cuff, up, ax*0.032,0.041,0.021,0.014,ankle)
  g.oval(enamel, cuff+ax*0.030, vec3(0.008,0.022,0.021), ankle, 20,8)
  g.oval(rubber, cuff+ax*0.036, vec3(0.007,0.018,0.016), ankle, 20,8)
  var loop: seq[Vec3]
  for i in 0..24:
    let t = i.float32*PI.float32/24
    loop.add cuff + vec3(0.034+0.067*sin(t), -0.075*sin(t)*sin(t),
      -0.028*sin(t)+0.011*cos(t))
  g.tube(enamel, loop, 0.004, ankle)

proc dressSwim*(root: Node, sand: bool) =
  var body: Node
  for node in root.walkNodes:
    if node.name == "Body": body = node
  let tex = body.mesh.primitives[0].material.baseColor.copy()
  tex.draw(swimAtlas(body, sand))
  for mesh in body.mesh.primitives:
    mesh.material.baseColor = tex
    mesh.material.baseColorName = if sand: "dune-swim.png" else: "reef-swim.png"
    mesh.material.markMaterialDirty()
  if not sand: hardware(root)
