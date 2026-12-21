## Run after pack_sword. Exercise both the unpacked script and the standalone zip.
import gltf, vmath
import polyworld/niftyvm

proc checkTake(vm: NiftyVm) =
  defer: vm.close()
  doAssert vm.assets.len == 1
  let root = vm.assets[0].file.root
  doAssert root.animations.len == 1
  doAssert root.animations[0].name == "Draw"
  doAssert root.animations[0].duration == 4
  var face, hand, sword, chest: Node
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
    else: discard
  doAssert face != nil and chest != nil and hand != nil and sword != nil
  doAssert sword in hand.nodes
  for joint in [rightHip, rightKnee, rightFoot, leftHip, leftKnee, leftFoot]:
    doAssert joint != nil
  let
    blink = face.mesh.targetNames.find("EYE_Close")
    mouth = face.mesh.targetNames.find("MTH_Angry")
  doAssert blink >= 0 and mouth >= 0
  root.activeClips = @[0]
  vm.graphics.viewport = ivec2(1280, 720)
  let marks = [0, 300, 400, 1000, 1700, 1766, 2030, 2380, 2950, 3033,
               3540, 3600, 3700, 3733, 3800, 3850, 3900, 3940, 4000, 5000]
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
      # The trailing shin points up and back toward the body through the
      # entire hold. A reversed knee used to fling the boot out to the left.
      let shin = normalize(rightFoot.mat.pos - rightKnee.mat.pos)
      doAssert shin.x > 0.25 and shin.y > 0.55
      doAssert rightFoot.mat.pos.y > rightHip.mat.pos.y
      doAssert leftFoot.mat.pos.y < leftKnee.mat.pos.y
      doAssert leftKnee.mat.pos.y < leftHip.mat.pos.y
    case t
    of 0:
      doAssert face.morphWeights[blink] == 1 and vm.scene.camera.eyeZ < 0.5
      doAssert face.morphWeights[mouth] < 0.25
    of 300: doAssert face.morphWeights[blink] in 0.5'f .. 0.85'f
    of 400:
      doAssert face.morphWeights[blink] == 0
      doAssert face.morphWeights[mouth] in 0.3'f .. 0.45'f
    of 1000: doAssert face.morphWeights[mouth] in 0.5'f .. 0.7'f
    of 1700:
      doAssert face.morphWeights[mouth] > 0.75
      doAssert vm.scene.camera.eyeZ in 0.7'f .. 1.0'f
    of 1766: doAssert vm.graphics.placements.len > 0 and vm.scene.camera.eyeZ > 2
    of 2030: doAssert blade.x > 0.5 and blade.y < -0.5
    of 2380: doAssert blade.x < -0.7 and blade.y > 0.5
    of 2950: doAssert blade.y > 0.7
    of 3033: doAssert blade.x < -0.5 and blade.y < -0.5
    of 3540, 3600:
      doAssert chest.mat[2, 2] > 0
      doAssert leftKnee.mat.pos.y > leftHip.mat.pos.y
      doAssert leftKnee.mat.pos.x < leftHip.mat.pos.x
    of 3940: doAssert vm.graphics.placements.len > 0
    of 4000, 5000:
      doAssert vm.graphics.placements.len == 0
      doAssert blade.x > 0.4 and blade.y < -0.7
    else: discard

checkTake(initNiftyVm("examples/nifty_sword/game", ["tmp/nifty_sword/sword_art"]))
checkTake(initNiftyVm("tmp/nifty_sword/sword.zip", interpreted = true))
echo "Sword take passed in native and interpreted Nifty."
