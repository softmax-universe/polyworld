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
  for n in root.walkNodes:
    case n.name
    of "Face": face = n
    of "J_Bip_R_Hand": hand = n
    of "J_Bip_C_UpperChest": chest = n
    of "Katana": sword = n
    else: discard
  doAssert face != nil and chest != nil and hand != nil and sword != nil
  doAssert sword in hand.nodes
  root.activeClips = @[0]
  vm.graphics.viewport = ivec2(1280, 720)
  let marks = [0, 290, 400, 1700, 1766, 2030, 2380, 2950, 3033, 3540, 3850, 3940, 4000, 5000]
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
    case t
    of 0:
      doAssert face.morphWeights[0] == 1 and vm.scene.camera.eyeZ < 0.5
    of 290: doAssert face.morphWeights[0] in 0.1'f .. 0.9'f
    of 400: doAssert face.morphWeights[0] == 0
    of 1700: doAssert vm.scene.camera.eyeZ in 0.7'f .. 1.0'f
    of 1766: doAssert vm.graphics.placements.len > 0 and vm.scene.camera.eyeZ > 2
    of 2030: doAssert blade.x > 0.5 and blade.y < -0.5
    of 2380: doAssert blade.x < -0.7 and blade.y > 0.5
    of 2950: doAssert blade.y > 0.7
    of 3033: doAssert blade.x < -0.5 and blade.y < -0.5
    of 3540: doAssert chest.mat[2, 2] > 0
    of 3940: doAssert vm.graphics.placements.len > 0
    of 4000, 5000:
      doAssert vm.graphics.placements.len == 0
      doAssert blade.x > 0.4 and blade.y < -0.7
    else: discard

checkTake(initNiftyVm("examples/nifty_sword/game", ["tmp/nifty_sword/sword_art"]))
checkTake(initNiftyVm("tmp/nifty_sword/sword.zip", interpreted = true))
echo "Sword take passed in native and interpreted Nifty."
