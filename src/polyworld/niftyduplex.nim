## Desktop push-to-talk using Voice Lab's manual Realtime turns.
import std/[monotimes, os, strutils, times]
import ../../experiments/voice/[audios, realtimes]
import niftyvoice

const MaxRecording = VoiceBytesPerSecond * 30

type DuplexPlayer* = ref object
  client*: VoiceClient
  recorder, output: VoiceAudio
  externalAudio, testMode, audioError: bool
  agent, pendingPcm: string
  lastBusy: MonoTime

proc newDuplexPlayer*(externalAudio = false, testMode = false): DuplexPlayer =
  ## External audio lets tests exercise the same press/release path without
  ## opening either of the user's devices.
  DuplexPlayer(externalAudio: externalAudio or testMode, testMode: testMode)

proc close*(player: DuplexPlayer) =
  if player == nil: return
  if player.client != nil:
    player.client.onTranscript = nil
    player.client.onAudioStart = nil
    player.client.onAudio = nil
    player.client.disconnect()
    player.client = nil
  for device in [player.recorder, player.output]:
    if device != nil:
      try: device.close()
      except CatchableError: discard
  player.recorder = nil
  player.output = nil
  player.pendingPcm = ""
  player.audioError = false

proc displayCaption(text: string): string =
  let ascii = text.multiReplace(("’", "'"), ("‘", "'"), ("“", "\""),
    ("”", "\""), ("—", " - "), ("–", "-"), ("…", "..."))
  for c in ascii:
    if c in {' '..'~'}: result.add c
    elif c in {'\n', '\t'}: result.add ' '
  if result.len > 192: result = result[^192..^1]

proc selectedVoice(channel: VoiceChannel): string =
  result = getEnv("OPENAI_REALTIME_VOICE", channel.voice)
  if result.len == 0: result = DefaultVoice

proc open(player: DuplexPlayer, channel: VoiceChannel) =
  let client = newVoiceClient(testMode = player.testMode)
  player.client = client
  player.agent = channel.agent
  client.instructions = channel.instructions
  client.voice = channel.selectedVoice()
  client.handsFree = false
  client.onTranscript = proc(text: string) =
    channel.heard = displayCaption(text)
  if not player.externalAudio:
    player.output = newVoiceAudio()
    client.onAudioStart = proc() = player.output.stopPlayback()
    client.onAudio = proc(pcm: string) =
      try: player.output.queuePcm(pcm)
      except CatchableError: player.audioError = true
  client.connect(if player.testMode: "test" else: "")

proc beginTurn(player: DuplexPlayer, channel: VoiceChannel) =
  # A second press can cut in. Reuse the same neighbor's conversation but
  # never carry a voice or an unfinished recording into another character.
  if player.client != nil and (player.agent != channel.agent or
      player.client.voice != channel.selectedVoice() or
      player.client.state in {Failed, Disconnected}):
    player.close()
  if player.client == nil:
    player.open(channel)
  else:
    let ms = if player.output == nil: 0 else: player.output.playbackMilliseconds()
    if player.output != nil: player.output.stopPlayback()
    player.client.interrupt(ms)
    player.client.discardTranscripts()
    player.client.transcripts.setLen(0)
    player.client.updateInstructions(channel.instructions)
  player.pendingPcm = ""
  if channel.request == RecordTurn and not player.externalAudio and
      player.client.state != Failed:
    player.recorder = newVoiceAudio(closeDevice = false)
    player.recorder.startCapture()
  channel.request = NoVoiceAction
  player.lastBusy = getMonoTime()

proc capture(player: DuplexPlayer, channel: VoiceChannel, held: bool, samples: string) =
  # Start immediately, even during the TLS handshake. Nothing is uploaded
  # while held. Losing focus discards this bounded buffer without a commit.
  if player.externalAudio:
    player.pendingPcm.add samples
    channel.level = min(100, int(pcmLevel(samples) * 600))
  else:
    if not held: player.recorder.stopCapture()
    player.pendingPcm.add player.recorder.readCapture()
    channel.level = min(100, int(player.recorder.inputLevel() * 600))
    if not held:
      player.recorder.close()
      player.recorder = nil
  if player.pendingPcm.len > MaxRecording:
    channel.resetVoice(VoiceTooLong)
    player.close()
  elif not held:
    channel.level = 0
    if player.pendingPcm.len < VoiceBytesPerSecond div 10:
      channel.resetVoice(VoiceTooShort)
      player.close()
    else:
      channel.phase = VoiceConnecting

proc pump*(player: DuplexPlayer, channel: VoiceChannel, focused, held: bool,
    samples = "") =
  ## Only the desktop input snapshot controls the lifetime of a recording.
  if not focused: channel.resetVoice()
  if not channel.active:
    if player != nil and player.client != nil: player.close()
    return
  if player == nil:
    channel.resetVoice()
    return
  try:
    if channel.request != NoVoiceAction:
      player.beginTurn(channel)
    let client = player.client
    client.poll()
    if client.state in {Failed, Disconnected} or client.failure.len > 0:
      let missing = "OPENAI_API_KEY" in client.failure
      channel.resetVoice(if missing: VoiceMissingKey else: VoiceFailed)
      player.close()
      return
    if player.audioError: raise newException(VoiceAudioError, "Audio unavailable")
    if channel.phase == VoiceRecording:
      player.capture(channel, held, samples)
      if channel.phase != VoiceConnecting: return
    if client.state != Connected: return
    if channel.phase == VoiceConnecting:
      if channel.cue.len > 0:
        client.sendText(channel.cue)
        channel.cue = ""
      else:
        # Leave room in the bounded transport queue for commit and cancel.
        for offset in countup(0, player.pendingPcm.high, VoiceBytesPerSecond):
          let stop = min(offset + VoiceBytesPerSecond, player.pendingPcm.len)
          client.sendAudio(player.pendingPcm[offset..<stop])
        player.pendingPcm = ""
        client.commitAudio()
      channel.phase = VoiceThinking
    if client.transcripts.len > 0 and client.transcripts[^1].role == Assistant:
      channel.caption = displayCaption(client.transcripts[^1].text)
    let playing = player.output != nil and player.output.outputActive()
    channel.phase =
      if playing: VoiceSpeaking
      elif client.responseActive: VoiceThinking
      else: VoiceReady
    if channel.phase != VoiceReady:
      player.lastBusy = getMonoTime()
    elif (getMonoTime() - player.lastBusy).inSeconds >= 45:
      channel.resetVoice()
      player.close()
  except CatchableError:
    channel.resetVoice(VoiceDeviceError)
    player.close()
