import
  gltf, vmath,
  polyworld/characters,
  ../[content, mountedposes, specialmodels]

proc nodeNamed(root: Node, name: string): Node =
  ## Finds a real authored joint for the focused locomotion layering check.
  for node in root.walkNodes:
    if node.name == name:
      return node
  doAssert false, "Missing authored node: " & name

proc distance(a, b: Quat): float32 =
  ## Compares antipodal quaternion representations as equivalent rotations.
  min(length(vec4(a.x - b.x, a.y - b.y, a.z - b.z, a.w - b.w)),
    length(vec4(a.x + b.x, a.y + b.y, a.z + b.z, a.w + b.w)))

for kind in [KnightUnit, CatapultUnit]:
  let
    model = specialModel(kind, [0.2'f, 0.4'f, 0.8'f])
    root = model.file.root
    action = if kind == KnightUnit: "Thrust" else: "Fire"
    movement = if kind == KnightUnit: "Trot_Loop" else: "Move_Loop"
    actionJoint =
      if kind == KnightUnit: "Rider_RightHand" else: "Arm"
    movementJoint =
      if kind == KnightUnit: "ForeUpper.L" else: "Wheel_Left_front_wheel"
  root.resetToBase()
  applyClipAt(root.animations[model.clipIndex(action)], 0.3)
  let actionRotation = root.nodeNamed(actionJoint).rot
  root.resetToBase()
  applyClipAt(root.animations[model.clipIndex(movement)], 0.25)
  let movementRotation = root.nodeNamed(movementJoint).rot
  root.resetToBase()
  applyClipAt(root.animations[model.clipIndex(action)], 0.3)
  model.applyMountedLocomotion(kind, 0.25)
  doAssert distance(root.nodeNamed(actionJoint).rot, actionRotation) < 0.00001
  doAssert distance(root.nodeNamed(movementJoint).rot, movementRotation) < 0.00001
  if kind == CatapultUnit:
    root.resetToBase()
    applyClipAt(root.animations[model.clipIndex(action)], 1)
    model.applyMountedLocomotion(kind, 0.25)
    doAssert root.nodeNamed("Projectile").scale == vec3(0)
  let scene = CharacterScene(shading: ToonCharacters)
  var first, second: CharacterPose
  scene.prepareMountedCharacter(first, model, kind, vec3(1, 0, 0), 0,
    model.clipIndex(action), 0.3, movingAttack = true, runTime = 0.25)
  doAssert first.toon.meshCount > 0
  if kind == KnightUnit:
    doAssert first.toon.meshCount == 1
    doAssert first.toon.meshes[0].packedParts
  let retained = first.toon.meshes[0].joints[0]
  scene.prepareMountedCharacter(second, model, kind, vec3(4, 0, 0), 1,
    model.clipIndex(action), 0.6, movingAttack = true, runTime = 0.5)
  doAssert first.toon.meshes[0].joints[0] == retained
  doAssert first.toon.meshes[0].transform != second.toon.meshes[0].transform
  echo kind, " retains weapon action, moving rig, and independent draw poses."
