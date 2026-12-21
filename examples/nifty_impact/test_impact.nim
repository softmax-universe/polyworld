## Run after pack_impact, from the Polyworld root.
import std/[os, sets, strutils], gltf, vmath
from windy/common import Button, Key1, Key2, KeyD, KeyS, KeyJ, KeyP, KeySpace,
  KeyLeftShift, KeyU
import polyworld/niftyvm

const
  Source = "examples/nifty_impact/game"
  Packed = "tmp/nifty_impact"

proc checkGame(interpreted: bool) =
  let vm =
    if interpreted: initNiftyVm(Packed / "impact.zip", interpreted = true)
    else: initNiftyVm(Source, [Packed / "art"])
  defer: vm.close()
  doAssert vm.assets.len == 10
  var hair: HashSet[string]
  for asset in vm.assets:
    let root = asset.file.root
    doAssert root.animations.len == 12
    doAssert root.animations[7].name == "Comet"
    doAssert root.animations[8].name == "Tumble"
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

  template stats: untyped = vm.scene.hudNumbers
  play()
  doAssert actors() == 10
  play({Key1})
  doAssert actors() == 5
  play({Key2})
  doAssert actors() == 5
  play({Key2})
  doAssert actors() == 10 and stats[6] == 0
  # Buffer a pass pressed between simulation ticks. Transfer input on
  # release at tick 8, while the ball still has to travel to the wing.
  play({KeyJ}, {KeyS}, 8)
  doAssert stats[6] == 0
  play({}, {KeyS}, 12)
  for tick in 2..8: play()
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

proc checkContacts(interpreted: bool) =
  let fixture = Packed / "contacts"
  createDir(fixture)
  copyFile(Source / "league.nifty",fixture / "league.nifty")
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

for interpreted in [false,true]:
  checkContacts(interpreted)
  checkGame(interpreted)
