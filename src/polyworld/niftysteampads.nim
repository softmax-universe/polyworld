## Windows fallback for the Steam Controller Puck when Steam's desktop
## mapping exposes a cursor but no XInput or DirectInput gamepad. Read only
## the controller collections, sharing the receiver with Steam. No feature
## reports, device mode changes or system-wide input hooks.
import std/[monotimes, strutils, times, winlean]
import paddy/common

const
  ReportSize = 54
  MaxSilenceMs = 100
  IoIncomplete = 996

type
  Guid = array[16, uint8]
  # The OS owns pointers into this object until the pending read completes.
  Receiver = ref object
    handle: Handle
    io: OVERLAPPED
    pending, live: bool
    report: array[ReportSize, byte]
    last: MonoTime
    pad: Gamepad
  SteamPads* = array[4, Receiver]

proc hidGuid(id: var Guid) {.stdcall, importc: "HidD_GetHidGuid", dynlib: "hid.dll".}
proc listSize(n: var uint32, id: ptr Guid, device: WideCString, flags: uint32): int32
  {.stdcall, importc: "CM_Get_Device_Interface_List_SizeW", dynlib: "cfgmgr32.dll".}
proc listInterfaces(id: ptr Guid, device: WideCString, buf: pointer, n, flags: uint32): int32
  {.stdcall, importc: "CM_Get_Device_Interface_ListW", dynlib: "cfgmgr32.dll".}
proc cancelIo(h: Handle): int32 {.stdcall, importc: "CancelIo", dynlib: "kernel32.dll".}

proc decodeSteamReport*(pad: var Gamepad, data: openArray[byte]): bool =
  ## Triton state reports share the same button, trigger and stick prefix.
  ## See SDL/src/joystick/hidapi/steam/controller_structs.h (TritonMTU).
  if data.len != ReportSize or data[0] notin [0x42'u8, 0x45, 0x47]: return false
  template word(i: int): uint16 = uint16(data[i]) or (uint16(data[i+1]) shl 8)
  template stick(i: int): float32 = cast[int16](word(i)).float32 / 32768'f
  let bits = uint32(word(2)) or (uint32(word(4)) shl 16)
  var buttons = 0'u64
  template map(bit: int, button: GamepadButton) =
    if (bits and (1'u32 shl bit)) != 0:
      buttons = buttons or (1'u64 shl button.ord)
  map(0, GamepadA)
  map(1, GamepadB)
  map(2, GamepadX)
  map(3, GamepadY)
  map(5, GamepadR3)
  map(6, GamepadSelect)
  # SDL_hidapi_steam_triton.c / TritonButtons. Both physical pad clicks
  # share Paddy's touchpad button. Touch sensors alone are not clicks.
  map(7, GamepadGripR)   # R4
  map(8, GamepadGripR2)  # R5
  map(9, GamepadR1)
  map(10, GamepadDown)
  map(11, GamepadRight)
  map(12, GamepadLeft)
  map(13, GamepadUp)
  map(14, GamepadStart)
  map(15, GamepadL3)
  map(17, GamepadGripL)  # L4
  map(18, GamepadGripL2) # L5
  map(19, GamepadL1)
  map(22, GamepadTouchpad)
  map(23, GamepadR2)
  map(26, GamepadTouchpad)
  map(27, GamepadL2)
  template trigger(i: int, axis: GamepadAxis, button: GamepadButton) =
    let value = max(0'f, stick(i))
    pad.axes[axis.ord] = value
    pad.pressures[button.ord] = value
    if value >= 0.15'f: buttons = buttons or (1'u64 shl button.ord)
  trigger(6, GamepadLTrigger, GamepadL2)
  trigger(8, GamepadRTrigger, GamepadR2)
  # Like XInput, slots 0..3 are positive up. Nifty converts Y once.
  pad.axes[GamepadLStickX.ord] = stick(10)
  pad.axes[GamepadLStickY.ord] = stick(12)
  pad.axes[GamepadRStickX.ord] = stick(14)
  pad.axes[GamepadRStickY.ord] = stick(16)
  # Several reports may arrive between frames. Preserve even short taps.
  pad.pressed = pad.pressed or (buttons and not pad.buttons)
  pad.released = pad.released or (pad.buttons and not buttons)
  pad.buttons = buttons
  true

proc close(r: Receiver) =
  if r.pending:
    var size: DWORD
    discard cancelIo(r.handle)
    discard getOverlappedResult(r.handle, addr r.io, size, 1)
  discard closeHandle(r.handle)

proc close*(pads: var SteamPads) =
  for r in pads.mitems:
    if r != nil:
      r.close()
      r = nil

proc discover*(pads: var SteamPads) =
  pads.close()
  var guid: Guid
  hidGuid(guid)
  var n: uint32
  if listSize(n, addr guid, nil, 0) != 0 or n < 2: return
  var buf = newSeq[uint16](n)
  if listInterfaces(addr guid, nil, addr buf[0], n, 0) != 0: return
  var start = 0
  for i, unit in buf:
    if unit != 0: continue
    if i == start: break
    let path = cast[WideCString](addr buf[start])
    start = i + 1
    let name = ($path).toLowerAscii()
    for slot in 0..3:
      # MI_02..05 each present mouse, keyboard and vendor collections.
      if pads[slot] != nil or not name.contains("#vid_28de&pid_1304&mi_0" & $(slot+2) & "&col03#"):
        continue
      let h = createFileW(path, GENERIC_READ, FILE_SHARE_READ or FILE_SHARE_WRITE,
                          nil, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0)
      if h != INVALID_HANDLE_VALUE:
        pads[slot] = Receiver(handle: h, pad: Gamepad(id: slot, name: "Steam Controller"))

proc poll(r: Receiver, now: MonoTime): bool =
  r.pad.pressed = 0
  r.pad.released = 0
  # Bound queue draining even on a permanently busy receiver.
  for i in 0..<64:
    var size: DWORD
    if not r.pending:
      r.io = default(OVERLAPPED)
      if readFile(r.handle, addr r.report[0], ReportSize, addr size, addr r.io) == 0:
        if getLastError() != ERROR_IO_PENDING: return false
        r.pending = true
        break
    else:
      if getOverlappedResult(r.handle, addr r.io, size, 0) == 0:
        if getLastError() == IoIncomplete: break
        r.pending = false
        return false
      r.pending = false
    if size == ReportSize and r.pad.decodeSteamReport(r.report):
      if not r.live:
        # Connecting or rescanning with a button held is not a new press.
        r.pad.pressed = 0
        r.pad.released = 0
      r.live = true
      r.last = now
  if r.live and (now - r.last).inMilliseconds >= MaxSilenceMs:
    r.live = false
  true

proc pollFallback*(pads: var SteamPads, devices: var seq[Gamepad]) =
  let useReceiver = devices.len == 0
  let now = getMonoTime()
  for r in pads.mitems:
    if r == nil: continue
    if not r.poll(now):
      r.close()
      r = nil
    elif useReceiver and r.live:
      devices.add r.pad
