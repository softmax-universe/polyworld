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
  var pcm, heard: string
  proc collect(chunk: string) =
    doAssert pcm.len + chunk.len <= 30 * 48000
    pcm.add chunk
  proc observe() =
    doAssert (getMonoTime() - started).inSeconds < 90, "Live test timed out"
    pollEvents()
    sleep(10)
  proc tick(pressed: set[Button] = {}, down: set[Button] = {}, ms = 16) =
    vm.voice.canStart = KeyV in pressed
    vm.step(FrameInput(pressed: pressed, down: down, dtMilli: ms))
    player.pump(vm.voice, true)
  proc pump() =
    observe()
    tick()
    doAssert vm.voice.active, $vm.voice.phase
  proc beginConversation() =
    tick({KeyV})
    player.client.onAudio = collect
    player.client.onTranscript = proc(text: string) = heard.add(" " & text)
    echo "Connecting ", player.client.voice, " on ", player.client.model
  proc finishReply() =
    while pcm.len == 0 or player.client.responseActive: pump()
    doAssert pcm.len >= 4800 and vm.voice.caption.len > 0
    echo player.client.voice, " (", pcm.len div 48, " ms) ", vm.voice.caption
    pcm = ""

  # Synthesize a fixed question on a separate voice to avoid priming Yura.
  let ivan = newVoiceClient()
  ivan.voice = "ash"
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

  tick()
  tick({KeyE})
  beginConversation()
  finishReply()
  var offset = 0
  # Keep the input stream running until semantic VAD closes the turn.
  let speaking = getMonoTime()
  while offset < question.len or "picnic" notin heard.toLowerAscii():
    doAssert (getMonoTime() - speaking).inSeconds < 20, "Heard " & heard
    let packetStart = getMonoTime()
    if offset < question.len:
      let stop = min(offset + 2400, question.len)
      player.client.sendAudio(question[offset..<stop])
      offset = stop
    else:
      player.client.sendAudio(newString(2400))
    while (getMonoTime() - packetStart).inMilliseconds < 50: pump()
  echo "Ivan said ", heard
  finishReply()
  tick({KeyQ})
  doAssert player.client == nil
  for i in 0..<4: tick(down = {KeyA}, ms = 98)
  for i in 0..<7: tick(down = {KeyW}, ms = 98)
  tick({KeyE})
  for i in 0..<2: tick(down = {KeyLeft}, ms = 98)
  tick(down = {KeyUp}, ms = 98)
  tick({KeyE})
  tick(down = {KeyDown}, ms = 100)
  tick({KeyE})
  doAssert vm.scene.hudNumbers[3] == 3
  beginConversation()
  tick({KeyG})
  doAssert "avocado" in vm.voice.cue and vm.scene.hudNumbers[6] == 1
  finishReply()
  tick({KeyQ})
  doAssert player.client == nil
  echo "Live audio, automatic turn detection, voice change and gift passed"

run()
