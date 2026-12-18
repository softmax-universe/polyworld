import
  std/[math, sets, tables],
  chroma, gltf, vmath,
  polyworld/[characters, chargen, profiles],
  assets, content, specialmodels, summonedmodels

const
  RunToeBones = ["LeftToeBase", "RightToeBase"]
  RunStrideSamples = 64
  RunPlantedShare = 0.15'f
  SoldierSwordScales*: array[0 .. MaxResearchLevel.int, float32] = [
    1.0'f, 1.30'f, 1.65'f
  ]

proc soldierSwordScale*(level: int32): float32 =
  ## Maps Tempered Edges tier to the Soldier's right-hand sword scale.
  SoldierSwordScales[clamp(level, 0'i32, MaxResearchLevel)]

type
  UnitAppearance = object
    preset: Preset
    kind: UnitKind
    swordTier: int32
    skin: array[3, float32]
    model: CharacterModel
  UnitModelCache* = object
    ## Owns variants for one roster and manifest during scene loading.
    appearances: seq[UnitAppearance]

proc unitClip*(kind: UnitKind, slot: AnimationSlot): string =
  ## Selects authored clips for the actual humanoid, mount or siege rig.
  if kind.specialUnit():
    case slot
    of RunAnimation:
      return if kind == KnightUnit: "Trot_Loop" else: "Move_Loop"
    of AttackAnimation, AttackAlternateAnimation:
      return if kind == KnightUnit: "Thrust" else: "Fire"
    of DeathAnimation:
      return "Death"
    of IdleAnimation, VictoryAnimation:
      return "Idle_Loop"
  case slot
  of RunAnimation:
    "Jog_Fwd_Loop"
  of DeathAnimation:
    "Death01"
  of VictoryAnimation:
    "Dance_Loop"
  of IdleAnimation:
    case kind
    of SoldierUnit, KnightUnit, SkeletonUnit:
      "Sword_Idle"
    of MageUnit:
      "Spell_Simple_Idle_Loop"
    of CatapultUnit:
      "Pistol_Idle_Loop"
    else:
      "Idle_Loop"
  of AttackAnimation, AttackAlternateAnimation:
    case kind
    of PeonUnit:
      "Interact"
    of SoldierUnit, KnightUnit, SkeletonUnit, SpiderUnit:
      "Sword_Attack"
    of ArcherUnit, CatapultUnit:
      "Pistol_Shoot"
    of MageUnit, ClericUnit, SummonUnit:
      "Spell_Simple_Shoot"

proc unitRunStride*(model: CharacterModel, kind: UnitKind): float32 =
  ## Measures world distance per run loop from the scaled planted-foot slide.
  if kind.specialUnit():
    return model.specialStride(kind)
  if kind in {SkeletonUnit, SpiderUnit}:
    let
      scale = length(model.baseTransform * vec3(1, 0, 0) -
        model.baseTransform * vec3(0))
      reach = if kind == SkeletonUnit: 0.45'f else: 0.66'f
      swing = if kind == SkeletonUnit: 0.45'f else: 0.2'f
    # Procedural limbs cover two opposing steps per loop. Skeletons swing
    # their leg length; spiders swing their average sideways foot reach.
    return 4 * reach * sin(swing) * scale
  let
    root = model.file.root
    clip = model.clipIndex(kind.unitClip(RunAnimation))
    duration = model.clipDuration(clip)
    previousClips = root.activeClips
    previousTime = root.animTime
  var
    toes: array[RunToeBones.len, Node]
    paths: array[RunToeBones.len, array[RunStrideSamples, Vec3]]
    poses: seq[tuple[node: Node, pos: Vec3, rot: Quat, scale: Vec3,
      mat: Mat4, visible: bool]]
    slide, planted = 0'f
  for node in root.walkNodes:
    let foot = RunToeBones.find(node.name)
    if foot >= 0:
      toes[foot] = node
    poses.add (node, node.pos, node.rot, node.scale, node.mat, node.visible)
  for toe in toes:
    if toe == nil:
      raise newException(ChargenError, "Run clip requires both toe bones.")
  defer:
    root.activeClips = previousClips
    root.animTime = previousTime
    for pose in poses:
      pose.node.pos = pose.pos
      pose.node.rot = pose.rot
      pose.node.scale = pose.scale
      pose.node.mat = pose.mat
      pose.node.visible = pose.visible
  root.activeClips = @[clip]
  for sample in 0 ..< RunStrideSamples:
    root.animTime = duration * sample.float32 / RunStrideSamples.float32
    root.updateAnimation(0)
    root.updateTransforms(model.baseTransform)
    for foot, toe in toes:
      paths[foot][sample] = toe.mat.pos
  for path in paths:
    var lowest, highest = path[0].y
    for point in path:
      lowest = min(lowest, point.y)
      highest = max(highest, point.y)
    let ceiling = lowest + (highest - lowest) * RunPlantedShare
    for sample in 0 ..< RunStrideSamples:
      let next = path[(sample + 1) mod RunStrideSamples]
      if path[sample].y <= ceiling and next.y <= ceiling:
        slide += path[sample].z - next.z
        planted += 1
  if planted <= 0 or slide <= 0:
    raise newException(ChargenError, "Run clip has no planted-foot travel.")
  slide / planted * RunStrideSamples.float32

proc scaleRightHandWeapon*(root: Node, inventory: Manifest,
    weaponScale: float32) =
  ## Scales rigid right-hand weapon meshes about their grip pivot in bind space.
  if abs(weaponScale - 1.0'f) < 0.0001'f:
    return
  let nodes = partNodes(root)
  for category in inventory.categories:
    if category.key != "Right hand":
      continue
    for item in category.items:
      let hasPivot = item.attachmentPivot != [0'f, 0'f, 0'f]
      for name in item.nodes:
        if name notin nodes or nodes[name].skin == nil or nodes[name].mesh == nil:
          continue
        let node = nodes[name]
        var socket = -1
        if item.attachmentBone.len > 0:
          for i, joint in node.skin.joints:
            if joint.name == item.attachmentBone:
              socket = i
              break
        if socket < 0:
          for primitive in node.mesh.primitives:
            for vertex, weights in primitive.jointWeights:
              for c in 0 ..< 4:
                if weights[c] > 0.5'f:
                  socket = primitive.jointIds[vertex][c].int
                  break
              if socket >= 0: break
            if socket >= 0: break
        if socket < 0 or socket >= node.skin.inverseBindMatrices.len:
          continue
        let
          pivot =
            if hasPivot:
              vec3(item.attachmentPivot[0], item.attachmentPivot[1],
                item.attachmentPivot[2])
            else:
              inverse(node.skin.inverseBindMatrices[socket]).pos
          offset = translate(pivot) * scale(vec3(weaponScale)) * translate(-pivot)
        node.skin.inverseBindMatrices[socket] =
          node.skin.inverseBindMatrices[socket] * offset

proc loadUnitModel*(
  manifest: Manifest,
  entry: UnitPreset,
  kind: UnitKind,
  swordTier: int32 = 0
): CharacterModel =
  ## Loads the approved outfit and sizes its body independently of gear.
  if kind.specialUnit():
    return specialModel(kind, entry.skinRgb)
  if kind in {SkeletonUnit, SpiderUnit}:
    return summonModel(kind, entry.skinRgb, UnitHeights[kind], CharacterClips)
  let
    inventory = manifest.presetManifest(entry.preset)
    height = UnitHeights[kind]
    rgb = entry.skinRgb
  result = loadCharacterModel(
    readPresetCharacter(ChargenLibrary, manifest, entry.preset, CharacterClips),
    height
  )
  let nodes = partNodes(result.file.root)
  nodes.applySkin(inventory, color(rgb[0], rgb[1], rgb[2], 1))
  var
    visibility: Table[string, bool]
    bodyNodes: HashSet[string]
  for category in inventory.categories:
    for item in category.items:
      if category.key in ["Eyes", "Mouth", "Brow"]:
        result.unlitParts.add item.nodes
      if category.key in ["Body", "Face"]:
        for name in item.nodes:
          bodyNodes.incl name
  for name, node in nodes:
    visibility[name] = node.visible
    node.visible = name in bodyNodes
    node.baseVisible = node.visible
  result.fitCharacterHeight(height, result.clipIndex("Idle_Loop"))
  for name, node in nodes:
    node.visible = visibility[name]
    node.baseVisible = node.visible
  if kind == SoldierUnit and swordTier > 0:
    result.file.root.scaleRightHandWeapon(inventory, soldierSwordScale(swordTier))
  discard result.mergeCharacterParts()

proc copyUnitModel(source: CharacterModel): CharacterModel =
  ## Copies mutable rigs and materials while retaining immutable GPU geometry.
  var
    nodes: Table[pointer, Node]
    materials: Table[pointer, Material]
  proc copyNode(node: Node): Node =
    ## Builds the new hierarchy before rebinding skins and animation targets.
    result = Node()
    result[] = node[]
    nodes[cast[pointer](node)] = result
    result.nodes.setLen(0)
    for child in node.nodes:
      result.nodes.add copyNode(child)
    if node.mesh != nil:
      result.mesh = Mesh(name: node.mesh.name)
      for primitive in node.mesh.primitives:
        if primitive.morphTargets.len > 0:
          raise newException(
            ChargenError, "LvD variants require immutable skinned geometry."
          )
        if primitive.data == nil:
          new(primitive.data)
        let variant = Primitive()
        variant[] = primitive[]
        let material = primitive.material
        if cast[pointer](material) notin materials:
          if material.data == nil:
            new(material.data)
          let copy = Material()
          copy[] = material[]
          materials[cast[pointer](material)] = copy
        variant.material = materials[cast[pointer](material)]
        result.mesh.primitives.add variant
  result = CharacterModel(
    file: GltfFile(root: copyNode(source.file.root)),
    clips: source.clips,
    baseTransform: source.baseTransform,
    unlitParts: source.unlitParts
  )
  for original in source.file.root.walkNodes:
    let node = nodes[cast[pointer](original)]
    if original.skin != nil:
      node.skin = gltf.Skin(
        name: original.skin.name,
        inverseBindMatrices: original.skin.inverseBindMatrices
      )
      for joint in original.skin.joints:
        node.skin.joints.add nodes[cast[pointer](joint)]
      if original.skin.skeleton != nil:
        node.skin.skeleton = nodes[cast[pointer](original.skin.skeleton)]
      result.file.skins.add node.skin
    node.animations.setLen(0)
    for originalClip in original.animations:
      let clip = AnimationClip(
        name: originalClip.name, duration: originalClip.duration
      )
      for originalChannel in originalClip.channels:
        let channel = AnimationChannel()
        channel[] = originalChannel[]
        if originalChannel.target != nil:
          channel.target = nodes[cast[pointer](originalChannel.target)]
        channel.materialTargets.setLen(0)
        for material in originalChannel.materialTargets:
          channel.materialTargets.add materials[cast[pointer](material)]
        clip.channels.add channel
      node.animations.add clip

proc loadUnitModel*(
  cache: var UnitModelCache,
  manifest: Manifest,
  entry: UnitPreset,
  kind: UnitKind,
  woodAxe = false,
  swordTier: int32 = 0
): CharacterModel =
  ## Reuses an assembled outfit while keeping variant colors and rigs separate.
  if woodAxe and kind != PeonUnit:
    raise newException(ChargenError, "Wood axe is only available to workers.")
  if swordTier != 0 and kind != SoldierUnit:
    raise newException(ChargenError, "Sword scaling is only available to soldiers.")
  let tier = clamp(swordTier, 0'i32, MaxResearchLevel)
  var
    variant = entry
    sameTemplate: CharacterModel
    baseTemplate: CharacterModel
  if woodAxe:
    variant.preset = woodAxePreset(entry.preset)
  var preset = variant.preset
  preset.name = ""
  for appearance in cache.appearances:
    if appearance.kind != kind or
      (not kind.specialUnit() and appearance.preset != preset):
        continue
    if appearance.swordTier == tier:
      if appearance.skin == variant.skinRgb:
        return appearance.model
      sameTemplate = appearance.model
    elif appearance.swordTier == 0:
      baseTemplate = appearance.model
  let templateModel = if sameTemplate != nil: sameTemplate else: baseTemplate
  if templateModel == nil or kind in {SkeletonUnit, SpiderUnit}:
    profileBlock "unit outfit":
      result = loadUnitModel(manifest, variant, kind, tier)
  else:
    result = copyUnitModel(templateModel)
    if kind.specialUnit():
      result.tintSpecialModel(kind, entry.skinRgb)
      if kind == KnightUnit:
        discard result.mergeCharacterParts(MountedAtlasSize)
    else:
      let
        rgb = entry.skinRgb
        inventory = manifest.presetManifest(variant.preset)
      partNodes(result.file.root).applySkin(
        inventory, color(rgb[0], rgb[1], rgb[2], 1)
      )
      if sameTemplate == nil and kind == SoldierUnit and tier > 0:
        result.file.root.scaleRightHandWeapon(inventory, soldierSwordScale(tier))
      discard result.mergeCharacterParts()
  cache.appearances.add UnitAppearance(
    preset: preset, kind: kind, swordTier: tier, skin: variant.skinRgb, model: result
  )
