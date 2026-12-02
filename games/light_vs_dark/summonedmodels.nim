import
  std/math,
  chroma, gltf, pixie, vmath,
  polyworld/characters,
  content

proc summonMaterial(name: string, tint: Color): Material =
  ## Creates a matte solid material without external texture dependencies.
  let white = newImage(1, 1)
  white.fill(color(1, 1, 1, 1))
  Material(name: name, baseColor: white, baseColorFactor: tint,
    baseColorSampler: defaultTextureSampler(), roughnessFactor: 1,
    alphaMode: OpaqueAlphaMode)

proc summonNode(name: string, at = vec3(0)): Node =
  ## Initializes both live and rest transforms for animated model parts.
  Node(name: name, visible: true, baseVisible: true,
    pos: at, basePos: at, scale: vec3(1), baseScale: vec3(1),
    rot: quat(0, 0, 0, 1), baseRot: quat(0, 0, 0, 1))

proc triangle(primitive: Primitive, a, b, c: Vec3) =
  ## Emits one flat-shaded outward face.
  let normal = normalize(cross(b - a, c - a))
  for point in [a, b, c]:
    primitive.indices32.add primitive.points.len.uint32
    primitive.points.add point
    primitive.normals.add normal
    primitive.uvs.add vec2(0)

proc solid(parent: Node, name: string, material: Material): Primitive =
  ## Adds an independently posed primitive beneath its owning part.
  result = Primitive(material: material, mode: TrianglesMode)
  let node = summonNode(name)
  node.mesh = Mesh(name: name, primitives: @[result])
  parent.nodes.add node

proc ellipsoid(parent: Node, name: string, center, size: Vec3,
    material: Material) =
  ## Builds a small faceted ellipsoid with a closed top and bottom.
  const
    Sides = 10
    Rings = 6
  let primitive = parent.solid(name, material)
  proc point(ring, side: int): Vec3 =
    ## Samples one latitude around the local Y axis.
    let
      latitude = PI.float32 * ring.float32 / Rings.float32
      longitude = PI.float32 * 2 * side.float32 / Sides.float32
    center + vec3(sin(latitude) * cos(longitude), cos(latitude),
      sin(latitude) * sin(longitude)) * size
  for ring in 0 ..< Rings:
    for side in 0 ..< Sides:
      let
        a = point(ring, side)
        b = point(ring, side + 1)
        c = point(ring + 1, side + 1)
        d = point(ring + 1, side)
      if ring > 0:
        primitive.triangle(a, b, c)
      if ring < Rings - 1:
        primitive.triangle(a, c, d)

proc bone(parent: Node, name: string, a, b: Vec3, radius: float32,
    material: Material) =
  ## Connects two points with a closed six-sided bone or leg segment.
  const Sides = 6
  let
    primitive = parent.solid(name, material)
    direction = normalize(b - a)
    reference =
      if abs(direction.y) > 0.9'f: vec3(1, 0, 0)
      else: vec3(0, 1, 0)
    x = normalize(cross(direction, reference)) * radius
    z = cross(direction, x)
  for side in 0 ..< Sides:
    let
      angleA = side.float32 * PI.float32 * 2 / Sides.float32
      angleB = (side + 1).float32 * PI.float32 * 2 / Sides.float32
      rimA = x * cos(angleA) + z * sin(angleA)
      rimB = x * cos(angleB) + z * sin(angleB)
    primitive.triangle(a + rimA, b + rimB, b + rimA)
    primitive.triangle(a + rimA, a + rimB, b + rimB)
    primitive.triangle(a, a + rimB, a + rimA)
    primitive.triangle(b, b + rimA, b + rimB)

proc skeleton(root: Node, team: Material): seq[Node] =
  ## Builds visible ribs, skull sockets, pelvis, and articulated long bones.
  let
    ivory = summonMaterial("Aged bone", color(0.84, 0.81, 0.65, 1))
    dark = summonMaterial("Skull sockets", color(0.045, 0.035, 0.04, 1))
  root.ellipsoid("Skull", vec3(0, 1.03, 0), vec3(0.145, 0.175, 0.13), ivory)
  root.ellipsoid("Jaw", vec3(0, 0.91, -0.025),
    vec3(0.11, 0.045, 0.09), ivory)
  for side in [-1'f, 1'f]:
    root.ellipsoid("Eye socket", vec3(side * 0.06, 1.05, -0.118),
      vec3(0.042, 0.046, 0.018), dark)
    root.ellipsoid("Soul eye", vec3(side * 0.06, 1.05, -0.133),
      vec3(0.014, 0.018, 0.008), team)
  root.ellipsoid("Nose socket", vec3(0, 0.98, -0.126),
    vec3(0.019, 0.027, 0.012), dark)
  root.bone("Spine", vec3(0, 0.48, 0), vec3(0, 0.9, 0), 0.034, ivory)
  root.ellipsoid("Pelvis", vec3(0, 0.48, 0),
    vec3(0.15, 0.075, 0.08), ivory)
  root.bone("Shoulders", vec3(-0.21, 0.83, 0),
    vec3(0.21, 0.83, 0), 0.033, ivory)
  for row in 0 ..< 4:
    let
      y = 0.79'f - row.float32 * 0.06
      width = 0.16'f - row.float32 * 0.014
    for side in [-1'f, 1'f]:
      root.bone("Rib back", vec3(0, y + 0.02, 0.025),
        vec3(side * width, y, 0), 0.018, ivory)
      root.bone("Rib front", vec3(side * width, y, 0),
        vec3(side * 0.025, y - 0.02, -0.075), 0.018, ivory)
  root.ellipsoid("Summoner seal", vec3(0, 0.76, -0.085),
    vec3(0.035, 0.043, 0.012), team)
  for side in [-1'f, 1'f]:
    let arm = summonNode("Arm", vec3(side * 0.21, 0.83, 0))
    arm.bone("Upper arm", vec3(0), vec3(side * 0.07, -0.22, 0),
      0.027, ivory)
    arm.bone("Forearm", vec3(side * 0.07, -0.22, 0),
      vec3(side * 0.09, -0.42, -0.06), 0.025, ivory)
    arm.ellipsoid("Hand", vec3(side * 0.09, -0.43, -0.06),
      vec3(0.04, 0.045, 0.04), ivory)
    root.nodes.add arm
    result.add arm
    let leg = summonNode("Leg", vec3(side * 0.1, 0.48, 0))
    leg.bone("Thigh", vec3(0), vec3(side * 0.035, -0.22, 0.015),
      0.032, ivory)
    leg.bone("Shin", vec3(side * 0.035, -0.22, 0.015),
      vec3(side * 0.02, -0.43, 0), 0.027, ivory)
    leg.ellipsoid("Foot", vec3(side * 0.02, -0.45, -0.045),
      vec3(0.05, 0.035, 0.09), ivory)
    root.nodes.add leg
    result.add leg

proc spider(root: Node, team: Material): seq[Node] =
  ## Builds an eight-legged arachnid with fangs and an owner-colored abdomen.
  let
    shell = summonMaterial("Spider shell", color(0.16, 0.095, 0.21, 1))
    legs = summonMaterial("Spider legs", color(0.075, 0.055, 0.11, 1))
    fang = summonMaterial("Spider fangs", color(0.79, 0.74, 0.61, 1))
  root.ellipsoid("Abdomen", vec3(0, 0.36, 0.2),
    vec3(0.34, 0.25, 0.41), shell)
  root.ellipsoid("Abdomen marking", vec3(0, 0.56, 0.18),
    vec3(0.14, 0.055, 0.22), team)
  root.ellipsoid("Thorax", vec3(0, 0.3, -0.22),
    vec3(0.25, 0.19, 0.26), shell)
  root.ellipsoid("Head", vec3(0, 0.3, -0.46),
    vec3(0.2, 0.16, 0.15), legs)
  for side in [-1'f, 1'f]:
    for row in 0 ..< 3:
      root.ellipsoid("Eye", vec3(side * (0.045'f + row.float32 * 0.048),
        0.35'f + row.float32 * 0.025, -0.587'f + row.float32 * 0.016),
        vec3(0.026, 0.029, 0.018), team)
    root.bone("Fang", vec3(side * 0.08, 0.27, -0.55),
      vec3(side * 0.1, 0.11, -0.65), 0.028, fang)
    for index in 0 ..< 4:
      let
        spread = -0.63'f + index.float32 * 0.4
        leg = summonNode("Spider leg", vec3(side * 0.16, 0.3,
          -0.3'f + index.float32 * 0.14))
        knee = vec3(side * 0.41, 0.13, spread * 0.38)
        foot = vec3(side * (0.62'f +
          (if index in 1 .. 2: 0.08'f else: 0'f)), -0.27, spread)
      leg.bone("Upper leg", vec3(0), knee, 0.037, legs)
      leg.bone("Lower leg", knee, foot, 0.027, legs)
      root.nodes.add leg
      result.add leg

proc rotation(clip: AnimationClip, node: Node, rotations: seq[Quat]) =
  ## Adds a short looping joint channel with evenly spaced keyframes.
  var times: seq[float32]
  for index in 0 ..< rotations.len:
    times.add clip.duration * index.float32 / (rotations.len - 1).float32
  clip.channels.add AnimationChannel(target: node, path: AnimRotation,
    interpolation: aiLinear, times: times, valuesQuat: rotations)

proc summonModel*(kind: UnitKind, rgb: array[3, float32],
    height: float32, names: openArray[string]): CharacterModel =
  ## Creates independently animated summoned creatures entirely in memory.
  let
    root = summonNode($kind)
    team = summonMaterial("Summoner color", color(rgb[0], rgb[1], rgb[2], 1))
    limbs =
      if kind == SpiderUnit: root.spider(team)
      else: root.skeleton(team)
  for name in names:
    let clip = AnimationClip(name: name, duration: 1)
    case name
    of "Jog_Fwd_Loop":
      clip.duration = 0.65
      for index, limb in limbs:
        let phase =
          if kind == SpiderUnit:
            if index mod 2 == 0: 1'f else: -1'f
          else:
            if index in [0, 3]: 1'f else: -1'f
        let angle = if kind == SpiderUnit: 0.2'f else: 0.45'f
        let axis = if kind == SpiderUnit: vec3(0, 1, 0) else: vec3(1, 0, 0)
        clip.rotation(limb, @[fromAxisAngle(axis, phase * angle),
          fromAxisAngle(axis, -phase * angle),
          fromAxisAngle(axis, phase * angle)])
    of "Sword_Attack", "Spell_Simple_Shoot", "Interact", "Pistol_Shoot":
      clip.duration = 0.7
      if kind == SpiderUnit:
        clip.rotation(root, @[quatRotateX(0'f), quatRotateX(-0.2'f),
          quatRotateX(0.16'f), quatRotateX(0'f)])
      else:
        for index in [0, 2]:
          clip.rotation(limbs[index], @[quatRotateX(0'f),
            quatRotateX(-1.3'f), quatRotateX(-0.2'f), quatRotateX(0'f)])
    of "Death01":
      clip.rotation(root, @[quatRotateX(0'f), quatRotateX(PI.float32 / 2)])
    else:
      discard
    root.animations.add clip
  result = loadCharacterModel(GltfFile(root: root), height)
  discard result.mergeCharacterParts()
  # These meshes face -Z in their authored pose. Unit yaw zero faces +Z.
  result.baseTransform = rotateY(PI.float32) * result.baseTransform
