## Assemble a local Nifty game from Polyworld Anime.
import std/[os, sequtils, tables], gltf, zippy/ziparchives
import polyworld_anime/libraries
import expressions, katana, motion, shadows, trail

const
  Output = "tmp/nifty_sword"
  Game = currentSourcePath().parentDir / "game"

proc packSword() =
  let
    library = openLibrary(DefaultLibrary)
    root = library.model.root
    art = Output / "sword_art"
    path = art / "ember.glb"
  library.applyOutfit("Ember")
  library.face.reset()
  library.face.update(0)
  root.animations.setLen(0)
  root.activeClips.setLen(0)
  for node in root.walkNodes:
    node.nodes.keepItIf(it.mesh == nil or it.visible)
    if node.mesh != nil:
      for p in node.mesh.primitives:
        p.material.unlit = node == library.face.node
  root.updateTransforms()
  createDir(art)
  let sword = katana()
  writeGLB(sword, Output / "katana.glb")
  root.animate(sword)
  root.addShadows()
  root.addTrail(sword)
  writeGLB(root, path)
  path.addExpressions(library.face)
  copyFile(DefaultLibrary / "CREDITS.txt", art / "CREDITS.txt")
  copyFile(ProjectDir / "LICENSE", art / "LICENSE.txt")

  var zip: OrderedTable[string, string]
  for file in walkFiles(Game / "*"):
    zip[file.extractFilename] = readFile(file)
  for name in ["ember.glb", "CREDITS.txt", "LICENSE.txt"]:
    zip[name] = readFile(art / name)
  writeFile(Output / "sword.zip", createZipArchive(zip))
  echo "Packed ", path, " and ", Output / "sword.zip"

when isMainModule:
  packSword()
