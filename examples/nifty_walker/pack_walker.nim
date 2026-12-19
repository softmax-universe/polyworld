## Packs `walker_art.zip` (Polyworld animated character art pack) and
## `walker_game.zip` (Nifty 3rd-person walker game scripts + manifest).

import
  std/os,
  chroma, gltf, vmath, zippy/ziparchives,
  polyworld/[chargen, common]

const
  WalkerClips = ["Idle_Loop", "Walk_Loop", "Jump_Start", "Jump_Loop", "Jump_Land"]

proc makeFallbackCharacterGlb(outPath: string) =
  ## Creates a simple blocky humanoid .glb if polyworld_art is unavailable.
  var
    points: seq[Vec3]
    normals: seq[Vec3]
    uvs: seq[Vec2]
    indices: seq[uint16]

  proc addBox(cx, cy, cz, sx, sy, sz: float32) =
    let
      hx = sx * 0.5'f32
      hy = sy * 0.5'f32
      hz = sz * 0.5'f32
    proc addFace(n, a, b, c, d: Vec3) =
      let base = points.len.uint16
      points.add([a, b, c, d])
      normals.add([n, n, n, n])
      uvs.add([vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)])
      indices.add([base, base + 1, base + 2, base, base + 2, base + 3])
    addFace(vec3(0, 1, 0), vec3(cx - hx, cy + hy, cz - hz), vec3(cx - hx, cy + hy, cz + hz), vec3(cx + hx, cy + hy, cz + hz), vec3(cx + hx, cy + hy, cz - hz))
    addFace(vec3(0, -1, 0), vec3(cx - hx, cy - hy, cz + hz), vec3(cx - hx, cy - hy, cz - hz), vec3(cx + hx, cy - hy, cz - hz), vec3(cx + hx, cy - hy, cz + hz))
    addFace(vec3(0, 0, 1), vec3(cx - hx, cy - hy, cz + hz), vec3(cx + hx, cy - hy, cz + hz), vec3(cx + hx, cy + hy, cz + hz), vec3(cx - hx, cy + hy, cz + hz))
    addFace(vec3(0, 0, -1), vec3(cx + hx, cy - hy, cz - hz), vec3(cx - hx, cy - hy, cz - hz), vec3(cx - hx, cy + hy, cz - hz), vec3(cx + hx, cy + hy, cz - hz))
    addFace(vec3(1, 0, 0), vec3(cx + hx, cy - hy, cz + hz), vec3(cx + hx, cy - hy, cz - hz), vec3(cx + hx, cy + hy, cz - hz), vec3(cx + hx, cy + hy, cz + hz))
    addFace(vec3(-1, 0, 0), vec3(cx - hx, cy - hy, cz - hz), vec3(cx - hx, cy - hy, cz + hz), vec3(cx - hx, cy + hy, cz + hz), vec3(cx - hx, cy + hy, cz - hz))

  addBox(0, 0.35, 0, 0.45, 0.7, 0.3)   # legs
  addBox(0, 1.05, 0, 0.55, 0.7, 0.32)  # torso
  addBox(0, 1.60, 0, 0.38, 0.38, 0.38) # head

  let mat = Material(
    name: "fallback_hero",
    baseColorFactor: color(0.24, 0.56, 0.88, 1.0),
    roughnessFactor: 0.8'f32,
    metallicFactor: 0.0'f32
  )
  let prim = Primitive(
    points: points,
    normals: normals,
    uvs: uvs,
    indices16: indices,
    material: mat,
    mode: TrianglesMode
  )
  let root = Node(
    name: "fallback_adventurer",
    visible: true,
    scale: vec3(1, 1, 1),
    rot: quat(0, 0, 0, 1),
    mat: mat4(),
    mesh: Mesh(name: "hero_mesh", primitives: @[prim])
  )
  writeGLB(root, outPath)

proc packWalker*(artRoot, outDir: string) =
  createDir(outDir)
  let
    artStage = outDir / "stage_walker_art"
    artZip = outDir / "walker_art.zip"
    gameZip = outDir / "walker_game.zip"
    gameDir = currentSourcePath().parentDir / "game"

  removeDir(artStage)
  createDir(artStage / "characters")

  let
    chargenDir = artRoot / "characters" / "chargen"
    heroGlb = artStage / "characters" / "adventurer.glb"
  if dirExists(chargenDir) and fileExists(chargenDir / "manifest.json"):
    echo "Assembling Polyworld chargen character from ", chargenDir
    let manifest = readManifest(chargenDir)
    let preset = manifest.namedPreset("Astronaut")
    let gltfFile = readPresetCharacter(chargenDir, manifest, preset, WalkerClips)
    writeGLB(gltfFile.root, heroGlb)
    echo "Wrote animated Polyworld character: ", heroGlb, " (preset: ", preset.name, ")"
  else:
    echo "polyworld_art not found at ", chargenDir, "; generating fallback adventurer.glb"
    makeFallbackCharacterGlb(heroGlb)

  if fileExists(artZip): removeFile(artZip)
  if fileExists(gameZip): removeFile(gameZip)
  createZipArchive(artStage & "/", artZip)
  createZipArchive(gameDir & "/", gameZip)
  removeDir(artStage)
  echo "Packed art pack:  ", artZip
  echo "Packed game zip:  ", gameZip

when isMainModule:
  var
    artRoot = DataRoot
    outDir = "build/nifty_walker"
    i = 1
  while i <= paramCount():
    let arg = paramStr(i)
    if arg == "--art-root" and i < paramCount():
      inc i
      artRoot = paramStr(i)
    elif arg == "--out-dir" and i < paramCount():
      inc i
      outDir = paramStr(i)
    inc i
  packWalker(artRoot, outDir)
