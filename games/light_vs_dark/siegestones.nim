import
  std/math,
  gltf, vmath

const
  SiegeStoneName* = "siege_stone"
  ProjectileMesh = "Removable stone projectile"
  ProjectileSocket = "Projectile"

type
  SiegeStoneError* = object of CatchableError
  SiegeStone* = object
    node*: Node
    radius*: float32
    sourceOrigin*: Vec3

proc loadSiegeStone*(path: string, modelScale = 0.5'f): SiegeStone =
  ## Extracts the loaded stone around its socket for target-directed flight.
  if modelScale <= 0 or classify(modelScale) in {fcNan, fcInf, fcNegInf}:
    raise newException(SiegeStoneError, "Invalid siege stone model scale")
  var file: GltfFile
  try:
    file = readGltfFile(path)
  except IOError, GltfError:
    raise newException(SiegeStoneError,
      "Cannot read catapult stone: " & getCurrentExceptionMsg())
  let root = file.root
  var clip = -1
  for i, animation in root.animations:
    if animation.name == "Idle_Loop":
      clip = i
      break
    if animation.name == "Fire":
      clip = i
  if clip < 0:
    raise newException(SiegeStoneError, "Catapult has no loaded reference pose")
  root.activeClips = @[clip]
  root.animTime = 0
  root.updateAnimation(0)
  root.updateTransforms()
  var mesh, socket: Node
  for node in root.walkNodes:
    if node.name == ProjectileMesh:
      mesh = node
    if node.name == ProjectileSocket:
      socket = node
  if mesh == nil or mesh.mesh == nil or socket == nil:
    raise newException(SiegeStoneError, "Catapult stone or socket is missing")
  result.sourceOrigin = socket.mat.pos * modelScale
  result.node = Node(
    name: SiegeStoneName,
    visible: true,
    baseVisible: true,
    scale: vec3(1),
    baseScale: vec3(1),
    rot: quat(0, 0, 0, 1),
    baseRot: quat(0, 0, 0, 1),
    mesh: Mesh(name: SiegeStoneName)
  )
  let
    joints = root.skinMatrices(mesh)
    normal = mesh.mat.normalMatrix
  for source in mesh.mesh.primitives:
    if source.mode != TrianglesMode or
      source.normals.len != source.points.len or source.material == nil:
        raise newException(SiegeStoneError, "Invalid catapult stone geometry")
    if joints.len > 0 and
      (source.jointIds.len != source.points.len or
      source.jointWeights.len != source.points.len):
        raise newException(SiegeStoneError, "Invalid catapult stone skin")
    let primitive = Primitive(
      mode: source.mode,
      material: source.material,
      uvs: source.uvs,
      uvs1: source.uvs1,
      colors: source.colors,
      indices16: source.indices16,
      indices32: source.indices32
    )
    for i, original in source.points:
      var
        point = vec4(original, 1)
        direction = vec4(source.normals[i], 0)
      if joints.len > 0:
        point = vec4(0)
        direction = vec4(0)
        for influence in 0 ..< 4:
          let weight = source.jointWeights[i][influence]
          if weight > 0:
            let joint = source.jointIds[i][influence].int
            if joint >= joints.len:
              raise newException(SiegeStoneError, "Invalid stone joint index")
            point += joints[joint] * vec4(original, 1) * weight
            direction += joints[joint] * vec4(source.normals[i], 0) * weight
      let
        position = (mesh.mat * point).xyz * modelScale - result.sourceOrigin
        transformed = normal * direction.xyz
      if transformed.length <= 0:
        raise newException(SiegeStoneError, "Degenerate catapult stone normal")
      primitive.points.add position
      primitive.normals.add transformed.normalize()
      result.radius = max(result.radius, position.length)
    result.node.mesh.primitives.add primitive
  if result.radius <= 0:
    raise newException(SiegeStoneError, "Catapult stone has no volume")
  result.node.updateTransforms()

proc siegeStoneNode*(path: string, modelScale = 0.5'f): Node =
  ## Returns the unskinned stone mesh ready for one shared prop upload.
  loadSiegeStone(path, modelScale).node
