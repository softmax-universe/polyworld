import
  chroma, gltf, pixie, vmath,
  polyworld/[characters, charactermeshes]

proc part(name: string, image: Image = nil): Node =
  ## Supplies UV corners and a center sample for a textured rigid part.
  Node(
    name: name, visible: true, baseVisible: true,
    rot: quat(), baseRot: quat(), scale: vec3(1), baseScale: vec3(1),
    mesh: Mesh(primitives: @[Primitive(
      mode: TrianglesMode,
      points: @[vec3(0), vec3(1, 0, 0), vec3(0, 1, 0)],
      normals: @[vec3(0, 0, 1), vec3(0, 0, 1), vec3(0, 0, 1)],
      uvs: @[vec2(0), vec2(1), vec2(0.5)],
      material: Material(baseColor: image, baseColorFactor: color(1, 1, 1, 1))
    )])
  )

let
  first = newImage(512, 512)
  second = newImage(512, 512)
for y in 0 ..< 512:
  for x in 0 ..< 512:
    first[x, y] = rgbx((x mod 256).uint8, (y mod 256).uint8, 31, 255)
    second[x, y] = rgbx(71, (x mod 256).uint8, (y mod 256).uint8, 255)
let
  root = Node(nodes: @[part("first", first), part("second", second), part("solid")],
    visible: true, baseVisible: true,
    rot: quat(), baseRot: quat(), scale: vec3(1), baseScale: vec3(1))
  firstMaterial = root.nodes[0].mesh.primitives[0].material
firstMaterial.unlit = true
firstMaterial.doubleSided = true
firstMaterial.alphaMode = MaskAlphaMode
firstMaterial.alphaCutoff = 0.4
firstMaterial.baseColorFactor = color(0.5, 0.75, 1, 1)
var defaultRejected = false
try:
  discard mergeCharacterMesh(root, [])
except CharacterMeshError:
  defaultRejected = true
doAssert defaultRejected, "The existing 512 default must still enforce padding."

let
  merged = mergeCharacterMesh(root, [], 2048)
  primitive = merged.mesh.primitives[0]
  atlas = primitive.material.baseColor
doAssert atlas.width == 2048 and atlas.height == 2048
doAssert primitive.points.len == 9
doAssert primitive.uvs[0] == vec2(4'f / 2048)
doAssert primitive.uvs[1] == vec2(516'f / 2048)
doAssert primitive.uvs[2] == vec2(260'f / 2048)
doAssert primitive.uvs[3] == vec2(524'f / 2048, 4'f / 2048)
doAssert primitive.uvs[5] == vec2(780'f / 2048, 260'f / 2048)
for y in 0 ..< 512:
  for x in 0 ..< 512:
    doAssert atlas[x + 4, y + 4] == first[x, y]
    doAssert atlas[x + 524, y + 4] == second[x, y]
for padding in 0 ..< 4:
  doAssert atlas[padding, 260] == first[0, 256]
  doAssert atlas[516 + padding, 260] == first[511, 256]
  doAssert atlas[260, padding] == first[256, 0]
  doAssert atlas[260, 516 + padding] == first[256, 511]
doAssert atlas[0, 0] == first[0, 0]
doAssert atlas[519, 519] == first[511, 511]
doAssert atlas[520, 0] == second[0, 0]
doAssert atlas[1039, 519] == second[511, 511]
doAssert primitive.colors[0] == firstMaterial.baseColorFactor.rgbx
doAssert primitive.uvs1[0] == vec2(1, 0.4)
doAssert primitive.tangents[0].w == 1
doAssert primitive.uvs1[3] == vec2(0, -1)
doAssert primitive.tangents[3].w == 0
doAssert primitive.uvs[6] == vec2(2047'f / 2048)
doAssert atlas[2047, 2047] == rgbx(255, 255, 255, 255)

let model = CharacterModel(file: GltfFile(root: root), baseTransform: mat4())
discard model.mergeCharacterParts(2048)
doAssert model.mergedMeshes[0].mesh.primitives[0].material.baseColor.width == 2048
for invalid in [-1, 0, 15]:
  var rejected = false
  try:
    discard mergeCharacterMesh(root, [], invalid)
  except CharacterMeshError:
    rejected = true
  doAssert rejected, "Invalid atlas size was accepted: " & $invalid

echo "Larger character atlases preserve pixels, padding, UVs, tint and render flags."
