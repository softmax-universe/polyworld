## Build the ten skinned players, stadium art and standalone Nifty cartridge.
import std/[os, sequtils, strutils, tables], gltf, pixie, vmath, zippy/ziparchives
import polyworld_anime/libraries
import motion, printshop, tailoring

const
  Output = "tmp/nifty_impact"
  Art = Output / "art"
  Game = currentSourcePath().parentDir / "game"
  Squad = [
    # Hair mesh, pigment, iris, skin, weight and muscle.
    ("Sample G", "FFCA55", "2696EB", "FFD9BF", -0.15, 0.42),
    ("Ember Bob", "F46143", "56BC8B", "B67654", 0.45, 0.65),
    ("Sendagaya", "40315C", "FFB632", "FFD4B9", -0.40, 0.18),
    ("Sample D", "5DE1D6", "AF64DE", "EFAD82", 0.25, 0.86),
    ("Sample E", "7750B2", "8E4226", "F3C69D", 0.52, 0.48),
    ("Sakurada", "402333", "E35747", "FFDABB", 0.12, 0.54),
    ("Briar Bob", "F392B4", "774596", "FFE2CC", -0.38, 0.26),
    ("Sample F", "D9DEFF", "37BDD9", "996146", 0.28, 0.59),
    ("Female Sample", "A44425", "69922B", "F5B587", 0.49, 0.72),
    ("Marina Bob", "277793", "ECB751", "F3CCA8", -0.12, 0.39)]

proc pigment(hex: string): Pigment =
  let c = parseHex(hex).rgba
  Pigment(enabled: true, rgb: [c.r.int, c.g.int, c.b.int])

proc outfit(lib: Library, index: int) =
  let (hair, dye, eyes, skin, weight, muscle) = Squad[index]
  for i, c in lib.manifest.categories:
    let item = case c.key
      of "Hair": hair
      of "Bottoms": "Board Shorts"
      else: continue
    lib.selection[i] = -1
    for j, choice in c.items:
      if choice.name == item: lib.selection[i] = j
    doAssert lib.selection[i] >= 0, item
  lib.colors.state[HairColor] = pigment(dye)
  lib.colors.state[EyeColor] = pigment(eyes)
  lib.colors.state[SkinColor] = pigment(skin)
  lib.applyParts()
  lib.chooseBody(BodyParams(bodyWeight: weight.float32, muscle: muscle.float32,
    hipWidth: weight.float32 * 0.45))

proc compact(source: Primitive, name: string, kit: Image, trim: bool): Primitive =
  # A source mesh can repeat its complete vertex array for each material
  # (including the 56 face targets). Keep just the referenced, fitted vertices.
  let
    material = Material()
    cloth = name in ["VneckTshirt", "BoardShorts", "Body", "Wardrobe_hairsample_male_Shoes"]
  material[] = source.material[]
  if cloth:
    material.baseColor = kit
    material.baseColorFactor = color(1,1,1,1)
    material.baseColorName = "match.png"
    material.baseColorPlaceholder = false
    material.alphaMode = OpaqueAlphaMode
  else:
    while material.baseColor.width > 512:
      material.baseColor = material.baseColor.minifyBy2()
  material.unlit = name == "Face"
  result = Primitive(mode: TrianglesMode, material: material)
  var remap = initTable[(int, bool), uint16]()
  let count = source.indices16.len + source.indices32.len
  template at(i: int): int =
    (if source.indices16.len > 0: int(source.indices16[i]) else: int(source.indices32[i]))
  for t in countup(0, count-3, 3):
    if at(t) == at(t+1): continue
    # The stock shorts' drawcord, piping and raised elastic penetrate the
    # jersey. Keep only the fabric and print the football trim onto it.
    if trim and name == "BoardShorts": continue
    if trim and name == "VneckTshirt":
      let v = source.points[at(t)]
      if v.y < 1.14 or abs(v.x) > 0.12: continue # retain the V-neck binding
    # Separate charts so shirt numbers read correctly on both sides.
    let back = name == "VneckTshirt" and
      source.points[at(t)].z + source.points[at(t+1)].z + source.points[at(t+2)].z > -0.04
    for k in t..t+2:
      let
        v = at(k)
        key = (v, back)
      if key notin remap:
        var p = source.points[v]
        # Increase the head silhouette slightly for a readable face at the
        # sideline distance. Hair and scalp pivot with the same head joint.
        if name == "Face" or name.startsWith("Hair"):
          let origin = vec3(0,1.437,0.01)
          p = origin + (p-origin)*1.16
        var uv = source.uvs[v]
        case name
        of "VneckTshirt":
          uv = if trim: vec2(55, 464) else: jerseyUV(p, back)
        of "BoardShorts":
          uv = shortsUV(p)
        of "Wardrobe_hairsample_male_Shoes":
          uv = vec2(642 + p.z*815, 501-p.y*736)
        of "Body":
          uv = vec2(840, clamp(495 - p.y*850, 8'f, 502'f))
        else: discard
        if cloth: uv = uv / vec2(1024,512)
        doAssert result.points.len < 65535
        remap[key] = result.points.len.uint16
        result.points.add p
        result.normals.add source.normals[v]
        result.uvs.add uv
        result.jointIds.add source.jointIds[v]
        result.jointWeights.add source.jointWeights[v]
      result.indices16.add remap[key]

proc exportPlayer(lib: Library, index: int) =
  lib.outfit(index)
  let
    root = lib.model.root
    shirt = kit(index, Squad[index][3])
  var saved: seq[tuple[node: Node, mesh: Mesh, children: seq[Node]]]
  for n in root.walkNodes:
    saved.add (n, n.mesh, n.nodes)
    n.nodes.keepItIf(it.mesh == nil or it.visible)
    if n.mesh != nil:
      let mesh = Mesh(name: n.mesh.name)
      for i, p in n.mesh.primitives:
        let surface = compact(p, n.name, shirt, i > 0)
        if surface.indices16.len == 0: continue
        if n.name in ["VneckTshirt", "BoardShorts"]:
          surface.fitWaist(n.skin, n.name == "VneckTshirt", Squad[index][4].float32)
        mesh.primitives.add surface
      n.mesh = mesh
  let path = Art / ($index & ".glb")
  writeGLB(root, path)
  echo path, "  ", getFileSize(path) div 1024, " KiB"
  for item in saved:
    item.node.mesh = item.mesh
    item.node.nodes = item.children

proc pack() =
  createDir(Art)
  if "--reuse" notin commandLineParams():
    let lib = openLibrary(DefaultLibrary)
    lib.applyOutfit("V-Neck T-Shirt")
    lib.face.reset()
    lib.face.update(0)
    lib.model.root.animate()
    for i in 0..Squad.high: lib.exportPlayer(i)
    copyFile(DefaultLibrary / "CREDITS.txt", Art / "CREDITS.txt")
    copyFile(ProjectDir / "LICENSE", Art / "LICENSE.txt")
  prints(Art)
  var zip: OrderedTable[string,string]
  for file in walkFiles(Game / "*"): zip[file.extractFilename] = readFile(file)
  for file in walkFiles(Art / "*"): zip[file.extractFilename] = readFile(file)
  writeFile(Output / "impact.zip", createZipArchive(zip))
  echo "Wrote ", Output / "impact.zip"

when isMainModule: pack()
