## Approved archer fabric colors survive roster expansion and model caching.
import
  std/tables,
  chroma, gltf,
  polyworld/[characters, chargen],
  ../[appearances, assets, content, factions]

const ApprovedCloth: array[Faction, array[3, float32]] = [
  [0.4661569'f, 0.6413432'f, 0.7228530'f],
  [0.6883137'f, 0.5054608'f, 0.6430491'f],
  [0.8522353'f, 0.4774216'f, 0.3799118'f],
  [0.4532157'f, 0.7535000'f, 0.4942255'f],
  [0.8500785'f, 0.5852647'f, 0.3238333'f],
  [0.4661569'f, 0.4709510'f, 0.4532451'f],
  [0.4100785'f, 0.7189902'f, 0.5869706'f],
  [0.8738039'f, 0.7362451'f, 0.2828529'f]
]

proc clothShade(name: string, primitive: int): float32 =
  ## Identifies the twelve approved fabric surfaces independently of metadata.
  case name
  of "Gota_ranger_Hood": [1'f, 1.15'f, 0.72'f][primitive]
  of "Gota_ranger_Cape": [1'f, 0.72'f][primitive]
  of "Gota_ranger_Cowl": [0.72'f, 1'f][primitive]
  of "Gota_ranger_SkirtPanel1", "Gota_ranger_SkirtPanel-1":
    [1.15'f, 1'f][primitive]
  of "Gota_ranger_Tunic": 1'f
  else: 0'f

proc closeColor(actual: Color, expected: array[3, float32], shade = 1'f): bool =
  ## Compares loaded material factors against the approved render palette.
  abs(actual.r - min(1'f, expected[0] * shade)) < 0.00001 and
    abs(actual.g - min(1'f, expected[1] * shade)) < 0.00001 and
    abs(actual.b - min(1'f, expected[2] * shade)) < 0.00001 and
    actual.a == 1

proc originalCloth(entry: UnitPreset): UnitPreset =
  ## Removes only the two fabric overrides from an independent part list.
  result = entry
  result.preset.parts = @[]
  for original in entry.preset.parts:
    var part = original
    if part.item in ["Ranger fitted hood", "Ranger tunic and cape"]:
      part.rgb = @[]
    result.preset.parts.add part

proc checkCloth(model: CharacterModel, faction: Faction) =
  ## Detects later roster or cached variants mutating an earlier archer.
  var count = 0
  for node in model.file.root.walkNodes:
    if node.mesh == nil: continue
    for index, primitive in node.mesh.primitives:
      let shade = clothShade(node.name, index)
      if shade > 0:
        doAssert primitive.material.baseColorFactor.closeColor(
          ApprovedCloth[faction], shade), $faction & " " & node.name
        inc count
  doAssert count == 12

var colors: seq[Faction]
for faction in Faction:
  colors.add faction
for faction in Faction:
  colors.add Faction((faction.ord + 1) mod FactionFiles.len)
let
  manifest = readManifest(ChargenLibrary)
  roster = readCharacterRoster(colors)
var
  cache: UnitModelCache
  models: seq[CharacterModel]
for player, faction in roster.factions:
  let
    entry = roster.players[player][ArcherUnit.ord]
    original = loadUnitModel(manifest, entry.originalCloth(), ArcherUnit)
    actual = cache.loadUnitModel(manifest, entry, ArcherUnit)
    fresh = loadUnitModel(manifest, entry, ArcherUnit)
    originalNodes = partNodes(original.file.root)
    actualNodes = partNodes(actual.file.root)
  doAssert entry.skinRgb == faction.skinRgb()
  var overrides = 0
  for part in entry.preset.parts:
    if part.item in ["Ranger fitted hood", "Ranger tunic and cape"]:
      doAssert part.rgb.len == 3
      for channel in 0 ..< 3:
        doAssert abs(part.rgb[channel] - ApprovedCloth[faction][channel]) <
          0.00001
      inc overrides
  doAssert overrides == 2
  doAssert actual.baseTransform == original.baseTransform
  doAssert actualNodes.len == originalNodes.len
  actual.checkCloth(faction)
  for name, node in actualNodes:
    let baseline = originalNodes[name]
    doAssert node.visible == baseline.visible
    doAssert node.mesh.primitives.len == baseline.mesh.primitives.len
    for index, primitive in node.mesh.primitives:
      let reference = baseline.mesh.primitives[index]
      doAssert primitive.points == reference.points
      doAssert primitive.normals == reference.normals
      doAssert primitive.uvs == reference.uvs
      doAssert primitive.jointIds == reference.jointIds
      doAssert primitive.jointWeights == reference.jointWeights
      doAssert primitive.indices16 == reference.indices16
      doAssert primitive.indices32 == reference.indices32
      if clothShade(name, index) == 0:
        doAssert primitive.material.baseColorFactor ==
          reference.material.baseColorFactor, "Changed fixed material: " & name
  doAssert actual.mergedMeshes.len == 1 and fresh.mergedMeshes.len == 1
  for index, primitive in actual.mergedMeshes[0].mesh.primitives:
    let reference = fresh.mergedMeshes[0].mesh.primitives[index]
    doAssert primitive.colors == reference.colors
    doAssert primitive.points == reference.points
    doAssert primitive.uvs == reference.uvs
  doAssert cache.loadUnitModel(manifest, entry, ArcherUnit) == actual
  models.add actual
for player, faction in roster.factions:
  models[player].checkCloth(faction)
doAssert readCharacterRoster(colors) == roster

var packedHood, packedCoat = false
for asset in browserAssets():
  if asset.source == "characters/chargen/hats/gota_ranger_headgear.json":
    packedHood = true
  if asset.source ==
      "characters/chargen/clothing/torsos/gota_ranger_chest.json":
    packedCoat = true
doAssert packedHood and packedCoat

echo "Archer team colors passed for all eight factions and both face presets."
echo "Fixed materials, geometry, cached colors and browser metadata preserved."
