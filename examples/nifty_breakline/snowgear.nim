## Winter race suit, fitted in millimetres in the sample G bind pose.
import std/math
import atelier

type
  Section = tuple[y, rx, rz, x, z: int]
  Weights = proc(p: Vec3): Binding

const
  Tau = PI.float32 * 2
  Orange = "FA4626"
  Shade = "C22B1C"
  Shell = "202D51"
  Dark = "12203A"
  Trim = "F9EACE"
  Sun = "FFAD15"
  Ice = "22D6D1"

func smooth(x, a, b: float32): float32 =
  let u = clamp((x-a)/(b-a), 0'f, 1'f)
  u*u*(3-2*u)

proc plain(w: Binding): Weights =
  result = proc(p: Vec3): Binding = w

proc loft(g: Garment, m: Primitive, sections: openArray[Section], weights: Weights,
          n = 24, arm = 0, folds = 0'f, boxy = 1'f,
          warp: proc(p: Vec3, a: float32): Vec3 = nil) =
  # Rows run from the lower hem to the collar, or shoulder to wrist.
  # Duplicate the texture seam, but share its two tangent samples.
  let base = m.points.len
  var lo = sections[0].y
  var hi = lo
  for row in sections:
    lo = min(lo, row.y)
    hi = max(hi, row.y)
  var rows = newSeq[seq[Vec3]](sections.len)
  for j,r in sections:
    rows[j] = newSeq[Vec3](n)
    for i in 0..<n:
      let a = Tau*(i.float32/n.float32 - 0.25'f)
      let x = sin(a)
      let z = cos(a)
      let y = r.y.float32
      let f = if arm != 0: smooth(y,293,321)*(1-smooth(y,490,530)) else: 1'f
      let pinch = f * folds * sin(a*3 + y*0.018) * sin(y*0.092 + cos(a)*2)
      var p = vec3(r.x.float32 + copySign(pow(abs(x), boxy), x) * (r.rx.float32 + pinch),
                   y, r.z.float32 + copySign(pow(abs(z), boxy), z) * (r.rz.float32 + pinch))
      if warp != nil: p = warp(p, a)
      if arm != 0: p = vec3(p.y * arm.float32, 1345 - p.x*arm.float32, p.z)
      rows[j][i] = p
  for j,r in sections:
    for i in 0..n:
      let p = rows[j][i mod n]
      let tangent = rows[j][(i+1) mod n]-rows[j][(i+n-1) mod n]
      let across = rows[min(rows.high,j+1)][i mod n]-rows[max(0,j-1)][i mod n]
      let normal = normalize(cross(tangent, across))
      let uv = vec2(i.float32/n.float32, clamp((hi-r.y).float32/(hi-lo).float32, 0.005'f, 0.995'f))
      g.vert(m,p*0.001,normal,weights(p),uv)
      if i>0 and j>0:
        let k = base+j*(n+1)+i
        m.quad(k-n-2,k-n-1,k,k-1)

proc coatPrint(): Image =
  # Unwrap the entire jacket around a vertical axis, with one side seam.
  let
    red = parseHex(Orange).rgbx
    crimson = parseHex(Shade).rgbx
    cream = parseHex(Trim).rgbx
    teal = parseHex(Ice).rgbx
    ink = parseHex(Dark).rgbx
    emblem = badgeImage()
  result = newImage(1024,512)
  for u in 0..<1024:
    let a = (u.float32 / 1024 - 0.25) * Tau
    let x = sin(a) * 158
    let front = cos(a) > 0
    let side = abs(x)
    let r = if front: 32'f else: 55'f
    let px = if front: x - 73 else: x
    for v in 0..<512:
      let y = 1405 - v.float32 * 515 / 512
      let diagonal = y - (if front: x else: -x) * 0.85
      var c = red
      if side > 126 and y < 1210: c = crimson
      if y > 1405 - side*0.90: c = cream
      if side < 142 and (not front or x>0):
        if diagonal in 1000'f..1031'f: c = teal
        if diagonal in 1040'f..1071'f: c = cream
      if y<919: c = crimson
      if y<915: c = red
      if front:
        let line = abs(side - 119 + (y-954)*0.29)
        if line<13 and y in 956'f..1068'f: c = crimson
        if line<9 and y in 957'f..1067'f: c = ink
        if line<6 and y in 962'f..1065'f: c = teal
        if side<12: c = crimson
        if side<7: c = ink
      let py = (if front: 1262'f else: 1219'f) - y
      if px*px+py*py < r*r:
        let sx = clamp(int((px/r+1)*0.5*emblem.width.float32),0,emblem.width-1)
        let sy = clamp(int((py/r+1)*0.5*emblem.height.float32),0,emblem.height-1)
        c = emblem[sx,sy]
        if c.a<128 or px*px+py*py > (r-2)*(r-2): c=cream
      result[u,v] = c

proc coat(g: Garment) =
  let
    red = g.fabric(Orange)
    collar = g.fabric(Shade)
    ink = g.fabric(Dark)
    teal = g.fabric(Ice)
    chest = g.rigid("C_UpperChest")
  let leftThigh = g.rigid("L_UpperLeg").ids[0]
  proc spine(p: Vec3): Binding =
    if p.y < 977:
      # Let the front hem follow both thighs through a compressed turn.
      let lift = smooth(p.z,-8,132) * (1-smooth(p.y,896,977)) * 0.42
      let left = lift * smooth(p.x,-72,72)
      var hem = g.blend("C_Hips", "R_UpperLeg", lift)
      hem.ids[2] = leftThigh
      hem.weights.y -= left
      hem.weights.z = left
      return hem
    if p.y < 1040: return g.blend("C_Hips","C_Spine",smooth(p.y,977,1040))
    if p.y < 1190: return g.blend("C_Spine","C_Chest",smooth(p.y,1040,1190))
    g.blend("C_Chest","C_UpperChest",smooth(p.y,1190,1280))
  g.loft(g.fabric(coatPrint(),"Sunrise anorak"), [
    (901,142,97,0,0),(890,186,146,0,2),(894,190,150,0,2),
    (918,187,148,0,2),(924,181,144,0,2),(948,183,145,0,3),
    (991,174,140,0,6),(1050,159,129,0,10),(1090,154,121,0,12),
    (1120,156,118,0,15),(1180,160,130,0,23),(1230,165,139,0,28),
    (1255,165,139,0,29),(1300,167,129,0,20),(1330,170,118,0,11),
    (1365,164,108,0,4),(1386,145,93,0,0),(1405,87,85,0,-2)],
    spine, n=48, folds=3)
  # Folded hood with a standing collar and a lined return at the neck.
  g.loft(collar,[(1272,40,14,0,-114),(1290,97,41,0,-125),
    (1331,146,50,0,-128),(1383,159,52,0,-116),
    (1414,129,42,0,-101),(1417,52,22,0,-90)], plain(chest), n=32)
  g.loft(red,[(1273,10,10,0,-116),(1277,67,22,0,-132),(1292,108,25,0,-148),
    (1320,141,31,0,-154),(1342,154,33,0,-148),
    (1352,152,29,0,-148),(1370,152,32,0,-147),(1380,141,29,0,-139),
    (1377,109,19,0,-112)], plain(chest), n=32)
  g.loft(red,[(1350,110,87,0,-2),(1366,134,119,0,-7),
    (1382,137,120,0,-8),(1390,131,116,0,-10),
    (1419,131,125,0,-12),(1438,132,128,0,-12),(1442,126,119,0,-12),
    (1437,119,109,0,-12)],plain(chest), n=40)
  g.loft(collar,[(1440,122,112,0,-12),(1416,93,101,0,-12),
    (1400,59,78,0,-12),(1394,25,31,0,-12)],plain(chest), n=32)
  for s in [-1'f,1'f]:
    let x = s*0.064
    g.oval(ink,vec3(x,1.407,0.098),vec3(0.011,0.011,0.007),chest,12,6)
    g.tube(teal,[vec3(x,1.407,0.10),vec3(x,1.388,0.113),
      vec3(x*1.06,1.337,0.131),vec3(x*1.09,1.326,0.139)],0.004,chest)
    g.oval(ink,vec3(x*1.09,1.326,0.139),vec3(0.005,0.012,0.005),chest,10,5)
  g.tube(ink,[vec3(0,1.34,0.126),vec3(0,1.368,0.114),
    vec3(0,1.39,0.109),vec3(0,1.44,0.116)],0.006,chest)
  g.oval(teal,vec3(0,1.4,0.12),vec3(0.008,0.021,0.005),chest,10,6)

proc sleeve(g: Garment, s: int, side: string) =
  let
    cream = g.fabric(Trim)
    yellow = g.fabric(Sun)
    red = g.fabric(Orange)
    ink = g.fabric(Dark)
    navy = g.fabric(Shell)
    teal = g.fabric(Ice)
    upper = side & "_UpperArm"
    lower = side & "_LowerArm"
    hand = g.rigid(side & "_Hand")
    sign = s.float32
  proc swing(p:Vec3):Binding =
    let x = abs(p.x)
    if x<204: return g.blend("C_UpperChest",upper,smooth(x,87,187))
    g.blend(upper,lower,smooth(x,297,402))
  proc cut(p: Vec3, a: float32): Vec3 =
    result = p
    result.y += sign*p.x*0.44*smooth(p.y,140,209)*(1-smooth(p.y,282,359))
  g.loft(cream,[(67,54,58,0,0),(113,72,75,0,0),(145,73,80,0,0),
    (176,70,79,0,0),(223,71,75,0,0)], swing, arm=s, warp=cut)
  g.loft(yellow,[(223,71,75,0,0),(258,69,73,0,0),(292,67,71,0,0)],
    swing, arm=s,warp=cut)
  g.loft(red,[(292,67,71,0,0),(319,68,69,0,0),(341,62,65,0,0),
    (353,64,68,0,2),(364,64,68,0,2),(385,58,61,0,5),
    (411,65,66,0,7),(425,56,60,0,8),(454,60,67,0,9),
    (482,55,60,0,10),(502,59,58,0,11),(516,56,56,0,11),
    (529,46,47,0,12),(539,48,50,0,12),(578,46,47,0,13),(579,30,31,0,13)],
    swing, arm=s, folds=5,warp=cut)
  g.loft(ink,[(540,49,51,0,12),(543,50,51,0,12),
    (564,49,50,0,12),(566,47,47,0,12)],swing,arm=s)
  g.oval(red,vec3(sign*0.553,1.345,0.062),vec3(0.018,0.022,0.004),g.rigid(lower),12,6)
  g.loft(navy,[(552,33,38,0,13),(580,34,42,0,14),(600,32,42,0,16),
    (653,34,53,0,18),(690,32,51,3*s,22),(720,26,43,9*s,25),
    (738,17,31,16*s,27),(744,1,1,19*s,27)],plain(hand),arm=s)
  g.oval(navy,vec3(sign*0.628,1.32,0.077),vec3(0.054,0.023,0.024),hand,16,9,rotateY(-sign*0.39'f))
  g.loft(ink,[(576,36,42,0,14),(581,38,45,0,14),(589,36,43,0,14)],plain(hand),arm=s)
  proc slash(p: Vec3, a:float32):Vec3 =
    result = p
    result.y += p.z*0.35
  g.loft(teal,[(617,38,52,0,17),(625,38,53,0,17)],plain(hand),arm=s,warp=slash)
  g.loft(yellow,[(627,38,53,0,17),(632,38,53,0,17)],plain(hand),arm=s,warp=slash)

proc pantPrint(): Image =
  let
    blue = parseHex(Shell).rgbx
    seam = parseHex(Dark).rgbx
    cream = parseHex(Trim).rgbx
    teal = parseHex(Ice).rgbx
  result = newImage(512,512)
  for i in 0..<512:
    let a = (i.float32/512 - 0.25)*Tau
    let x = sin(a)*95
    for j in 0..<512:
      let y = 959 - j.float32/512*754
      let diag = y - x*0.83
      var c = blue
      if abs(x)>87: c = seam
      if cos(a)>0.2 and abs(x)<89:
        if diag in 699'f..731'f: c = teal
        if diag in 744'f..774'f: c = cream
      result[i,j] = c

proc trousers(g: Garment, s:int, side:string) =
  let
    upper = side & "_UpperLeg"
    lower = side & "_LowerLeg"
    navy = g.fabric(Shell)
    ink = g.fabric(Dark)
    pocket = g.fabric("304166")
    knee = g.fabric("424A69")
    sign = s.float32
    foot = side & "_Foot"
    hip = g.rigid(upper)
  proc leg(p:Vec3):Binding =
    if p.y < 354:
      return g.blend(foot,lower,smooth(p.y,158,354))
    if p.y < 658:
      return g.blend(lower,upper,smooth(p.y,474,652))
    g.blend(upper,"C_Hips",smooth(p.y,795,945))
  proc tuck(p: Vec3, a: float32): Vec3 =
    # Leave room inside the hem on a full crouch, and between the legs.
    result = p
    let top = smooth(p.y,779,904)
    result.z = p.z*(1-top*0.19)
    result.x += sign*(1-top)*max(0'f, 7-p.x*sign)
    result.x *= 1-top*0.085
  let cloth = if s==1: g.fabric(pantPrint(),"Left stripe") else: navy
  g.loft(cloth,[(205,58,62,53*s,-29),(220,69,72,54*s,-31),
    (237,78,80,54*s,-32),(259,75,83,54*s,-33),
    (279,69,77,55*s,-34),(291,76,83,58*s,-35),
    (327,76,84,60*s,-36),(366,81,80,60*s,-34),
    (390,77,85,60*s,-33),(418,73,78,59*s,-30),
    (444,75,76,61*s,-25),(472,69,73,60*s,-23),
    (491,71,81,60*s,-16),(525,77,77,62*s,-13),
    (561,74,79,63*s,-7),(584,81,85,64*s,-5),
    (604,79,84,65*s,-3),(645,85,86,70*s,0),
    (691,87,96,76*s,1),(731,91,106,79*s,0),
    (783,95,115,83*s,-2),(821,98,123,85*s,-3),
    (875,94,120,84*s,0),(919,91,113,83*s,0),(959,74,99,79*s,0)],
    leg,folds=5,boxy=0.82,warp=tuck)
  g.loft(ink,[(155,51,56,63*s,-28),(168,53,60,63*s,-28),
    (214,57,62,62*s,-29),(226,55,62,62*s,-29)],leg,boxy=0.84)
  # Articulated kneecap and a raised cargo pocket on the outside seam.
  g.loft(knee,[(472,35,14,65*s,40),(482,51,26,65*s,47),
    (531,55,31,66*s,50),(548,57,26,66*s,55),
    (552,57,31,66*s,56),(587,53,30,68*s,60),
    (595,42,23,68*s,60),(598,31,16,68*s,60)],leg,boxy=0.6)
  g.loft(ink,[(543,57,29,66*s,54),(548,57,29,66*s,55)],leg,boxy=0.6)
  g.loft(pocket,[(668,14,39,153*s,1),(674,19,48,156*s,1),
    (768,18,51,167*s,0),(781,14,48,164*s,0)],plain(hip),n=16,boxy=0.42)
  g.loft(ink,[(737,15,52,173*s,0),(743,17,56,173*s,0),
    (780,14,58,172*s,0),(787,11,52,169*s,0)],plain(hip),n=16,boxy=0.4)
  g.tube(g.fabric(Ice),[vec3(sign*0.182,0.753,0.049),
    vec3(sign*0.185,0.73,0.058),vec3(sign*0.182,0.708,0.056)],0.005,hip)

proc boot(g: Garment,s:int,side:string) =
  let
    leather = g.fabric(Trim)
    sole = g.fabric(Dark)
    yellow = g.fabric(Sun)
    navy = g.fabric(Shell)
    foot = g.rigid(side & "_Foot")
    rigidFoot = plain(foot)
    x = s.float32*0.062'f
  g.loft(sole,[(2,1,1,s*62,32),(0,54,123,s*62,32),(9,59,127,s*62,32),
    (29,59,128,s*62,32),(37,57,127,s*62,32)],rigidFoot,boxy=0.64)
  g.loft(leather,[(28,57,124,s*62,32),(50,57,123,s*62,32),
    (67,55,118,s*62,31),(79,54,109,s*62,26),(89,52,89,s*62,8),
    (111,52,66,s*62,-15),(145,54,64,s*62,-23),
    (175,57,70,s*62,-24),(183,53,62,s*62,-24),(184,37,46,s*62,-24)],
    rigidFoot,boxy=0.75)
  g.loft(navy,[(21,55,39,s*62,113),(33,58,45,s*62,119),
    (50,54,39,s*62,122),(57,43,29,s*62,120)],rigidFoot,boxy=0.65)
  g.loft(sole,[(31,57,49,s*62,-43),(84,53,51,s*62,-44),
    (106,54,42,s*62,-53),(132,51,31,s*62,-48)],rigidFoot,boxy=0.76)
  g.loft(navy,[(70,37,30,s*62,79),(88,40,30,s*62,64),
    (129,37,27,s*62,21),(170,39,22,s*62,22)],rigidFoot,boxy=0.8)
  g.loft(yellow,[(132,56,66,s*62,-22),(137,57,68,s*62,-22),
    (156,57,68,s*62,-22),(159,54,67,s*62,-22)],rigidFoot,boxy=0.8)
  g.loft(yellow,[(130,22,8,s*62,46),(133,28,11,s*62,46),
    (159,28,11,s*62,46),(163,22,8,s*62,46)],rigidFoot,n=16,boxy=0.4)
  for d in [-1'f,1'f]:
    g.tube(sole,[vec3(x+d*0.020,0.131,0.057), vec3(x+d*0.020,0.162,0.057)],0.003,foot)
    g.tube(yellow,[vec3(x+d*0.030,0.081,0.108),vec3(x-d*0.030,0.103,0.080),
      vec3(x+d*0.030,0.123,0.058)],0.004,foot)


proc beaniePrint(): Image =
  result = newImage(512,128)
  for i in 0..<512:
    let a = i.float32*Tau/512
    for j in 0..<128:
      let f = 0.98'f - 0.21*pow(abs(sin(23*a)),14'f) - 0.018*cos(92*a)
      let d = if j in 84..85: 0.7'f else: 1'f
      result[i,j] = color(d*f,d*0.67*f*f,d*0.074*f,1).rgbx

proc lensPrint(): Image =
  let tints = [color(0.27,0.14,0.49,1), color(0.98,0.50,0.69,1),
    color(0.34,0.5,1,1),color(0.10,0.83,1,1),color(0.63,1,1,1),
    color(0,0.87,0.91,1), color(0.29,0.49,0.94,1),color(0.19,0.18,0.53,1)]
  result = newImage(256,128)
  for i in 0..<256:
    for j in 0..<128:
      let
        u = clamp((i.float32+j.float32*0.27)/295*7,0'f,6.999'f)
        c = mix(tints[int(u)], tints[int(u)+1], u-floor(u))
        highlight = if j in 6..10 and i>24 and i<183: 0.42'f else: 0'f
      result[i,j] = mix(c,color(1,1,1,1),highlight).rgbx

proc cap(g: Garment) =
  let
    head = g.rigid("C_Head")
    band = g.fabric(Dark)
    frame = g.fabric("374260")
    lens = g.fabric(lensPrint(),"Glacier lens")
  proc slant(p:Vec3, a:float32):Vec3 =
    result = p
    result.y += 25*(cos(a)-1)*(1-smooth(p.y,1570,1750))
  g.loft(g.fabric(beaniePrint(),"Rib knit"),[
    (1588,97,99,0,-13),(1580,138,144,0,-13),(1585,146,149,0,-13),
    (1613,149,151,0,-13),(1638,148,151,0,-13),(1644,144,146,0,-13),
    (1646,141,144,0,-13),(1673,137,141,0,-13),(1704,121,124,0,-13),
    (1727,98,100,0,-13),(1743,72,76,0,-13),(1755,37,39,0,-13),
    (1758,1,1,0,-13)],plain(head),n=48,warp=slant)
  g.loft(band,[(1625,148,153,0,-13),(1628,153,156,0,-13),
    (1664,150,153,0,-13),(1668,143,144,0,-13)],plain(head),n=48,warp=slant)
  g.loft(frame,[(1584,25,6,0,-173),(1587,28,10,0,-173),
    (1631,28,10,0,-173),(1635,22,7,0,-173)],plain(head),n=12,boxy=0.45)
  # The frame, gasket and mirrored lens share a curved bridge.
  for layer,m in [band,frame,lens]:
    let k = layer.float32
    for j in 0..8:
      let v = j.float32/8
      for i in 0..32:
        let u = i.float32/32
        let t = u*2-1
        let a = t*(0.91-0.048*k)
        let crown = sqrt(1-0.86*t*t)
        let bridge = 0.029'f*exp(-65*t*t)
        let lo = 1.617'f+bridge-0.027*crown+0.006*k
        let hi = 1.665'f+0.058*crown-0.006*k
        let radius = 0.155'f+0.004*k+0.004*sin(PI.float32*v)
        let p = vec3(sin(a)*radius,lo+(hi-lo)*v,-0.013+cos(a)*radius)
        let normal = normalize(vec3(sin(a),0.23*(v-0.5),cos(a)))
        let q = g.vert(m,p,normal,head,vec2(u,1-v))
        if i>0 and j>0: m.quad(q-34,q-33,q,q-1)

proc dressSnow*(root:Node) =
  let g = garment(root, "Snow")
  g.mask(proc(p:Vec3):bool = p.y<1.38 or (abs(p.x)>0.096 and p.y<1.45))
  # Tuck the ends of the bob into the collar, keeping the ponytail free.
  for node in root.walkNodes:
    if node.name == "Hair_sample_g":
      for m in node.mesh.primitives:
        for pt in m.points.mitems:
          let p = g.world(pt)
          let tuck = 1-smooth(p.y,1.36,1.50)
          let loose = smooth(p.x,0.127,0.157)
          pt.z *= 1-tuck*0.54
          pt.x *= 1-tuck*0.32 + loose*0.07
          pt.y += (0.065 - loose*0.012)*tuck
  g.cap()
  g.coat()
  g.loft(g.fabric(Shell),[(775,2,2,0,0),(795,111,104,0,0),
    (821,150,123,0,0),(865,170,131,0,0),(911,169,122,0,0),(936,151,110,0,0)],
    plain(g.rigid("C_Hips")), n=32)
  for s in [-1,1]:
    let side = if s>0: "L" else: "R"
    g.sleeve(s,side)
    g.trousers(s,side)
    g.boot(s,side)
