## Exercise keyboard and Paddy gestures and Realtime without hardware or a key.
import std/[base64, json, os, strutils]
import polyworld/[niftyvm, niftyduplex], paddy/common
from windy/common import Button, KeyV, KeyEnter
import ../experiments/voice/realtimes

let
  player = newDuplexPlayer(testMode = true)
  channel = VoiceChannel()
  pcm = repeat("\x01\x20", 4800) # 200 ms of signed 16-bit mono

proc press(samples = pcm, agent = "Yura") =
  channel.resetVoice(VoiceRecording)
  channel.request = RecordTurn
  channel.instructions = "You are " & agent & "."
  channel.agent = agent
  channel.voice = "coral"
  player.pump(channel, true, true, samples)

proc connected(client: VoiceClient) =
  doAssert client.state == Connecting
  client.receiveEvent("""{"type":"session.created"}""")
  let session = parseJson(client.testEvents[0])["session"]
  doAssert session["instructions"].getStr == channel.instructions
  let selected = getEnv("OPENAI_REALTIME_VOICE", "coral")
  doAssert session{"audio", "output", "voice"}.getStr ==
    (if selected.len > 0: selected else: DefaultVoice)
  doAssert session{"audio", "input", "turn_detection"}.kind == JNull
  client.receiveEvent("""{"type":"session.updated"}""")

# No spontaneous greeting and no uploaded audio, even during a slow connection.
press()
let first = player.client
doAssert channel.phase == VoiceRecording and channel.level > 0
player.pump(channel, true, true, pcm)
doAssert first.testEvents.len == 0
player.pump(channel, true, false)
doAssert channel.phase == VoiceConnecting and channel.level == 0
first.connected()
player.pump(channel, true, false)
doAssert channel.phase == VoiceThinking and first.testEvents.len == 4
doAssert decode(parseJson(first.testEvents[1])["audio"].getStr) == pcm & pcm
doAssert "input_audio_buffer.commit" in first.testEvents[2]
doAssert "response.create" in first.testEvents[3]
player.pump(channel, true, false)
doAssert first.testEvents.len == 4

# The gnome's first words can arrive before the user's transcription.
first.receiveEvent("""{"type":"input_audio_buffer.committed","item_id":"question"}""")
first.receiveEvent("""{"type":"response.created","response":{"id":"one"}}""")
first.receiveEvent("""{"type":"response.output_audio_transcript.delta","item_id":"hat","delta":"Let’s picnic!"}""")
first.receiveEvent("""{"type":"response.output_audio.delta","item_id":"hat","delta":"QUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFB"}""")
first.receiveEvent("""{"type":"conversation.item.input_audio_transcription.completed","item_id":"question","transcript":"Are you hungry?"}""")
player.pump(channel, true, false)
doAssert channel.heard == "Are you hungry?" and channel.caption == "Let's picnic!"

# V interrupts the old turn and keeps the same neighbor's session.
press()
doAssert first == player.client and not first.responseActive
doAssert channel.heard.len == 0 and channel.caption.len == 0
doAssert "conversation.item.truncate" in first.testEvents[^1]
let before = first.testEvents.len
player.pump(channel, true, true, pcm)
doAssert first.testEvents.len == before
player.pump(channel, true, false)
doAssert first.testEvents.len == before + 3
first.receiveEvent("""{"type":"response.output_audio_transcript.delta","item_id":"hat","response_id":"one","delta":"late"}""")
player.pump(channel, true, false)
doAssert channel.caption.len == 0

# The same gnome gets updated facts without a fresh connection.
channel.resetVoice(VoiceConnecting)
channel.request = GameReaction
channel.agent = "Yura"
channel.voice = "coral"
channel.instructions = "You are Yura. Ivan is a friend now."
channel.cue = "Ivan shared a pear."
player.pump(channel, true, false)
doAssert player.client == first
doAssert parseJson(first.testEvents[^3]){"session", "instructions"}.getStr == channel.instructions
doAssert "shared a pear" in first.testEvents[^2]

# Losing focus while held cancels without committing. A short tap is harmless.
press(agent = "Sasha")
let second = player.client
doAssert first.state == Disconnected and second != first
second.connected()
player.pump(channel, false, true)
doAssert second.state == Disconnected and second.testEvents.len == 1
doAssert channel.phase == VoiceOff and channel.instructions.len == 0
# A scene's cancelVoice() resets the channel before the desktop pump.
# Even releasing V on that frame must not submit any recorded samples.
press()
let canceled = player.client
canceled.connected()
channel.resetVoice()
player.pump(channel, true, false)
doAssert canceled.state == Disconnected and player.client == nil
doAssert canceled.testEvents.len == 1
press(newString(40))
player.pump(channel, true, false)
doAssert channel.phase == VoiceTooShort and player.client == nil
press(newString(30 * 48000 + 2))
doAssert channel.phase == VoiceTooLong and player.client == nil

# A gift uses only a text cue. A failure closes the session without a retry loop.
channel.resetVoice(VoiceConnecting)
channel.request = GameReaction
channel.cue = "Ivan shared a carrot"
channel.voice = "coral"
player.pump(channel, true, false)
let third = player.client
third.connected()
player.pump(channel, true, false)
doAssert third.testEvents.len == 3 and "Ivan shared a carrot" in third.testEvents[1]
doAssert channel.heard.len == 0
third.receiveEvent("""{"type":"error","error":{"code":"test","message":"server failure"}}""")
player.pump(channel, true, false)
doAssert channel.phase == VoiceFailed and player.client == nil

proc padVoice() =
  let vm = initNiftyVm("examples/nifty_heartleaf/game")
  defer: vm.close()
  defer: player.close()
  let voice = vm.voice
  const y = 1'u64 shl GamepadY.ord
  let
    begin = Gamepad(id: 5, buttons: y, pressed: y)
    hold = Gamepad(id: 5, buttons: y or (1'u64 shl GamepadDown.ord))
    other = Gamepad(id: 0, buttons: y)
    release = Gamepad(id: 5, released: y)
  proc tick(pads: seq[Gamepad], down: set[Button] = {}, pressed: set[Button] = {},
      focused = true, samples = "") =
    let held = voice.voiceKeys(down, pressed, focused, pads)
    vm.step(FrameInput(dtMilli: 16, gamepads: pads, down: down, pressed: pressed))
    player.pump(voice, focused, held, samples)

  tick(@[begin]) # No mic from a menu, on focus loss or on a held button alone.
  tick(@[hold], pressed = {KeyEnter})
  tick(@[hold])
  tick(@[begin], focused = false)
  doAssert voice.phase == VoiceOff and player.client == nil
  tick(@[other, begin], samples = pcm)
  doAssert voice.phase == VoiceRecording and voice.agent == "Yura"
  let startY = vm.scene.hudNumbers[1]
  let live = player.client
  live.receiveEvent("""{"type":"session.created"}""")
  live.receiveEvent("""{"type":"session.updated"}""")
  tick(@[hold], samples = pcm)
  doAssert voice.phase == VoiceRecording and live.testEvents.len == 1
  doAssert vm.scene.hudNumbers[1] > startY
  # Neither a second controller nor V can extend the original gesture.
  tick(@[other, release], {KeyV}, {KeyV})
  doAssert voice.phase == VoiceThinking and live.testEvents.len == 4
  doAssert decode(parseJson(live.testEvents[1])["audio"].getStr) == pcm & pcm
  doAssert "input_audio_buffer.commit" in live.testEvents[2]
  tick(@[begin], samples = pcm)
  let before = live.testEvents.len
  tick(@[other])
  doAssert voice.phase == VoiceOff and live.state == Disconnected
  doAssert player.client == nil and live.testEvents.len == before
  tick(@[other], {KeyV}, {KeyV}, samples = pcm)
  doAssert voice.phase == VoiceRecording
  tick(@[other])
  doAssert voice.phase == VoiceConnecting

padVoice()
echo "Keyboard and Paddy release, disconnection, captions, interruption, gifts and focus loss passed"
