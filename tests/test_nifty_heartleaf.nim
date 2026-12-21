## Drive the desktop keyboard and Paddy inputs, including all nine round trips.
import std/[algorithm, deques, strutils]
import pixie, paddy/common
from windy/common import Button, KeyE, KeyG, KeySpace, KeyA, KeyW,
  KeyLeft, KeyRight, KeyUp, KeyDown, KeyLeftShift, KeyV, KeyEscape, KeyEnter, MouseLeft
import polyworld/niftyvm

const
  Game = "examples/nifty_heartleaf/game"
  Art = Game & "/art/"
  Doors = [(237, 816), (107, 553), (147, 354), (196, 184), (375, 143),
    (569, 210), (593, 373), (590, 582), (493, 787)]

type Keys = set[Button]

proc tick(vm: NiftyVm, down: Keys = {}, pressed: Keys = {}, ms = 16,
    pads: seq[Gamepad] = @[]) =
  vm.voice.voiceKeys(down, pressed, true, pads)
  vm.step(FrameInput(down: down, pressed: pressed, dtMilli: ms, gamepads: pads))
  doAssert vm.graphics.pixelFrame.token > 0 and vm.scene.commands.len == 0

proc feet(vm: NiftyVm): (int, int) =
  (vm.scene.hudNumbers[0].int, vm.scene.hudNumbers[1].int)

proc controller(interpreted: bool, slot: int) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1248, 702)
  template state: untyped = vm.scene.hudNumbers
  let north = when defined(windows): (if slot < 4: 1'f else: -1'f)
              elif defined(macosx): 1'f
              else: -1'f
  proc padTick(x = 0'f, y = 0'f, down: set[GamepadButton] = {},
      press: set[GamepadButton] = {}, trigger = 0'f, keys: Keys = {}) =
    var pad = Gamepad(id: slot)
    pad.axes[GamepadLStickX.ord] = x
    pad.axes[GamepadLStickY.ord] = -north * y
    pad.pressures[GamepadR2.ord] = trigger
    for b in down + press: pad.buttons = pad.buttons or (1'u64 shl b.ord)
    for b in press: pad.pressed = pad.pressed or (1'u64 shl b.ord)
    let pads = if slot == 0: @[pad] else: @[Gamepad(id: 0), pad]
    vm.tick(pressed = keys, ms = 98, pads = pads)

  padTick(y = 0.1)
  doAssert state[4] == -1
  for i in 0..3: padTick(y = 0.8)
  doAssert state[4] == -2 # One selection per deflection.
  padTick(press = {GamepadA})
  doAssert state[4] == -4
  padTick(press = {GamepadB})
  doAssert state[4] == -2
  padTick(press = {GamepadDown})
  padTick(press = {GamepadA})
  doAssert state[4] == -7
  padTick(press = {GamepadB})
  padTick(press = {GamepadA})
  doAssert state[4] == 2 and not vm.graph.closeRequested
  padTick(0.11, -0.1)
  doAssert vm.feet == (244, 250)
  padTick(y = 0.6)
  doAssert vm.feet == (244, 254)
  padTick(y = -0.6)
  doAssert vm.feet == (244, 250)
  padTick()
  padTick(1, 1)
  doAssert vm.feet == (249, 255)
  padTick()
  padTick(-1, -1)
  doAssert vm.feet == (244, 250)
  padTick()
  padTick(y = 1, trigger = 0.8)
  doAssert vm.feet == (244, 263)
  padTick(down = {GamepadUp, GamepadR2})
  doAssert vm.feet == (244, 250)
  padTick(y = -1, press = {GamepadStart})
  padTick(y = -1)
  doAssert state[4] == -1 and vm.feet == (244, 250)
  padTick(press = {GamepadStart})
  doAssert state[4] == 2
  padTick()

  # Pick a crop, visit Sasha, share once and return using only the pad.
  for i in 0..<4: padTick(x = -1)
  for i in 0..<7: padTick(down = {GamepadUp})
  doAssert vm.feet == (212, 194), $vm.feet
  padTick(press = {GamepadA})
  padTick(down = {GamepadA})
  doAssert state[5] == 1
  for i in 0..<2: padTick(down = {GamepadLeft})
  padTick(y = -1)
  let porch = vm.feet
  padTick(press = {GamepadA})
  padTick(down = {GamepadA, GamepadDown})
  doAssert state[2] == 4 and state[4] == 3
  padTick(press = {GamepadX, GamepadY})
  doAssert state[5] == 1 and vm.voice.phase == VoiceRecording and vm.voice.agent == "Sasha"
  padTick(down = {GamepadY}, press = {GamepadStart})
  doAssert state[4] == -1 and vm.voice.phase == VoiceOff
  padTick(down = {GamepadY}, press = {GamepadB})
  padTick(down = {GamepadB, GamepadY}, keys = {KeyEscape}) # Steam desktop mapping
  doAssert state[2] == 4 and state[4] == 3 and vm.voice.phase == VoiceOff
  padTick(press = {GamepadX})
  doAssert state[5] == 0 and state[6] == 1
  doAssert vm.voice.request == GameReaction and "avocado" in vm.voice.cue
  for i in 0..<4: padTick(y = -1, trigger = 1)
  padTick(press = {GamepadA})
  doAssert state[2] == 0 and vm.feet == porch
  padTick(press = {GamepadStart})
  padTick(press = {GamepadUp})
  padTick(press = {GamepadA})
  padTick(press = {GamepadDown})
  doAssert state[4] == -8 and not vm.graph.closeRequested
  padTick(press = {GamepadA})
  doAssert vm.graph.closeRequested

proc mainMenu(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  doAssert vm.bundle.manifest.handlesEscape
  template menu: untyped = vm.scene.hudNumbers[4]
  vm.graphics.viewport = ivec2(1280, 720)
  vm.tick()
  doAssert menu == -1
  vm.tick({KeyV}, {KeyV, KeyEscape})
  doAssert menu == -1 and not vm.graph.closeRequested and not vm.voice.active
  vm.tick(pressed = {KeyDown})
  doAssert menu == -2
  vm.tick(pressed = {KeyEnter})
  doAssert menu == -4
  vm.tick(pressed = {KeyEscape})
  doAssert menu == -2
  vm.tick(pressed = {KeyDown})
  vm.tick(pressed = {KeySpace})
  doAssert menu == -7 and not vm.graph.closeRequested
  vm.tick(pressed = {KeyEscape})
  doAssert menu == -1 and not vm.graph.closeRequested
  # The sign coordinates are on the cropped 512x320 canvas at 3x zoom.
  vm.graph.pointerX = 952
  vm.graph.pointerY = 282
  vm.tick(pressed = {MouseLeft})
  doAssert menu == 2
  vm.tick({KeyV}, {KeyV})
  doAssert vm.voice.phase == VoiceRecording
  vm.tick({KeyV, KeyUp}, {KeyEscape})
  doAssert menu == -1 and not vm.graph.closeRequested
  doAssert vm.voice.phase == VoiceOff and vm.voice.instructions.len == 0
  for i in 0..<8: vm.tick({KeyUp, KeyV}, ms = 100)
  doAssert vm.feet == (244, 250) and not vm.voice.active
  vm.tick(pressed = {KeyEscape})
  doAssert menu == 2 and not vm.graph.closeRequested
  vm.tick(pressed = {KeyEscape})
  # Resize to the compact layout. Moving over a button updates selection.
  vm.graphics.viewport = ivec2(640, 360)
  vm.graph.pointerX = 478
  vm.graph.pointerY = 200
  vm.tick()
  vm.graph.pointerX = 480
  vm.tick()
  doAssert menu == -2
  vm.tick(pressed = {MouseLeft})
  doAssert menu == -4
  vm.graph.pointerX = 320
  vm.graph.pointerY = 316
  vm.tick(pressed = {MouseLeft})
  doAssert menu == -2
  vm.tick(pressed = {KeyDown})
  vm.tick(pressed = {KeyEnter})
  vm.tick(pressed = {KeyEnter}) # Stay is selected first.
  doAssert menu == -1 and not vm.graph.closeRequested
  vm.tick(pressed = {KeyUp})
  vm.tick(pressed = {KeyEnter})
  vm.tick(pressed = {KeyDown})
  doAssert menu == -8 and not vm.graph.closeRequested
  vm.tick(pressed = {KeyEnter})
  doAssert vm.graph.closeRequested

proc visit(interpreted: bool) =
  let vm = initNiftyVm(Game, interpreted = interpreted)
  defer: vm.close()
  template state: untyped = vm.scene.hudNumbers
  vm.graphics.viewport = ivec2(1280, 720)
  vm.tick(pressed = {KeyEnter})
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
  vm.tick(pressed = {KeyEscape})
  vm.tick({KeyLeft}, {KeyE, KeyG}, 100)
  doAssert vm.feet == (212, 194) and state[5] == 1 and state[4] > 0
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
  let indoor = vm.feet
  vm.tick(pressed = {KeyEscape})
  vm.tick({KeyLeft}, {KeyG, KeyV}, 100)
  doAssert state[4] == -1 and not vm.voice.active
  vm.tick(pressed = {KeyEnter})
  doAssert state[2] == 4 and vm.feet == indoor and state[5] == 0 and state[6] == 1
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
  vm.tick(pressed = {KeyEnter})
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
  vm.tick(pressed = {KeyEnter})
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

mainMenu(false)
mainMenu(true)
controller(false, 0)
controller(true, 5)
visit(false)
visit(true)
allHouses()
makeFriends()
echo "Heartleaf keyboard, Paddy, speech, gifts, eight friendships and nine visits passed"
