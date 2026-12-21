## VM side of optional duplex conversations. No devices, network, credentials,
## player transcripts or model output other than a bounded display caption.
import nifty/scripting, niftygraph

type
  VoicePhase* = enum
    VoiceOff, VoiceConnecting, VoiceListening, VoiceHearing, VoiceThinking,
    VoiceSpeaking, VoiceDisabled, VoiceFailed, VoiceDeviceError, VoiceMissingKey
  VoiceChannel* = ref object
    phase*: VoicePhase
    canStart*: bool
    instructions*, voice*, cue*, caption*: string

proc active*(channel: VoiceChannel): bool =
  channel.phase in VoiceConnecting..VoiceSpeaking

proc resetVoice*(channel: VoiceChannel, phase = VoiceOff) =
  reset(channel[])
  channel.phase = phase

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

  host.addFunction("voiceBegin", 6, proc(a: openArray[int64]): int64 =
    if channel.active: return 0
    if not channel.canStart:
      channel.phase = VoiceDisabled
      return 0
    channel.resetVoice(VoiceConnecting)
    channel.voice = field(a[1], 32)
    channel.instructions = field(a[2], 2048) & "\nYou are " & field(a[0], 64) &
      ". " & field(a[3], 1024) & "\n" & field(a[4], 512) & " " & field(a[5], 512)
    1, workUnits = 500)
  host.addFunction("voiceEnqueue", 2, proc(a: openArray[int64]): int64 =
    if not channel.active or channel.cue.len != 0: return 0
    channel.cue = field(a[0], 512) & " " & field(a[1], 256)
    1, workUnits = 100)
  host.addFunction("voiceEnd", 0, proc(a: openArray[int64]): int64 =
    channel.resetVoice()
    0)
  host.addQuery("voiceState", 0, proc(a: openArray[int64]): int64 =
    channel.phase.ord)
  host.addQuery("voiceCaptionLength", 0, proc(a: openArray[int64]): int64 =
    channel.caption.len)
  host.addQuery("voiceCaptionByte", 1, proc(a: openArray[int64]): int64 =
    if a[0] < 0 or a[0] >= channel.caption.len: return 0
    channel.caption[a[0]].ord)
