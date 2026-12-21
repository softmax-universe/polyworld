## The desktop session and Voice Lab protocol, without a key or any devices.
import std/[json, os, strutils]
import polyworld/[niftyvoice, niftyduplex]
import ../experiments/voice/realtimes

proc start(player: DuplexPlayer, channel: VoiceChannel): VoiceClient =
  channel.phase = VoiceConnecting
  channel.instructions = "You are Yura, the mushroom forager."
  channel.voice = "coral"
  player.pump(channel, true)
  result = player.client
  doAssert result.state == Connecting
  result.receiveEvent("""{"type":"session.created"}""")
  let session = parseJson(result.testEvents[0])["session"]
  doAssert session["instructions"].getStr == channel.instructions
  doAssert session{"audio", "output", "voice"}.getStr == getEnv("OPENAI_REALTIME_VOICE", "coral")
  let turn = session{"audio", "input", "turn_detection"}
  doAssert turn["type"].getStr == "semantic_vad"
  doAssert turn["interrupt_response"].getBool and turn["create_response"].getBool
  result.receiveEvent("""{"type":"session.updated"}""")
  player.pump(channel, true)
  doAssert channel.phase == VoiceThinking
  doAssert result.testEvents.len == 3

let
  player = newDuplexPlayer(testMode = true)
  channel = VoiceChannel()
  first = player.start(channel)
first.receiveEvent("""{"type":"response.created","response":{"id":"greeting"}}""")
first.receiveEvent("""{"type":"response.output_audio_transcript.delta","item_id":"hat","delta":"That's my mushroom!"}""")
first.receiveEvent("""{"type":"response.output_audio.delta","item_id":"hat","delta":"QUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFB"}""")
player.pump(channel, true)
doAssert channel.caption == "That's my mushroom!"
first.receiveEvent("""{"type":"input_audio_buffer.speech_started","item_id":"ivan"}""")
player.pump(channel, true)
doAssert channel.phase == VoiceHearing and channel.caption.len == 0
doAssert not first.responseActive
doAssert "conversation.item.truncate" in first.testEvents[^1]
first.receiveEvent("""{"type":"input_audio_buffer.speech_stopped","item_id":"ivan"}""")
first.receiveEvent("""{"type":"input_audio_buffer.committed","item_id":"ivan"}""")
first.receiveEvent("""{"type":"conversation.item.input_audio_transcription.completed","item_id":"ivan","transcript":"private question"}""")
player.pump(channel, true)
doAssert channel.phase == VoiceThinking and channel.caption.len == 0
first.receiveEvent("""{"type":"response.created","response":{"id":"picnic"}}""")
first.receiveEvent("""{"type":"response.output_audio_transcript.done","item_id":"reply","transcript":"Let’s picnic!"}""")
channel.cue = "Ivan shared a carrot"
player.pump(channel, true)
doAssert channel.caption == "Let's picnic!" and channel.cue.len > 0
first.receiveEvent("""{"type":"response.done","response":{"id":"picnic"}}""")
player.pump(channel, true)
doAssert channel.cue.len == 0 and "Ivan shared a carrot" in first.testEvents[^2]
player.pump(channel, false)
doAssert first.state == Disconnected and player.client == nil
doAssert channel.phase == VoiceOff and channel.instructions.len == 0
let second = player.start(channel)
doAssert second != first and channel.caption.len == 0
second.receiveEvent("""{"type":"error","error":{"code":"test","message":"server failure"}}""")
player.pump(channel, true)
doAssert channel.phase == VoiceFailed and player.client == nil
doAssert channel.caption.len == 0
let third = player.start(channel)
channel.resetVoice()
player.pump(channel, true)
doAssert third.state == Disconnected and player.client == nil
echo "Nifty voice configuration, barge-in, captions, gifts and shutdown passed"
