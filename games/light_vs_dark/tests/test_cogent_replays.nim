## What the player's cogent may do with replays: each action's answer, the
## request it leaves for a frame loop, and the events that say when it is
## done. No window and no network.
import std/[json, options, os, strutils, tempfiles]
import ../[content, cogentreplays, replays, replaylibraries, replaystores]
when defined(cogent):
  import crunchy, zippy
  import polyworld/softmaxaccounts

proc sampleReplay(): ReplayData =
  ## A tiny valid tape.
  let recorder = initReplayRecorder(Setup(
    mapSeed: DefaultSeed,
    tickRate: uint16(TickRate),
    gridTiles: uint16(DefaultMapSize),
    decisionTicks: uint16(DecisionTicks),
    maximumTicks: uint32(DecisionTicks * 2),
    mapHash: 0x123456789ABCDEF0'u64,
    contentHash: contentHash(),
    players: @[
      ReplayPlayerSetup(id: 0, startX: 19, startY: 19),
      ReplayPlayerSetup(
        id: 1, startX: DefaultMapSize - 22, startY: DefaultMapSize - 22
      )
    ]
  ))
  for tick in 1 .. DecisionTicks * 2:
    recorder.recordHash(uint64(tick))
  recorder.data

proc act(data: JsonNode): JsonNode =
  result = actOnReplays(data)
  doAssert result != nil, "the action is one of this client's: " & $data

proc kinds(events: seq[JsonNode]): seq[string] =
  for event in events:
    result.add event["kind"].getStr

let showing = Playback(replay: true, name: "Softmax-ereq_1", tick: 100,
  endTick: 2400, tickRate: 24, playing: true, speed: 1, players: 2,
  mapSize: 90)

replayFolder = createTempDir("lvd-cogent-replays-", "")
try:
  # An object that is no replay action is left for someone else to answer.
  doAssert actOnReplays(%*{"kind": "view.show"}) == nil
  doAssert actOnReplays(newJNull()) == nil

  # The library: a good replay, one named for an episode, and one this
  # version of the game cannot play.
  let saved = saveLibraryReplay(sampleReplay(), replayFolder)
  copyFile(saved, replayFolder / "Softmax-ereq_1.replay")
  var old = readFile(saved)
  old[17] = chr(ord(old[17]) xor 0x7F) # The game version in the file header.
  writeFile(replayFolder / "Softmax-ereq_old.replay", old)

  let listed = act(%*{"kind": "replay_library"})
  doAssert listed["ok"].getBool and listed["total"].getInt == 3
  var playable = 0
  for replay in listed["replays"]:
    if replay["name"].getStr == "Softmax-ereq_1":
      doAssert replay["episode"].getStr == "ereq_1"
      doAssert replay["ticks"].getInt == DecisionTicks * 2
    if replay["name"].getStr == "Softmax-ereq_old":
      doAssert not replay["playable"].getBool
      doAssert replay["problem"].getStr.len > 0
    if replay["playable"].getBool:
      inc playable
  doAssert playable == 2

  # On the menu: status says so, and nothing can be driven yet.
  reportPlayback(Playback(menu: true))
  doAssert currentPlayback()["screen"].getStr == "menu"
  for kind in ["replay_control", "replay_camera", "replay_close"]:
    let refused = act(%*{"kind": kind, "playing": false, "zoom": 20})
    doAssert not refused["ok"].getBool and refused["error"].getStr.len > 0

  # Opening: by name or by episode, only what exists and can be played.
  doAssert not act(%*{"kind": "replay_open"})["ok"].getBool
  doAssert not act(%*{"kind": "replay_open", "name": "nope"})["ok"].getBool
  let unplayable = act(%*{"kind": "replay_open", "episode": "ereq_old"})
  doAssert not unplayable["ok"].getBool
  doAssert "cannot play" in unplayable["error"].getStr
  doAssert not replayRequested()
  doAssert act(%*{"kind": "replay_open", "episode": "ereq_1", "tick": 240,
    "paused": true, "tag": "first"})["ok"].getBool
  doAssert replayRequested()
  let asked = takeReplayRequest()
  doAssert not asked.stored and asked.path == replayFolder / "Softmax-ereq_1.replay"
  doAssert asked.name == "Softmax-ereq_1" and not replayRequested()
  # Where to start waits for the match loop.
  let starting = takeReplayCommands()
  doAssert starting.len == 1 and starting[0].seekTick.get == 240
  doAssert not starting[0].playing.get
  doAssert takeReplayEvents().len == 0

  # The match loop shows it: the cogent is told, with the action's tag.
  reportPlayback(showing)
  var events = takeReplayEvents()
  doAssert events.kinds == @["replay_opened"]
  doAssert events[0]["tag"].getStr == "first"
  doAssert events[0]["playback"]["name"].getStr == "Softmax-ereq_1"
  doAssert events[0]["playback"]["end_tick"].getInt == 2400

  # A replay the menu loop cannot open is reported too.
  replayOpenFailed(asked, "The file is gone.")
  events = takeReplayEvents()
  doAssert events.kinds == @["replay_open_failed"]
  doAssert events[0]["error"].getStr == "The file is gone."

  # Playback: every field is checked before a command is queued.
  doAssert not act(%*{"kind": "replay_control"})["ok"].getBool
  doAssert not act(%*{"kind": "replay_control", "speed": 3})["ok"].getBool
  doAssert not act(%*{"kind": "replay_control", "tick": 5,
    "step_ticks": 5})["ok"].getBool
  doAssert takeReplayCommands().len == 0
  doAssert act(%*{"kind": "replay_control", "playing": false, "speed": 16,
    "seconds": 30, "tag": "jump"})["ok"].getBool
  doAssert act(%*{"kind": "replay_control", "step_seconds": -5})["ok"].getBool
  var commands = takeReplayCommands()
  doAssert commands.len == 2 and commands[0].kind == ControlReplay
  doAssert not commands[0].playing.get and commands[0].speed.get == 16
  doAssert commands[0].seekTick.get == 30 * 24 and commands[0].tag == "jump"
  doAssert commands[1].stepTicks == -5 * 24 and commands[1].playing.isNone

  # A seek is done when the loop stops seeking, and the end is told once.
  var state = showing
  state.seeking = true
  reportPlayback(state)
  doAssert takeReplayEvents().len == 0
  state.seeking = false
  state.tick = 720
  reportPlayback(state)
  events = takeReplayEvents()
  doAssert events.kinds == @["replay_seek_finished"]
  doAssert events[0]["playback"]["tick"].getInt == 720
  state.tick = 2400
  state.ended = true
  reportPlayback(state)
  reportPlayback(state)
  doAssert takeReplayEvents().kinds == @["replay_ended"]

  # The camera: a point needs both coordinates, a view a real player.
  doAssert not act(%*{"kind": "replay_camera", "x": 4})["ok"].getBool
  doAssert not act(%*{"kind": "replay_camera", "view": 3})["ok"].getBool
  doAssert not act(%*{"kind": "replay_camera"})["ok"].getBool
  doAssert act(%*{"kind": "replay_camera", "x": 45, "y": 12.5, "zoom": 30,
    "view": 2, "automatic": false})["ok"].getBool
  commands = takeReplayCommands()
  doAssert commands.len == 1 and commands[0].kind == MoveCamera
  doAssert commands[0].x.get == 45.0 and commands[0].y.get == 12.5
  doAssert commands[0].zoom.get == 30.0 and commands[0].view.get == 2
  doAssert not commands[0].automatic.get and commands[0].unit.isNone
  postReplayChange("replay_camera_moved", "look", "No unit 9 is alive now.")
  events = takeReplayEvents()
  doAssert events[0]["tag"].getStr == "look"
  doAssert events[0]["error"].getStr.len > 0

  # Closing, and leaving for the menu, is told with the replay's name.
  doAssert act(%*{"kind": "replay_close", "tag": "bye"})["ok"].getBool
  doAssert takeReplayCommands()[0].kind == CloseReplay
  reportPlayback(Playback(menu: true))
  events = takeReplayEvents()
  doAssert events.kinds == @["replay_closed"]
  doAssert events[0]["tag"].getStr == "bye"
  doAssert events[0]["name"].getStr == "Softmax-ereq_1"
  doAssert events[0]["playback"]["screen"].getStr == "menu"

  # A live match is not interrupted.
  reportPlayback(Playback(live: true))
  let busy = act(%*{"kind": "replay_open", "episode": "ereq_1"})
  doAssert not busy["ok"].getBool and "live match" in busy["error"].getStr
  doAssert not replayRequested()

  # Downloads need the connection's build; any build answers the action.
  when defined(cogent):
    doAssert not act(%*{"kind": "replay_download",
      "episodes": ["ereq_1"]})["ok"].getBool, "not started yet"
    startReplayLibrary("http://127.0.0.1:9")
    doAssert not act(%*{"kind": "replay_download"})["ok"].getBool
    doAssert not act(%*{"kind": "replay_download",
      "episodes": ["../etc"]})["ok"].getBool
    # Already in the library, so nothing is fetched.
    let download = act(%*{"kind": "replay_download", "episodes": ["ereq_1"]})
    doAssert download["ok"].getBool and download["queued"].len == 0
    doAssert download["already_downloaded"][0].getStr == "Softmax-ereq_1"
    # What the platform stored is gzip, zlib or the replay itself.
    let bytes = readFile(saved)
    doAssert unpacked(bytes) == bytes
    doAssert unpacked(compress(bytes, dataFormat = dfGzip)) == bytes
    doAssert unpacked(compress(bytes, dataFormat = dfZlib)) == bytes

    # Uploads go to the cogent's storage on Softmax, by the bytes' SHA-256.
    discard takeReplayEvents()
    startReplayLibrary("")
    doAssert "cogent's id" in act(%*{"kind": "replay_upload",
      "name": "Softmax-ereq_1"})["error"].getStr
    pumpReplays("credential", "ply_1")
    doAssert not act(%*{"kind": "replay_upload"})["ok"].getBool
    doAssert "No replay named" in act(%*{"kind": "replay_upload",
      "names": ["Softmax-ereq_1", "../etc"]})["error"].getStr
    let
      sha = sha256(bytes).toHex()
      route = "/v2/cogents/ply_1/artifacts"
      queued = act(%*{"kind": "replay_upload", "name": "Softmax-ereq_1",
        "tag": "up"})
    doAssert queued["ok"].getBool and queued["queued"].len == 1
    doAssert queued["queued"][0]["sha256"].getStr == sha
    doAssert queued["queued"][0]["fetch"].getStr.endsWith(route & "/" & sha)
    # A small replay goes in the request that names it.
    pumpReplays("credential", "ply_1")
    var sent = replayRequests()
    doAssert sent.len == 1 and sent[0].verb == "POST" and sent[0].route == route
    let declared = parseJson(sent[0].body)
    doAssert declared["kind"].getStr == "replay"
    doAssert declared["size_bytes"].getInt == bytes.len
    doAssert (bytes.len <= 262144) == declared.hasKey("content_base64")
    # A larger one is put to the link Softmax hands back, then finished.
    settleReplay(HttpReply(tag: "declare:" & sha, status: 200, body: $(%*{
      "stored": false, "upload": {"url": "https://storage.example/put",
        "headers": {"x-amz-checksum-sha256": "abc"}}})))
    sent = replayRequests()
    doAssert sent[^1].verb == "PUT" and sent[^1].body == bytes
    doAssert sent[^1].route == "https://storage.example/put"
    doAssert takeReplayEvents().len == 0
    settleReplay(HttpReply(tag: "send:" & sha, status: 200))
    sent = replayRequests()
    doAssert sent[^1].route == route & "/" & sha & "/finish"
    settleReplay(HttpReply(tag: "finish:" & sha, status: 200,
      body: $(%*{"stored": true, "upload": nil})))
    var told = takeReplayEvents()
    doAssert told.len == 2 and told[0]["kind"].getStr == "replay_uploaded"
    doAssert told[0]["ok"].getBool and told[0]["tag"].getStr == "up"
    doAssert told[0]["artifact"]["sha256"].getStr == sha
    doAssert told[1]["kind"].getStr == "replay_uploads_finished"
    doAssert told[1]["uploaded"].getInt == 1 and told[1]["failed"].getInt == 0
    # A refusal is reported, and nothing more is sent. Two replays with
    # the same bytes are sent once and each is answered.
    copyFile(saved, replayFolder / "Copy.replay")
    discard act(%*{"kind": "replay_upload",
      "names": ["Softmax-ereq_1", "Copy"]})
    let before = replayRequests().len
    pumpReplays("credential", "ply_1")
    doAssert replayRequests().len == before + 1
    settleReplay(HttpReply(tag: "declare:" & sha, status: 403))
    told = takeReplayEvents()
    doAssert told.len == 3 and told[1]["name"].getStr == "Copy"
    doAssert not told[0]["ok"].getBool and "storage" in told[0]["error"].getStr
    doAssert told[2]["failed"].getInt == 2
  else:
    doAssert not act(%*{"kind": "replay_download",
      "episodes": ["ereq_1"]})["ok"].getBool
    doAssert not act(%*{"kind": "replay_upload",
      "name": "Softmax-ereq_1"})["ok"].getBool
finally:
  removeDir(replayFolder)
  replayFolder = ""
  reportPlayback(Playback())
  discard takeReplayEvents()

proc testManagedLibrary() =
  let folder = createTempDir("lvd-cogent-store-", "")
  let previousRoot = getEnv("WINDY_FILE_STORE_DIR")
  putEnv("WINDY_FILE_STORE_DIR", folder)
  defer:
    if previousRoot.len > 0:
      putEnv("WINDY_FILE_STORE_DIR", previousRoot)
    else:
      delEnv("WINDY_FILE_STORE_DIR")
    removeDir(folder)

  let replay = sampleReplay()
  let saved = saveStoredReplay(replay)
  let listed = act(%*{"kind": "replay_library"})
  doAssert listed["ok"].getBool and listed["total"].getInt == 1
  let name = listed["replays"][0]["name"].getStr
  doAssert name.len > 0 and not name.endsWith(".replay")
  reportPlayback(Playback(menu: true))
  doAssert act(%*{"kind": "replay_open", "name": name})["ok"].getBool
  let asked = takeReplayRequest()
  doAssert asked.stored and asked.path == saved and asked.name == name
  doAssert loadStoredReplay(asked.path).hashes == replay.hashes

  when defined(cogent):
    startReplayLibrary("")
    pumpReplays("credential", "ply_1")
    let download = %*{"kind": "replay_download", "episodes": ["ereq_store"]}
    let queued = act(download)
    doAssert queued["ok"].getBool and queued["queued"].len == 1
    pumpReplays("credential", "ply_1")
    doAssert replayRequests()[^1].route.endsWith("/ereq_store/artifacts/replay")
    let bytes = encodeReplay(replay)
    settleReplay(HttpReply(tag: "replay:ereq_store", status: 200,
      body: compress(bytes, dataFormat = dfGzip)))
    let events = takeReplayEvents()
    doAssert events.kinds == @["replay_downloaded", "replay_downloads_finished"]
    doAssert events[0]["ok"].getBool
    doAssert events[0]["replay"]["name"].getStr == "Softmax-ereq_store"
    doAssert readStoredReplayBytes("Softmax-ereq_store.replay") == bytes
    let present = act(download)
    doAssert present["queued"].len == 0
    doAssert present["already_downloaded"][0].getStr == "Softmax-ereq_store"
    let upload = act(%*{"kind": "replay_upload", "name": "Softmax-ereq_store"})
    doAssert upload["ok"].getBool and upload["queued"].len == 1
    doAssert upload["queued"][0]["sha256"].getStr == sha256(bytes).toHex()

testManagedLibrary()
