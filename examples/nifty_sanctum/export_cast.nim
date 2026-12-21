## Run from Polyworld with --path:../polyworld_anime/src. The preset loader
## handles the authored outfit, fitted skin, texture layers and colors.
import std/[os, sequtils, strutils]
import gltf
import polyworld_anime/libraries

const game = "examples/nifty_sanctum/game"
let library = openLibrary(DefaultLibrary)

proc bake(name: string, clips: openArray[string]) =
  library.applyOutfit(name)
  doAssert library.outfitName() == name
  let root = library.model.root
  let animations = root.animations
  # GLB has no visibility flag. Omit unequipped parts from the scene,
  # including their skins, then restore the wardrobe for the next preset.
  var wardrobe: seq[(Node, seq[Node])]
  for node in root.walkNodes:
    if node.nodes.anyIt(it.mesh != nil and not it.visible):
      wardrobe.add (node, node.nodes)
      node.nodes = node.nodes.filterIt(it.mesh == nil or it.visible)
  root.animations = @[]
  for clip in clips:
    let index = animations.findIt(it.name == clip)
    doAssert index >= 0, clip
    root.animations.add animations[index]
    echo clip, " ", animations[index].duration
  root.writeGLB(game / name.toLowerAscii() & ".glb")
  root.animations = animations
  for (node, children) in wardrobe: node.nodes = children

const playable = ["Idle_Loop", "Walk_Loop", "Jog_Fwd_Loop", "Spell_Simple_Shoot"]
bake("Ember", playable)
# Share the same GLB between the guards and the playable Briar.
bake("Briar", ["Idle_Loop", "Jog_Fwd_Loop", "Hit_Chest", "Death01",
               "Walk_Loop", "Spell_Simple_Shoot"])
bake("Zephyr", playable)
bake("Marina", playable)

var credits = library.profile
credits.name = "Ember, Briar, Zephyr and Marina from Polyworld Anime"
credits.credits = credits.credits.filterIt(it.title in [
  "VRoid Studio Base Female", "Universal Animation Library Standard",
  "Ember modular outfit", "Briar modular outfit",
  "Zephyr modular outfit", "Marina modular outfit"])
doAssert credits.credits.len == 6
writeFile(game / "CREDITS.txt", credits.creditText() & readFile(ProjectDir / "LICENSE"))
