## Run after pack_sword. Exercise both the unpacked script and the standalone zip.
import std/math, gltf, vmath
import polyworld/niftyvm
import katana

proc checkDraw(root, sword, hand, chest: Node) =
  var lastTip, lastStep, lastHand, socket, grip: Vec3
  var lastRotation: Quat
  for frame in 84 .. 150:
    let ms = frame * 1000 div 60
    root.animTime = ms.float32 / 1000
    root.updateAnimation(0)
    root.updateTransforms()
    let
      tip = sword.mat * bladeCenter(1)
      step = tip - lastTip
      onBack = inverse(chest.mat) * sword.mat.pos
    if frame == 84:
      socket = onBack
      doAssert length(hand.mat.pos - sword.mat.pos) > 0.5
    else:
      doAssert length(hand.mat.pos - lastHand) < 0.09
      doAssert abs(dot(hand.rot, lastRotation)) > 0.94
      doAssert length(step) < 0.30
      if frame > 85: doAssert length(step - lastStep) < 0.13
    if ms <= 1850: doAssert length(onBack - socket) < 0.004
    if ms == 1850:
      grip = sword.pos
      doAssert length(hand.mat.pos - sword.mat.pos) < 0.08
    if ms > 1850: doAssert length(sword.pos - grip) < 0.001
    lastStep = step
    lastTip = tip
    lastHand = hand.mat.pos
    lastRotation = hand.rot

proc checkCut(root, sword, trail, chest, rightFoot, leftFoot: Node) =
  let mesh = trail.mesh.primitives[0]
  doAssert mesh.material.alphaMode == BlendAlphaMode
  var ridge: seq[int]
  for i, uv in mesh.uvs:
    if abs(uv.y - 0.8) < 0.001: ridge.add i
  doAssert ridge.len > 20
  var previous, previousStep, earlier: Vec3
  var facing, plantedRight, plantedLeft: Vec3
  var yaw = 0'f
  for frame in 150 .. 240:
    let ms = frame * 1000 div 60
    root.animTime = ms.float32 / 1000
    root.updateAnimation(0)
    root.updateTransforms()
    let
      tip = sword.mat * bladeCenter(1)
      step = tip - previous
      joints = root.skinMatrices(trail)
    proc crest(column: int): Vec3 =
      # The brightest part of the texture is 80% across the skinned strip.
      let i = ridge[column]
      var point: Vec3
      for k in 0 .. 3:
        let joint = joints[mesh.jointIds[i][k]]
        point += (joint * mesh.points[i]) * mesh.jointWeights[i][k]
      trail.mat * point
    # Accumulate signed rotation through the turn, including the wrap at pi.
    let next = normalize(vec3(chest.mat[2, 0], 0, chest.mat[2, 2]))
    if frame > 150:
      let delta = arctan2(cross(facing, next).y, dot(facing, next))
      doAssert abs(delta) < 0.4
      yaw += delta
    facing = next
    if ms == 3700:
      plantedRight = rightFoot.mat.pos
      plantedLeft = leftFoot.mat.pos
    if ms > 3700:
      doAssert length(rightFoot.mat.pos - plantedRight) < 0.002
      doAssert length(leftFoot.mat.pos - plantedLeft) < 0.002
    if ms in 3450 .. 3800:
      doAssert length(crest(0) - tip) < 0.006
    if ms == 3500: earlier = tip
    if ms == 3600:
      # A tenth of a second of actual blade travel, including wrist roll.
      doAssert length(crest(20) - earlier) < 0.002
      doAssert length(crest(20) - tip) > 1
    if ms < 3430 or ms >= 3810:
      doAssert length(crest(0) - crest(ridge.high)) < 0.001
    # Catch single-frame jumps and sudden reversals at 60 Hz.
    if frame > 150: doAssert length(step) < 0.50
    if frame > 151: doAssert length(step - previousStep) < 0.24
    previous = tip
    previousStep = step
  doAssert abs(yaw + 2*PI.float32) < 0.5

proc checkTake(vm: NiftyVm) =
  defer: vm.close()
  doAssert vm.assets.len == 1
  let root = vm.assets[0].file.root
  doAssert root.animations.len == 1
  doAssert root.animations[0].name == "Draw"
  doAssert root.animations[0].duration == 4
  var face, hand, sword, chest, trail: Node
  var rightHip, rightKnee, rightFoot, leftHip, leftKnee, leftFoot: Node
  for n in root.walkNodes:
    case n.name
    of "Face": face = n
    of "J_Bip_R_Hand": hand = n
    of "J_Bip_C_UpperChest": chest = n
    of "J_Bip_R_UpperLeg": rightHip = n
    of "J_Bip_R_LowerLeg": rightKnee = n
    of "J_Bip_R_Foot": rightFoot = n
    of "J_Bip_L_UpperLeg": leftHip = n
    of "J_Bip_L_LowerLeg": leftKnee = n
    of "J_Bip_L_Foot": leftFoot = n
    of "Katana": sword = n
    of "Sword trail": trail = n
    else: discard
  doAssert face != nil and chest != nil and hand != nil and sword != nil
  doAssert sword in hand.nodes and trail != nil
  for joint in [rightHip, rightKnee, rightFoot, leftHip, leftKnee, leftFoot]:
    doAssert joint != nil
  let
    blink = face.mesh.targetNames.find("EYE_Close")
    mouth = face.mesh.targetNames.find("MTH_Angry")
  doAssert blink >= 0 and mouth >= 0
  root.activeClips = @[0]
  vm.graphics.viewport = ivec2(1280, 720)
  let marks = [0, 300, 400, 1000, 1490, 1600, 1700, 1750, 1766, 1800,
               1850, 1900, 2000, 2030, 2090, 2380, 2950, 3032, 3033, 3340, 3500, 3600, 3700, 3733, 3800, 3850, 3900, 3940, 4000, 5000]
  var previousZ: float32
  for i, t in marks:
    let dt = if i < marks.high: marks[i+1] - t else: 16
    vm.step(FrameInput(frameIndex: i, dtMilli: dt, timeMilli: t))
    doAssert vm.scene.commands.len == 2 and vm.uiWindows.len == 0
    let actor = vm.scene.commands[1]
    doAssert actor.kind == DrawCharacterCmd
    doAssert abs(actor.charAnimTime - min(t, 4000).float32 / 1000) < 0.0001
    root.animTime = actor.charAnimTime
    root.updateAnimation(0)
    root.updateTransforms()
    let blade = (sword.mat * vec3(0, 1, 0)) - sword.mat.pos
    if t >= 3700:
      # The lead knee flexes into the lunge while both boots stay grounded.
      doAssert rightFoot.mat.pos.x < rightHip.mat.pos.x - 0.2
      doAssert rightFoot.mat.pos.y < rightKnee.mat.pos.y
      doAssert rightKnee.mat.pos.z > rightHip.mat.pos.z
      doAssert leftFoot.mat.pos.y < leftKnee.mat.pos.y
      doAssert leftKnee.mat.pos.y < leftHip.mat.pos.y
      doAssert leftFoot.mat.pos.x - rightFoot.mat.pos.x > 0.85
    let z = vm.scene.camera.eyeZ
    if t in 1600 .. 2090:
      doAssert z > previousZ and z - previousZ < (t - marks[i-1]).float32 * 0.007
    if t == 3033: doAssert abs(z - previousZ) < 0.01
    previousZ = z
    case t
    of 0:
      doAssert face.morphWeights[blink] == 1 and vm.scene.camera.eyeZ < 0.5
      doAssert face.morphWeights[mouth] < 0.25
      # The inactive trail must not increase the height used to frame the face.
      for joint in trail.skin.joints:
        doAssert joint.mat.pos.y in 0'f .. 1.7'f
    of 300: doAssert face.morphWeights[blink] in 0.5'f .. 0.85'f
    of 400:
      doAssert face.morphWeights[blink] == 0
      doAssert face.morphWeights[mouth] in 0.3'f .. 0.45'f
    of 1000: doAssert face.morphWeights[mouth] in 0.5'f .. 0.7'f
    of 1700:
      doAssert face.morphWeights[mouth] > 0.75
      doAssert z in 1.3'f .. 1.6'f
    of 1766: doAssert vm.graphics.placements.len > 0 and z in 1.6'f .. 2.0'f
    of 2030: doAssert blade.x > 0.5 and blade.y < -0.5
    of 2380: doAssert blade.x < -0.7 and blade.y > 0.5
    of 2950: doAssert blade.x < -0.6
    of 3340: doAssert chest.mat[2, 2] > 0.8
    of 3500: doAssert blade.x > 0.8 and rightFoot.mat.pos.y > 0.25
    of 3600: doAssert blade.z > 0.7
    of 3940: doAssert vm.graphics.placements.len == 0
    of 4000, 5000:
      doAssert vm.graphics.placements.len == 0
      doAssert blade.x < -0.6 and blade.y < -0.1
      doAssert rightHip.mat.pos.y < 0.61
      doAssert face.morphWeights[blink] in 0.1'f .. 0.2'f
    else: discard
  checkDraw(root, sword, hand, chest)
  checkCut(root, sword, trail, chest, rightFoot, leftFoot)

checkTake(initNiftyVm("examples/nifty_sword/game", ["tmp/nifty_sword/sword_art"]))
checkTake(initNiftyVm("tmp/nifty_sword/sword.zip", interpreted = true))
echo "Sword take passed in native and interpreted Nifty."
