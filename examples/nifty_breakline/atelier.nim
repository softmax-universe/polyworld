## Small garment construction helpers. Author in metres about the standing
## character, then transform every point back into the original bind space.
import std/[math, strutils], gltf, pixie, vmath
export gltf, pixie, vmath

type
  Binding* = object
    ids*: JointIds
    weights*: Vec4
  Garment* = ref object
    body*, node*: Node
    toWorld, toBind: Mat4

proc world*(g: Garment, p: Vec3): Vec3 = g.toWorld * p

proc garment*(root: Node, name: string): Garment =
  var body: Node
  for n in root.walkNodes:
    if n.name == "Body": body = n
  doAssert body != nil
  let
    rig = body.skin
    frame = rig.joints[0].mat * rig.inverseBindMatrices[0]
    node = Node(name: name, mesh: Mesh(name: name), skin: rig,
      visible: true, baseVisible: true, scale: vec3(1), baseScale: vec3(1),
      rot: quat(0,0,0,1), baseRot: quat(0,0,0,1))
  root.nodes.add node
  result = Garment(body: body, node: node, toWorld: frame, toBind: inverse(frame))

proc joint(g: Garment, name: string): uint16 =
  let full = if name.startsWith("J_"): name else: "J_Bip_" & name
  for i,j in g.body.skin.joints:
    if j.name == full: return i.uint16
  raise newException(ValueError, "Missing rig joint " & full)

proc rigid*(g: Garment, name: string): Binding =
  result.ids[0] = g.joint(name)
  result.weights.x = 1

proc blend*(g: Garment, a,b: string, t: float32): Binding =
  let u = clamp(t, 0'f, 1'f)
  result.ids[0] = g.joint(a)
  result.ids[1] = g.joint(b)
  result.weights = vec4(1-u,u,0,0)

proc mask*(g: Garment, covered: proc(p: Vec3): bool) =
  ## Strip hidden skin triangles to avoid breakthroughs at tight bends.
  for mesh in g.body.mesh.primitives:
    var kept: seq[uint16]
    let n = mesh.indices16.len + mesh.indices32.len
    template idx(i: int): int =
      (if mesh.indices16.len > 0: int(mesh.indices16[i]) else: int(mesh.indices32[i]))
    for i in countup(0, n-3, 3):
      let a = idx(i)
      let b = idx(i+1)
      let c = idx(i+2)
      if not covered(g.world((mesh.points[a]+mesh.points[b]+mesh.points[c])/3)):
        kept.add [uint16(a), uint16(b), uint16(c)]
    mesh.indices16 = kept
    mesh.indices32.setLen(0)

proc fabric*(g: Garment, image: Image, name: string): Primitive =
  result = Primitive(mode: TrianglesMode, material: Material(
    name: name, baseColor: image, baseColorName: name & ".png",
    baseColorFactor: color(1,1,1,1), roughnessFactor: 0.84, doubleSided: true))
  g.node.mesh.primitives.add result

proc fabric*(g: Garment, hex: string, name = ""): Primitive =
  let label = if name.len > 0: name else: g.node.name & hex
  for m in g.node.mesh.primitives:
    if m.material.name == label: return m
  let tex = newImage(4,4)
  tex.fill(parseHex(hex.strip(chars = {'#'})))
  g.fabric(tex, label)

proc vert*(g: Garment, m: Primitive, pos, normal: Vec3, skin: Binding,
           uv = vec2(0)): int {.discardable.} =
  result = m.points.len
  doAssert result < 65535
  m.points.add g.toBind * pos
  m.normals.add normalize((g.toBind * vec4(normal, 0)).xyz)
  m.jointIds.add skin.ids
  m.jointWeights.add skin.weights
  m.uvs.add uv

proc tri*(m: Primitive, a,b,c: int) =
  m.indices16.add [uint16(a),uint16(b),uint16(c)]

proc quad*(m: Primitive, a,b,c,d: int) =
  m.tri(a,b,c)
  m.tri(a,c,d)

proc oval*(g: Garment, m: Primitive, center,radii: Vec3, skin: Binding,
           segments = 20, rings = 12, rot = mat4()) =
  for j in 0..rings:
    let v = j.float32/rings.float32
    let lat = (v-0.5)*PI.float32
    for i in 0..<segments:
      let u = i.float32/segments.float32
      let a = u*TAU.float32
      let unit = vec3(cos(lat)*sin(a),sin(lat),cos(lat)*cos(a))
      let k = g.vert(m, center+rot*(unit*radii), (rot*vec4(unit/radii,0)).xyz,
        skin, vec2(u,1-v))
      if j > 0:
        let prev = if i == 0: k+segments-1 else: k-1
        if j > 1: m.tri(prev-segments,k-segments,k)
        if j < rings: m.tri(prev-segments,k,prev)

proc tube*(g: Garment, m: Primitive, path: openArray[Vec3], radius: float32,
           skin: Binding, sides = 8) =
  var up = vec3(0,1,0)
  for i,p in path:
    let axis = normalize(path[min(i+1,path.high)]-path[max(0,i-1)])
    if abs(dot(up,axis)) > 0.999:
      up = if abs(axis.x) < 0.9: vec3(1,0,0) else: vec3(0,0,1)
    let right = normalize(cross(up,axis))
    up = cross(axis,right)
    for k in 0..<sides:
      let a = TAU.float32*k.float32/sides.float32
      let n = cos(a)*right + sin(a)*up
      let j = g.vert(m,p+n*radius,n,skin)
      if i > 0:
        let prev = if k == 0: j+sides-1 else: j-1
        m.quad(prev-sides,j-sides,j,prev)

proc badgeImage*(): Image =
  result = newImage(128,128)
  for y in 0..<128:
    for x in 0..<128:
      let p = vec2(x.float32-63.5,y.float32-63.5)/64
      let line = p.y + 0.098*sin(5*p.x)
      var c = color(1,0.47-0.4*p.y,0.15,1)
      if length(p) > 0.93 or abs(line-0.12) < 0.085 or abs(line-0.39)<0.055:
        c = color(1,0.97,0.86,1)
      elif line > 0.12:
        c = if line < 0.58: color(0.03,0.8,0.79,1) else: color(0.026,0.2,0.35,1)
      if length(p) <= 1.0: result[x,y] = c.rgbx
