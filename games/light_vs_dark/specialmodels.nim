import
  std/[math, tables],
  chroma, gltf, pixie, vmath,
  polyworld/[characters, chargen],
  assets, content

const
  MountedSkinNodes* = [
    "Rider Ears_Round_Left", "Rider Ears_Round_Right",
    "Rider GotaHand.Left", "Rider GotaHand.Right", "Rider GotaSkinUpper",
    "Rider Head", "Rider Nose_Tiny"
  ]
  MountedPlumeNode* = "Rider Gota_vanguard_knight_BluePlume31"
  MountedCapeNode* = "Rider Gota_vanguard_knight_Cape26"
  MountedShieldNode* = "Rider GotaWeapon_vanguard_knight_left_hand"
  MountedClothNode* = "Blue saddlecloth"
  CatapultClothNodes* = ["Blue banner cloth", "Blue padded arm stop"]
  MountedRunSpeed = 1.25'f
  CatapultRunSpeed = 1.3823007676'f
  MountedAtlasSize* = 2048

proc specialUnit*(kind: UnitKind): bool =
  ## Identifies the authored quadruped and mechanical unit rigs.
  kind in {KnightUnit, CatapultUnit}

proc specialScale*(kind: UnitKind): float32 =
  ## Keeps authored dimensions independent of weapons and flying projectiles.
  doAssert kind.specialUnit()
  if kind == KnightUnit: SpecialUnitScale * MountedKnightSizeMultiplier
  else: SpecialUnitScale

proc specialModelPath*(kind: UnitKind): string =
  ## Selects the portable model shared by desktop and browser asset packs.
  case kind
  of KnightUnit:
    MountedKnightPath
  of CatapultUnit:
    CatapultModelPath
  else:
    raise newException(ChargenError, "Unit has no mounted or siege model.")

proc tintSpecialModel*(
  model: CharacterModel,
  kind: UnitKind,
  rgb: array[3, float32]
) =
  ## Recolors declared faction surfaces while preserving armor and face art.
  for channel in rgb:
    if classify(channel) in {fcNan, fcInf, fcNegInf} or
      channel < 0 or channel > 1:
        raise newException(ChargenError, "Faction RGB is outside zero to one.")
  let nodes = partNodes(model.file.root)
  proc paint(name: string, shade = 1'f, slot = -1) =
    ## Applies a color to one known faction surface or material slot.
    if name notin nodes:
      raise newException(ChargenError, "Missing faction mesh: " & name)
    let primitives = nodes[name].mesh.primitives
    if slot >= primitives.len:
      raise newException(ChargenError, "Missing faction material: " & name)
    for index, primitive in primitives:
      if slot < 0 or index == slot:
        primitive.material.baseColorFactor =
          color(rgb[0] * shade, rgb[1] * shade, rgb[2] * shade, 1)
        primitive.material.markMaterialDirty()
  case kind
  of KnightUnit:
    for name in MountedSkinNodes:
      paint(name)
    paint(MountedPlumeNode)
    paint(MountedCapeNode, slot = 0)
    paint(MountedCapeNode, shade = 0.8'f, slot = 1)
    paint(MountedShieldNode, slot = 1)
    paint(MountedClothNode)
  of CatapultUnit:
    for name in CatapultClothNodes:
      paint(name)
  else:
    raise newException(ChargenError, "Unit has no mounted or siege palette.")

proc limitTextures(file: GltfFile) =
  ## Matches the browser texture cap before building the mounted unit atlas.
  var resized: Table[pointer, Image]
  for node in file.root.walkNodes:
    if node.mesh == nil:
      continue
    for primitive in node.mesh.primitives:
      let
        material = primitive.material
        image = material.baseColor
      if image == nil or max(image.width, image.height) <= SpecialTextureSize:
        continue
      let key = cast[pointer](image)
      if key notin resized:
        let factor = SpecialTextureSize.float /
          max(image.width, image.height).float
        resized[key] = image.resize(
          max(1, int(image.width.float * factor)),
          max(1, int(image.height.float * factor))
        )
      material.baseColor = resized[key]
      material.markMaterialDirty()

proc specialModel*(
  kind: UnitKind,
  rgb: array[3, float32]
): CharacterModel =
  ## Loads authored rigs without humanoid skeleton or height assumptions.
  let file = readGltfFile(kind.specialModelPath())
  file.limitTextures()
  result = CharacterModel(
    file: file,
    baseTransform: scale(vec3(kind.specialScale()))
  )
  for index, clip in file.root.animations:
    result.clips[clip.name] = index
  let required =
    if kind == KnightUnit:
      @["Idle_Loop", "Walk_Loop", "Trot_Loop", "Thrust", "Death"]
    else:
      @["Idle_Loop", "Move_Loop", "Fire", "Reload", "Death"]
  for name in required:
    if name notin result.clips or
      result.clipDuration(result.clipIndex(name)) <= 0:
        raise newException(ChargenError, "Missing authored unit clip: " & name)
  for node in file.root.walkNodes:
    if node.mesh == nil:
      continue
    for primitive in node.mesh.primitives:
      if primitive.material.unlit:
        result.unlitParts.add node.name
        break
  result.tintSpecialModel(kind, rgb)
  file.root.activeClips = @[result.clipIndex("Idle_Loop")]
  file.root.animTime = 0
  file.root.updateAnimation(0)
  file.root.updateTransforms()
  if kind == KnightUnit:
    discard result.mergeCharacterParts(MountedAtlasSize)

proc specialStride*(model: CharacterModel, kind: UnitKind): float32 =
  ## Converts the authored hoof or wheel travel to game distance per loop.
  let
    modelScale = length(model.baseTransform * vec3(1, 0, 0) -
      model.baseTransform * vec3(0))
    speed = if kind == KnightUnit: MountedRunSpeed else: CatapultRunSpeed
    clip = if kind == KnightUnit: "Trot_Loop" else: "Move_Loop"
  doAssert kind.specialUnit()
  speed * model.clipDuration(model.clipIndex(clip)) * modelScale
