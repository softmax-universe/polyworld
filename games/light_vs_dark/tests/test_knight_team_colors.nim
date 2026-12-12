## Factions recolor the lizard rider's skin and cloth without changing its mount.
import
  std/[strutils, tables],
  chroma,
  polyworld/[characters, chargen],
  ../[appearances, assets, content, factions, specialmodels]

proc closeColor(actual: Color, expected: array[3, float32]): bool =
  ## Checks a faction tint without accepting altered fixed material channels.
  abs(actual.r - expected[0]) < 0.00001 and
    abs(actual.g - expected[1]) < 0.00001 and
    abs(actual.b - expected[2]) < 0.00001

let
  manifest = readManifest(ChargenLibrary)
  roster = readCharacterRoster([Amethyst, Emerald, Alizarin, PeterRiver,
    Carrot, WetAsphalt, Turquoise, SunFlower])
var
  cache: UnitModelCache
  fixedColors: Table[string, seq[Color]]
for player, faction in roster.factions:
  let
    entry = roster.players[player][KnightUnit.ord]
    actual = cache.loadUnitModel(manifest, entry, KnightUnit)
    fresh = loadUnitModel(manifest, entry, KnightUnit)
    nodes = partNodes(actual.file.root)
    tint = faction.skinRgb()
  var skinCount, clothCount: int
  for name, node in nodes:
    let
      skin = name.startsWith(MountedSkinPrefix)
      cloth = name.startsWith(MountedFactionPrefix)
    if skin: inc skinCount
    if cloth: inc clothCount
    for index, primitive in node.mesh.primitives:
      let color = primitive.material.baseColorFactor
      if skin or cloth:
        doAssert closeColor(color, tint), $faction & " " & name
      elif player == 0:
        fixedColors.mgetOrPut(name, @[]).add color
      else:
        doAssert color == fixedColors[name][index],
          "Faction changed fixed lizard, armor or facial art: " & name
  doAssert skinCount >= 5 and clothCount > 0
  doAssert actual.mergedMeshes.len == 1 and fresh.mergedMeshes.len == 1
  for index, primitive in actual.mergedMeshes[0].mesh.primitives:
    doAssert primitive.colors == fresh.mergedMeshes[0].mesh.primitives[index].colors
  echo faction, " lizard rider faction colors passed"
