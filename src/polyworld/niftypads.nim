## Read-only gamepad queries. Only the desktop player imports the backend.
## Tests and other VM hosts can supply the same Paddy snapshots directly.
import std/math, nifty/scripting, paddy/common

func milli(value: float32): int64 =
  if value != value: return 0
  int64(round(clamp(value, -1'f, 1'f)*1000))

func axisMilli(pad: Gamepad, axis: GamepadAxis): int64 =
  let value = pad.axis(axis)
  case axis
  of GamepadLStickY, GamepadRStickY:
    # Screen coordinates throughout Nifty. Apple's sticks and XInput
    # report up as positive. DirectInput occupies Windows slots 4..7.
    when defined(windows) and not defined(emscripten):
      if pad.id < 4: return milli(-value)
    elif defined(macosx) and not defined(emscripten):
      return milli(-value)
  of GamepadLTrigger, GamepadRTrigger:
    # XInput and GameController expose triggers as button pressure.
    let button = if axis == GamepadLTrigger: GamepadL2 else: GamepadR2
    return max(0'i64, max(milli(value), milli(pad.buttonPressure(button))))
  else: discard
  milli(value)

proc installPaddy*(host: var Host, current: proc(): lent seq[Gamepad]) =
  var source = "import host\nconst MaxGamepads = " & $MaxGamepads & "\n"
  for axis in GamepadAxis:
    if axis != GamepadAxisCount:
      source.add "const " & $axis & " = " & $ord(axis) & "\n"
  for button in GamepadButton:
    if button != GamepadButtonCount:
      source.add "const " & $button & " = " & $ord(button) & "\n"
  const PaddyModule = staticRead("nifty_paddy.nifty")
  source.add PaddyModule
  host.addModule("paddy", source)

  host.addQuery("firstGamepad", 0, proc(a: openArray[int64]): int64 =
    for pad in current():
      if pad.id in 0..<MaxGamepads: return pad.id.int64
    -1'i64)
  host.addQuery("paddyConnected", 1, proc(a: openArray[int64]): int64 =
    if a[0] in 0'i64..<MaxGamepads:
      for pad in current():
        if pad.id == a[0]: return 1
    0'i64)
  host.addQuery("paddyAxis", 2, proc(a: openArray[int64]): int64 =
    if a[0] in 0'i64..<MaxGamepads and a[1] in 0'i64..<ord(GamepadAxisCount):
      for pad in current():
        if pad.id == a[0]: return pad.axisMilli(GamepadAxis(a[1]))
    0'i64)
  template addButtonQuery(name: string, read: untyped) =
    host.addQuery(name, 2, proc(a: openArray[int64]): int64 =
      if a[0] in 0'i64..<MaxGamepads and a[1] in 0'i64..<ord(GamepadButtonCount):
        for pad in current():
          if pad.id == a[0]: return int64(read(pad, GamepadButton(a[1])))
      0'i64)
  func pressure(pad: Gamepad, button: GamepadButton): int64 =
    max(0'i64, milli(pad.buttonPressure(button)))
  addButtonQuery("paddyDown", button)
  addButtonQuery("paddyPressed", buttonPressed)
  addButtonQuery("paddyReleased", buttonReleased)
  addButtonQuery("paddyPressure", pressure)
