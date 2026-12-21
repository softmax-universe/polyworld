## Drive the same keys as the desktop player, including all nine round trips.
import std/[algorithm, deques, strutils]
import pixie
from windy/common import Button, KeyE, KeyG, KeySpace, KeyA, KeyW,
  KeyLeft, KeyRight, KeyUp, KeyDown, KeyLeftShift, KeyV
import polyworld/niftyvm

const
  Game = "examples/nifty_heartleaf/game"
  Art = Game & "/art/"
  Doors = [(237, 816), (107, 553), (147, 354), (196, 184), (375, 143),
    (569, 210), (593, 373), (590, 582), (493, 787)]

type Keys = set[Button]

proc tick(vm: NiftyVm, down: Keys = {}, pressed: Keys = {}, ms = 16) =
  vm.voice.voiceKeys(down, pressed, true)
  vm.step(FrameInput(down: down, pressed: pressed, dtMilli: ms))
  doAssert vm.graphics.pixelFrame.token > 0 and vm.scene.commands.len == 0

proc feet(vm: NiftyVm): (int, int) =
  (vm.scene.hudNumbers[0].int, vm.scene.hudNumbers[1].int)

proc visit(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  template state: untyped = vm.scene.hudNumbers
  vm.graphics.viewport = ivec2(1280, 720)
  vm.tick()
  doAssert vm.feet == (244, 250) and vm.graphics.pixelFrame.zoom == 3
  let count = vm.graphics.surfaces.len
  doAssert state[4] == 2 and state[3] == 0
  vm.tick(pressed = {KeyE})
  doAssert state[3] == 0 and vm.voice.phase == VoiceOff
  vm.tick({KeyV}, {KeyV})
  doAssert state[3] == 2 and vm.voice.phase == VoiceRecording
  doAssert vm.voice.voice == "coral"
  vm.tick({KeyDown, KeyV}, ms = 98)
  doAssert vm.feet == (244, 258) and state[3] == 2
  vm.tick({KeyUp}, ms = 98)
  doAssert vm.feet == (244, 250)
  vm.voice.phase = VoiceReady
  vm.voice.heard = repeat("W", 192)
  vm.voice.caption = repeat("W", 100) & repeat(" picnic", 13)
  vm.tick()
  for i in 0..<51: vm.tick(ms = 100)
  doAssert state[3] == 0
  vm.voice.resetVoice()

  # Approach Sasha's right garden and collect it once.
  for i in 0 ..< 4: vm.tick({KeyA}, ms = 98)
  for i in 0 ..< 7: vm.tick({KeyW}, ms = 98)
  doAssert vm.feet == (212, 194), $vm.feet
  vm.tick(pressed = {KeyE})
  doAssert state[5] == 1, $state
  vm.tick(pressed = {KeyE})
  doAssert state[5] == 1 and state[3] == 0
  for i in 0 ..< 2: vm.tick({KeyLeft}, ms = 98)
  vm.tick({KeyUp}, ms = 98)
  doAssert state[7] == 4, $state
  let back = vm.feet
  vm.tick(pressed = {KeySpace})
  doAssert state[2] == 4 and vm.feet == (125, 71)
  vm.tick({KeyDown}, ms = 100)
  doAssert state[4] == 3 and state[3] == 0
  vm.tick(pressed = {KeyG})
  doAssert state[3] == 3 and state[5] == 0 and state[6] == 1
  doAssert vm.voice.request == GameReaction and "avocado" in vm.voice.cue
  vm.voice.resetVoice()
  for i in 0 ..< 4: vm.tick({KeyUp, KeyLeftShift}, ms = 100)
  # The exterior side of the door blocks further movement until interaction.
  doAssert vm.feet[1] in 50..60 and state[7] == 4
  vm.tick(pressed = {KeyE})
  doAssert state[2] == 0 and vm.feet == back
  vm.graphics.viewport = ivec2(1920, 1080)
  vm.tick()
  doAssert vm.graphics.pixelFrame.zoom == 5
  doAssert vm.graphics.surfaces.len == count

proc walkTo(vm: NiftyVm, mask: Image, target: (int, int)) =
  # An independent four-neighbor search proves door access from the previous
  # house. Replay the route through the controller without teleporting.
  let w = mask.width
  let (x, y) = vm.feet
  let start = x + y * w
  let finish = target[0] + target[1] * w
  var parent = newSeq[int](mask.data.len)
  var queue = initDeque[int]()
  parent[start] = start
  queue.addLast(start)
  while queue.len > 0 and parent[finish] == 0:
    let here = queue.popFirst()
    for next in [here - 1, here + 1, here - w, here + w]:
      if next > 0 and next < parent.len and parent[next] == 0 and
          abs(next mod w - here mod w) <= 1 and mask.data[next].a > 0:
        parent[next] = here
        queue.addLast(next)
  doAssert parent[finish] != 0, "Inaccessible door " & $target
  var route: seq[Button]
  var p = finish
  while p != start:
    let delta = p - parent[p]
    route.add(if delta == 1: KeyRight elif delta == -1: KeyLeft
              elif delta == w: KeyDown else: KeyUp)
    p = parent[p]
  route.reverse()
  var i, elapsed = 0
  while i < route.len:
    let key = route[i]
    var n = 1
    while i + n < route.len and n < 8 and route[i + n] == key: inc n
    i += n
    let time = (i * 1000 + 81) div 82
    vm.tick({key}, ms = time - elapsed)
    elapsed = time
  doAssert vm.feet == target, $vm.feet & " expected " & $target

proc allHouses() =
  let vm = initNiftyVm(Game)
  defer: vm.close()
  vm.graphics.viewport = ivec2(960, 540)
  vm.tick()
  let mask = readImage(Art & "map_walkable.png")
  for i, target in Doors:
    vm.walkTo(mask, target)
    vm.tick(pressed = {KeyE})
    doAssert vm.scene.hudNumbers[2] == i + 1
    vm.tick({KeyV}, {KeyV})
    doAssert vm.voice.phase == VoiceRecording and vm.scene.hudNumbers[3] > 0
    if i > 0: doAssert vm.scene.hudNumbers[3] == i
    vm.voice.resetVoice()
    vm.tick(pressed = {KeyE})
    doAssert vm.scene.hudNumbers[2] == 0 and vm.feet == target

proc makeFriends() =
  let vm = initNiftyVm(Game)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280, 720)
  vm.tick()
  let paths = readImage(Art & "map_walkable.png")
  let floorMask = readImage(Art & "home_map_walkable.png")
  template state: untyped = vm.scene.hudNumbers
  for i, plot in [(288, 409), (290, 450), (319, 481), (385, 490),
                  (422, 475), (444, 450), (425, 395), (499, 495)]:
    vm.walkTo(paths, plot)
    vm.tick(pressed = {KeyE})
    doAssert state[5] == i + 1, $state
  for i, stop in [(176, 580), (214, 235), (125, 87), (375, 207),
                  (125, 87), (514, 450), (365, 558), (125, 117)]:
    let indoors = i in [2, 4, 7]
    if indoors:
      vm.walkTo(paths, Doors[i + 1])
      vm.tick(pressed = {KeyE})
      vm.walkTo(floorMask, stop)
    else:
      vm.walkTo(paths, stop)
    vm.tick({KeyV}, {KeyV})
    doAssert state[3] == i + 1, $state
    doAssert vm.voice.phase == VoiceRecording
    doAssert vm.voice.voice == ["sage", "coral", "marin", "echo", "verse",
      "cedar", "ash", "ballad"][i]
    doAssert ["Anton", "Yura", "Sasha", "Maxim", "Nikita", "Vova", "Dima",
      "Egor"][i] in vm.voice.instructions
    doAssert ("little cottage" in vm.voice.instructions) == indoors
    doAssert "can share with you" in vm.voice.instructions
    vm.voice.phase = VoiceReady
    vm.tick(pressed = {KeyG})
    doAssert vm.voice.cue.startsWith("Game event.")
    doAssert ("All eight" in vm.voice.cue) == (i == 7)
    # A second press recognizes the same friend, with no duplicate gift.
    vm.tick({KeyV}, {KeyV})
    doAssert (if i == 7: "feast" else: "supper friends") in vm.voice.instructions
    vm.voice.phase = VoiceReady
    vm.tick(pressed = {KeyG})
    doAssert vm.voice.cue.len == 0
    doAssert state[5] == 7 - i and state[6] == i + 1, $state
    vm.voice.resetVoice()
    if indoors:
      vm.walkTo(floorMask, (125, 71))
      vm.tick(pressed = {KeyE})
      doAssert state[2] == 0

visit(false)
visit(true)
allHouses()
makeFriends()
echo "Heartleaf movement during speech, captions, direct gifts, eight friendships and nine visits passed"
