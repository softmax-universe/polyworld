import
  std/[json, os, sets, tables],
  chroma, gltf, vmath,
  polyworld/chargen,
  ../../games/light_vs_dark/[assets, content, factions]

const
  ArtRoot = currentSourcePath().parentDir.parentDir.parentDir.parentDir / "polyworld_art"
  Library = ArtRoot / "characters/chargen"
  OutputRoot = ArtRoot / "characters/mounts/source/lizard-rider"

proc removeHiddenMeshes(node: Node, removed: var seq[string]) =
  ## Omits runtime-hidden surfaces from the portable assembled character.
  var children: seq[Node]
  for child in node.nodes:
    if child.mesh != nil and not child.visible:
      doAssert child.nodes.len == 0
      removed.add child.name
    else:
      removeHiddenMeshes(child, removed)
      children.add child
  node.nodes = children

proc evaluatedBounds(root: Node): AABounds =
  ## Measures the assembled skin in its authored rest pose.
  result = AABounds(min: vec3(float32.high), max: vec3(float32.low))
  for node in root.walkNodes:
    if node.mesh == nil or not node.visible:
      continue
    let joints = root.skinMatrices(node)
    for primitive in node.mesh.primitives:
      for i, point in primitive.points:
        var posed = point
        if joints.len > 0:
          posed = vec3(0)
          for j in 0 ..< 4:
            let weight = primitive.jointWeights[i][j]
            if weight != 0:
              posed += joints[primitive.jointIds[i][j].int] * point * weight
        let position = node.mat * posed
        result.min = min(result.min, position)
        result.max = max(result.max, position)

proc verifyRoundTrip(source: GltfFile, path: string): JsonNode =
  ## Compares the standalone export against freshly assembled runtime data.
  let
    copy = readGltfFile(path)
    originalNodes = partNodes(source.root)
    copiedNodes = partNodes(copy.root)
  doAssert originalNodes.len == copiedNodes.len
  doAssert copy.root.animations.len == 0
  var vertices, primitives, checkedTextures = 0
  for name, original in originalNodes:
    doAssert name in copiedNodes, name
    let duplicate = copiedNodes[name]
    doAssert original.visible == duplicate.visible, name
    doAssert original.pos == duplicate.pos, name
    doAssert original.rot == duplicate.rot, name
    doAssert original.scale == duplicate.scale, name
    doAssert original.skin.joints.len == duplicate.skin.joints.len, name
    doAssert original.skin.inverseBindMatrices ==
      duplicate.skin.inverseBindMatrices, name
    for i, joint in original.skin.joints:
      let other = duplicate.skin.joints[i]
      doAssert joint.name == other.name, name
      doAssert joint.basePos == other.basePos, name
      doAssert joint.baseRot == other.baseRot, name
      doAssert joint.baseScale == other.baseScale, name
    doAssert original.mesh.primitives.len == duplicate.mesh.primitives.len
    for i, primitive in original.mesh.primitives:
      let other = duplicate.mesh.primitives[i]
      doAssert primitive.points == other.points, name & " positions"
      doAssert primitive.normals == other.normals, name & " normals"
      doAssert primitive.uvs == other.uvs, name & " UV"
      doAssert primitive.jointIds == other.jointIds, name & " joints"
      doAssert primitive.jointWeights == other.jointWeights, name & " weights"
      doAssert primitive.indices16 == other.indices16, name & " indices16"
      doAssert primitive.indices32 == other.indices32, name & " indices32"
      let a = primitive.material
      let b = other.material
      doAssert a.baseColorFactor == b.baseColorFactor, name & " color"
      doAssert a.unlit == b.unlit, name & " unlit"
      doAssert a.alphaMode == b.alphaMode, name & " alpha"
      doAssert a.alphaCutoff == b.alphaCutoff, name & " cutoff"
      if not a.baseColorPlaceholder:
        doAssert a.baseColor.width == b.baseColor.width
        doAssert a.baseColor.height == b.baseColor.height
        doAssert a.baseColor.data == b.baseColor.data, name & " pixels"
        inc checkedTextures
      vertices += primitive.points.len
      inc primitives
  result = %*{"status": "PASS", "meshes": originalNodes.len,
    "primitives": primitives, "vertices": vertices,
    "facialTexturePrimitives": checkedTextures,
    "checks": ["exact positions and normals", "exact UVs and indices",
      "exact joint ids and weights", "exact inverse bind matrices",
      "exact canonical joint names and rest transforms",
      "exact materials, unlit, alpha mode and facial PNG pixels",
      "exact visibility; hidden meshes omitted", "no animation clips"]}

let
  manifest = readManifest(Library)
  rgb = PeterRiver.skinRgb()
var preset = Preset(name: "Lizard rider parts", pose: "A_TPose",
  group: "Lizard rider", hairColor: "Dark brown", pupilColor: "Amber",
  hatColor: "Red", skin: 1)
for category in manifest.categories:
  preset.parts.add PresetPart(category: category.key, item: "None")
for choice in [
    ("Body", "Gota base"), ("Face", "Base"),
    ("Eyes", "Monster 05 Viper"), ("Mouth", "02 Confident smirk"),
    ("Nose", "Tiny"), ("Ears", "Elf"), ("Brow", "02 Confident"),
    ("Chest", "Gota Druid Warden bark mantle"),
    ("Headgear", "Gota Arcanist circlet"),
    ("Leg", "Gota Demon Hunter leggings"),
    ("Foot", "Gota Demon Hunter boots"),
    ("Belt", "Gota Demon Hunter belt")]:
  for part in preset.parts.mitems:
    if part.category == choice[0]:
      part.item = choice[1]
let
  inventory = manifest.presetManifest(preset)
  file = readPresetCharacter(Library, manifest, preset, [])
  nodes = partNodes(file.root)
createDir(OutputRoot)

nodes.applySkin(inventory, color(rgb[0], rgb[1], rgb[2], 1))
var
  dependencies = @[manifest.rig, "manifest.json", manifest.skinPalette, manifest.hairPalette, manifest.pupilPalette, manifest.hatPalette]
  selected = newJArray()
  unlit: seq[string]
  removed: seq[string]
for category in inventory.categories:
  for item in category.items:
    selected.add %*{"category": category.key, "id": item.id,
      "name": item.name, "files": item.files, "nodes": item.nodes,
      "hides": item.hides, "attachmentBone": item.attachmentBone,
      "attachmentPivot": item.attachmentPivot,
      "attachmentRotation": item.attachmentRotation}
    dependencies.add item.files
    dependencies.add item.id & ".json"
    if item.texture.len > 0:
      dependencies.add item.texture
    if item.pupilMask.len > 0:
      dependencies.add item.pupilMask
    if category.key in ["Eyes", "Mouth", "Brow"]:
      for name in item.nodes:
        unlit.add name
        for primitive in nodes[name].mesh.primitives:
          primitive.material.unlit = true

removeHiddenMeshes(file.root, removed)
file.root.updateTransforms()
let outputPath = OutputRoot / "rider-parts.glb"
file.root.writeGLB(outputPath)
writeFile(OutputRoot / "rider-parts-roundtrip.json",
  pretty(verifyRoundTrip(file, outputPath)))
var
  boneNames: seq[string]
  meshNames: seq[string]
  skinNames: seq[string]
  triangles = 0
  uniqueDependencies = initHashSet[string]()
  dependencyPaths: seq[string]
for node in file.root.walkNodes:
  if node.mesh == nil:
    boneNames.add node.name
  else:
    meshNames.add node.name
    if node.name in inventory.skinNodes:
      skinNames.add node.name
    for primitive in node.mesh.primitives:
      triangles += (primitive.indices16.len + primitive.indices32.len) div 3
for path in dependencies:
  if path notin uniqueDependencies:
    uniqueDependencies.incl path
    dependencyPaths.add Library / path
let bounds = file.root.evaluatedBounds()
writeFile(OutputRoot / "rider-parts.json", pretty(%*{
  "output": outputPath,
  "preset": preset.name,
  "faction": "PeterRiver",
  "skinRgb": rgb,
  "gameBodyHeight": UnitHeights[KnightUnit],
  "coordinateSystem": "glTF Y-up; front +Z; raw authored rest scale",
  "animations": newJArray(),
  "triangles": triangles,
  "boundsMin": [bounds.min.x, bounds.min.y, bounds.min.z],
  "boundsMax": [bounds.max.x, bounds.max.y, bounds.max.z],
  "rigNodes": boneNames,
  "meshNodes": meshNames,
  "unlitParts": unlit,
  "skinNodes": skinNames,
  "omittedHiddenMeshes": removed,
  "selectedParts": selected,
  "dependencies": dependencyPaths
}))
echo outputPath
echo "Meshes: ", meshNames.len, "; triangles: ", triangles

writeFile(OutputRoot / "rider-preset.json", pretty(%*preset))
writeFile(OutputRoot / "rider-dependencies.json", pretty(%*dependencyPaths))
