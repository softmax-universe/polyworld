import
  std/[math, os],
  gltf, vmath,
  polyworld/common,
  ../siegestones

let
  path =
    if paramCount() > 0:
      paramStr(1)
    else:
      DataRoot / "vehicles/catapult-game.glb"
  stone = loadSiegeStone(path)
  full = loadSiegeStone(path, 1)
  original = readGltfFile(path)
var
  source: Node
  points, triangles, sourceTriangles: int
  center = vec3(0)
for node in original.root.walkNodes:
  if node.name == "Removable stone projectile":
    source = node
doAssert source != nil
doAssert stone.node.name == SiegeStoneName
doAssert stone.node.skin == nil
doAssert stone.node.animations.len == 0
doAssert stone.node.nodes.len == 0
doAssert stone.node.mesh.primitives.len == source.mesh.primitives.len
doAssert stone.radius > 0.14 and stone.radius < 0.2
doAssert abs(full.radius - stone.radius * 2) < 0.00001
doAssert (full.sourceOrigin - stone.sourceOrigin * 2).length < 0.00001
for i, primitive in stone.node.mesh.primitives:
  let expected = source.mesh.primitives[i]
  doAssert primitive.jointIds.len == 0
  doAssert primitive.jointWeights.len == 0
  doAssert primitive.points.len == expected.points.len
  doAssert primitive.normals.len == primitive.points.len
  doAssert primitive.indices16 == expected.indices16
  doAssert primitive.indices32 == expected.indices32
  doAssert primitive.uvs == expected.uvs
  doAssert primitive.material.baseColorFactor ==
    expected.material.baseColorFactor
  doAssert primitive.material.roughnessFactor ==
    expected.material.roughnessFactor
  triangles += (primitive.indices16.len + primitive.indices32.len) div 3
  sourceTriangles += (expected.indices16.len + expected.indices32.len) div 3
  for j, point in primitive.points:
    center += point
    inc points
    for axis in 0 ..< 3:
      doAssert classify(point[axis]) notin {fcNan, fcInf, fcNegInf}
      doAssert classify(primitive.normals[j][axis]) notin
        {fcNan, fcInf, fcNegInf}
    doAssert abs(primitive.normals[j].length - 1) < 0.00001
    doAssert (full.node.mesh.primitives[i].points[j] -
      point * 2).length < 0.00001
doAssert triangles == sourceTriangles and triangles == 80
doAssert points > 0
doAssert (center / points.float32).length < 0.00001
var rejected = false
try:
  discard loadSiegeStone(path, 0)
except SiegeStoneError:
  rejected = true
doAssert rejected
echo "Target-directed stone preserves the original 80 triangles and shading"
