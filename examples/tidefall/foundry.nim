## Build Tidefall's models and bake their occlusion. Three RGBA texels hold
## each vertex: 16-bit position, octahedral normal, material and occlusion.
import std/[math, random, strformat, strutils]
import pixie/fileformats/png, vmath

const
  root = currentSourcePath.rsplit({'/', '\\'}, 1)[0] & "/game/"
  Wide = 1024
  Steel = 0
  Concrete = 1
  Oxide = 2
  Copper = 3
  Bone = 4
  Glass = 5
  Amber = 6
  Cyan = 7
  Ochre = 8
  Panel = 9
  Crop = 10
  Soil = 11
  Coral = 12
  Bark = 13
  Rock = 14
  Crystal = 15
  Moss = 16
  Paving = 17
  Soot = 18

type
  Vertex = object
    p, n: Vec3
    mat: int
    ao: float32
  Model = object
    name: string
    id: int
    follow: bool
    verts: seq[Vertex]

var
  verts: seq[Vertex]
  frame = mat4()
  models: seq[Model]
  rng = initRand(7)

func v(x, y, z: float): Vec3 = vec3(x.float32, y.float32, z.float32)
proc rnd(a, b: float): float = rng.rand(a..b)

proc tri(m: int, a, b, c, na, nb, nc: Vec3) =
  for (p, n) in [(a,na),(b,nb),(c,nc)]:
    verts.add Vertex(p: frame*p, n: normalize((frame*vec4(n,0)).xyz), mat: m, ao: 1)

proc face(m: int, a, b, c, d, inside: Vec3) =
  ## Wind a planar patch away from a point inside its solid.
  var n = cross(c-a, d-b)
  if n.length < 1e-7: return
  n = normalize(n)
  if dot(n, (a+b+c+d)/4-inside) < 0:
    n = -n
    tri(m,a,d,c,n,n,n)
    if (b-a).length > 1e-5 and (c-b).length > 1e-5: tri(m,a,c,b,n,n,n)
  else:
    tri(m,a,b,c,n,n,n)
    if (d-a).length > 1e-5 and (d-c).length > 1e-5: tri(m,a,c,d,n,n,n)

template at(m: Mat4, body: untyped) =
  let kept = frame
  frame = frame*m
  body
  frame = kept

func move(x, y, z: float): Mat4 = translate(v(x,y,z))
func turn(a: float): Mat4 = rotateY(a.float32)

proc slab(m: int, x, y, z, w, h, d: float, top = 1.0, bevel = 0.012, topZ = -1.0) =
  ## A tapered block with a chamfered crown.
  let
    tz = if topZ < 0: top else: topZ
    b = min(bevel, min(h, min(w*top, d*tz))*0.4)
    mid = v(x,y+h*0.5,z)
  proc ring(w, d, y: float): array[4, Vec3] =
    [v(x-w/2,y,z-d/2), v(x+w/2,y,z-d/2), v(x+w/2,y,z+d/2), v(x-w/2,y,z+d/2)]
  let
    r0 = ring(w,d,y)
    r1 = ring(w*top,d*tz,y+h-b)
    r2 = ring(w*top-2*b,d*tz-2*b,y+h)
  for i in 0..3:
    let j = (i+1) mod 4
    face(m,r0[i],r0[j],r1[j],r1[i],mid)
    face(m,r1[i],r1[j],r2[j],r2[i],mid)
  face(m,r2[0],r2[1],r2[2],r2[3],mid)
  if y > 0.02: face(m,r0[0],r0[1],r0[2],r0[3],mid)

proc lathe(m: int, x, z: float, profile: openArray[(float, float)], n = 16,
           smooth = true, a0 = 0.0, a1 = TAU) =
  for k in 0..<profile.high:
    let
      (r0,y0) = profile[k]
      (r1,y1) = profile[k+1]
      slope = normalize(v(y1-y0, r0-r1, 0))
    for i in 0..<n:
      let
        a = a0+(a1-a0)*i.float/n.float
        b = a0+(a1-a0)*(i+1).float/n.float
        m0 = (a+b)/2
      proc pt(r, y, t: float): Vec3 = v(x+r*cos(t), y, z+r*sin(t))
      proc nm(t: float): Vec3 = v(slope.x*cos(t), slope.y, slope.x*sin(t))
      let
        na = if smooth: nm(a) else: nm(m0)
        nb = if smooth: nm(b) else: nm(m0)
      if r1 > 1e-4: tri(m,pt(r0,y0,a),pt(r1,y1,a),pt(r1,y1,b),na,na,nb)
      if r0 > 1e-4: tri(m,pt(r0,y0,a),pt(r1,y1,b),pt(r0,y0,b),na,nb,nb)

proc tube(m: int, pts: openArray[Vec3], r: float, n = 6) =
  ## Straight pipe runs with slightly fat welded joints.
  for k in 0..<pts.high:
    let
      a = pts[k]
      b = pts[k+1]
      d = normalize(b-a)
      u = normalize(cross(d, if abs(d.y) > 0.9: v(1,0,0) else: v(0,1,0)))
      w = cross(d,u)
    for i in 0..<n:
      let
        s = TAU*i.float/n.float
        t = TAU*(i+1).float/n.float
        p = u*cos(s).float32+w*sin(s).float32
        q = u*cos(t).float32+w*sin(t).float32
        rr = r.float32
      tri(m,a+p*rr,a+q*rr,b+q*rr,p,q,q)
      tri(m,a+p*rr,b+q*rr,b+p*rr,p,q,p)

proc hull(plates, trim: int, w, h, l: float, y0 = 0.0, ribs = 5, blunt = 2.6) =
  ## An upturned ship's hull lying along z, with proud ribs and a keel.
  const S = 14
  const T = 10
  proc pt(s, t, grow: float): Vec3 =
    let
      e = pow(max(0.0, 1-pow(abs(s), blunt)), 0.62)
      c = cos(t)
      k = sin(t)
    v((w/2*e+grow)*sgn(c).float*pow(abs(c),0.72), y0+(h*(0.45+0.55*e)+grow)*pow(max(0.0,k),0.82), s*l/2)
  for i in 0..<S:
    let
      a = -1+2*i.float/S
      b = -1+2*(i+1).float/S
    for j in 0..<T:
      let
        s = PI*j.float/T
        t = PI*(j+1).float/T
        mat = if j in 1..8: (if i in [4,9]: Steel else: plates) else: trim
      face(mat,pt(a,s,0),pt(a,t,0),pt(b,t,0),pt(b,s,0),v(0,y0+h*0.2,(a+b)*l/4))
  for i in 0..<ribs:
    let s = -0.78+1.56*i.float/max(1,ribs-1).float
    var line: seq[Vec3]
    for j in 0..T: line.add pt(s,PI*j.float/T,0.006)
    tube(Steel,line,0.011,5)
  var keel: seq[Vec3]
  for i in 0..S: keel.add pt(-1+2*i.float/S,PI/2,0.012)
  tube(Steel,keel,0.017,5)

proc portholes(x0, z0, x1, z1, y: float, n: int, r = 0.017) =
  let
    d = normalize(v(x1-x0,0,z1-z0))
    a = arctan2(d.z,d.x)
  for i in 0..<n:
    let t = (i.float+0.5)/n.float
    at move(x0+(x1-x0)*t,y,z0+(z1-z0)*t)*turn(-a)*rotateX(PI.float32/2):
      lathe(Steel,0,0,[(r*1.5,0.0),(r*1.4,0.012),(r,0.012)],8)
      lathe((if rng.rand(1.0) < 0.72: Amber else: Glass),0,0,[(r,0.006),(0.0,0.007)],8,false)

proc greebles(x, y, z, w, d: float, n: int) =
  ## Ducts, tanks and lockers on a deck. Every roof gets a different layout.
  for i in 0..<n:
    let
      a = x+rnd(-0.42,0.42)*w
      b = z+rnd(-0.42,0.42)*d
      s = rnd(0.028,0.065)
    case rng.rand(3)
    of 0: slab(Steel,a,y,b,s*1.5,s*rnd(0.5,1.2),s,1,0.004)
    of 1: lathe(Bone,a,b,[(s*0.5,y),(s*0.5,y+s),(s*0.3,y+s*1.3),(0.0,y+s*1.35)],8)
    of 2: slab(Ochre,a,y,b,s,s*0.8,s*1.4,0.85,0.004)
    else: tube(Steel,[v(a,y,b),v(a,y+s*1.6,b),v(a+s,y+s*1.6,b),v(a+s,y,b)],0.008,5)

proc railing(w, d, y: float) =
  for (a,b) in [(v(-w,y,-d),v(w,y,-d)),(v(w,y,-d),v(w,y,d)),(v(w,y,d),v(-w,y,d)),(v(-w,y,d),v(-w,y,-d))]:
    tube(Steel,[a+v(0,0.036,0),b+v(0,0.036,0)],0.003,4)
    for i in 0..4: tube(Steel,[a+(b-a)*(i.float32/4),a+(b-a)*(i.float32/4)+v(0,0.036,0)],0.003,4)

proc mast(x, y, z, h: float) =
  tube(Steel,[v(x,y,z),v(x,y+h,z)],0.008,5)
  for i in 1..3:
    let k = y+h*(0.4+0.17*i.float)
    tube(Steel,[v(x-0.05/i.float,k,z),v(x+0.05/i.float,k,z)],0.004,4)
  slab(Amber,x,y+h,z,0.013,0.013,0.013)

proc truss(a, b: Vec3, r = 0.03, bays = 5) =
  let
    d = normalize(b-a)
    u = normalize(cross(d, if abs(d.y) > 0.8: v(1,0,0) else: v(0,1,0)))*r.float32
    w = normalize(cross(d,u))*r.float32
    c = [u+w,u-w,-u-w,-u+w]
  for i in 0..3:
    tube(Ochre,[a+c[i],b+c[i]],0.007,4)
    for k in 0..<bays:
      let
        p = a+(b-a)*(k.float32/bays.float32)
        q = a+(b-a)*((k+1).float32/bays.float32)
      tube(Ochre,[p+c[i],q+c[(i+1) mod 4]],0.004,4)

proc footing(w = 0.94, y = 0.05) =
  slab(Concrete,0,-0.42,0,w,0.42+y,w,0.965,0.014)

proc stack(x, z, y, h, r: float) =
  lathe(Steel,x,z,[(r*1.3,y),(r*1.25,y+0.03),(r,y+0.05),(r*0.92,y+h*0.9)],10)
  lathe(Soot,x,z,[(r*0.92,y+h*0.9),(r*1.12,y+h*0.92),(r*1.12,y+h),(r*0.8,y+h),(r*0.7,y+h*0.9)],10)
  for i in 1..3: lathe(Ochre,x,z,[(r*1.06,y+h*0.22*i.float),(r*1.06,y+h*0.22*i.float+0.014)],10)

proc bake(m: var Model) =
  ## March cosine rays through a small occupancy grid.
  const N = 72
  var lo = v(9,9,9)
  var hi = -lo
  for a in m.verts:
    lo = min(lo,a.p)
    hi = max(hi,a.p)
  let
    cell = max(max(hi.x-lo.x,hi.y-lo.y),hi.z-lo.z)/(N-4).float32
    base = lo-vec3(cell*2)
  var grid = newSeq[bool](N*N*N)
  proc slot(p: Vec3): int =
    let q = (p-base)/cell
    if q.x < 0 or q.y < 0 or q.z < 0 or q.x >= N or q.y >= N or q.z >= N: return -1
    (q.z.int*N+q.y.int)*N+q.x.int
  for i in countup(0,m.verts.high,3):
    let
      a = m.verts[i].p
      b = m.verts[i+1].p
      c = m.verts[i+2].p
      steps = int(max((b-a).length,(c-a).length)/cell*1.6)+1
    for s in 0..steps:
      for t in 0..steps-s:
        let k = slot(a+(b-a)*(s/steps).float32+(c-a)*(t/steps).float32)
        if k >= 0: grid[k] = true
  for a in m.verts.mitems:
    var open = 0.0
    const Rays = 40
    for i in 0..<Rays:
      let
        z = 1-2*(i.float+0.5)/Rays
        r = sqrt(1-z*z)
        dir = normalize(a.n*1.02+v(r*cos(i.float*2.39996),z,r*sin(i.float*2.39996)))
      var free = 1.0
      for s in 2..18:
        let p = a.p+a.n*cell*1.3+dir*cell*s.float32
        let k = slot(p)
        if (k >= 0 and grid[k]) or (p.y < 0 and not m.follow):
          free = s.float/22
          break
      open += free
    a.ao = clamp(open/Rays*1.12,0.0,1.0).float32

template forge(label: string, slotId: int, onGround: bool, body: untyped) =
  verts.setLen(0)
  frame = mat4()
  body
  var item = Model(name: label, id: slotId, follow: onGround, verts: verts)
  item.bake()
  models.add item

# The kind and craft numbers match colony.nifty and models.nifty.
forge "causeway", 1, true:
  for i in 0..3:
    let z = -0.375+i.float*0.25
    slab(Paving,0,-0.05,z,0.62,0.085,0.243,0.98,0.008)
    for s in [-1.0,1.0]: slab(Concrete,s*0.33,-0.06,z,0.07,0.135,0.23,0.8,0.008)
  for s in [-1.0,1.0]:
    tube(Steel,[v(s*0.39,0.045,-0.5),v(s*0.39,0.045,0.5)],0.014,5)
    slab(Cyan,s*0.33,0.07,0,0.018,0.012,0.05)
  slab(Ochre,0,0.034,0,0.016,0.004,0.2)

forge "crossing", 18, true:
  for i in 0..3:
    for j in 0..3:
      let
        x = -0.375+i.float*0.25
        z = -0.375+j.float*0.25
      if (i in 1..2) or (j in 1..2): slab(Paving,x,-0.05,z,0.243,0.086,0.243,0.98,0.008)
      else: slab(Concrete,x*0.93,-0.05,z*0.93,0.2,0.10,0.2,0.9,0.01)
  lathe(Steel,0,0,[(0.09,0.036),(0.085,0.044),(0.05,0.044),(0.04,0.038),(0.0,0.038)],12)

forge "canopy", 2, false:
  footing(0.96,0.03)
  for k in 0..2:
    let x = -0.31+0.31*k.float
    slab(Steel,x,0.03,0,0.27,0.05,0.88,0.97)
    slab(Soil,x,0.075,0,0.23,0.012,0.83)
    for i in 0..12:
      for s in [-0.065,0.0,0.065]:
        let
          z = -0.38+i.float*0.063
          h = rnd(0.07,0.14)
        for q in 0..2:
          let a = q.float*2.1+i.float
          face(Crop,v(x+s,0.085,z),v(x+s+0.03*cos(a),0.085+h*0.7,z+0.03*sin(a)),
            v(x+s+0.036*cos(a+0.3),0.085+h,z+0.036*sin(a+0.3)),v(x+s+0.03*cos(a+0.9),0.085+h*0.6,z+0.03*sin(a+0.9)),v(x+s,0.0,z))
    if k != 1:
      for i in 0..6:
        var arc: seq[Vec3]
        for j in 0..8:
          let a = PI*j.float/8
          arc.add v(x+0.135*cos(a),0.075+0.19*sin(a),-0.4+i.float*0.133)
        tube(Steel,arc,0.006,4)
      for a in [0.6,PI/2,2.54]:
        tube(Copper,[v(x+0.135*cos(a),0.075+0.19*sin(a),-0.42),v(x+0.135*cos(a),0.075+0.19*sin(a),0.42)],0.007,4)
  tube(Copper,[v(-0.44,0.06,-0.45),v(-0.44,0.13,-0.45),v(0.44,0.13,-0.45),v(0.44,0.06,-0.45)],0.018,7)
  lathe(Oxide,0.0,-0.36,[(0.085,0.08),(0.085,0.24),(0.06,0.29),(0.0,0.30)],12)
  lathe(Steel,0.0,-0.36,[(0.091,0.13),(0.091,0.145)],12)
  slab(Amber,0,0.21,-0.27,0.03,0.014,0.008)

forge "sunloom", 3, false:
  footing(0.9,0.02)
  for s in [-1.0,1.0]:
    slab(Concrete,s*0.33,0.02,0,0.12,0.16,0.3,0.6,0.012,0.8)
    truss(v(s*0.33,0.14,0),v(s*0.33,0.39,0),0.028,3)
  tube(Steel,[v(-0.43,0.39,0),v(0.43,0.39,0)],0.026,8)
  at move(0,0.41,0)*rotateX(0.52'f32):
    for i in 0..3:
      for j in 0..2:
        let
          x = -0.342+i.float*0.228
          z = -0.275+j.float*0.275
        slab(Steel,x,-0.014,z,0.216,0.02,0.262,1,0.004)
        slab(Panel,x,0.006,z,0.198,0.004,0.244,1,0.001)
    for z in [-0.28,0.0,0.28]: tube(Ochre,[v(-0.46,-0.026,z),v(0.46,-0.026,z)],0.011,5)
    for x in [-0.23,0.23]: tube(Ochre,[v(x,-0.04,-0.42),v(x,-0.04,0.42)],0.011,5)
  for s in [-1.0,1.0]: tube(Copper,[v(s*0.2,0.03,0.3),v(s*0.2,0.2,0.2),v(s*0.1,0.37,0)],0.009,5)
  slab(Oxide,0,0.02,0.02,0.2,0.13,0.17,0.86)
  slab(Cyan,0,0.10,0.108,0.10,0.012,0.006)

forge "deepbore", 4, false:
  footing(0.96,0.06)
  slab(Oxide,-0.24,0.06,0.13,0.38,0.27,0.52,0.82,0.02,0.88)
  slab(Steel,-0.24,0.32,0.13,0.27,0.06,0.41,0.9)
  greebles(-0.24,0.375,0.13,0.25,0.36,6)
  portholes(-0.415,0.36,-0.415,-0.1,0.19,3)
  for s in [(-1.0,-1.0),(1.0,-1.0),(1.0,1.0),(-1.0,1.0)]:
    tube(Ochre,[v(0.2+s[0]*0.21,0.05,-0.12+s[1]*0.21),v(0.2+s[0]*0.05,1.02,-0.12+s[1]*0.05)],0.014,5)
  for k in 0..4:
    let
      y0 = 0.08+0.18*k.float
      a = 0.205-0.029*k.float
      b = a-0.029
    for i in 0..3:
      let c = [(-1.0,-1.0),(1.0,-1.0),(1.0,1.0),(-1.0,1.0)]
      let j = (i+1) mod 4
      tube(Steel,[v(0.2+c[i][0]*a,y0,-0.12+c[i][1]*a),v(0.2+c[j][0]*b,y0+0.18,-0.12+c[j][1]*b)],0.007,4)
      tube(Steel,[v(0.2+c[i][0]*a,y0,-0.12+c[i][1]*a),v(0.2+c[j][0]*a,y0,-0.12+c[j][1]*a)],0.006,4)
  slab(Oxide,0.2,0.98,-0.12,0.15,0.09,0.15,0.8)
  lathe(Steel,0.2,-0.12,[(0.02,0.95),(0.02,0.32),(0.055,0.3),(0.05,0.2),(0.0,0.04)],8)
  lathe(Steel,0.2,-0.12,[(0.16,0.05),(0.15,0.12),(0.09,0.12),(0.08,0.06)],14)
  mast(0.2,1.07,-0.12,0.16)
  stack(-0.33,-0.33,0.06,0.72,0.045)
  stack(-0.18,-0.35,0.06,0.58,0.038)
  tube(Copper,[v(-0.33,0.18,-0.33),v(-0.05,0.18,-0.36),v(0.1,0.18,-0.2)],0.024,8)
  lathe(Bone,0.33,0.33,[(0.105,0.06),(0.105,0.25),(0.08,0.29),(0.0,0.305)],14)
  tube(Copper,[v(0.33,0.2,0.33),v(0.33,0.36,0.33),v(0.0,0.36,0.24)],0.017,7)
  slab(Amber,-0.24,0.24,0.372,0.17,0.02,0.02)

forge "glasslab", 5, false:
  footing(0.94,0.05)
  slab(Concrete,0,0.05,0,0.8,0.17,0.8,0.8,0.02)
  for i in 0..3:
    at turn(PI/2*i.float):
      slab(Concrete,0.34,0.05,0,0.14,0.34,0.13,0.45,0.012,0.8)
      portholes(-0.2,0.345,0.2,0.345,0.14,3,0.015)
  # A tide-glass prism held between copper jaws.
  lathe(Glass,0,0,[(0.24,0.22),(0.27,0.44),(0.17,0.66)],6,false)
  lathe(Copper,0,0,[(0.17,0.66),(0.21,0.68),(0.2,0.74),(0.05,0.79),(0.0,0.79)],6,false)
  for i in 0..5:
    let a = TAU*i.float/6
    tube(Steel,[v(0.29*cos(a),0.2,0.29*sin(a)),v(0.285*cos(a),0.44,0.285*sin(a)),v(0.18*cos(a),0.68,0.18*sin(a))],0.015,5)
  lathe(Cyan,0,0,[(0.278,0.43),(0.278,0.446)],6,false)
  for k in 0..2: lathe(Steel,0,0,[(0.105-0.02*k.float,0.8+0.05*k.float),(0.105-0.02*k.float,0.82+0.05*k.float),(0.03,0.835+0.05*k.float)],12)
  mast(0.0,0.94,0.0,0.26)
  at move(0.28,0.22,-0.26)*rotateZ(-0.5'f32):
    lathe(Bone,0,0,[(0.02,0.0),(0.025,0.12),(0.09,0.21),(0.082,0.21),(0.02,0.14),(0.0,0.13)],12)
  greebles(-0.26,0.2,0.26,0.2,0.2,5)
  tube(Copper,[v(-0.42,0.05,-0.2),v(-0.42,0.27,-0.2),v(-0.2,0.31,-0.12)],0.018,7)

forge "reef", 6, false:
  for i in 0..3:
    at turn(PI/2*i.float):
      at move(0.4,0,0)*rotateX(PI.float32/2): lathe(Oxide,0,0,[(0.0,-0.4),(0.085,-0.36),(0.085,0.36),(0.0,0.4)],10)
      tube(Steel,[v(0.4,0.02,0.4),v(0.4,0.26,0.4)],0.017,6)
      lathe(Ochre,0.4,0.4,[(0.05,0.03),(0.05,0.10),(0.0,0.11)],8)
      slab(Amber,0.4,0.26,0.4,0.03,0.02,0.03)
      for k in 0..3: tube(Steel,[v(0.34,0.06,-0.3+0.2*k.float),v(0,0.06,-0.3+0.2*k.float)],0.007,4)
  slab(Steel,0,0.05,0,0.5,0.045,0.5,0.98)
  railing(0.24,0.24,0.095)
  at move(-0.05,0.09,0.02): hull(Copper,Bone,0.3,0.2,0.42,0.0,5)
  slab(Amber,-0.05,0.13,0.232,0.05,0.045,0.012)
  truss(v(0.19,0.09,-0.18),v(0.19,0.5,-0.18),0.022,4)
  truss(v(0.19,0.5,-0.18),v(0.44,0.41,0.13),0.018,4)
  tube(Soot,[v(0.44,0.41,0.13),v(0.44,-0.1,0.13)],0.004,4)

forge "haven", 7, false:
  footing(1.06,0.06)
  slab(Concrete,0,0.06,0,0.98,0.22,0.98,0.84,0.025)
  for i in 0..3:
    at turn(PI/2*i.float):
      for s in [-0.3,0.3]: slab(Concrete,0.43,0.04,s,0.18,0.46,0.09,0.35,0.012,0.9)
      portholes(-0.2,0.437,0.2,0.437,0.18,4)
      slab(Steel,0,0.05,0.48,0.17,0.15,0.05,0.9)
      slab(Amber,0,0.07,0.507,0.09,0.09,0.004)
  # Two standing halves of a ship's bow, with a lit street between them.
  for side in [-1.0,1.0]:
    const Rows = 12
    const Cols = 7
    proc shell(r, c: float, grow = 0.0): Vec3 =
      let
        y = 0.28+1.42*r
        swell = (0.34+0.07*sin(r*PI*0.9))*(1-pow(r,3.2)*0.62)+grow
        a = PI*(c-0.5)
      v(side*(0.055+swell*pow(max(0.0,cos(a)),0.8)*0.95), y+0.17*cos(a)*r, swell*1.12*sin(a))
    for r in 0..<Rows:
      for c in 0..<Cols:
        let
          a = r.float/Rows
          b = (r+1).float/Rows
          p = c.float/Cols
          q = (c+1).float/Cols
          mat = if r < 4: Oxide elif r == 4: Bone elif r > 8: Copper elif r in [6,8] and c in 1..5: Glass else: Steel
        face(mat,shell(a,p),shell(a,q),shell(b,q),shell(b,p),v(side*0.09,0.28+1.42*(a+b)/2,0))
    for c in 0..Cols:
      var rib: seq[Vec3]
      for r in 0..Rows: rib.add shell(r.float/Rows,c.float/Cols,0.007)
      tube(Steel,rib,0.012,5)
    for r in [0,4,5,7,10,12]:
      var hoop: seq[Vec3]
      for c in 0..Cols*2: hoop.add shell(r.float/Rows,c.float/(Cols*2).float,0.01)
      tube((if r == 12: Copper else: Steel),hoop,0.014,5)
    # Close the cut face and hang decks in the chasm.
    for r in 0..<Rows:
      let
        a = shell(r.float/Rows,0)
        b = shell(r.float/Rows,1)
        c = shell((r+1).float/Rows,1)
        d = shell((r+1).float/Rows,0)
        x = side*0.052
      face((if r mod 3 == 2: Steel else: Glass),v(x,a.y,a.z),v(x,b.y,b.z),v(x,c.y,c.z),v(x,d.y,d.z),v(side*0.3,a.y,0))
    let crown = shell(1,0.5)
    for c in 0..<Cols: face(Copper,shell(1,c.float/Cols),shell(1,(c+1).float/Cols),v(side*0.06,1.7,0),v(side*0.06,1.7,0),v(side*0.1,1.2,0))
    mast(crown.x*0.6,1.74,0,if side > 0: 0.42 else: 0.24)
  for i in 0..4: slab(Steel,0,0.5+0.24*i.float,(if i mod 2 == 0: 0.16 else: -0.12),0.12,0.018,0.16)
  tube(Copper,[v(0.44,0.06,-0.2),v(0.47,0.7,-0.2),v(0.4,0.82,-0.16)],0.024,8)
  tube(Copper,[v(-0.42,0.06,0.24),v(-0.47,0.95,0.17),v(-0.38,1.05,0.12)],0.02,8)
  tube(Steel,[v(-0.45,0.06,0.17),v(-0.5,0.8,0.1),v(-0.4,0.9,0.06)],0.014,7)
  greebles(-0.36,0.28,-0.36,0.14,0.14,4)
  greebles(0.36,0.28,0.36,0.14,0.14,4)

forge "skyglass", 8, false:
  footing(1.06,0.05)
  for k in 0..2: slab(Concrete,0,0.05+0.1*k.float,0,0.98-0.17*k.float,0.11,0.98-0.17*k.float,0.92,0.02)
  # Three leaning keel ribs hold the light above the tide.
  for i in 0..2:
    at turn(TAU/3*i.float):
      var outer, inner: seq[Vec3]
      for k in 0..16:
        let
          t = k.float/16
          r = 0.40-0.16*t+0.17*sin(t*PI)
        outer.add v(r,0.18+2.35*t,0)
        inner.add v(r-0.15*(1-t*0.75),0.18+2.35*t,0)
      for k in 0..15:
        let
          w = 0.075*(1-k.float/22)
          q = v(0,0,w)
          mid = (outer[k]+inner[k+1])/2
          m = if k < 5: Oxide elif k == 5: Bone else: Steel
        face(m,outer[k]-q,outer[k]+q,outer[k+1]+q,outer[k+1]-q,mid)
        face(Copper,inner[k]-q,inner[k]+q,inner[k+1]+q,inner[k+1]-q,mid)
        face(m,outer[k]+q,inner[k]+q,inner[k+1]+q,outer[k+1]+q,mid)
        face(m,outer[k]-q,inner[k]-q,inner[k+1]-q,outer[k+1]-q,mid)
        if k mod 3 == 1: slab(Amber,outer[k].x+0.003,outer[k].y,0,0.02,0.03,0.05)
      face(Copper,outer[16]-v(0,0,0.03),outer[16]+v(0,0,0.03),inner[16]+v(0,0,0.03),inner[16]-v(0,0,0.03),v(0.2,2,0))
      slab(Concrete,0.42,0.05,0,0.2,0.3,0.24,0.6)
  lathe(Cyan,0,0,[(0.035,0.35),(0.055,1.2),(0.03,2.2),(0.0,2.4)],8)
  lathe(Glass,0,0,[(0.11,0.34),(0.09,0.62),(0.075,0.66)],8)
  for y in [0.72,1.3,1.86]:
    lathe(Steel,0,0,[(0.30,y),(0.31,y+0.02),(0.30,y+0.05),(0.25,y+0.05),(0.24,y+0.02),(0.25,y),(0.30,y)],24)
    lathe(Cyan,0,0,[(0.247,y+0.045),(0.24,y+0.02)],24)

proc habitat(tower: bool) =
  footing(0.94,0.05)
  if tower:
    slab(Concrete,-0.12,0.05,-0.08,0.52,0.82,0.5,0.86,0.02)
    slab(Steel,-0.12,0.86,-0.08,0.36,0.05,0.35,0.9)
    greebles(-0.12,0.91,-0.08,0.32,0.3,7)
    for y in 0..3:
      let k = 0.2+0.17*y.float
      let s = 1-0.028*y.float
      slab(Steel,-0.12,k-0.055,-0.08,0.58*s,0.016,0.56*s)
      portholes(-0.36*s,0.19-0.012*y.float,0.12*s,0.19-0.012*y.float,k,5,0.018)
      at move(-0.12,0,-0.08)*turn(PI/2): portholes(-0.2*s,0.28*s,0.2*s,0.28*s,k,4,0.018)
    slab(Oxide,0.27,0.05,0.12,0.34,0.36,0.46,0.86,0.02)
    slab(Bone,0.27,0.405,0.12,0.25,0.04,0.36,0.9)
    portholes(0.13,0.352,0.41,0.352,0.24,3)
    tube(Copper,[v(0.2,0.05,-0.3),v(0.2,0.66,-0.27),v(0.1,0.74,-0.2)],0.022,8)
    mast(-0.26,0.9,-0.22,0.3)
    at move(-0.12,0.05,0.38): hull(Copper,Steel,0.18,0.13,0.4,0,3)
  else:
    slab(Concrete,0,0.05,-0.02,0.76,0.25,0.84,0.93,0.02)
    portholes(-0.31,0.401,0.31,0.401,0.17,5)
    for s in [-1.0,1.0]:
      at turn(s*PI/2): portholes(-0.33,0.371,0.33,0.371,0.17,6)
    at move(0,0.29,-0.02): hull(Copper,Oxide,0.68,0.36,0.86,0,7)
    slab(Bone,0,0.27,-0.02,0.78,0.03,0.84,0.98)
    slab(Steel,0.0,0.59,-0.12,0.15,0.13,0.23,0.8)
    slab(Amber,0.0,0.65,0.0,0.09,0.03,0.012)
    stack(0.14,-0.28,0.5,0.24,0.027)
    for s in [-1.0,1.0]: slab(Concrete,s*0.4,0.03,0.2,0.08,0.23,0.09,0.6)
    tube(Copper,[v(0.41,0.05,-0.3),v(0.41,0.31,-0.3),v(0.3,0.42,-0.26)],0.018,7)
  slab(Steel,0.1,0.05,0.43,0.15,0.1,0.05)

forge "habitat", 10, false: habitat(false)
forge "tenement", 9, false: habitat(true)

forge "petrel", 11, false:
  # A blunt tug: cargo barge below, wheelhouse off to one side.
  slab(Oxide,0,0.22,-0.02,0.42,0.13,0.86,1.06,0.02)
  slab(Bone,0,0.35,-0.02,0.44,0.05,0.9,0.96)
  slab(Steel,0,0.40,-0.1,0.38,0.09,0.62,0.84,0.02)
  slab(Oxide,0,0.23,0.45,0.36,0.14,0.12,0.7,0.02)
  slab(Steel,0.1,0.40,0.27,0.17,0.13,0.2,0.82,0.016)
  slab(Glass,0.1,0.455,0.29,0.165,0.04,0.2,0.94)
  greebles(0,0.485,-0.12,0.32,0.5,12)
  for s in [-1.0,1.0]:
    for z in [-0.3,0.28]:
      tube(Steel,[v(s*0.2,0.3,z),v(s*0.36,0.3,z)],0.035,8)
      lathe(Steel,s*0.4,z,[(0.05,0.16),(0.085,0.2),(0.095,0.34),(0.07,0.4),(0.0,0.41)],12)
      lathe(Amber,s*0.4,z,[(0.0,0.17),(0.048,0.163)],10)
      lathe(Ochre,s*0.4,z,[(0.099,0.27),(0.099,0.295)],12)
      tube(Steel,[v(s*0.26,0.24,z*0.8),v(s*0.35,0.02,z*0.95)],0.016,6)
      slab(Steel,s*0.35,-0.05,z*0.95,0.11,0.07,0.11,0.8)
    portholes(s*0.226,-0.3,s*0.226,0.2,0.3,5,0.014)
  mast(-0.12,0.48,0.2,0.17)

forge "tender", 12, false:
  slab(Ochre,0,0.12,-0.06,0.24,0.12,0.42,0.86,0.018)
  slab(Steel,0,0.05,-0.05,0.19,0.08,0.36)
  slab(Glass,0,0.15,0.165,0.15,0.07,0.08,0.7)
  for s in [-1.0,1.0]:
    for z in [-0.2,0.12]:
      tube(Steel,[v(s*0.1,0.17,z),v(s*0.25,0.19,z)],0.014,6)
      lathe(Soot,s*0.29,z,[(0.075,0.15),(0.082,0.17),(0.082,0.22),(0.07,0.235),(0.06,0.22),(0.06,0.16)],12)
      lathe(Cyan,s*0.29,z,[(0.0,0.172),(0.058,0.17)],10)
  truss(v(0,0.24,-0.14),v(0,0.34,0.24),0.016,4)
  tube(Soot,[v(0,0.34,0.24),v(0,0.16,0.28)],0.005,4)
  slab(Amber,0,0.24,-0.24,0.04,0.025,0.02)

forge "staging", 13, false:
  for s in [(-1.0,-1.0),(1.0,-1.0),(1.0,1.0),(-1.0,1.0)]:
    tube(Ochre,[v(s[0]*0.47,-0.2,s[1]*0.47),v(s[0]*0.47,0.62,s[1]*0.47)],0.012,5)
    slab(Amber,s[0]*0.47,0.62,s[1]*0.47,0.025,0.025,0.025)
  for i in 0..3:
    at turn(PI/2*i.float):
      for y in [0.24,0.5]: tube(Steel,[v(-0.47,y,0.47),v(0.47,y,0.47)],0.008,4)
      tube(Steel,[v(-0.47,0.0,0.47),v(0.47,0.5,0.47)],0.006,4)
      if i mod 2 == 0: slab(Bark,0,0.245,0.43,0.9,0.012,0.09)

proc blade(m: int, a, b, c: Vec3) =
  ## Leaves are visible from both sides.
  let n = normalize(cross(b-a,c-a))
  tri(m,a,b,c,n,n,n)
  tri(m,a,c,b,-n,-n,-n)

forge "coralfan", 14, false:
  for i in 0..4:
    let
      x = rnd(-0.36,0.36)
      z = rnd(-0.36,0.36)
      h = rnd(0.22,0.46)
      lean = rnd(-0.07,0.07)
    tube(Bark,[v(x,-0.1,z),v(x+lean,h*0.5,z),v(x+lean*0.4,h,z+lean)],0.016,5)
    for k in 0..12:
      let
        a = k.float*2.4
        y = h*(0.45+0.045*k.float)
        r = rnd(0.08,0.17)
        o = v(x+lean*0.6,y,z)
      blade((if k mod 4 == 0: Bark else: Coral),o,o+v(r*cos(a-0.35),r*0.62,r*sin(a-0.35)),o+v(r*cos(a+0.35),r*0.5,r*sin(a+0.35)))

forge "tidereed", 15, false:
  for i in 0..15:
    let
      x = rnd(-0.42,0.42)
      z = rnd(-0.42,0.42)
      h = rnd(0.12,0.38)
      a = rnd(0,TAU)
      b = v(x+h*0.35*cos(a),h,z+h*0.35*sin(a))
      w = v(-0.02*sin(a),0,0.02*cos(a))
      k = v(x+h*0.08*cos(a),h*0.6,z+h*0.08*sin(a))
    blade(Moss,v(x,-0.04,z)-w,v(x,-0.04,z)+w,k)
    blade(Moss,k-w*0.7,k+w*0.7,b)
    if i mod 3 == 0: lathe(Coral,b.x,b.z,[(0.0,h-0.02),(0.018,h),(0.0,h+0.045)],5)

forge "crags", 16, false:
  for i in 0..6:
    at move(rnd(-0.36,0.36),-0.12,rnd(-0.36,0.36))*turn(rnd(0,6))*rotateZ(rnd(0.15,0.65).float32):
      slab(Rock,0,0,0,rnd(0.1,0.25),rnd(0.18,0.55),rnd(0.07,0.17),rnd(0.35,0.75),0.03)

forge "vein", 17, false:
  for i in 0..4:
    at move(rnd(-0.3,0.3),-0.14,rnd(-0.3,0.3))*turn(rnd(0,6))*rotateZ(rnd(-0.4,0.4).float32):
      slab(Rock,0,0,0,rnd(0.16,0.3),rnd(0.16,0.24),rnd(0.14,0.2),0.7,0.03)
  for i in 0..8:
    at move(rnd(-0.26,0.26),-0.03,rnd(-0.26,0.26))*rotateZ(rnd(-0.5,0.5).float32)*rotateX(rnd(-0.5,0.5).float32):
      let h = rnd(0.14,0.42)
      lathe(Crystal,0,0,[(0.03,0.0),(0.045,h*0.7),(0.0,h)],5,false)

forge "beam", 19, false:
  lathe(Cyan,0,0,[(0.10,0.0),(0.012,1.0)],10)

var
  data: seq[array[4, uint8]]
  table = "# Generated by foundry.nim.\nfunc meshStart(m: 0 .. 20): 0 .. 262144 =\n"
  counts = "\nfunc meshCount(m: 0 .. 20): 0 .. 60000 =\n"
  heights = "\nfunc meshTop(m: 0 .. 20): 0 .. 4000 =\n"
  follows = "\nfunc meshFollows(m: 0 .. 20): bool =\n"
  total = 0
for m in models:
  var top = 0.0'f32
  for a in m.verts:
    top = max(top,a.p.y)
    var n = a.n/(abs(a.n.x)+abs(a.n.y)+abs(a.n.z))
    if n.y < 0:
      let x = n.x
      n.x = (1-abs(n.z))*(if x < 0: -1'f32 else: 1'f32)
      n.z = (1-abs(x))*(if n.z < 0: -1'f32 else: 1'f32)
    func u16(f: float32): uint16 = uint16(clamp(round((f+1)*16384),0,65535))
    func u8(f: float32): uint8 = uint8(clamp(round(f*255),0,255))
    let
      x = a.p.x.u16
      y = a.p.y.u16
      z = a.p.z.u16
    data.add [uint8(x shr 8),uint8(x and 255),uint8(y shr 8),uint8(y and 255)]
    data.add [uint8(z shr 8),uint8(z and 255),u8(n.x*0.5+0.5),u8(n.z*0.5+0.5)]
    data.add [uint8(a.mat*10),u8(a.ao),0'u8,255'u8]
  table.add &"  if m == {m.id}: return {total}\n"
  counts.add &"  if m == {m.id}: return {m.verts.len}\n"
  heights.add &"  if m == {m.id}: return {int(top*1000)+20}\n"
  if m.follow: follows.add &"  if m == {m.id}: return true\n"
  echo &"{m.name:10} {m.verts.len div 3:6} triangles"
  total += m.verts.len
while data.len mod Wide != 0: data.add [0'u8,0,0,255]
writeFile(root & "foundry.png",encodePng(Wide,data.len div Wide,4,data[0].addr,data.len*4))
writeFile(root & "castings.nifty",table & "  return 0\n" & counts & "  return 0\n" & heights & "  return 0\n" & follows & "  return false\n")
echo total, " vertices, ", Wide, " x ", data.len div Wide
