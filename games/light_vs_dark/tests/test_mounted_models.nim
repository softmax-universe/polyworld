import
  std/[math, os, sets, sha1, strutils, tables],
  gltf, pixie, pixie/fileformats/png, vmath,
  polyworld/[assets, characters, chargen, common],
  ../[appearances, assets, content, factions, specialmodels],
  ../../../tools/assetpacks

const
  LancerPath = "characters/mounts/lizard-rider.glb"
  CatapultPath = "vehicles/catapult-game.glb"
  PackOutput = "tmp/lvd-mounted-model-test"

proc signature(material: Material): string =
  ## Captures values and texture pixels before another faction is loaded.
  result = $material.baseColorFactor & $material.unlit & $material.alphaMode
  if material.baseColor != nil:
    result.add $secureHash(material.baseColor.encodePng())

proc materials(model: CharacterModel): Table[string, seq[string]] =
  ## Snapshots all visible and hidden source materials for isolation checks.
  for name, node in partNodes(model.file.root):
    for primitive in node.mesh.primitives:
      result.mgetOrPut(name, @[]).add primitive.material.signature()

proc checkTint(model: CharacterModel, rgb: array[3, float32]) =
  ## Verifies the current mounted rider keeps the selected faction skin.
  let nodes = partNodes(model.file.root)
  var count: int
  for name, node in nodes:
    if not name.startsWith(MountedSkinPrefix):
      continue
    inc count
    for primitive in node.mesh.primitives:
      let tint = primitive.material.baseColorFactor
      doAssert abs(tint.r - rgb[0]) < 0.00001, name
      doAssert abs(tint.g - rgb[1]) < 0.00001, name
      doAssert abs(tint.b - rgb[2]) < 0.00001, name
  doAssert count >= 5, "Mounted rider must retain a modular face and limbs."

proc checkCloth(model: CharacterModel, kind: UnitKind,
    rgb: array[3, float32]) =
  ## Samples cloth triangle interiors to catch baked blue beneath faction tint.
  let nodes = partNodes(model.file.root)
  var names: seq[string]
  if kind == KnightUnit:
    for name in nodes.keys:
      if name.startsWith(MountedFactionPrefix):
        names.add name
    doAssert names.len > 0
  else:
    names = @CatapultClothNodes
  for name in names:
    doAssert name in nodes
    for primitive in nodes[name].mesh.primitives:
      let
        material = primitive.material
        tint = material.baseColorFactor
        image = material.baseColor
      doAssert abs(tint.r - rgb[0]) < 0.00001
      doAssert abs(tint.g - rgb[1]) < 0.00001
      doAssert abs(tint.b - rgb[2]) < 0.00001
      if image == nil:
        doAssert kind == KnightUnit, "Catapult cloth requires its trim atlas."
        continue
      if primitive.uvs.len == 0:
        doAssert kind == KnightUnit, "Trim-mapped cloth requires UVs."
        for pixel in image.data:
          doAssert abs(pixel.r.int - pixel.g.int) <= 2 and
            abs(pixel.g.int - pixel.b.int) <= 2,
            name & " has baked color beneath its solid faction material."
        continue
      let count = primitive.indices16.len + primitive.indices32.len
      doAssert count > 0 and count mod 3 == 0
      for triangle in 0 ..< count div 3:
        var uv: Vec2
        for corner in 0 ..< 3:
          let offset = triangle * 3 + corner
          let vertex =
            if primitive.indices16.len > 0: primitive.indices16[offset].int
            else: primitive.indices32[offset].int
          uv += primitive.uvs[vertex] / 3
        let pixel = image[
          clamp(int(uv.x * image.width.float32), 0, image.width - 1),
          clamp(int(uv.y * image.height.float32), 0, image.height - 1)]
        doAssert abs(pixel.r.int - pixel.g.int) <= 2 and
          abs(pixel.g.int - pixel.b.int) <= 2,
          name & " still has baked color beneath its faction tint."

proc checkRig(model: CharacterModel, kind: UnitKind) =
  ## Checks the custom skeleton and authored travel instead of humanoid toes.
  let nodes = partNodes(model.file.root)
  if kind == KnightUnit:
    doAssert "Lancer Spear" in nodes
    for name in nodes.keys:
      doAssert "Horse continuous" notin name, "Horse geometry remains."
      doAssert "vanguard_knight" notin name, "Old knight equipment remains."
  else:
    for name in ["Left front wheel", "Left rear wheel", "Right front wheel",
        "Right rear wheel", "Open wooden throwing spoon"]:
      doAssert name in nodes, name
    for name in nodes.keys:
      doAssert not name.startsWith("Gota"), "Bomber placeholder remains."
  var ownNodes: HashSet[pointer]
  for node in model.file.root.walkNodes:
    ownNodes.incl cast[pointer](node)
  for node in nodes.values:
    doAssert node.skin != nil
    doAssert node.skin.joints.len in 1 .. 128
    doAssert node.skin.inverseBindMatrices.len == node.skin.joints.len
    for joint in node.skin.joints:
      doAssert cast[pointer](joint) in ownNodes
    for primitive in node.mesh.primitives:
      doAssert primitive.points.len == primitive.normals.len
      doAssert primitive.points.len == primitive.jointWeights.len
      for index, weights in primitive.jointWeights:
        var total = 0'f
        for influence in 0 ..< 4:
          doAssert weights[influence] >= 0
          total += weights[influence]
          if weights[influence] > 0:
            doAssert primitive.jointIds[index][influence].int <
              node.skin.joints.len
        doAssert abs(total - 1) < 0.0001
  let
    scale = length(model.baseTransform * vec3(1, 0, 0) -
      model.baseTransform * vec3(0))
    expected =
      if kind == KnightUnit: 1.25'f * 0.8'f * scale
      else: 2 * PI.float32 * 0.44'f * scale
  let expectedScale = if kind == KnightUnit: 0.7'f else: 0.5'f
  doAssert abs(scale - expectedScale) < 0.00001
  doAssert abs(model.unitRunStride(kind) - expected) < 0.0001
  for slot in AnimationSlot:
    let clip = model.clipIndex(kind.unitClip(slot))
    doAssert model.clipDuration(clip) > 0
  doAssert kind.unitClip(AttackAnimation) ==
    (if kind == KnightUnit: "Thrust" else: "Fire")

proc checkPacked(original, packed: GltfFile, maximumTexture: int) =
  ## Proves browser packing retains actual skinning and custom clip samples.
  let
    sourceNodes = partNodes(original.root)
    packedNodes = partNodes(packed.root)
  doAssert packedNodes.len == sourceNodes.len
  doAssert packed.root.animations.len == original.root.animations.len
  for name, node in sourceNodes:
    doAssert name in packedNodes
    let copy = packedNodes[name]
    doAssert copy.skin.joints.len == node.skin.joints.len
    doAssert copy.skin.inverseBindMatrices == node.skin.inverseBindMatrices
    for index, joint in node.skin.joints:
      doAssert copy.skin.joints[index].name == joint.name
    doAssert copy.mesh.primitives.len == node.mesh.primitives.len
    for index, primitive in node.mesh.primitives:
      let duplicate = copy.mesh.primitives[index]
      doAssert duplicate.points == primitive.points
      doAssert duplicate.normals == primitive.normals
      doAssert duplicate.uvs == primitive.uvs
      doAssert duplicate.indices16 == primitive.indices16
      doAssert duplicate.indices32 == primitive.indices32
      doAssert duplicate.jointIds == primitive.jointIds
      doAssert duplicate.jointWeights == primitive.jointWeights
      doAssert duplicate.material.baseColorFactor ==
        primitive.material.baseColorFactor
      doAssert duplicate.material.unlit == primitive.material.unlit
      doAssert duplicate.material.alphaMode == primitive.material.alphaMode
      if primitive.material.baseColor != nil:
        doAssert duplicate.material.baseColor != nil
        let
          sourceImage = primitive.material.baseColor
          factor = min(1.0, maximumTexture.float /
            max(sourceImage.width, sourceImage.height).float)
          width = max(1, int(sourceImage.width.float * factor))
          height = max(1, int(sourceImage.height.float * factor))
          expected =
            if factor < 1: sourceImage.resize(width, height)
            else: sourceImage
        doAssert duplicate.material.baseColor.width == width
        doAssert duplicate.material.baseColor.height == height
        doAssert duplicate.material.baseColor.data == expected.data,
          name & " packed texture differs from declared size cap."
  for index, clip in original.root.animations:
    let duplicate = packed.root.animations[index]
    doAssert duplicate.name == clip.name
    doAssert duplicate.duration == clip.duration
    doAssert duplicate.channels.len == clip.channels.len
    for channelIndex, channel in clip.channels:
      let copy = duplicate.channels[channelIndex]
      doAssert copy.target.name == channel.target.name
      doAssert copy.path == channel.path
      doAssert copy.interpolation == channel.interpolation
      doAssert copy.times == channel.times
      doAssert copy.valuesVec3 == channel.valuesVec3
      doAssert copy.valuesQuat == channel.valuesQuat
      doAssert copy.valuesFloat == channel.valuesFloat

let
  manifest = readManifest(ChargenLibrary)
  roster = readCharacterRoster([PeterRiver, Emerald, Alizarin, Carrot])
var cache: UnitModelCache
for kind in [KnightUnit, CatapultUnit]:
  let
    first = cache.loadUnitModel(manifest, roster.players[0][kind.ord], kind)
    before = first.materials()
    second = cache.loadUnitModel(manifest, roster.players[1][kind.ord], kind)
    after = second.materials()
  first.checkRig(kind)
  second.checkRig(kind)
  first.checkCloth(kind, roster.players[0][kind.ord].skinRgb)
  second.checkCloth(kind, roster.players[1][kind.ord].skinRgb)
  doAssert first.materials() == before,
    "Loading another faction mutated the first model."
  doAssert before != after, "Faction recoloring has no visible effect."
  if kind == KnightUnit:
    first.checkTint(roster.players[0][kind.ord].skinRgb)
    second.checkTint(roster.players[1][kind.ord].skinRgb)
    var fixedCount: int
    for name in before.keys:
      if not name.startsWith(MountedSkinPrefix) and
        not name.startsWith(MountedFactionPrefix):
          doAssert before[name] == after[name], "Recolored fixed part: " & name
          inc fixedCount
    doAssert fixedCount > 5, "Fixed mount, armor and face parts are required."
  else:
    for name in ["Arm spoon-neck iron collar", "Removable stone projectile"]:
      doAssert before[name] == after[name], "Recolored fixed part: " & name
  for player in 2 ..< roster.players.len:
    let
      entry = roster.players[player][kind.ord]
      variant = cache.loadUnitModel(manifest, entry, kind)
    variant.checkCloth(kind, entry.skinRgb)
    if kind == KnightUnit:
      variant.checkTint(entry.skinRgb)
    doAssert first.materials() == before
  echo kind, ": custom rig, stride, attack mapping and faction isolation passed."

var selectedAssets: seq[Asset]
for asset in generatedCharacterAssets():
  if asset.source in [LancerPath, CatapultPath]:
    doAssert asset.kind == ModelAsset
    doAssert fileExists(DataRoot / asset.source)
    selectedAssets.add asset
doAssert selectedAssets.len == 2, "Missing or duplicate custom browser models."
discard packAssets(selectedAssets, DataRoot, PackOutput)
for asset in selectedAssets:
  let
    original = readGltfFile(DataRoot / asset.source)
    packed = readGltfFile(PackOutput / "stage" / asset.output)
  checkPacked(original, packed, asset.size)
echo "Custom unit browser packing preserves rigs, textures and all clips."
