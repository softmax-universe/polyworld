## Verify flight, gunnery, lighting and retained meshes in both Nifty VMs.
import vmath, paddy/common
from windy/common import Key1, Key2, Key3, Key4, Key5, KeyC, KeyE, KeyA,
  KeySpace, KeyLeft, KeyRight, KeyUp, KeyDown, KeyEnter, KeyEscape, MouseLeft, MouseRight
import polyworld/[niftyvm, niftypack, niftymaterials, niftyeffects, particleshaders]

proc uniform(vm: NiftyVm, draw: int, name: string): MaterialValue =
  let
    lib = vm.bundle.shaders.materials
    m = lib.instances[vm.scene.commands[draw].meshMaterial-1]
  for i, field in lib.definitions[m.definition].fields:
    if field.name == name: return m.values[i]
  raiseAssert "Missing uniform " & name

const
  Sky = 0
  Scout = 1
  Mount = 2
  Port = 3
  Starboard = 4
  Magazine = 5
  Capital = 6

proc world(vm: NiftyVm, draw: int): Mat4 =
  vm.scene.commands[draw].matrixWorld

proc checkGunnery(vm: NiftyVm) =
  # The first volley traverses towards the cruiser and alternates barrels.
  vm.step(FrameInput(pressed: {Key2}))
  let resting = vm.world(Magazine)[3].xyz
  doAssert vm.uniform(Sky,"feed").numbers[0] == 1
  var last = -1
  var flash: MaterialValue
  for tick in 1..80:
    vm.step(FrameInput(dtMilli: 20))
    let loaded = int(vm.uniform(Sky,"feed").numbers[0]*6+0.5)
    if loaded < 6 and 5-loaded != last:
      last = 5-loaded
      let
        origin = vm.uniform(Sky,"a" & $last)
        path = vm.uniform(Sky,"b" & $last)
        barrel = vm.world(Port + last mod 2)
        muzzle = barrel * vec4(0,0,-1.84,1)
        a = origin.numbers
        b = path.numbers
      doAssert dist(muzzle.xyz,vec3(a[0],a[1],a[2])) < 0.01
      doAssert dist(-barrel[2].xyz,vec3(b[0],b[1],b[2])) < 0.003
      doAssert b[3] in 5'f32..17'f32
      doAssert origin == vm.uniform(Capital,"a" & $last)
      if last == 0: flash = origin
      if last == 5: break
    if last == 0 and vm.uniform(Sky,"a0").numbers[3] > 0.03:
      doAssert dist(vm.world(Port)[3].xyz,vm.world(Mount)[3].xyz) >
        dist(vm.world(Starboard)[3].xyz,vm.world(Mount)[3].xyz)
      doAssert vm.uniform(Sky,"a0").numbers[0..2] == flash.numbers[0..2]
  doAssert last == 5 and vm.uniform(Sky,"feed").numbers[1] == 1
  let fired = vm.uniform(Sky,"a5")
  vm.step(FrameInput(dtMilli: 300, pressed: {KeySpace}))
  doAssert vm.uniform(Sky,"a5") == fired
  doAssert vm.uniform(Sky,"feed").numbers[1] == 1
  vm.step(FrameInput(dtMilli: 820, pressed: {KeySpace,KeyA}))
  doAssert vm.uniform(Sky,"feed").numbers[1] == 0.5
  doAssert vm.world(Magazine)[3,1] > resting.y+0.09
  vm.step(FrameInput(dtMilli: 819, down: {MouseLeft}))
  doAssert vm.uniform(Sky,"feed").numbers[0] == 0
  vm.step(FrameInput(dtMilli: 1))
  doAssert vm.uniform(Sky,"feed").numbers[0] == 1
  doAssert vm.world(Magazine)[3,1] == resting.y

  # A tap queues one shot until the mount reaches the cursor. Moving the
  # pointer again traverses the mount but leaves the fired round alone.
  vm.graph.pickGround = proc(): GroundHit = (true, 8800'i64, 0'i64)
  defer: vm.graph.pickGround = nil
  vm.step(FrameInput(dtMilli: 20, pressed: {Key3,MouseLeft}))
  doAssert vm.uniform(Sky,"feed").numbers[0] == 1
  for tick in 0..<34: vm.step(FrameInput(dtMilli: 20))
  let
    aim = vm.uniform(Sky,"cursor").numbers
    flight = vm.uniform(Sky,"b0")
    axis = normalize(vec3(aim[0],0,aim[2]-0.18))
  doAssert vm.uniform(Sky,"feed").numbers[0] in 0.83'f32..0.84'f32
  doAssert dist(-vm.world(Mount)[2].xyz,axis) < 0.005
  doAssert flight.numbers[3] == 0
  vm.graph.pickGround = proc(): GroundHit = (true, -8800'i64, 2000'i64)
  vm.step(FrameInput(dtMilli: 80, pressed: {KeyE}))
  doAssert vm.uniform(Sky,"b0") == flight
  doAssert dist(-vm.world(Mount)[2].xyz,axis) > 0.18
  doAssert vm.uniform(Sky,"feed").numbers[1] == 1
  vm.step(FrameInput(dtMilli: 1000))
  vm.step(FrameInput(dtMilli: 640))
  doAssert vm.uniform(Sky,"feed").numbers[0] == 1

  # Taking over with the right button only aims. A held trigger fires
  # again when the loader finishes, and A hands the sights back to auto.
  vm.step(FrameInput(pressed: {Key2, MouseRight}))
  for tick in 0..<12: vm.step(FrameInput(dtMilli: 100))
  doAssert vm.uniform(Sky,"cursor").numbers[1] > 0
  doAssert vm.uniform(Sky,"feed").numbers[0] == 1
  for shot in 1..6:
    vm.step(FrameInput(dtMilli: 155, down: {MouseLeft}))
    doAssert int(vm.uniform(Sky,"feed").numbers[0]*6+0.5) == 6-shot
  for tick in 1..16:
    vm.step(FrameInput(dtMilli: 100, down: {MouseLeft}))
    doAssert vm.uniform(Sky,"feed").numbers[0] == 0
  vm.step(FrameInput(dtMilli: 40, down: {MouseLeft}))
  doAssert vm.uniform(Sky,"feed").numbers[0] in 0.83'f32..0.84'f32
  vm.step(FrameInput(dtMilli: 20, pressed: {KeyA}))
  doAssert vm.uniform(Sky,"cursor").numbers[1] == 0
  for tick in 0..<10: vm.step(FrameInput(dtMilli: 100))
  doAssert vm.uniform(Sky,"feed").numbers[0] < 0.83

proc checkFlight(vm: NiftyVm) =
  vm.step(FrameInput(pressed: {Key5}))
  doAssert vm.uniform(Sky,"mode").integer == 5
  doAssert vm.scene.commands.len == 9
  let start = vm.scene.camera
  let contact = vm.uniform(Sky,"foe0")
  doAssert vm.uniform(Sky,"squad").numbers == [0'f32,1,2,16]
  for i, hp in [5,2,16]:
    doAssert vm.uniform(Sky,"foe" & $i).numbers[3] == hp.float32
    doAssert vm.uniform(Capital+i,"design").integer == i
    for j in 0..<i:
      doAssert vm.scene.commands[Capital+i].geometryId != vm.scene.commands[Capital+j].geometryId
  vm.step(FrameInput(dtMilli: 100,mouseScrollMilli: -12000))
  doAssert vm.scene.camera.eyeY > start.eyeY*1.3
  doAssert vm.uniform(Sky,"foe0") != contact
  vm.step(FrameInput(pressed: {Key5}))
  for i in 1..10: vm.step(FrameInput(dtMilli: 100,down: {KeyUp}))
  let burn = vm.uniform(Sky,"centers").numbers
  doAssert burn[1] < -3 and burn[3] in -8'f32 .. -6'f32
  doAssert vm.uniform(Scout,"throttle").numbers[0] == 1
  vm.step(FrameInput(dtMilli: 100,down: {KeyRight}))
  doAssert vm.uniform(Sky,"turn").numbers[0] < 0
  vm.step(FrameInput(dtMilli: 50))
  doAssert vm.uniform(Sky,"turn").numbers[0] > 0
  vm.step(FrameInput(dtMilli: 850))
  let coast = vm.uniform(Sky,"centers").numbers
  doAssert coast[1] < burn[1]-5
  doAssert coast[2] == 0 and coast[3] > burn[3] and coast[3] < burn[3]*0.75
  doAssert vm.uniform(Scout,"throttle").numbers[0] == 0
  doAssert vm.uniform(Sky,"heading").numbers[0] < -0.05
  vm.step(FrameInput(dtMilli: 1000,pressed: {KeySpace},down: {KeyUp,MouseLeft}))
  doAssert vm.uniform(Sky,"centers").numbers == coast
  doAssert vm.uniform(Sky,"feed").numbers[0] == 1
  vm.step(FrameInput(dtMilli: 1000,pressed: {Key5},down: {KeyUp}))
  doAssert vm.uniform(Sky,"centers").numbers == burn
  vm.step(FrameInput(dtMilli: 1000,down: {KeyDown}))
  doAssert vm.uniform(Sky,"centers").numbers[3] > burn[3]*0.2
  vm.step(FrameInput(dtMilli: 500,down: {KeyDown}))
  doAssert vm.uniform(Sky,"centers").numbers[3] > 0
  doAssert vm.uniform(Sky,"reverse").numbers[0] == 1

func mask(button: GamepadButton): uint64 =
  1'u64 shl button.ord

proc checkDeck(vm: NiftyVm) =
  var
    captions: seq[string]
    art: seq[string]
  vm.graph.overlayLabel = proc(font, label: string, x, y: int, r, g, b: uint8) =
    captions.add label
  vm.graph.overlayImage = proc(name: string, x, y: int) = art.add name
  defer:
    vm.graph.overlayLabel = nil
    vm.graph.overlayImage = nil
  template viewport(w, h: int) =
    let size = ivec2(w.int32, h.int32)
    vm.graphics.viewport = (size.vec2 / vm.graph.hud.fitScale(size)).ivec2
  template point(x, y, w, h: int) =
    let scale = vm.graph.hud.fitScale(ivec2(w.int32, h.int32))
    vm.graph.pointerX = int(x.float32 / scale)
    vm.graph.pointerY = int(y.float32 / scale)
  template stat(name: string): untyped = vm.uniform(Sky,name).integer
  template data(name: string): untyped = vm.uniform(Sky,name).numbers
  template key(button: untyped) =
    vm.step(FrameInput(dtMilli: 16, pressed: {button}))
  template press(button: GamepadButton) =
    vm.step(FrameInput(dtMilli: 16, gamepads: @[Gamepad(id: 0, pressed: mask(button))]))
  vm.step(FrameInput(dtMilli: 32))
  doAssert stat("page") == 1 and stat("choice") == 1 and "Standard" in captions
  doAssert "NEW GAME" in captions and "FLIGHT TUTORIAL" in captions
  doAssert vm.graph.hud.vectors.len == 2 and art.len == 2 and art[0] != art[1]
  doAssert vm.graph.hud.fitScale(ivec2(2560,1440)) == 2
  doAssert vm.graph.hud.fitScale(ivec2(1280,720), 0.625'f) == 0.625'f
  doAssert vm.scene.commands.len == 6
  press(GamepadDown)
  captions.setLen(0)
  press(GamepadRight)
  doAssert "Hard" in captions and "Standard" notin captions
  press(GamepadUp)
  press(GamepadA)
  doAssert stat("page") == 0 and stat("mission") == 0
  doAssert data("cursor")[2] < -5.9
  for i in 0..2:
    let foe = data("foe" & $i)
    doAssert length(vec2(foe[0],foe[1])) > 28
  var warning, fired, damaged, destroyed: bool
  for t in 1..300:
    vm.step(FrameInput(dtMilli: 100))
    let
      s = data("shot0")
      extent = length(vec2(s[2],s[3]))
    if t < 15: doAssert extent == 0 and stat("health") == 9
    if extent > 2: warning = true
    elif extent > 0:
      doAssert warning
      fired = true
    if stat("health") < 9:
      doAssert fired
      damaged = true
    if stat("health") == 0 and stat("page") == 0:
      # The sky, patrol and belt remain once the scout is gone.
      doAssert vm.scene.commands.len > 4
      doAssert vm.uniform(1,"design").integer == 0
      doAssert vm.uniform(2,"design").integer == 1
      doAssert vm.scene.commands[2].geometryId == vm.scene.commands[3].geometryId
      destroyed = true
    if stat("page") == 3: break
  doAssert warning and fired and damaged and destroyed
  doAssert stat("page") == 3 and stat("choice") == 1
  key(KeyEnter)
  doAssert stat("page") == 0 and stat("health") == 9 and data("feed")[0] == 1
  # Sidestep the locked point during the first warning.
  for t in 1..20: vm.step(FrameInput(dtMilli: 100))
  let lock = data("shot0")
  doAssert length(vec2(lock[2],lock[3])) > 2
  var pad = Gamepad(id: 0)
  pad.axes[GamepadLStickX.ord] = 1
  for t in 1..19: vm.step(FrameInput(dtMilli: 100, gamepads: @[pad]))
  doAssert stat("health") == 9 and data("centers")[0] > 10
  key(KeyEscape)
  doAssert stat("page") == 2 and stat("choice") == 0
  key(KeyDown)
  key(KeyDown)
  key(KeyRight)
  doAssert "Easy" in captions
  key(KeyDown)
  key(KeyEnter)
  doAssert stat("mission") == 1 and stat("health") == 9
  for t in 1..18:
    vm.step(FrameInput(dtMilli: 1000))
    doAssert stat("health") == 9
    for i in 0..2: doAssert data("shot" & $i) == default(array[4,float32])

  # Click the tutorial at 4:3. Holding the mouse across the transition
  # must not consume any ammo.
  viewport(960,720)
  key(KeyEscape)
  point(134,460,960,720)
  key(MouseLeft)
  doAssert stat("page") == 0 and stat("mission") == 2
  vm.step(FrameInput(dtMilli: 500, down: {KeyUp,MouseLeft}))
  doAssert data("feed")[0] == 1 and stat("lesson") == 1
  vm.step(FrameInput(dtMilli: 520))
  doAssert stat("lesson") == 2 and vm.scene.commands.len == 6
  for i in 0..2: doAssert data("foe" & $i)[3] == 1
  var target: array[4,float32]
  vm.graph.pickGround = proc(): GroundHit =
    (true,int64(target[0]*1000),int64(target[1]*1000))
  defer: vm.graph.pickGround = nil
  target = data("foe0")
  for t in 1..40:
    vm.step(FrameInput(dtMilli: 50, down: {MouseLeft}))
  doAssert stat("lesson") == 3 and data("feed")[0] in 0.83'f32 .. 0.84'f32
  doAssert "04    Reload with E, X or a touchpad click." in captions
  press(GamepadTouchpad)
  doAssert stat("lesson") == 4 and data("feed")[1] == 1
  vm.step(FrameInput(dtMilli: 1000))
  vm.step(FrameInput(dtMilli: 640))
  doAssert stat("lesson") == 5 and data("feed")[0] == 1
  for t in 1..200:
    if stat("lesson") == 6: break
    if stat("kills") < 3: target = data("foe" & $stat("kills"))
    vm.step(FrameInput(dtMilli: 50, down: {MouseLeft}))
    doAssert stat("health") == 9
  doAssert stat("lesson") == 6 and stat("kills") == 3
  # Stacked portrait layout. Change the setting, then select New Game.
  viewport(480,720)
  key(KeyEscape)
  captions.setLen(0)
  point(310,501,480,720)
  key(MouseLeft)
  doAssert "Standard" in captions and stat("choice") == 2
  point(310,466,480,720)
  key(MouseLeft)
  doAssert stat("page") == 0 and stat("mission") == 0 and stat("kills") == 0
  doAssert data("feed")[0] == 1
  vm.graphics.viewport = ivec2(1280,720)
  vm.graph.pointerX = 0
  vm.graph.pointerY = 0

proc checkBelt(vm: NiftyVm) =
  # checkDeck leaves us at the start of a Standard combat run.
  template data(name: string): untyped = vm.uniform(Sky,name).numbers
  template stat(name: string): untyped = vm.uniform(Sky,name).integer
  doAssert vm.scene.commands.len == 9 + 12
  let first = data("r0")
  doAssert first[2] > 2 and first[3] == 2
  for i in 0..<12:
    let rock = data("r" & $i)
    let transform = vm.world(9+i)
    doAssert abs(transform[3,0] - rock[0]) < 0.002
    doAssert abs(transform[3,2] - rock[1]) < 0.002
    doAssert (rock[2] < 1.25) == (i >= 8)
  var pad = Gamepad(id: 0)
  vm.step(FrameInput(dtMilli: 50, gamepads: @[pad]))
  pad.pressures[GamepadR2.ord] = 1
  var chipped, debris, sparks: bool
  for t in 1..35:
    vm.step(FrameInput(dtMilli: 20, gamepads: @[pad]))
    for event in vm.effects.requests:
      if event.kind == DebrisBurst: debris = true
      if event.kind == CombatSparks: sparks = true
    if data("r0")[3] == 1: chipped = true
    if data("r0")[3] == 0: break
  doAssert chipped and debris and sparks
  doAssert data("r0")[2] == 0 and stat("kills") == 0
  doAssert vm.scene.commands.len == 9 + 11 + 6
  # Fly through the expanding fragments without taking a hit. Verify
  # cruiser and fighters keep clearance while following the moving scout.
  var near = false
  for t in 1..22:
    vm.step(FrameInput(dtMilli: 100, down: {KeyUp}))
    for i in 0..2:
      let foe = data("foe" & $i)
      for j in 1..11:
        let r = data("r" & $j)
        let gap = length(vec2(foe[0]-r[0],foe[1]-r[1])) - r[2]
        doAssert gap > (if i == 0: 2.75 else: 1.67), $gap
        if gap < 5: near = true
  doAssert near and data("centers")[1] < first[1] and stat("health") == 9
  for t in 1..80: vm.step(FrameInput(dtMilli: 100))
  doAssert data("r0")[2] > 0 and data("r0") != first
  doAssert vm.scene.commands.len <= 9 + 12
  template restart() =
    for key in [KeyEscape, KeyDown, KeyEnter]:
      vm.step(FrameInput(dtMilli: 16, pressed: {key}))
  restart()
  doAssert data("r0") == first and stat("health") == 9
  var bounced = false
  for t in 1..20:
    vm.step(FrameInput(dtMilli: 100, down: {KeyUp}))
    if stat("health") == 8 and data("centers")[3] > 0: bounced = true
  doAssert bounced and stat("health") == 8 and data("centers")[1] > first[1]
  # Pass through an intact small rock under full thrust.
  restart()
  let
    small = data("r11")
    direction = normalize(vec2(small[0],-small[1]*0.904))
    up = when defined(windows) or defined(macosx): 1'f else: -1'f
  pad = Gamepad(id: 0)
  pad.axes[GamepadLStickX.ord] = direction.x
  pad.axes[GamepadLStickY.ord] = up*direction.y
  var passed = false
  for t in 1..28:
    vm.step(FrameInput(dtMilli: 100, gamepads: @[pad]))
    let p = data("centers")
    if length(vec2(small[0]-p[0],small[1]-p[1])) < small[2]: passed = true
  doAssert passed and data("r11") == small and stat("health") == 9

proc checkBoss(vm: NiftyVm) =
  # Replay a Standard fight using only the controller. Leave the Bastion
  # alive at half armour long enough to see a second three-way volley.
  template stat(name: string): untyped = vm.uniform(Sky,name).integer
  template data(name: string): untyped = vm.uniform(Sky,name).numbers
  template foe(i: int): untyped = data("foe" & $i)
  for key in [KeyEscape, KeyDown, KeyEnter]:
    vm.step(FrameInput(pressed: {key}))
  doAssert stat("mission") == 0 and data("squad") == [0'f32,1,1,0]
  var
    previous: array[3,Vec2]
    target = 1
    flagship = -1
    firstVolley, secondVolley, warnings, hits, sinceDeath: int
    warned, destroyed, repaired, overdrive: bool
  let up = when defined(windows) or defined(macosx): 1'f else: -1'f
  for frame in 1..820:
    let
      classes = data("squad")
      hullBefore = stat("health")
      armour = classes[3].int
    doAssert hullBefore > 0
    if armour > 0 and flagship < 0:
      doAssert stat("kills") >= 3 and armour == 16
      for i in 0..2:
        if classes[i] == 2: flagship = i
      doAssert flagship >= 0
    if armour in 1..8: overdrive = true
    let
      left = data("lance0")
      right = data("lance1")
      width = length(vec2(left[2],left[3]))
    if width > 2 and not warned:
      doAssert flagship >= 0 and length(vec2(right[2],right[3])) > 2
      let central = data("shot" & $flagship)
      doAssert length(vec2(central[2],central[3])) > 2
      doAssert abs(left[0]-right[0])+abs(left[1]-right[1]) > 4
      warned = true
      inc warnings
    if width in 0.99'f32 .. 1.01'f32 and warned:
      doAssert length(vec2(right[2],right[3])) in 0.99'f32 .. 1.01'f32
      if firstVolley == 0: firstVolley = frame
      elif secondVolley == 0:
        doAssert overdrive
        secondVolley = frame
      warned = false

    # Lead the nearest target, favouring the current one until it breaks.
    var best = 1e5'f32
    var selected = target
    for i in 0..2:
      let e = foe(i)
      if e[3] <= 0: continue
      var rank = length(vec2(e[0],e[1]))
      if i == target: rank -= 10
      if classes[i] == 2: rank -= 100
      if rank < best:
        best = rank
        selected = i
    target = selected
    var pad = Gamepad(id: 0)
    for i in 0..2:
      let
        e = foe(i)
        position = vec2(e[0],e[1])
        travel = position-previous[i]
      previous[i] = position
      if i != target or e[3] <= 0: continue
      var aim = position
      if length(travel) < 0.86:
        aim += travel*max(0'f32,(length(position)-2)*0.755'f32)
      let direction = normalize(vec2(aim.x,-aim.y*0.91))
      pad.axes[GamepadRStickX.ord] = direction.x
      pad.axes[GamepadRStickY.ord] = up*direction.y
      if frame > 36 and length(position) < 26.5 and not destroyed and
          (not overdrive or secondVolley > 0):
        pad.pressures[GamepadR2.ord] = 1
    let dt = if frame mod 3 == 0: 34 else: 33
    vm.step(FrameInput(dtMilli: dt,gamepads: @[pad]))
    if armour > 0:
      let remaining = int(data("squad")[3])
      doAssert remaining in 0..armour
      hits += armour-remaining
      if remaining == 0:
        destroyed = true
        repaired = stat("health") == min(9,hullBefore+3)
    if destroyed:
      sinceDeath += dt
      if sinceDeath > 1550: break
  doAssert firstVolley > 0 and warnings >= 2
  doAssert secondVolley-firstVolley in 102..106 # 3.47 s on Standard
  doAssert destroyed and repaired and hits == 16
  doAssert data("squad") == [0'f32,1,1,0]
  doAssert foe(flagship)[3] > 0

proc checkSticks(vm: NiftyVm) =
  # Exercise the real Paddy bridge on both the first and a nonzero slot.
  # Windows DirectInput reports Y with the opposite sign to XInput.
  for id in [0,5]:
    let up = when defined(windows): (if id < 4: 1'f else: -1'f)
             elif defined(macosx): 1'f
             else: -1'f
    var pad = Gamepad(id: id)
    template step(ms: int) =
      vm.step(FrameInput(dtMilli: ms,gamepads: @[pad]))
    template field(name: string): untyped = vm.uniform(Sky,name).numbers
    vm.step(FrameInput(pressed: {Key5}))
    pad.axes[GamepadLStickX.ord] = 0.09
    pad.axes[GamepadLStickY.ord] = -0.09
    pad.axes[GamepadRStickX.ord] = 0.13
    pad.axes[GamepadRStickY.ord] = -0.12
    step(250)
    doAssert field("centers") == default(array[4,float32])
    doAssert field("cursor")[2] < -5.9 and field("feed")[0] == 1

    # Half thrust up gives less acceleration. The right stick points
    # sideways and can aim without spending a round.
    pad.axes[GamepadLStickX.ord] = 0
    pad.axes[GamepadLStickY.ord] = up*0.58
    pad.axes[GamepadRStickX.ord] = 0.45
    pad.axes[GamepadRStickY.ord] = 0
    step(300)
    doAssert field("centers")[3] in -1.3'f32 .. -1.0'f32
    doAssert field("p0")[2] in 0.48'f32 .. 0.51'f32
    doAssert field("mount")[2] > 0.99 and field("feed")[0] == 1
    let partial = field("cursor")[0]
    pad.axes[GamepadRStickX.ord] = 1
    step(500)
    doAssert field("cursor")[0] > partial+5
    doAssert field("feed")[0] == 1
    pad.pressures[GamepadR2.ord] = 0.7
    step(20)
    doAssert field("b0")[0] > 0.99 and field("feed")[0] < 0.84
    pad = Gamepad(id: id,pressed: mask(GamepadX))
    step(20)
    doAssert field("feed")[1] == 1
    let frozen = field("centers")
    pad.pressed = mask(GamepadStart)
    step(100)
    pad.pressed = 0
    step(100)
    doAssert vm.uniform(Sky,"page").integer == 2
    pad = Gamepad(id: id,pressed: mask(GamepadStart))
    step(100)
    doAssert field("centers") == frozen and field("feed")[1] == 1
    let distance = vm.scene.camera.eyeY
    pad.pressed = 0
    pad.buttons = mask(GamepadDown)
    step(150)
    doAssert vm.scene.camera.eyeY > distance
    doAssert field("centers")[1] < frozen[1]

    # Fly right from rest, fire straight up as the hull turns under
    # the turret, then coast. A stray cursor event must not steal aim.
    vm.step(FrameInput(pressed: {Key5}))
    pad = Gamepad(id: id)
    pad.axes[GamepadLStickX.ord] = 1
    pad.axes[GamepadRStickY.ord] = up
    step(100)
    doAssert field("lateral")[0] > 0.99
    doAssert field("turn")[0] < 0
    doAssert field("centers")[2] > 0.7 and abs(field("centers")[3]) < 0.01
    doAssert field("cursor")[2] < -9
    doAssert field("feed")[0] == 1
    pad.buttons = mask(GamepadR2)
    step(20)
    doAssert field("b0")[2] < -0.99
    for i in 1..5: step(160)
    doAssert field("heading")[0] < -0.95
    doAssert field("b5")[2] < -0.99 and field("feed")[1] == 1
    step(1000)
    step(640)
    doAssert field("b0")[2] < -0.99 and field("feed")[0] in 0.83'f32 .. 0.84'f32
    let before = field("centers")
    pad = Gamepad(id: id)
    vm.graph.pointerX = 130
    step(20)
    step(300)
    doAssert field("mount")[2] > 0.99
    doAssert field("cursor")[0] > field("centers")[0]+5.9
    doAssert field("centers")[0] > before[0] and field("centers")[2] < before[2]
    doAssert field("feed")[0] in 0.83'f32 .. 0.84'f32
    vm.graph.pickGround = proc(): GroundHit = (true,-25000'i64,0'i64)
    vm.graph.pointerX = 50
    step(700)
    step(420)
    doAssert field("mount")[2] < -0.99
    vm.graph.pointerX = 0

    # New controller direction beats a simultaneous pointer movement.
    # Disconnect while slewing cancels a pending digital trigger tap
    # and returns the sight to the mouse's ground intersection.
    vm.step(FrameInput(pressed: {Key5}))
    pad.axes[GamepadRStickY.ord] = -up*0.45
    pad.pressed = mask(GamepadR2)
    vm.graph.pointerX = 220
    step(10)
    doAssert field("cursor")[2] > 7 and field("feed")[0] == 1
    vm.step(FrameInput(dtMilli: 500))
    doAssert field("feed")[0] == 1 and field("cursor")[0] < -20
    vm.graph.pickGround = nil
    vm.graph.pointerX = 0

    # A diagonal doesn't boost acceleration. Use the camera elevation
    # to project the diagonal back onto the screen and compare the axes.
    vm.step(FrameInput(pressed: {Key5}))
    pad = Gamepad(id: id)
    pad.axes[GamepadLStickX.ord] = -1
    pad.axes[GamepadLStickY.ord] = up
    pad.axes[GamepadRStickX.ord] = 0.3
    pad.axes[GamepadRStickY.ord] = -up*0.3
    pad.axes[GamepadRTrigger.ord] = 0.75
    step(400)
    let
      delta = vec2(field("centers")[2],field("centers")[3])
      shot = vec2(field("b0")[0],field("b0")[2])
      tilt = sin(1.13'f32)
    doAssert length(delta) in 2.8'f32 .. 3.1'f32
    doAssert delta.x < 0 and delta.y < 0 and abs(delta.x-tilt*delta.y) < 0.07
    doAssert shot.x > 0 and shot.y > 0 and abs(shot.x-tilt*shot.y) < 0.01
    doAssert field("feed")[0] in 0.83'f32 .. 0.84'f32
    # Reverse both sticks to neutral while the hull is still banking.
    # Despite the previous shot, the sight now follows the velocity.
    pad = Gamepad(id: id)
    step(20)
    let sight = vec2(field("cursor")[0]-field("mount")[0],
                     field("cursor")[2]-field("mount")[1])
    doAssert dist(normalize(sight),normalize(delta)) < 0.006
  vm.step(FrameInput(pressed: {Key5}))

proc checkLongFlight(vm: NiftyVm) =
  # Cross the floating origin at top speed. The scout, camera, nozzle
  # history and approaching ships should all remain in the same formation.
  vm.step(FrameInput(pressed: {Key5}))
  var previous = 0'f32
  var crossed = false
  for second in 1..70:
    vm.step(FrameInput(dtMilli: 1000,down: {KeyUp}))
    let
      center = vm.uniform(Sky,"centers").numbers
      tail = vm.uniform(Sky,"p8").numbers
      camera = vm.scene.camera
    if center[1] > previous:
      doAssert previous < -730 and abs(center[1]) < 12
      crossed = true
    if second > 2:
      doAssert center[3] in -11.51'f32 .. -11.49'f32
      doAssert tail[1]-center[1] in 19'f32 .. 23'f32
    doAssert abs(camera.targetZ-center[1]-center[3]/4) < 0.002
    doAssert abs(vm.world(Scout)[3,2]-center[1]) < 0.001
    for i in 0..2:
      let foe = vm.uniform(Sky,"foe" & $i).numbers
      doAssert length(vec2(foe[0],foe[1]-center[1])) < 23
    previous = center[1]
  doAssert crossed

proc checkPatrol(vm: NiftyVm) =
  vm.step(FrameInput(pressed: {Key5}))
  var target = vm.uniform(Sky,"foe0").numbers
  vm.graph.pickGround = proc(): GroundHit =
    (true,int64(target[0]*1000),int64(target[1]*1000))
  defer: vm.graph.pickGround = nil
  var
    impacts, reactors, fire, debris: int
    health = 5
    returned = false
  # Only the first ship is under the cursor. Track its replacement too.
  for tick in 1..500:
    vm.step(FrameInput(dtMilli: 20,down: {MouseLeft}))
    target = vm.uniform(Sky,"foe0").numbers
    for event in vm.effects.requests:
      case event.kind
      of CombatSparks: inc impacts
      of FireBurst: inc fire
      of HeatEmbers: inc reactors
      of DebrisBurst: inc debris
      else: discard
    let hp = max(0,target[3].int)
    if tick <= 20: doAssert hp == 5 # No damage before arrival.
    if hp < health: doAssert hp == health-1
    if hp == 0:
      doAssert vm.scene.commands.len == 8
      doAssert vm.uniform(Sky,"kills").integer == reactors
      doAssert impacts == reactors*5
    elif health == 0:
      doAssert hp == 5 and vm.scene.commands.len == 9
      doAssert length(vec2(target[0],target[1])) > 45
      doAssert fire == 3 and debris == 3
      returned = true
    health = hp
    if reactors == 2: break
  doAssert returned and reactors == 2 and impacts == 10
  doAssert vm.uniform(Sky,"foe1").numbers[3] == 2
  doAssert vm.uniform(Sky,"foe2").numbers[3] == 16
  vm.step(FrameInput(pressed: {Key5}))
  doAssert vm.uniform(Sky,"kills").integer == 0
  doAssert vm.effects.requests.len == 1 and vm.effects.requests[0].op == ClearOp

proc exercise(interpreted: bool) =
  let vm = initNiftyVm("examples/nifty_slipstream/game", interpreted = interpreted)
  defer: vm.close()
  vm.graphics.viewport = ivec2(1280, 720)
  vm.checkDeck()
  vm.checkBelt()
  vm.checkBoss()
  vm.checkFlight()
  vm.checkSticks()
  vm.checkPatrol()
  vm.checkLongFlight()
  vm.step(FrameInput(pressed: {Key1}))
  let
    lib = vm.bundle.shaders.materials
    flight = vm.scene.camera
    scout = vm.scene.commands[1].geometryId
    pose = vm.scene.commands[1].matrixWorld
  doAssert lib.textures.len == 3 and lib.geometries.len == 9
  doAssert vm.scene.commands.len == 6 and flight.configured
  doAssert vm.scene.commands[Port].geometryId == vm.scene.commands[Starboard].geometryId
  doAssert vm.uniform(1, "throttle").numbers[0] == 1
  let previousBurn = vm.uniform(0, "p8")
  doAssert previousBurn.numbers[2] in 0.5'f32 .. 0.7'f32

  # After the burn stops the plume detaches, then dissipates. Each knot
  # stores the throttle when it left the nozzle, independent of frame rate.
  for i in 1..120:
    vm.step(FrameInput(dtMilli: 100))
    # Initiate the turn with one diagonal, brake with the other. The
    # bearing counter-rolls, keeping the barrels level through the bank.
    if i == 24: doAssert vm.uniform(Sky,"turn").numbers[0] > 0.1
    if i == 34: doAssert vm.uniform(Sky,"turn").numbers[0] < -0.1
    doAssert abs(vm.world(Mount)[0,1]) < 0.001
    doAssert vm.uniform(Sky,"turn") == vm.uniform(Scout,"turn")
    if i == 30:
      doAssert vm.scene.commands[1].matrixWorld != pose
      let
        head = vm.uniform(0, "p0").numbers
        tail = vm.uniform(0, "p8").numbers
        nozzle = vm.scene.commands[1].matrixWorld * vec4(0,0,3.36,1)
      doAssert dist(nozzle.xz,vec2(head[0],head[1])) < 0.01
      doAssert abs(head[0]*tail[1]-head[1]*tail[0]) > 1
    if i == 78:
      doAssert vm.uniform(1, "throttle").numbers[0] == 0
      doAssert vm.uniform(0, "p8").numbers[2] > 0.9
    if i == 93: doAssert vm.uniform(0, "p8").numbers[2] == 0
  doAssert vm.scene.commands[1].matrixWorld == pose
  doAssert vm.uniform(0, "p8") == previousBurn
  doAssert vm.uniform(1, "throttle").numbers[0] == 1

  let before = vm.uniform(0, "drift")
  vm.step(FrameInput(dtMilli: 200, pressed: {KeySpace,KeyC}))
  doAssert vm.uniform(0, "drift") == before
  doAssert vm.uniform(0, "clay").integer == 1 and vm.uniform(1, "clay").integer == 1
  doAssert vm.uniform(1, "throttle").numbers[0] == 0
  vm.step(FrameInput(pressed: {Key2,KeyC}))
  doAssert vm.scene.camera != flight and vm.scene.commands.len == 7
  doAssert vm.uniform(Capital, "heavy").integer == 1 and vm.uniform(Capital, "clay").integer == 0
  let cruiser = vm.scene.commands[Capital].geometryId
  doAssert cruiser != scout
  for key in [Key3,Key4]:
    vm.step(FrameInput(pressed: {key}))
    doAssert vm.scene.commands.len == (if key == Key3: 6 else: 2)
    doAssert vm.scene.commands[1].geometryId == (if key == Key3: scout else: cruiser)
    let initial = vm.scene.camera
    vm.step(FrameInput(dtMilli: 100))
    doAssert vm.scene.camera == initial
    vm.step(FrameInput(dtMilli: 100, down: {KeyLeft,KeyUp}, mouseScrollMilli: 1000))
    doAssert vm.scene.camera != initial
  vm.step(FrameInput(pressed: {Key1,KeySpace}))
  doAssert vm.scene.camera == flight
  vm.step(FrameInput(dtMilli: 100))
  doAssert vm.uniform(0, "drift") != before
  vm.checkGunnery()
  doAssert vm.bundle.shaders.materials == lib and lib.geometries.len == 9

exercise(false)
exercise(true)
echo "Slipstream menu, combat, fighters, boss, belt, tutorial, twin sticks, flight, gunnery, respawn and demo views passed"
