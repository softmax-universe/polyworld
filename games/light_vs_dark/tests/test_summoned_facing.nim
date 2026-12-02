## Procedural summons face the direction the normal character transform moves.
import gltf, vmath
import ../[assets, content, summonedmodels]

for kind in [SkeletonUnit, SpiderUnit]:
  let
    model = summonModel(kind, [0.2'f32, 0.5'f32, 0.2'f32],
      UnitHeights[kind], CharacterClips)
    root = model.file.root
    face = if kind == SkeletonUnit: "Eye socket" else: "Eye"
    origin = model.baseTransform * vec3(0)
  root.updateTransforms(model.baseTransform)
  var faceVertices = 0
  for node in root.walkNodes:
    if node.name == face:
      for primitive in node.mesh.primitives:
        for point in primitive.points:
          doAssert (node.mat * point).z > origin.z
          inc faceVertices
  doAssert faceVertices > 0

echo "Skeleton and Spider models face forward"
