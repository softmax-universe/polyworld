## Optional live Heartleaf smoke test. Uses the configured OpenAI key and
## synthetic PCM. Neither the microphone nor the speakers are opened.
import std/[monotimes, os, strutils, times]
import windy
import polyworld/[niftyvm, niftyduplex]
import ../experiments/voice/realtimes

proc run() =
  let
    vm = initNiftyVm("examples/nifty_heartleaf/game")
    player = newDuplexPlayer(externalAudio = true)
    started = getMonoTime()
  defer:
    player.close()
    vm.close()
  vm.graphics.viewport = ivec2(1248, 702)
  var pcm: string
  proc collect(chunk: string) =
    doAssert pcm.len + chunk.len <= 30 * 48000
    pcm.add chunk
  proc observe() =
    doAssert (getMonoTime() - started).inSeconds < 90, "Live test timed out"
    pollEvents()
    sleep(10)
  proc tick(down: set[Button] = {}, pressed: set[Button] = {}, ms = 16,
      samples = "") =
    let talkHeld = vm.voice.voiceKeys(down, pressed, true)
    vm.step(FrameInput(pressed: pressed, down: down, dtMilli: ms))
    player.pump(vm.voice, true, talkHeld, samples)
  proc finishReply() =
    let waitStart = getMonoTime()
    while pcm.len == 0 or vm.voice.phase != VoiceReady:
      observe()
      tick()
      doAssert vm.voice.active, $vm.voice.phase
      doAssert (getMonoTime() - waitStart).inSeconds < 35, "Reply timed out"
    doAssert pcm.len >= 4800 and vm.voice.caption.len > 0
    echo player.client.voice, " (", pcm.len div 48, " ms) ", vm.voice.caption
    pcm = ""

  # Synthesize a fixed question on a separate voice to avoid priming Yura.
  let ivan = newVoiceClient()
  ivan.voice = "ash"
  ivan.instructions = "You are Ivan. Read the player line verbatim. Ask the question once, then stop."
  ivan.onAudio = collect
  ivan.connect()
  while ivan.state == Connecting:
    observe()
    ivan.poll()
  doAssert ivan.state == Connected, ivan.failure
  doAssert ivan.speakText("What food should we pack for our picnic?")
  while ivan.responseActive:
    observe()
    ivan.poll()
  ivan.disconnect()
  doAssert pcm.len >= 4800
  let question = newString(12000) & pcm
  pcm = ""

  tick(pressed = {KeyEnter})
  # Press V straight from the map, then release before the connection is
  # ready. All speech must survive that first handshake.
  tick({KeyV}, {KeyV}, samples = question)
  doAssert vm.voice.phase == VoiceRecording and vm.voice.agent == "Yura"
  player.client.onAudio = collect
  tick()
  finishReply()
  while vm.voice.heard.len == 0:
    observe()
    tick()
    doAssert vm.voice.active
  echo "Ivan said ", vm.voice.heard
  doAssert "picnic" in vm.voice.heard.toLowerAscii()
  for i in 0..<4: tick({KeyA}, ms = 98)
  for i in 0..<7: tick({KeyW}, ms = 98)
  tick(pressed = {KeyE})
  for i in 0..<2: tick({KeyLeft}, ms = 98)
  tick({KeyUp}, ms = 98)
  tick(pressed = {KeyE})
  tick({KeyDown}, ms = 100)
  doAssert vm.scene.hudNumbers[4] == 3
  tick(pressed = {KeyG})
  doAssert vm.voice.agent == "Sasha" and vm.scene.hudNumbers[6] == 1
  player.client.onAudio = collect
  finishReply()
  doAssert vm.voice.heard == ""
  echo "Live press-to-talk, transcription, voice change and gift passed"

run()
