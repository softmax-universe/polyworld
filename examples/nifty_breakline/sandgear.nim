## Bind-space tailoring for the dune rider.
import std/math
import atelier

const
  Ivory = "FFF1D8"
  Ochre = "F8A02C"
  Lagoon = "19BBC0"
  Ink = "282C53"
  Indigo = "3443A6"

type
  Patch = proc(u,v: float32): Vec3
  Rigging = proc(p: Vec3): Binding

func ramp(a,b,v: float32): float32 =
  let f = clamp((v-a)/(b-a), 0'f, 1'f)
  f*f*(3-2*f)

proc panel(g: Garment, m: Primitive, nu,nv: int, surface: Patch, bindAt: Rigging, flip = false,
           streamer = 0'f) =
  # Cross the cloth tangents in parameter space to give folded edges
  # continuous normals, even where the material changes at a selvage.
  let step = 0.0005'f
  for j in 0..nv:
    let v = j.float32/nv.float32
    for i in 0..nu:
      let
        u = i.float32/nu.float32
        p = surface(u,v)
        du = surface(min(1'f,u+step),v) - surface(max(0'f,u-step),v)
        dv = surface(u,min(1'f,v+step)) - surface(u,max(0'f,v-step))
        n = if flip: cross(dv,du) else: cross(du,dv)
        # The vertex shader uses the free ends' longitudinal coordinates.
        uv = if streamer == 0: vec2(u,v) else: vec2(8+v,streamer)
        k = g.vert(m,p,normalize(n),bindAt(p),uv)
      if j > 0 and i > 0:
        if flip: m.quad(k-nu-2,k-1,k,k-nu-1)
        else: m.quad(k-nu-2,k-nu-1,k,k-1)

proc fixed(s: Binding): Rigging =
  return proc(p: Vec3): Binding = s

proc weave(g: Garment): Primitive =
  # Repeated pennants with an inset diamond and two narrow woven rails.
  let
    image = newImage(2048,256)
    gold = parseHex("FFB541").rgbx
    base = parseHex(Indigo)
  for y in 0..<image.height:
    let v = y.float32/image.height.float32
    for x in 0..<image.width:
      let
        u = x.float32/image.width.float32
        h = abs(((u*26) mod 1'f)-0.5)*2
        t = (v-0.758'f)/0.166'f
        fold = 0.08'f*sin(23*v+4*cos(TAU.float32*u)) + 0.055'f*sin(26*u+7*v)
        grain = (if v < 0.14 or v > 0.964: 0.74'f else: 1'f) + fold
      var c = color(base.r*grain,base.g*grain,base.b*grain,1).rgbx
      if t >= 0 and t <= 1:
        if t < 0.135 or t > 0.865 or abs(t-(0.24+0.52*h)) < 0.104 or
            abs(t-0.676)+0.69*h < 0.142 or abs(t-0.324)+0.69*(1-h) < 0.142:
          c = gold
      image[x,y] = c
  g.fabric(image, "Dune weave")

proc sarong(g: Garment) =
  let
    blue = g.fabric(Indigo)
    dark = g.fabric("222D74")
    hip = g.rigid("C_Hips")
    left = g.rigid("L_UpperLeg")
    right = g.rigid("R_UpperLeg")
  proc skirtSkin(p: Vec3): Binding =
    let
      # Drape the middle of the front panel between both knees. Pulling
      # this fully onto the leg joints would flip the hem up in a tuck.
      span = ramp(0.11,0,abs(p.x))*ramp(0.07,0.126,p.z)
      f = ramp(0.977,0.812,p.y)*(1-0.46*span)
      side = ramp(-0.062,0.062,p.x)
    result.ids = [hip.ids[0],left.ids[0],right.ids[0],0]
    result.weights = vec4(1-f, f*side, f*(1-side), 0)
  proc skirt(u,v:float32): Vec3 =
    let
      a = 0.83'f + (TAU.float32-0.19'f)*u
      rise = pow(0.5'f+0.5'f*cos(a-0.86'f), 1.6'f)
      hem = 0.661'f + 0.213'f*rise - 0.046'f*cos(2*a) - 0.005'f*sin(2*a+0.7)
      y = mix(1.05'f,hem,v)
      s = ramp(1.06,0.88,y)
      waves = 0.006'f*sin(16*v+1.4*cos(a))*sin(PI.float32*v)
      fold = 0.007'f*cos(7*a-2*v)*s + waves
      w = 0.145'f + 0.048'f*s + 0.022'f*v + fold
      d = 0.117'f + 0.023'f*s + 0.021'f*v + fold
    vec3(sin(a)*w,y,cos(a)*d+0.029'f*(1-s))
  g.panel(g.weave(),80,24,skirt,skirtSkin,true)
  # A visible turquoise lining behind the diagonal opening.
  proc liner(u,v: float32): Vec3 =
    let
      a = -0.33'f+1.96'f*u
      y = 1.026'f - v*(0.168'f+0.090'f*(1-u))
      s = ramp(1.06,0.88,y)
    vec3(sin(a)*(0.144+0.037*s),y,cos(a)*(0.115+0.015*s)+0.029*(1-s))
  g.panel(g.fabric(Lagoon),12,7,liner,skirtSkin,true)
  proc belt(u,v: float32): Vec3 =
    let
      a = TAU.float32*u
      y = 1.048'f - 0.051'f*v - 0.021'f*sin(0.73'f-a)
      wave = 0.004'f*sin(9*v+2*cos(a))
    vec3(sin(a)*(0.161+wave+0.012*v),y,cos(a)*(0.126+wave+0.012*v)+0.025)
  g.panel(blue,60,8,belt,fixed(hip),true)
  let knot = vec3(0.129,1.012,0.122)
  g.oval(dark,knot,vec3(0.049,0.034,0.04),hip)
  g.oval(g.fabric("4756BC"),knot,vec3(0.029,0.042,0.047),hip,rot=rotateZ(0.42'f))
  for side in [-1'f,1'f]:
    proc tie(u,v: float32): Vec3 =
      let
        t = v*(1+u*0.12)
        w = (u-0.5'f)*(0.025'f+t*0.053'f)
      knot + vec3(t*(0.060+side*0.038)+w,-t*(0.142+side*0.024),
        0.026+0.014*sin(8*t)-side*t*0.032-w*0.86+0.006*cos(8*u))
    proc flap(p: Vec3): Binding =
      g.blend("C_Hips","L_UpperLeg",0.79*ramp(0.989,0.845,p.y))
    g.panel(if side>0: blue else: g.fabric("3F4FB5"),7,14,tie,flap,true)

proc cover(g: Garment) =
  let
    cloth = g.fabric(Ivory)
    gold = g.fabric(Ochre)
    teal = g.fabric(Lagoon)
    hood = g.rigid("C_UpperChest")
  proc trunk(p:Vec3): Binding =
    if p.y > 1.155: g.blend("C_Chest","C_UpperChest",ramp(1.155,1.307,p.y))
    elif p.y > 1.026: g.blend("C_Spine","C_Chest",ramp(1.026,1.155,p.y))
    else: g.blend("C_Hips","C_Spine",ramp(0.93,1.026,p.y))
  let cotton = newImage(256,256)
  for i in 0..<256:
    let v = i.float32/255
    for j in 0..<256:
      let
        u = j.float32/255
        fold = 0.032'f*sin(7*u+6*v) + 0.035'f*cos(20*u+11*v+4*sin(3*v))
        shading = max(0'f,0.052'f + fold +
          0.20'f*ramp(0.41,0.29,v)*ramp(0.3,0.6,u) + 0.165'f*ramp(0.97,1,u))
      cotton[j,i] = color(1-0.48*shading,0.949-0.76*shading,0.86-shading,1).rgbx
  let linen = g.fabric(cotton,"Sun cloak")
  for side in [-1'f,1'f]:
    let arm = if side>0: "L_UpperArm" else: "R_UpperArm"
    proc panelSkin(p: Vec3): Binding =
      if p.y > 1.275:
        g.blend("C_UpperChest",arm,ramp(0.118,0.244,abs(p.x))*ramp(1.275,1.375,p.y))
      else: trunk(p)
    # Each side grows from the collar, skims the ribs, then folds out
    # into its own wind-lifted pennant behind the rider.
    proc wing(u,v: float32): Vec3 =
      let
        lift = ramp(0.36,1,v)
        collar = ramp(0.19,0,v)
        bust = ramp(0.08,0.24,v)*(1-ramp(0.27,0.50,v))
        tail = ramp(0.53,1,v)
        start = 0.674'f + 0.116'f*bust + 1.14'f*lift
        stop = PI.float32 + 0.018'f - 0.61'f*tail
        a = mix(start,stop,u)
        drape = sin(9*u+5*v)*0.008'f + 0.003'f*cos(19*u-4*v)
        # Ease the waist in below the sleeve, leaving room for the resting forearm.
        waist = ramp(0.19,0.39,v) * ramp(0.83,0.50,v)
        rx = 0.181'f - 0.094'f*collar + 0.152'f*lift + drape - 0.055'f*waist
        rz = 0.122'f + 0.079'f*bust - 0.039'f*collar + 0.278'f*lift + drape
        y = 1.442'f - 0.663'f*v + (0.039'f*sin(6*u+side)+0.063'f*(1-u))*tail
      vec3(side*sin(a)*rx,y,cos(a)*rz + 0.019'f*(1-collar) + 0.026'f*bust - 0.147'f*lift)
    g.panel(linen,24,28,wing,panelSkin,side>0)
    proc front(u,v: float32): Vec3 =
      let p = wing(0.028'f*u,v)
      p + vec3(side*0.001,0.0001,0.002)
    g.panel(gold,2,28,front,panelSkin,side>0)
    proc edge(u,v: float32): Vec3 =
      let p = wing(u,0.981'f+v*0.019'f)
      p + vec3(side*0.002,0,-0.001)
    g.panel(gold,24,2,edge,panelSkin,side>0)
    proc binding(u,v: float32): Vec3 =
      let p = wing(0.968'f+u*0.032'f,0.50'f+0.5'f*v)
      p + vec3(side*0.002,0,-0.003)
    g.panel(gold,2,14,binding,panelSkin,side>0)
    proc sleeveBinding(p: Vec3): Binding =
      g.blend("C_UpperChest",arm,ramp(0.097,0.186,abs(p.x)))
    proc sleeve(u,v: float32): Vec3 =
      let
        a = TAU.float32*u
        r = 0.066'f + 0.014'f*sin(v*PI.float32) + 0.022'f*v + 0.006'f*sin(6*a+v)
        y = 1.35'f-0.021'f*v
      vec3(side*(0.086+v*0.217),y+r*cos(a),r*sin(a))
    for (m,lo,hi) in [(cloth,0'f,0.690'f),(gold,0.690'f,0.735'f),
        (cloth,0.735'f,0.787'f),(teal,0.787'f,0.847'f),(cloth,0.847'f,1'f)]:
      proc strip(u,v:float32): Vec3 = sleeve(u,mix(lo,hi,v))
      g.panel(m,28,if lo==0: 9 else: 2,strip,sleeveBinding,side<0)
    proc facing(u,v:float32): Vec3 =
      let a = TAU.float32*u
      sleeve(u,1)-vec3(0,cos(a)*v*0.007,sin(a)*v*0.007)
    g.panel(cloth,28,1,facing,sleeveBinding,side<0)
    let tips = [
      vec3(side*0.116,1.377,0.08),vec3(side*0.123,1.337,0.139),
      vec3(side*0.126,1.287,0.167),vec3(side*0.130,1.191,0.166)]
    g.tube(g.fabric("BF7627"),tips,0.0035,hood)
    g.oval(gold,tips[^1],vec3(0.007,0.019,0.007),hood,12,6)
  # A soft folded hood. The deep central dip sits between the blades.
  proc cowl(u,v: float32): Vec3 =
    let
      a = mix(0.68'f,TAU.float32-0.68'f,u)
      down = pow(sin(PI.float32*u),3'f)
      roll = sin(PI.float32*v)
      y = 1.425'f - v*(0.072'f+down*0.15'f) + 0.018'f*down
      r = 0.110'f + 0.049'f*roll + 0.015'f*v
      z = 0.142'f + 0.095'f*roll - 0.035'f*v - 0.056'f*ramp(0.5,0,down)
    vec3(sin(a)*r,y,cos(a)*z-0.006)
  let fleece = newImage(256,128)
  for y in 0..<128:
    let v = y.float32/127
    for x in 0..<256:
      let
        u = x.float32/255
        fold = 0.043'f*sin(15*v + 2*cos(PI.float32*4*u)) + 0.045'f*sin(9*u-3*v)
        ao = max(0'f, 0.15'f*(1-ramp(0,0.45,v)) + 0.17'f*ramp(0.75,1,v) + fold)
      fleece[x,y] = color(1-0.49*ao,0.945-0.70*ao,0.85-ao,1).rgbx
  g.panel(g.fabric(fleece,"Dune collar"),44,16,cowl,fixed(hood),true)
  var edge: seq[Vec3]
  for i in 0..40: edge.add cowl(i.float32/40,0)
  g.tube(cloth,edge,0.009,hood)

proc accessories(g: Garment) =
  let
    scarlet = g.fabric("ED2027")
    crimson = g.fabric("B60924")
    head = g.rigid("C_Head")
    origin = vec3(0.092,1.704,-0.009)
  let silk = newImage(128,64)
  for i in 0..<64:
    let v = i.float32/63
    for j in 0..<128:
      let
        u = j.float32/127
        gloss = sin(PI.float32*v)*0.24'f + 0.062'f*sin(4*TAU.float32*u + 3*v)
        luster = clamp(0.75'f + gloss,0'f,1'f)
      silk[j,i] = color(luster,0.07+0.09*gloss,0.14,1).rgbx
  let bow = g.fabric(silk,"Bow")
  # Satin loops, pinched at their knot, and two tapered, twisting tails.
  for side in [-1'f,1'f]:
    proc loop(u,v:float32): Vec3 =
      let
        a = TAU.float32*u
        spread = sin(2.19'f*v)
        width = (0.006'f+0.027'f*spread)*cos(a)
        height = (0.018'f+0.034'f*spread)*sin(a)
      origin + vec3(side*width+v*0.082,height-0.017*v-0.014*side*v,-side*(v*0.12+0.25*height))
    g.panel(bow,18,12,loop,fixed(head),side>0)
    proc stream(u,v: float32): Vec3 =
      let
        f = v + v*v*(0.036'f*u-0.015'f)
        rip = f*7+side*1.12'f
        width = (0.022'f+0.026'f*sin(v*PI.float32))*(1-0.56'f*v*v)
        band = width*(2*u-1)
        twist = 0.72'f*sin(rip) + side*f
        y = 0.016'f*sin(rip) - (0.179'f+side*0.086'f)*f + 0.046'f*sin(f*8)
      origin + vec3(f*(0.196-0.056*side)+0.090*sin(2.96*f),y+band*cos(twist),
        side*0.028 - 0.632*f - 0.048*sin(5*f) + band*sin(twist) + 0.004*sin(u*PI.float32))
    g.panel(scarlet,6,36,stream,fixed(head),streamer=side)
  g.oval(crimson,origin,vec3(0.046,0.035,0.034),head)
  g.oval(scarlet,origin,vec3(0.031,0.045,0.031),head,rot=rotateZ(0.45'f))
  let
    wrist = g.rigid("L_LowerArm")
    gold = g.fabric(Ochre)
    teal = g.fabric(Lagoon)
  for i in 0..2:
    var loop: seq[Vec3]
    for j in 0..26:
      let a = TAU.float32*j.float32/26
      loop.add vec3(0.531+0.011*i.float32,1.344+cos(a)*0.024,0.012+sin(a)*0.028)
    g.tube(if i==2: teal else: gold,loop,0.006,wrist)
    if i==0:
      for k in countup(0,24,2):
        g.oval(g.fabric(Ivory),loop[k]+vec3(0.0055,0,0),vec3(0.004,0.006,0.006),
          wrist,8,5,rotateX(k.float32*TAU.float32/26))

proc boots(g: Garment) =
  let
    suede = g.fabric("DBA96D")
    leather = g.fabric("91603E")
    rubber = g.fabric(Ink)
    gold = g.fabric(Ochre)
    trim = g.fabric(Lagoon)
  for side in [-1'f,1'f]:
    let
      name = if side>0: "L_" else: "R_"
      foot = g.rigid(name & "Foot")
      leg = g.rigid(name & "LowerLeg")
    proc bootSkin(p:Vec3): Binding =
      g.blend(name & "Foot",name & "LowerLeg",ramp(0.092,0.174,p.y))
    proc tread(y,rx,toe,heel: float32, a:float32): Vec3 =
      let
        z = cos(a)
        x = sin(a)*(1+0.1*z)
      vec3(side*0.054 + x*rx,y,(toe+heel)*0.5 + (toe-heel)*0.5*z)
    let profile = [
      (rubber, -0.012'f,0.003'f,0.027'f,0.003'f),
      (rubber, -0.010'f,0.051'f,0.156'f,-0.091'f),
      (rubber,  0.015'f,0.052'f,0.163'f,-0.095'f),
      (trim,    0.022'f,0.052'f,0.163'f,-0.095'f),
      (leather, 0.027'f,0.051'f,0.161'f,-0.093'f),
      (suede,   0.055'f,0.050'f,0.151'f,-0.090'f),
      (suede,   0.069'f,0.048'f,0.117'f,-0.086'f),
      (gold,    0.074'f,0.047'f,0.090'f,-0.085'f),
      (suede,   0.091'f,0.045'f,0.051'f,-0.081'f),
      (suede,   0.112'f,0.042'f,0.029'f,-0.078'f),
      (leather, 0.12'f,0.043'f,0.026'f,-0.079'f),
      (suede,   0.183'f,0.049'f,0.026'f,-0.090'f),
      (gold,    0.19'f,0.049'f,0.026'f,-0.090'f),
      (suede,   0.192'f,0.041'f,0.019'f,-0.080'f),
      (leather, 0.17'f,0.039'f,0.017'f,-0.074'f)]
    for i in 1..profile.high:
      let
        a = profile[i-1]
        b = profile[i]
      proc welt(u,v:float32): Vec3 =
        tread(mix(a[1],b[1],v),mix(a[2],b[2],v),mix(a[3],b[3],v),
          mix(a[4],b[4],v),TAU.float32*u)
      g.panel(b[0],24,1,welt,bootSkin)
    g.oval(rubber,vec3(side*0.054,-0.01,0.03),vec3(0.049,0.004,0.119),foot,16,6)
    g.oval(gold,vec3(side*0.054,0.175,0.024),vec3(0.012,0.036,0.009),leg,12,8)
    g.oval(gold,vec3(side*0.054,0.188,-0.084),vec3(0.012,0.031,0.007),leg,12,8)
    g.oval(leather,vec3(side*0.099,0.115,-0.025),vec3(0.006,0.019,0.019),foot,12,8)
    g.oval(gold,vec3(side*0.102,0.115,-0.025),vec3(0.005,0.012,0.012),foot,12,8)

proc dressSand*(root: Node) =
  let g = garment(root,"Sand")
  g.mask(proc(p: Vec3): bool = p.y < 0.142)
  # The lower hair ends get caught in the hood when she turns her head.
  # Lift the back sections onto the collar and keep the face locks free.
  for n in root.walkNodes:
    if n.name == "Hair_sample_g":
      let
        frame = n.skin.joints[0].mat * n.skin.inverseBindMatrices[0]
        toHair = inverse(frame)
      for m in n.mesh.primitives:
        for p in m.points.mitems:
          var pos = frame * p
          let lift = ramp(0.055,0.008,pos.z) * ramp(1.46,1.32,pos.y)
          if lift > 0:
            pos.y += 0.051'f*lift
            pos.x *= 1-0.31'f*lift
            pos.z *= 1-0.30'f*lift
            p = toHair*pos
  g.sarong()
  g.cover()
  g.accessories()
  g.boots()
