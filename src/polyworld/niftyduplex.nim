## Desktop owner of the Voice Lab session. The VM exchanges only requests,
## state and the agent's display caption with this side of the boundary.
import std/[os, strutils]
import ../../experiments/voice/[audios, realtimes]
import niftyvoice

type DuplexPlayer* = ref object
  client*: VoiceClient
  audio: VoiceAudio
  externalAudio, testMode, hearing, waiting, started, audioError: bool
  pendingPcm: string

proc newDuplexPlayer*(externalAudio = false, testMode = false): DuplexPlayer =
  ## External audio lets tests feed PCM through the same session without
  ## opening either of the user's devices.
  DuplexPlayer(externalAudio: externalAudio or testMode, testMode: testMode)

proc close*(player: DuplexPlayer) =
  if player == nil or player.client == nil: return
  let client = player.client
  client.onSpeechStart = nil
  client.onSpeechStop = nil
  client.onAudioStart = nil
  client.onAudio = nil
  client.disconnect()
  player.client = nil
  if player.audio != nil:
    try: player.audio.close()
    except CatchableError: discard
    player.audio = nil
  player.pendingPcm = ""
  player.hearing = false
  player.waiting = false
  player.started = false
  player.audioError = false

proc open(player: DuplexPlayer, channel: VoiceChannel) =
  let client = newVoiceClient(testMode = player.testMode)
  player.client = client
  client.instructions = channel.instructions
  client.voice = getEnv("OPENAI_REALTIME_VOICE", channel.voice)
  if client.voice.len == 0: client.voice = DefaultVoice
  client.handsFree = true
  client.semanticVad = true
  client.onSpeechStart = proc() =
    player.hearing = true
    player.waiting = false
    channel.caption = ""
    try:
      let ms = if player.audio != nil: player.audio.playbackMilliseconds() else: 0
      if player.audio != nil: player.audio.stopPlayback()
      client.interrupt(ms)
    except CatchableError:
      player.audioError = true
  client.onSpeechStop = proc() =
    player.hearing = false
    player.waiting = true
  client.onAudioStart = proc() =
    player.waiting = false
    if player.audio != nil: player.audio.stopPlayback()
  if not player.externalAudio:
    player.audio = newVoiceAudio(duplex = true)
    client.onAudio = proc(pcm: string) =
      try: player.audio.queuePcm(pcm)
      except CatchableError: player.audioError = true
  client.connect(if player.testMode: "test" else: "")

proc displayCaption(text: string): string =
  # Keep the tail of long replies for a scrolling pixel-font subtitle.
  let ascii = text.multiReplace(("’", "'"), ("‘", "'"), ("“", "\""),
    ("”", "\""), ("—", "-"), ("–", "-"), ("…", "..."))
  for c in ascii:
    if c in {' '..'~'}: result.add c
    elif c in {'\n', '\t'}: result.add ' '
  if result.len > 192: result = result[^192..^1]

proc pump*(player: DuplexPlayer, channel: VoiceChannel, focused: bool) =
  ## Called after the script step. A stop discards this frame's microphone
  ## samples, even when the server is still connecting or sending audio.
  channel.canStart = false
  if not focused: channel.resetVoice()
  if not channel.active:
    player.close()
    return
  if player == nil:
    channel.resetVoice(VoiceDisabled)
    return
  try:
    if player.client == nil: player.open(channel)
    let client = player.client
    client.poll()
    if client.state in {Failed, Disconnected} or client.failure.len > 0:
      let missing = "OPENAI_API_KEY" in client.failure
      channel.resetVoice(if missing: VoiceMissingKey else: VoiceFailed)
      player.close()
      return
    if client.state != Connected: return
    if player.audioError: raise newException(VoiceAudioError, "Audio unavailable")
    if not player.started:
      if player.audio != nil:
        player.audio.startCapture()
        player.audio.prepareOutput()
      player.started = true
      if channel.cue.len == 0:
        client.sendText("I just came over to chat. Greet me briefly in character.")
    if player.audio != nil:
      player.pendingPcm.add player.audio.readCapture()
      # Batch about 40 ms at 24 kHz so even a fast renderer leaves room for
      # control events between audio packets.
      if player.pendingPcm.len >= VoiceBytesPerSecond div 25:
        client.sendAudio(player.pendingPcm)
        player.pendingPcm.setLen(0)
    let playing = player.audio != nil and player.audio.outputActive()
    if client.responseActive: player.waiting = false
    if channel.cue.len > 0 and not playing and not client.responseActive and
        not player.hearing and not player.waiting:
      client.sendText(channel.cue)
      channel.cue = ""
    if client.transcripts.len > 0 and client.transcripts[^1].role == Assistant and
        not player.hearing:
      channel.caption = displayCaption(client.transcripts[^1].text)
    channel.phase =
      if player.hearing: VoiceHearing
      elif playing: VoiceSpeaking
      elif player.waiting or client.responseActive: VoiceThinking
      else: VoiceListening
  except CatchableError:
    channel.resetVoice(VoiceDeviceError)
    player.close()
