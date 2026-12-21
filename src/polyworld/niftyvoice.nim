## Scene interface to the desktop player's push-to-talk channel.
## Only a physical button edge grants one request. The host owns capture.
import nifty/scripting, niftygraph, paddy/common
from windy/common import Button, KeyV, KeyG

type
  VoicePhase* = enum
    VoiceOff, VoiceRecording, VoiceConnecting, VoiceThinking, VoiceSpeaking,
    VoiceReady, VoiceTooShort, VoiceTooLong, VoiceFailed, VoiceDeviceError, VoiceMissingKey
  VoiceAction* = enum
    NoVoiceAction, RecordTurn, GameReaction
  VoiceChannel* = ref object
    phase*: VoicePhase
    grant: VoiceAction
    talkSlot: int # -1 for keyboard, otherwise the Paddy slot that began this turn
    request*: VoiceAction
    agent*, instructions*, voice*, cue*, caption*, heard*: string
    level*: int

proc active*(channel: VoiceChannel): bool =
  channel.phase in VoiceRecording..VoiceReady

proc resetVoice*(channel: VoiceChannel, phase = VoiceOff) =
  reset(channel[])
  channel.phase = phase

proc voiceKeys*(channel: VoiceChannel, down, pressed: set[Button], focused: bool,
    gamepads: openArray[Gamepad] = []): bool {.discardable.} =
  ## Return whether the original talk button is still held for the audio pump.
  channel.grant = NoVoiceAction
  if not focused: return false
  if channel.phase == VoiceRecording:
    if channel.talkSlot < 0: return KeyV in down
    for pad in gamepads:
      if pad.id == channel.talkSlot: return pad.button(GamepadY)
    # Disconnect is not a deliberate release. Drop the unsent recording.
    channel.resetVoice()
    return false
  if KeyV in pressed and KeyV in down:
    channel.talkSlot = -1
    channel.grant = RecordTurn
    return true
  for pad in gamepads:
    if pad.id notin 0..<MaxGamepads: continue
    if pad.buttonPressed(GamepadY) and pad.button(GamepadY):
      channel.talkSlot = pad.id
      channel.grant = RecordTurn
      return true
    if pad.buttonPressed(GamepadX): channel.grant = GameReaction
  if KeyG in pressed: channel.grant = GameReaction

proc installVoice*(host: var Host, channel: VoiceChannel, graph: SceneGraph) =
  var source = "import host\n"
  for phase in VoicePhase:
    source.add "const " & $phase & " = " & $phase.ord & "\n"
  const VoiceModule = staticRead("nifty_voice.nifty")
  host.addModule("voice", source & VoiceModule)

  proc field(id: int64, limit: int): string =
    let text = graph.literal(id)
    if text.len > limit: raise newException(ValueError, "Voice text too long")
    text

  proc request(action: VoiceAction, a: openArray[int64]): int64 =
    if channel.grant != action: return 0
    let slot = channel.talkSlot
    channel.resetVoice(if action == RecordTurn: VoiceRecording else: VoiceConnecting)
    if action == RecordTurn: channel.talkSlot = slot
    channel.request = action
    channel.agent = field(a[0], 64)
    channel.voice = field(a[1], 32)
    channel.instructions = field(a[2], 2048) & "\nYou are " & channel.agent &
      ". " & field(a[3], 1024) & "\n" & field(a[4], 512) & " " & field(a[5], 512)
    if action == GameReaction:
      channel.cue = field(a[6], 512) & " " & field(a[7], 256)
    1

  host.addFunction("voiceBegin", 6, proc(a: openArray[int64]): int64 =
    request(RecordTurn, a), workUnits = 500)
  host.addFunction("voiceReact", 8, proc(a: openArray[int64]): int64 =
    request(GameReaction, a), workUnits = 500)
  host.addFunction("cancelVoice", 0, proc(a: openArray[int64]): int64 =
    # The desktop pump closes capture and playback on the same frame.
    channel.resetVoice()
    0)
  host.addQuery("voiceState", 0, proc(a: openArray[int64]): int64 =
    channel.phase.ord)
  host.addQuery("voiceLevel", 0, proc(a: openArray[int64]): int64 =
    channel.level)
  host.addQuery("voiceCaptionLength", 1, proc(a: openArray[int64]): int64 =
    if a[0] == 0: channel.heard.len else: channel.caption.len)
  host.addQuery("voiceCaptionByte", 2, proc(a: openArray[int64]): int64 =
    let text = if a[0] == 0: channel.heard else: channel.caption
    if a[1] < 0 or a[1] >= text.len: return 0
    text[a[1]].ord)
