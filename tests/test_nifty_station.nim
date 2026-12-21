import std/[os, unittest]
import vmath
import paddy/common
import polyworld/[niftyvm, stations, niftypack]
from windy/common import Button

suite "Ground-level walking":
  test "the front moves for 3.35 seconds, night holds and the train restarts":
    let s = Station()
    s.spawn(2, 10, 0, 0)
    proc tick(count: int) =
      for i in 0..<count:
        s.advance(0.05, vec2(0), vec2(0), false, false)
    s.mode = Summer
    tick(33)
    check s.transit.crossing
    check abs(s.transit.elapsed-1.65) < 0.0001
    tick(34)
    check not s.transit.crossing
    check s.transit.source == Summer
    s.mode = Night
    tick(67)
    check s.transit.source == Night
    check s.transit.eclipse.y == 1
    check s.transit.eclipse.w == 10
    let train = s.transit.railSeconds
    tick(600)
    check s.transit.motion > 30
    check abs(s.transit.eclipse.z-1) < 0.0001
    check s.transit.railSeconds == train
    s.mode = Sunset
    tick(67)
    check s.transit.railSeconds > train
    check s.transit.source == Sunset
    check s.transit.eclipse.y == 0
    check s.fps.position == vec2(2,10)

  test "the idle glance releases at the current angle on movement or mouse input":
    for input in ["walk", "mouse", "crouch"]:
      let s = Station()
      s.spawn(2, 10, 0, 0)
      s.mode = Night
      for i in 1..45: s.advance(0.05, vec2(0), vec2(0), false, false)
      let angle = vec2(s.fps.yaw, s.fps.pitch)
      check angle.x < -0.1 and angle.y > 0.05
      let walk = if input == "walk": vec2(0,1) else: vec2(0)
      let mouse = if input == "mouse": vec2(5,0) else: vec2(0)
      s.advance(0.05, walk, mouse, false, input == "crouch")
      for i in 1..50: s.advance(0.05, vec2(0), vec2(0), false, false)
      check abs(s.fps.yaw - (angle.x - mouse.x*0.00192)) < 0.0001
      check abs(s.fps.pitch - angle.y) < 0.0001
      check s.transit.source == Night

  test "rapid T taps reverse a partial crossing while walking":
    let s = Station()
    s.spawn(2, 10, 0, 0)
    s.mode = Summer
    for i in 1..8: s.advance(0.05, vec2(0,1), vec2(0), false, false)
    s.mode = Night
    s.advance(0.05, vec2(0,1), vec2(2,0), false, false)
    check abs(s.transit.elapsed - 0.35) < 0.0001
    check s.fps.yaw < 0
    check s.fps.position.y < 10
    for i in 1..80: s.advance(0.05, vec2(0), vec2(0), false, false)
    check s.transit.source == Night
    check not s.transit.crossing

  test "keep the player on the platform, even at sprint speed":
    let s = Station()
    s.spawn(3, -53, 0, 0)
    for i in 0..12:
      s.advance(0.1, vec2(1, 1), vec2(0), true, false)
    check abs(s.fps.position.x-3.433) < 0.0001
    check abs(s.fps.position.y+53.34) < 0.0001

  test "slide along a thin sign and resolve a spawn inside it":
    let s = Station()
    s.model.obstacles.add Obstacle(w: 0.01, d: 1)
    s.spawn(-0.5, 0, 0, 0)
    for i in 0..3:
      s.advance(0.1, vec2(1, 1), vec2(0), true, false)
    check s.fps.position.x < -0.257
    check s.fps.position.y < -0.45
    s.spawn(0, 0, 0, 0)
    check abs(s.fps.position.x) >= 0.257

  test "reject unsupported and oversized texture data":
    expect NiftyPackError:
      discard StationTexture(format: "rgb", w: 2, h: 2, levels: 1).textureBytes()
    expect NiftyPackError:
      discard StationTexture(format: "rgba", w: high(int), h: 2, levels: 1).textureBytes()

  test "F1 controls the station panel without capturing clicks or losing settings":
    if not fileExists("tmp/tokyo_art/station.json"):
      skip()
    else:
      let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"])
      defer: vm.close()
      var click = ""
      var panels, ends, controls: int
      var closed = false
      vm.graph.panel = proc(title: string, x, y, w, h: int): int =
        inc panels
        if closed: -1 else: 1
      vm.graph.endPanel = proc() = inc ends
      vm.graph.control = proc(kind: PanelControl, label: string, current: bool): bool =
        if kind == PanelSeparator: return false
        inc controls
        if click == label: not current else: current
      vm.step(FrameInput())
      check panels == 0
      check vm.station.rendering == DefaultStationRendering
      vm.step(FrameInput(pressed: {KeyEnter}))
      vm.step(FrameInput(captured: true, pressed: {KeyF1, MouseLeft}))
      check vm.graph.captureRequest == EndCapture
      check panels == 1 and ends == 1 and controls == 11
      vm.step(FrameInput(pressed: {KeyT}))
      check vm.station.mode == Summer
      for label in ["Post effects", "Sun shadows", "Ambient occlusion", "Normal maps",
                    "Temporal AA", "Flood water", "Lighting only"]:
        click = label
        vm.step(FrameInput(down: {KeyF1}, overUi: true, pressed: {MouseLeft}))
        check vm.graph.captureRequest == KeepCapture
      check vm.station.rendering == StationRendering(view: LightingOnly)
      click = "World normals"
      vm.step(FrameInput())
      check vm.station.rendering.view == WorldNormals
      click = "Wireframe"
      vm.step(FrameInput())
      check vm.station.rendering.view == Wireframe
      let before = panels
      vm.step(FrameInput(pressed: {KeyF1}))
      check vm.graph.captureRequest == StartCapture
      check panels == before and vm.station.rendering.view == Wireframe
      vm.step(FrameInput(pressed: {MouseLeft}))
      check vm.graph.captureRequest == StartCapture
      check vm.reload().ok
      vm.step(FrameInput())
      check vm.station.rendering == StationRendering(view: Wireframe)
      click = "Reset defaults"
      vm.step(FrameInput(pressed: {KeyF1}))
      check vm.station.rendering == DefaultStationRendering
      closed = true
      vm.step(FrameInput(pressed: {MouseLeft}, overUi: true))
      check vm.graph.captureRequest == KeepCapture
      let total = panels
      vm.step(FrameInput())
      check panels == total and ends == panels

  test "native station script and the baked pack":
    if not fileExists("tmp/tokyo_art/station.json"):
      skip()
    else:
      let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"])
      defer: vm.close()
      check vm.station.model.obstacles.len == 31
      check vm.station.model.scenes[1].len > 50
      vm.step(FrameInput(pressed: {KeyEnter}, dtMilli: 16))
      check vm.graph.captureRequest == StartCapture
      check vm.scene.commands.worldPass == StationPass
      check vm.scene.camera.near == 0.045'f32
      check vm.scene.camera.far == 420
      check vm.scene.camera.fov == 61
      var perLayer: array[3, int]
      for cmd in vm.scene.commands:
        inc perLayer[cmd.layer]
        if cmd.layer == 2: check cmd.matrixWorld[3, 0] == -5.99'f32
      for i, meshes in vm.station.model.scenes: check perLayer[i] == meshes.len
      let initialZ = vm.scene.commands[^1].matrixWorld[3, 2]
      vm.step(FrameInput(dtMilli: 16))
      check vm.scene.commands[^1].matrixWorld[3, 2] > initialZ
      check vm.station.mode == Sunset
      let start = vm.station.fps.position
      vm.step(FrameInput(pressed: {KeyT}, dtMilli: 16))
      check vm.station.mode == Summer
      vm.step(FrameInput(down: {KeyT}, dtMilli: 16))
      check vm.station.mode == Summer
      check vm.station.fps.position == start
      vm.step(FrameInput(pressed: {KeyT}, dtMilli: 16))
      check vm.station.mode == Night
      vm.step(FrameInput(pressed: {KeyT}, dtMilli: 16))
      check vm.station.mode == Sunset
      for i in 0..24: vm.step(FrameInput(keyUp: 1, dtMilli: 40))
      check vm.station.fps.position.y < start.y - 1.4
      let moved = vm.station.fps.position
      vm.step(FrameInput(pressed: {KeyT}, mouseDeltaXMilli: 81000, dtMilli: 0))
      check vm.station.fps.position == moved
      vm.step(FrameInput(mouseDeltaXMilli: 81000, dtMilli: 50, down: {KeyC}))
      check vm.station.fps.yaw < 0
      check vm.scene.camera.eyeY < 1.4
      let before = vm.station.fps.position
      let crossing = vm.station.transit
      check vm.reload().ok
      vm.step(FrameInput(dtMilli: 0))
      check vm.station.transit == crossing
      check vm.station.fps.position == before
      check vm.station.mode == Summer
      check vm.reload(preserveState = false).ok
      vm.step(FrameInput(dtMilli: 0))
      check vm.station.fps.position == start
      check vm.station.mode == Sunset
      check vm.graph.captureRequest == EndCapture

  test "the station menu selects a destination without moving the player":
    if not fileExists("tmp/tokyo_art/station.json"):
      skip()
    else:
      let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"])
      defer: vm.close()
      proc press(key: Button) =
        vm.step(FrameInput(pressed: {key}, dtMilli: 80))
      vm.graphics.viewport = ivec2(1600, 900)
      let start = vm.station.fps.position
      check vm.bundle.manifest.handlesEscape
      vm.step(FrameInput(dtMilli: 16))
      check vm.graphics.placements.len == 8
      check vm.graph.captureRequest == EndCapture
      press(MouseLeft) # outside the menu
      check vm.graph.captureRequest == EndCapture
      check vm.graphics.placements.len == 8
      vm.graph.pointerX = 200
      vm.graph.pointerY = 495 # Summer
      vm.step(FrameInput(dtMilli: 50, keyUp: 1))
      # Keyboard focus takes priority over a stationary pointer.
      press(KeyDown)
      check vm.station.mode == Sunset
      check vm.station.fps.position == start
      press(KeyEnter)
      check vm.station.mode == Night
      check vm.station.transit.crossing
      check vm.graph.captureRequest == StartCapture
      check vm.graphics.placements[0].opacity < 255
      vm.step(FrameInput(dtMilli: 90, keyUp: 1))
      check vm.graphics.placements.len == 0
      let moved = vm.station.fps.position
      let yaw = vm.station.fps.yaw
      let elapsed = vm.station.transit.elapsed
      check moved != start
      press(KeyEscape)
      check vm.graph.captureRequest == EndCapture
      vm.step(FrameInput(pressed: {KeyUp}, dtMilli: 80, keyUp: 1, mouseDeltaXMilli: 81000))
      check vm.station.fps.position == moved
      check vm.station.fps.yaw == yaw
      check vm.station.transit.elapsed > elapsed
      press(KeyEscape) # resume without confirming the highlighted ticket
      check vm.station.mode == Night
      check vm.graph.captureRequest == StartCapture
      check vm.station.fps.position == moved
      press(KeyEscape)
      # Resize while open, then click each destination.
      vm.graphics.viewport = ivec2(800, 450)
      vm.graph.pointerX = 100
      for destination in [Sunset, Summer, Night]:
        vm.graph.pointerY = 201 + ord(destination) * 46
        press(MouseLeft)
        check vm.station.mode == destination
        check vm.graph.captureRequest == StartCapture
        check vm.station.fps.position == moved
        press(KeyEscape)
      check not vm.graph.closeRequested
      press(KeyQ)
      check vm.graph.closeRequested

  test "Paddy navigates tickets, walks by tilt and hands control back without drift":
    if not fileExists("tmp/tokyo_art/station.json"):
      skip()
    else:
      let vm = initNiftyVm("examples/nifty_tokyo/game", ["tmp/tokyo_art"])
      defer: vm.close()
      vm.graphics.viewport = ivec2(1600, 900)
      let start = vm.station.fps
      var pad = Gamepad(id: 2)
      const up = when defined(windows) or defined(macosx): 1'f32 else: -1'f32
      proc tick(press: set[GamepadButton] = {}, keys: set[Button] = {},
                held: set[GamepadButton] = {}, mouseX = 0) =
        pad.pressed = 0
        pad.buttons = 0
        for key in press: pad.pressed = pad.pressed or (1'u64 shl key.ord)
        for key in press + held: pad.buttons = pad.buttons or (1'u64 shl key.ord)
        vm.step(FrameInput(dtMilli: 100, gamepads: @[Gamepad(id: 0), pad],
                           mouseDeltaXMilli: mouseX, pressed: keys))
      # A held tilt moves one ticket only, even with another idle pad present.
      pad.axes[GamepadLStickY.ord] = -up
      for i in 0..3: tick()
      vm.graph.pointerX = 200
      vm.graph.pointerY = 595
      tick({GamepadA}, {MouseLeft})
      check vm.graph.captureRequest == StartCapture
      check vm.station.mode == Summer
      tick()
      check vm.station.fps.position == start.position
      pad.axes[GamepadLStickY.ord] = 0.10 * up
      pad.axes[GamepadRStickX.ord] = -0.14
      tick()
      check vm.station.fps.position == start.position
      check vm.station.fps.yaw == start.yaw
      pad.axes[GamepadLStickY.ord] = 0.5 * up
      tick()
      check length(vm.station.fps.velocity) in 0.3'f32..0.6'f32
      check vm.station.fps.position.y < start.position.y
      pad.axes[GamepadLStickY.ord] = up
      pad.pressures[GamepadR2.ord] = 0.8
      pad.axes[GamepadRStickX.ord] = 0.8
      pad.axes[GamepadRStickY.ord] = 0.5 * up
      tick(mouseX = -120000) # The Steam desktop mouse must not override stick look.
      check length(vm.station.fps.velocity) > 2
      check vm.station.fps.yaw < start.yaw
      check vm.station.fps.pitch > start.pitch
      pad.pressures[GamepadR2.ord] = 0
      pad.axes[GamepadLTrigger.ord] = 0.9
      tick()
      check vm.scene.camera.eyeY < 1.35
      let parked = vm.station.fps.position
      tick({GamepadStart})
      check vm.graph.captureRequest == EndCapture
      tick()
      check vm.station.fps.position == parked
      tick({GamepadA})
      check vm.station.mode == Summer # stick already deflected at pause
      pad = Gamepad(id: 2)
      tick({GamepadX})
      tick(held = {GamepadX})
      check vm.station.mode == Night
      tick({GamepadStart})
      tick({GamepadUp})
      tick({GamepadB}, {KeyEscape})
      check vm.graph.captureRequest == StartCapture
      check vm.station.mode == Night
      tick({GamepadStart})
      tick({GamepadDown})
      tick({GamepadA})
      check vm.station.mode == Sunset
      tick({GamepadStart})
      tick({GamepadY})
      for i in 1..5: tick(held = {GamepadY})
      vm.step(FrameInput(dtMilli: 100)) # disconnect cancels a partial hold
      check not vm.graph.closeRequested
      check vm.graphics.placements[^2].h == 36
      tick({GamepadY})
      for i in 1..9: tick(held = {GamepadY})
      check vm.graph.closeRequested
