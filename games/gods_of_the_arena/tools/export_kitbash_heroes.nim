## Exports the exact runtime preset assemblies as standalone review models.
import std/[os, strutils]
import gltf
import polyworld/[chargen, characters]
import ../assets

if paramCount()!=2:
  quit("Usage: export_kitbash_heroes <chargen library> <output directory>",1)
let directory=paramStr(1)
let output=paramStr(2)
let manifest=readManifest(directory)
createDir(output)
proc removeHidden(node:Node) =
  var kept:seq[Node]
  for child in node.nodes:
    if child.mesh!=nil and not child.visible:continue
    child.removeHidden()
    kept.add child
  node.nodes=kept
for name in ["Iron Guardian","Venom Archer","Stormcaller","Frost Warden","Hexcaster"]:
  let file=readPresetCharacter(directory,manifest,manifest.namedPreset(name),HeroClips)
  file.root.removeHidden()
  let path=output/(name.toLowerAscii.replace(' ','_') & ".glb")
  writeGLB(file.root,path)
  let restored=loadCharacterModel(readGltfFile(path),HeroTargetHeight)
  for clip in HeroClips:
    doAssert restored.clipDuration(restored.clipIndex(clip))>0
  echo "Exported and reloaded ",path
