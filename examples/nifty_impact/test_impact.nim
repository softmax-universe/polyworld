## Run after pack_impact, from the Polyworld root.
import std/[math, os, sets, strutils], gltf, vmath, paddy/common, tailoring
from windy/common import Button, Key1, Key2, KeyD, KeyS, KeyJ, KeyP, KeySpace,
  KeyLeftShift, KeyU, KeyRight, KeyO, KeyV, KeyEnter, KeyDown, KeyUp, KeyEscape,
  KeyLeftControl, KeyK, KeyL, KeyI, KeyBackspace, KeyTab, MouseLeft, KeyLeft
import polyworld/[niftyvm, niftymaterials]

const
  Source = "examples/nifty_impact/game"
  Packed = "tmp/nifty_impact"

proc checkWaist(root: Node) =
  # Inspect the exported mesh, including UV splits. The shorts must extend
  # behind the shirt but stay below its flex zone. A common rigid attachment
  # carries this clearance through every clip on the player.
  var hemRing, elastic: seq[Vec2]
  var top = 0'f
  for n in root.walkNodes:
    if n.mesh == nil or n.name notin ["VneckTshirt", "BoardShorts"]: continue
    let jersey = n.name == "VneckTshirt"
    for p in n.mesh.primitives:
      var hipWeights: seq[float32]
      for i, v in p.points:
        let w = p.jointWeights[i]
        doAssert abs(w.x+w.y+w.z+w.w-1) < 0.0001
        doAssert abs(length(p.normals[i])-1) < 0.001
        var hipWeight = 0'f
        for k in 0..3:
          if n.skin.joints[p.jointIds[i][k]].name == "J_Bip_C_Hips":
            hipWeight += w[k]
        hipWeights.add hipWeight
        if (jersey and v.y > HipLock) or (not jersey and v.y < Hem): continue
        doAssert hipWeight > 0.9999
        if jersey:
          if abs(v.y-Hem) < 0.0001: hemRing.add vec2(v.x,v.z)
        else:
          top = max(top, v.y)
          elastic.add vec2(v.x,v.z)
      if not jersey:
        # A sudden switch between the hip and thigh inverted faces on
        # the stock shorts even in the starting stance.
        template verify(indices: untyped) =
          for t in countup(0, indices.len-3, 3):
            for k in 0..2:
              let a = indices[t+k]
              let b = indices[t+(k+1) mod 3]
              doAssert abs(hipWeights[a]-hipWeights[b]) < 0.35
        verify(p.indices16)
        verify(p.indices32)
  doAssert hemRing.len > 16 and elastic.len > 16
  doAssert top in Hem+0.010'f .. HipLock
  for i in 0..<64:
    let angle = i.float32 * PI.float32 / 32
    let axis = vec2(cos(angle),sin(angle))
    var outer, inner = -1'f
    for v in hemRing: outer = max(outer,dot(v,axis))
    for v in elastic: inner = max(inner,dot(v,axis))
    doAssert outer - inner > 0.002, "Waistband too close to jersey at " & $angle

proc checkMotion(root: Node) =
  # Check the actual exported rig, including conversion back to local axes.
  for clip in root.animations:
    for c in clip.channels:
      doAssert c.times[0] == 0 and abs(c.times[^1]-clip.duration) < 0.001
      for i,q in c.valuesQuat:
        doAssert abs(length(q)-1) < 0.001
        if i > 0: doAssert dot(q,c.valuesQuat[i-1]) >= 0
      if clip.name in ["Guard","Walk","Sprint_Loop","Rally"]:
        if c.path == AnimRotation:
          doAssert abs(dot(c.valuesQuat[0],c.valuesQuat[^1])) > 0.9999
        elif c.path == AnimTranslation:
          doAssert length(c.valuesVec3[0]-c.valuesVec3[^1]) < 0.0001

  proc joint(clip, ms: int, name: string): Vec3 =
    root.resetToBase()
    applyClipAt(root.animations[clip], ms.float32/1000)
    root.updateTransforms()
    for n in root.walkNodes:
      if n.name == "J_Bip_" & name: return n.mat.pos
    raise newException(ValueError,"No joint " & name)

  let support = joint(1,80,"L_Foot")
  for ms in countup(80,280,20):
    let foot = joint(1,ms,"L_Foot")
    doAssert length(foot.xz-support.xz) < 0.003
  let strike = joint(1,160,"R_Foot")
  doAssert strike.z in 0.16'f..0.32'f and strike.y < 0.23
  doAssert joint(1,80,"R_Foot").z < -0.20
  doAssert joint(1,220,"R_Foot").z > strike.z+0.2
  doAssert joint(2,100,"R_Hand").z > 0.55
  doAssert joint(8,400,"C_Head").y < 0.24
  doAssert joint(8,860,"C_Head").y > 1.3
  root.resetToBase()
  root.updateTransforms()

proc checkGame(interpreted: bool) =
  let vm =
    if interpreted: initNiftyVm(Packed / "impact.zip", interpreted = true)
    else: initNiftyVm(Source, [Packed / "art"])
  defer: vm.close()
  doAssert vm.assets.len == 10
  var hair: HashSet[string]
  for asset in vm.assets:
    let root = asset.file.root
    checkWaist(root)
    doAssert root.animations.len == 13
    doAssert root.animations[12].name == "Walk"
    doAssert root.animations[7].name == "Comet"
    doAssert root.animations[8].name == "Tumble"
    checkMotion(root)
    var parts: HashSet[string]
    for n in root.walkNodes:
      if n.mesh == nil: continue
      doAssert n.skin != nil
      parts.incl n.name
      if n.name.startsWith("Hair_"): hair.incl n.name
      for p in n.mesh.primitives:
        doAssert p.points.len > 0 and p.points.len == p.jointWeights.len
    for name in ["VneckTshirt","BoardShorts","Face","Body"]: doAssert name in parts
  doAssert hair.len == 10
  vm.graphics.viewport = ivec2(1280,720)

  proc play(pressed: set[Button] = {}, down: set[Button] = {}, ms = 20) =
    vm.step(FrameInput(dtMilli: ms, down: down, pressed: pressed))
    doAssert vm.scene.postDivisor == 1 and vm.scene.postMaterial != 0

  proc actors(): int =
    for cmd in vm.scene.commands:
      if cmd.kind == DrawCharacterCmd: inc result

  proc soraPose(): DrawCommand =
    for cmd in vm.scene.commands:
      if cmd.kind == DrawCharacterCmd and cmd.charAssetId == 0: return cmd
    raise newException(ValueError, "Missing Sora")

  proc finishValue(name: string, component = 0): float32 =
    let lib = vm.bundle.shaders.materials
    let material = lib.instance(vm.scene.postMaterial)
    for i, field in lib.definitions[material.definition].fields:
      if field.name == name: return material.values[i].numbers[component]
    raise newException(ValueError, "Missing finish uniform " & name)

  template stats: untyped = vm.scene.hudNumbers
  play()
  doAssert actors() == 3 and finishValue("homeView") == 1
  doAssert finishValue("homeView",1) == 0 and finishValue("homeView",2) == 1
  play({KeyRight})
  doAssert finishValue("homeView",2) == 2
  play({KeyLeft})
  play({KeyLeft})
  doAssert finishValue("homeView",2) == 0
  # Click the right arrow, then Tutorial. A parked mouse must not
  # override keyboard or gamepad navigation.
  vm.graph.pointerX = 512
  vm.graph.pointerY = 350
  play({MouseLeft})
  doAssert finishValue("homeView",2) == 1 and finishValue("homeView") == 1
  vm.graph.pointerX = 254
  vm.graph.pointerY = 445
  play({MouseLeft})
  doAssert finishValue("homeView") == 2 and actors() == 2
  doAssert stats[6] == 0 and stats[1] == 0
  let startX = soraPose().charX
  play({}, {KeyD},100)
  doAssert soraPose().charX > startX
  vm.graph.pointerX = 697
  vm.graph.pointerY = 20
  play({MouseLeft})
  doAssert soraPose().charX == startX and stats[6] == 0
  vm.graph.pointerX = 822
  play({MouseLeft})
  doAssert finishValue("score",3) == 5
  play({KeyP})
  play({KeyEnter})
  doAssert finishValue("lesson") == 0 # No skipping an unfinished drill.
  for i in 0..13:
    doAssert finishValue("lesson") == i.float32
    doAssert actors() == (if i in 7..12: 3 else: 2)
    case i
    of 0,2:
      for n in 0..2:
        if i == 0: play({}, {KeyRight},100)
        else: play({}, {KeyD,KeyLeftShift},100)
    of 1: play({}, {KeyLeftControl,KeyUp})
    of 3:
      play({KeyJ})
      doAssert finishValue("lesson",1) == 3
      for n in 1..30: play()
      doAssert stats[0] == 2 and stats[1] == 2
      play({KeyJ})
      for n in 1..30: play()
      doAssert stats[0] == 0 and stats[1] == 0
    of 4: play({KeyK})
    of 5: play({KeySpace})
    of 6:
      play({KeySpace})
      play({KeyK})
    of 7: play({KeyJ})
    of 8:
      play({KeyK},{KeyLeftControl,KeyLeft})
      for n in 1..22: play()
      doAssert finishValue("lesson",1) == 8 # Missing a jab cannot count.
      play({KeyK})
    of 9: play({KeyL})
    of 10,11: play({KeyI})
    else: play({KeyU})
    for n in 1..18: play()
    doAssert finishValue("lesson",1) == (i+1).float32, $i & " " & $stats
    if i == 11: doAssert stats[1] == 0
    if i == 4 or i == 8 or i == 11 or i == 13:
      for n in 1..24: play(ms=100)
      doAssert finishValue("lesson") == i.float32
      doAssert stats[1] == (if i == 8 or i == 11: 5 else: 0)
    if i == 0:
      vm.graph.pointerX = 1070
      vm.graph.pointerY = 650
      play({MouseLeft})
    else: play({KeyEnter})
  doAssert finishValue("lesson") == 14 and actors() == 3
  play({KeyBackspace})
  doAssert finishValue("lesson") == 13 and finishValue("lesson",1) == 14
  play({KeyTab})
  play({KeyEnter})
  play({KeyEnter})
  doAssert finishValue("homeView") == 1
  play({KeyUp})
  play({KeyEnter})
  doAssert finishValue("homeView",1) == 3 and not vm.graph.closeRequested
  play({KeyEscape})
  doAssert finishValue("homeView",1) == 0
  var navPad = Gamepad(id: 2)
  proc navigate(key: GamepadButton) =
    navPad.pressed = 1'u64 shl key.ord
    navPad.buttons = navPad.pressed
    vm.step(FrameInput(dtMilli: 20, gamepads: @[navPad]))
  navigate(GamepadDown)
  navigate(GamepadA)
  doAssert finishValue("homeView") == 2 and stats[7] == 0
  proc roll(ms = 20) =
    navPad.buttons = 0
    navPad.pressed = 0
    vm.step(FrameInput(dtMilli: ms, gamepads: @[navPad]))
  for i in 0..13:
    case i
    of 0,2:
      navPad.axes[GamepadLStickX.int] = 1
      if i == 2: navPad.pressures[GamepadL2.int] = 1
      for n in 1..3: roll(100)
    of 1:
      navPad.axes[GamepadRStickX.int] = 1
      roll()
    of 3,7: navigate(GamepadR1)
    of 4,8: navigate(GamepadB)
    of 5: navigate(GamepadA)
    of 6:
      navigate(GamepadA)
      navigate(GamepadR2)
    of 9: navigate(GamepadX)
    of 10,11: navigate(GamepadL1)
    else: navigate(GamepadY)
    navPad = Gamepad(id: 2)
    for n in 1..7: roll(100)
    doAssert finishValue("lesson",1) == (i+1).float32, $i & " " & $stats
    navigate(GamepadR3)
  doAssert finishValue("lesson") == 14
  navigate(GamepadSelect)
  doAssert finishValue("lesson") == 13
  navigate(GamepadStart)
  navigate(GamepadL1)
  doAssert finishValue("homeView") == 1
  # One tilt per change, even if held. Compare the nearest defender on
  # the same opening run at each level. Only the opposition changes.
  roll()
  navPad.axes[GamepadLStickX.int] = -1
  roll()
  roll()
  doAssert finishValue("homeView",2) == 0
  navPad = Gamepad(id: 2)
  roll()
  var redX, blueX: array[3,float32]
  for level in 0..2:
    if level > 0: navigate(GamepadRight)
    doAssert finishValue("homeView",2) == level.float32
    navigate(GamepadA)
    play({}, {KeyRight},100)
    for c in vm.scene.commands:
      if c.kind == DrawCharacterCmd and c.charAssetId == 5: redX[level] = c.charX
    blueX[level] = soraPose().charX
    play({KeyEscape})
    play({KeyEscape})
    doAssert finishValue("homeView") == 1
  doAssert redX[0] > redX[1] and redX[1] > redX[2], $redX
  doAssert blueX[0] == blueX[1] and blueX[1] == blueX[2]
  play({KeyLeft})
  play({KeyEnter})
  echo "Menu and all tutorial drills passed (interpreted=", interpreted, ")"
  doAssert actors() == 10 and finishValue("ink") == 1
  play({Key1,KeyO})
  doAssert actors() == 5 and finishValue("ink") == 2
  play({Key2,KeyO})
  doAssert actors() == 5 and finishValue("ink") == 0
  play({Key2})
  doAssert finishValue("ink") == 0 and finishValue("marker",2) == 1
  play({KeyO})
  doAssert finishValue("ink") == 1
  play({KeyV})
  doAssert finishValue("marker",2) == 0
  play({KeyV})
  doAssert finishValue("ink") == 1 and finishValue("marker",2) == 1
  doAssert actors() == 10 and stats[6] == 0
  # Buffer a pass pressed between simulation ticks. Transfer input on
  # release at tick 8, while the ball still has to travel to the wing.
  play({KeyJ}, {KeyS}, 8)
  doAssert stats[6] == 0
  play({}, {KeyS}, 12)
  doAssert soraPose().charClip == 1 and soraPose().charFromClip == 0
  doAssert soraPose().charFromWeight > 0 and soraPose().charFromWeight < 1
  for tick in 2..8: play()
  doAssert soraPose().charFromWeight == 0
  doAssert abs(soraPose().charAnimTime-0.16) < 0.001
  doAssert stats[0] == 2 and stats[1] == 10, $stats
  for tick in 9..21: play()
  doAssert stats[1] == 2, $stats
  let before = vm.scene.camera
  play({KeyP})
  play({KeyU}, {KeyD}, 100)
  doAssert stats[6] == 21 and vm.scene.camera == before
  play({KeyP,KeySpace}, {KeyD,KeyLeftShift})
  doAssert stats[7] == 5
  for tick in 1..18: play({}, {KeyD,KeyLeftShift})
  doAssert vm.scene.camera.eyeX > before.eyeX
  play({KeyU})
  doAssert stats[5] == 0 and stats[7] == 7
  var launched = false
  for tick in 1..72:
    play()
    if stats[2] == 2 and stats[1] == 10: launched = true
  doAssert launched and stats[3] == 1 and stats[4] == 0, $stats
  doAssert vm.scene.camera.eyeX > 8 and vm.scene.camera.eyeZ > 10
  for tick in 1..100:
    play()
    if stats[1] == 5: break
  doAssert stats[1] == 5, $stats
  # Exercise the defence, both goal lines, final whistle and restart freeze.
  for frame in 0..<1300:
    play(ms = 100)
    if stats[6] >= 4500 or stats[3] == 5 or stats[4] == 5: break
  doAssert stats[6] >= 4500 or stats[3] == 5 or stats[4] == 5, $stats
  doAssert stats[4] > 0
  for frame in 0..<25: play(ms = 100)
  let final = stats
  play({KeyJ,KeyU},{KeyD},100)
  doAssert stats == final
  echo "Match passed (interpreted=", interpreted, "), final HUD ", final

  # Feed the same snapshots that Paddy supplies in the player. Slot zero
  # uses XInput on Windows, whose positive Y points up.
  const down = when defined(windows) or defined(macosx): -1'f else: 1'f
  var pad = Gamepad(id: 0)
  proc press(key: GamepadButton) =
    pad.pressed = 1'u64 shl ord(key)
    pad.buttons = pad.pressed
  proc frame(ms = 20) =
    vm.step(FrameInput(dtMilli: ms, gamepads: @[pad]))
    pad.pressed = 0
    pad.buttons = 0
  proc sora(): Vec3 =
    for c in vm.scene.commands:
      if c.kind == DrawCharacterCmd and c.charAssetId == 0:
        return vec3(c.charX, c.charY, c.charZ)
    raise newException(ValueError, "Missing player")

  press(GamepadStart)
  frame()
  doAssert stats[3] == 0 and stats[4] == 0 and stats[6] == 0
  doAssert finishValue("info",3) == 2
  # Use the controls from a nonzero slot without a keyboard. The pause
  # guide must remain available even when the match HUD has been hidden.
  pad = Gamepad(id: 2)
  let wide = vm.scene.camera
  press(GamepadR3)
  frame()
  doAssert vm.scene.camera.eyeZ < wide.eyeZ
  press(GamepadR3)
  frame()
  doAssert vm.scene.camera.eyeZ == wide.eyeZ
  press(GamepadSelect)
  frame()
  doAssert finishValue("info",2) == 0
  press(GamepadStart)
  frame()
  doAssert finishValue("score",3) == 5 and finishValue("info",2) == 1
  press(GamepadUp)
  frame()
  doAssert finishValue("ink") == 2
  press(GamepadDown)
  frame()
  doAssert finishValue("marker",2) == 0
  press(GamepadLeft)
  frame()
  doAssert actors() == 5 and finishValue("info",3) == 3
  discard soraPose()
  press(GamepadRight)
  frame()
  doAssert actors() == 5
  for c in vm.scene.commands:
    if c.kind == DrawCharacterCmd: doAssert c.charAssetId >= 5
  press(GamepadB)
  frame()
  doAssert actors() == 10 and finishValue("score",3) == 5
  press(GamepadB)
  frame()
  frame()
  doAssert stats[6] == 0 and finishValue("info",2) == 0 # No shot on resume.
  press(GamepadTouchpad)
  frame()
  doAssert finishValue("info",2) == 1
  press(GamepadL3)
  pad.axes[GamepadLStickX.int] = -1
  let kickoffX = sora().x
  frame()
  doAssert kickoffX - sora().x in 0.147'f..0.149'f
  pad = Gamepad(id: 2)
  press(GamepadGripL)
  frame()
  doAssert stats[7] == 5
  press(GamepadStart)
  frame()
  let holdY = 1'u64 shl ord(GamepadY)
  pad.buttons = holdY # Already held when entering pause.
  frame(100)
  doAssert finishValue("holds") == 0
  press(GamepadY)
  frame(100)
  doAssert abs(finishValue("holds")-0.1) < 0.001
  frame(100)
  doAssert finishValue("holds") == 0 and stats[6] == 2
  press(GamepadY)
  for i in 1..10:
    pad.buttons = holdY
    frame(100)
    if i < 10: doAssert stats[6] == 2
  doAssert stats[6] == 0 and stats[1] == 0 and stats[5] == 100
  doAssert finishValue("score",3) == 0 and finishValue("holds") == 0
  pad = Gamepad(id: 0)
  let start = sora()
  pad.axes[GamepadLStickX.int] = 0.09
  pad.axes[GamepadRStickY.int] = down
  frame()
  doAssert stats[6] == 0 and sora() == start
  pad.axes[GamepadLStickX.int] = 0.575
  frame()
  let walk = sora()
  doAssert walk.x - start.x in 0.051'f..0.055'f and walk.z == start.z
  doAssert soraPose().charClip == 12
  pad.axes[GamepadLStickX.int] = 1
  pad.pressures[GamepadL2.int] = 0.8
  frame()
  doAssert sora().x - walk.x in 0.147'f..0.149'f
  doAssert soraPose().charClip == 10 and soraPose().charFromClip == 12
  pad = Gamepad(id: 0)
  press(GamepadStart)
  frame()
  let frozen = sora()
  press(GamepadDown)
  frame()
  doAssert sora() == frozen
  press(GamepadStart)
  frame()
  press(GamepadDown)
  frame()
  doAssert sora().z > frozen.z
  play(down = {KeyRight}) # Unplugged. Keyboard still drives the match.
  doAssert sora().x > frozen.x
  # Aim toward Rei while moving upfield in the opposite direction.
  # Release both sticks before the simulation consumes the pass.
  pad.axes[GamepadLStickY.int] = -down
  pad.axes[GamepadRStickY.int] = down
  press(GamepadR1)
  frame(8)
  pad = Gamepad(id: 0)
  frame(12)
  for tick in 2..8: frame()
  doAssert stats[0] == 2 and stats[1] == 10, $stats
  for tick in 9..21: frame()
  doAssert stats[1] == 2
  press(GamepadA)
  frame()
  doAssert stats[7] == 5
  pad.pressures[GamepadR2.int] = 0.8
  frame()
  doAssert stats[7] == 6 # Aerial volley
  for tick in 2..8: frame()
  doAssert stats[2] == 1
  # A short trigger tap can arrive pressed and released in a single poll.
  pad = Gamepad(id: 0)
  press(GamepadStart)
  frame()
  press(GamepadY)
  for i in 1..10:
    pad.buttons = holdY
    frame(100)
  press(GamepadR2)
  pad.released = pad.pressed
  pad.buttons = 0
  frame()
  doAssert stats[7] == 1
  pad = Gamepad(id: 2)
  press(GamepadStart)
  frame()
  press(GamepadX)
  frame(100)
  doAssert abs(finishValue("holds",1)-0.1) < 0.001
  frame()
  doAssert finishValue("holds",1) == 0
  press(GamepadX)
  for i in 1..10:
    pad.buttons = 1'u64 shl ord(GamepadX)
    frame(100)
    doAssert vm.graph.closeRequested == (i == 10)
  echo "Twin sticks passed (interpreted=", interpreted, ")"

proc checkContacts(interpreted: bool) =
  let fixture = Packed / "contacts"
  createDir(fixture)
  copyFile(Source / "league.nifty",fixture / "league.nifty")
  copyFile(Source / "controls.nifty",fixture / "controls.nifty")
  copyFile("examples/nifty_impact/contacts.nifty",fixture / "main.nifty")
  copyFile(Source / "game.json",fixture / "game.json")
  let vm = initNiftyVm(fixture, interpreted = interpreted)
  defer: vm.close()
  var cases: array[10, array[8,int64]]
  for i, stats in cases.mpairs:
    vm.step(FrameInput(frameIndex: i, dtMilli: 20))
    stats = vm.scene.hudNumbers
  const down = 8
  doAssert cases[0][0] == down and cases[0][1] > 0 and cases[0][2] == 10
  doAssert cases[1][0] == down and cases[1][1] > cases[0][1]
  doAssert cases[2][1] < 0 and cases[2][2] == 0 # Pull steals possession.
  doAssert cases[3][0] != down and cases[3][2] == 5 # Jump evades the punch.
  doAssert cases[4][0] == down and cases[4][3] == 0
  doAssert cases[5][0] == down and cases[5][4] == down and cases[5][3] == 2
  doAssert cases[6][2] == 9 # The keeper catches an ordinary shot.
  doAssert cases[7][0] == down and cases[7][4] == down and cases[7][5] < 100
  doAssert cases[8][6] < 0 # The ball crossed above the bar.
  doAssert cases[9][7] == 1
  var attacks: array[6, array[8,int64]]
  for i, button in [GamepadB,GamepadB,GamepadX,GamepadL1,GamepadY,GamepadY]:
    let bit = 1'u64 shl button.int
    var pad = Gamepad(id: 0, buttons: bit, pressed: bit)
    pad.axes[GamepadRStickX.int] = if i == 0: -1 else: 1
    if i == 5:
      const up = when defined(windows) or defined(macosx): 1'f else: -1'f
      pad.axes[GamepadLStickY.int] = -up
      pad.axes[GamepadRStickY.int] = up
    vm.step(FrameInput(frameIndex: 10+i, dtMilli: 20, gamepads: @[pad]))
    attacks[i] = vm.scene.hudNumbers
  doAssert attacks[0][0] != down # A jab aimed away misses.
  doAssert attacks[1][0] == down
  doAssert attacks[2][1] > attacks[1][1]
  doAssert attacks[3][2] == 0 # LB steals the ball.
  doAssert attacks[4][0] == down and attacks[4][5] == 15 # Burst earns one hit back.
  doAssert attacks[5][3] == 2 and attacks[5][7] < 0 # Comet aimed up, moving down.
  for i, button in [GamepadGripR, GamepadGripL2, GamepadGripR2]:
    let bit = 1'u64 shl button.int
    var pad = Gamepad(id: 3, buttons: bit, pressed: bit)
    pad.axes[GamepadRStickX.int] = 1
    vm.step(FrameInput(frameIndex: 12+i, dtMilli: 20, gamepads: @[pad]))
    doAssert vm.scene.hudNumbers == attacks[i+2]

for interpreted in [false,true]:
  checkContacts(interpreted)
  checkGame(interpreted)
