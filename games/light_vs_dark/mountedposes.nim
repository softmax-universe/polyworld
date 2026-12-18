import
  std/strutils,
  gltf, vmath,
  polyworld/[characters, toon],
  content

proc applyMountedLocomotion*(model: CharacterModel, kind: UnitKind,
    runTime: float32) =
  ## Layers moving legs or wheels beneath the already sampled weapon action.
  doAssert kind in {KnightUnit, CatapultUnit}
  var retained: seq[tuple[node: Node, pos: Vec3, rot: Quat, scale: Vec3]]
  let root = model.file.root
  for node in root.walkNodes:
    let keep =
      if kind == KnightUnit:
        node.name.startsWith("Rider_")
      else:
        not node.name.startsWith("Wheel_")
    if keep:
      retained.add (node, node.pos, node.rot, node.scale)
  root.resetToBase()
  let clip = model.clipIndex(
    if kind == KnightUnit: "Trot_Loop" else: "Move_Loop")
  applyClipAt(root.animations[clip], runTime)
  for saved in retained:
    saved.node.pos = saved.pos
    saved.node.rot = saved.rot
    saved.node.scale = saved.scale

proc prepareMountedCharacter*(scene: CharacterScene, pose: var CharacterPose,
    model: CharacterModel, kind: UnitKind, position: Vec3, facing: float32,
    clip: int, time: float32, movingAttack = false, runTime = 0.0'f) =
  ## Uses the game's retained Toon pose for color, shadow and outline passes.
  scene.prepareCharacter(pose, model, position, facing, clip, time)
  if movingAttack and scene.shading == ToonCharacters:
    model.applyMountedLocomotion(kind, runTime)
    pose.toon.prepareToonPose(model.file.root,
      translate(position) * rotateY(facing) * model.baseTransform,
      model.unlitParts,
      (if model.mergedMeshes.len > 0:
        model.mergedMeshes[model.mergedMesh]
      else:
        nil),
      model.ensureBindBounds())
