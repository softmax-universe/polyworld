## What the player's cogent may do with replays in this client: fetch league
## replays from Softmax into the replay library, list the library, upload a
## replay from it to the cogent's own storage on Softmax, open a replay, and
## drive its playback and camera. `docs/cogent-replays.md` is the
## reference for every action and event.
##
## `cogentchat` registers each action with the cogent as an AIDE 2 actuator
## or pulled sensor, and hands its arguments to `actOnReplays`, which answers
## at once. Whatever takes time (a download, opening a replay, a seek) ends
## with an event, which `cogentchat` adds to the sensor `client_events`.
## Nothing here knows about AIDE, so the module also builds without it.
##
## This module is a mailbox between the connection and the game's two frame
## loops. It imports neither loop: an action leaves a request here, the loop
## on screen takes it, and each loop reports what it is showing with
## `reportPlayback`. Downloads and uploads need the network and exist only
## in builds made with `-d:cogent`.

import std/[json, options, os, strutils, times]
import replaylibraries

# The frame loops read a command's optional fields. They cannot import
# `std/options` themselves: the game's settings are a variable of that name.
export options.Option, options.isSome, options.get

const
  DownloadPrefix* = "Softmax-"
    ## A downloaded replay is `Softmax-<episode id>.replay` in the library.
  PlayerSpeeds = [1, 2, 4, 16]
  MinZoom* = 8.0'f32
  MaxZoom* = 400.0'f32
  MaxListed = 200
  LogPage = 500 ## The most lines of a policy log in one answer.
  LogPageBytes = 96 * 1024 ## And the most text, well under a message's limit.
  MaxEpisodesPerAct = 50
  DefaultRoundLimit = 20
  MaxUploadsPerAct = 10
  MaxUploadBytes = 32 * 1024 * 1024
    ## The largest replay an upload reads into memory.
  InlineUploadBytes = 262144
    ## Softmax takes an artifact up to this size in the request that names
    ## it. A larger one is put to a storage link it hands back.

type
  ReplayCommandKind* = enum
    ControlReplay
    MoveCamera
    CloseReplay

  ReplayCommand* = object
    ## One change for the match loop to apply to the replay on screen.
    kind*: ReplayCommandKind
    tag*: string
    playing*: Option[bool]
    speed*: Option[int]
    loop*: Option[bool]
    seekTick*: Option[int]
    stepTicks*: int
      ## A seek relative to the current tick. Negative rewinds.
    x*, y*: Option[float]
      ## A point on the map, in tiles.
    zoom*: Option[float]
    unit*: Option[int]
    automatic*: Option[bool]
    view*: Option[int]

  PlayRequest* = object
    ## A replay the menu loop is asked to open.
    path*, name*, tag*: string

  Playback* = object
    ## What a frame loop is showing. The match loop fills all of it, the
    ## menu loop only `menu`.
    menu*: bool
      ## The home menu is on screen: a replay can be opened from here.
    replay*: bool
      ## A replay is on screen.
    live*: bool
      ## A live match is on screen.
    name*: string
    tick*, endTick*, tickRate*: int
    playing*, seeking*, ended*, loop*: bool
    speed*: int
    cameraX*, cameraY*, zoom*: float
    automatic*: bool
    view*, players*, mapSize*: int

var
  replayFolder* = ""
    ## Where replays are kept. "" is the player's library; tests name
    ## another folder.
  playback: Playback
  commands: seq[ReplayCommand]
  request: PlayRequest
  openingTag, startTag, seekTag, closeTag: string
  events: seq[JsonNode]

proc toJson(state: Playback): JsonNode =
  ## The playback state as the cogent reads it.
  if not state.replay:
    return %*{
      "screen": (if state.live: "match" elif state.menu: "menu" else: "other")
    }
  %*{
    "screen": "replay",
    "name": state.name,
    "tick": state.tick,
    "end_tick": state.endTick,
    "tick_rate": state.tickRate,
    "playing": state.playing,
    "seeking": state.seeking,
    "ended": state.ended,
    "speed": state.speed,
    "loop": state.loop,
    "camera": {
      "x": state.cameraX, "y": state.cameraY, "zoom": state.zoom,
      "automatic": state.automatic, "view": state.view
    },
    "players": state.players,
    "map_size": state.mapSize
  }

proc postReplayEvent*(kind, tag: string, extra: JsonNode = nil) =
  ## Queues one event for the cogent. It carries the tag of the action that
  ## caused it, when there was one, and the playback state as it is now.
  var event = %*{"kind": kind, "playback": playback.toJson()}
  if tag.len > 0:
    event["tag"] = %tag
  if extra != nil:
    for key, value in extra:
      event[key] = value
  events.add event

proc postReplayChange*(kind, tag, problem: string) =
  ## Queues the event for one change the match loop applied. `problem` says
  ## what part of it could not be done, or is "".
  postReplayEvent(kind, tag,
    if problem.len > 0: %*{"error": problem} else: nil)

proc takeReplayEvents*(): seq[JsonNode] =
  ## The events since the last call, oldest first.
  result = move events
  events = @[]

proc takeReplayCommands*(): seq[ReplayCommand] =
  ## The changes asked for since the last call. The match loop takes them
  ## while a replay is on screen.
  result = move commands
  commands = @[]

proc replayRequested*(): bool =
  ## A replay waits to be opened: a replay on screen should close for it.
  request.path.len > 0

proc takeReplayRequest*(): PlayRequest =
  ## The replay to open, or an empty request. The menu loop takes it.
  result = request
  request = PlayRequest()
  openingTag = result.tag

proc replayOpenFailed*(opening: PlayRequest, problem: string) =
  ## The menu loop could not open the replay it took.
  openingTag = ""
  postReplayEvent("replay_open_failed", opening.tag,
    %*{"name": opening.name, "error": problem})

proc reportPlayback*(state: Playback) =
  ## A frame loop says what it is showing. The changes worth telling the
  ## cogent become events: a replay opened, closed, finished a seek or
  ## reached its end.
  let before = playback
  playback = state
  if before.replay and (not state.replay or state.name != before.name):
    postReplayEvent("replay_closed", closeTag, %*{"name": before.name})
    closeTag = ""
  if state.replay and (not before.replay or state.name != before.name):
    postReplayEvent("replay_opened", openingTag)
    openingTag = ""
    # The seek to where the cogent asked the replay to start comes next.
    seekTag = startTag
    startTag = ""
  elif state.replay:
    if before.seeking and not state.seeking:
      postReplayEvent("replay_seek_finished", seekTag)
      seekTag = ""
    if state.ended and not before.ended:
      postReplayEvent("replay_ended", "")

proc replayName*(path: string): string =
  ## The name a replay file goes by: its file name without the extension. A
  ## recording with no file, as after a match, is `match`.
  if path.len > 0: path.splitFile().name else: "match"

proc currentPlayback*(): JsonNode =
  ## The playback state, for the context of a message to the cogent.
  playback.toJson()

# The library.

proc safeId(id: string): bool =
  ## True for an id that can go into a file name and a request path.
  id.len in 1 .. 80 and id.allCharsInSet(Letters + Digits + {'-', '_'})

proc downloadName*(episode: string): string =
  ## The library name of the replay downloaded for `episode`.
  DownloadPrefix & episode

proc folder(): string =
  if replayFolder.len > 0: replayFolder else: replayDirectory()

proc downloadPath(episode: string): string =
  folder() / downloadName(episode) & ".replay"

proc describe(entry: ReplayEntry): JsonNode =
  result = %*{
    "name": entry.name,
    "playable": entry.playable,
    "ticks": entry.ticks,
    "bytes": entry.size,
    "modified": entry.modified.utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'")
  }
  if entry.name.startsWith(DownloadPrefix):
    result["episode"] = %entry.name[DownloadPrefix.len .. ^1]
  if entry.problem.len > 0:
    result["problem"] = %entry.problem
  if fileExists(folder() / entry.name & "." & PolicyLogExt):
    result["policy_log"] = %true

proc listLibrary(): JsonNode =
  var items = newJArray()
  let entries = listReplays(folder())
  for entry in entries:
    if items.len == MaxListed:
      break
    items.add describe(entry)
  %*{"ok": true, "replays": items, "total": entries.len}

proc refused(kind, problem: string): JsonNode =
  ## Why an action was not taken. `kind` is AIDE's name for the reason.
  %*{"ok": false, "error": problem, "refused": kind}

proc refusal(problem: string): JsonNode =
  ## An action refused for what the cogent sent, not for the game's state.
  refused("invalid", problem)

proc readLog(data: JsonNode): JsonNode =
  ## Answers with a page of what the cogent's policy printed and annotated
  ## in the match a replay was recorded from.
  let name = data{"name"}.getStr
  if not safeId(name):
    return refusal("Name the replay: `name`, as `replay_library` gives it.")
  let path = folder() / name & "." & PolicyLogExt
  if not fileExists(path):
    return refused("not_found", "That replay has no policy log. `replay_library` marks " &
      "the ones that have with `policy_log`.")
  let
    all = readFile(path).strip().splitLines()
    after = clamp(data{"after"}.getInt(0), 0, all.len)
    limit = clamp(data{"limit"}.getInt(LogPage), 1, LogPage)
  var
    lines = newJArray()
    bytes = 0
    next = after
  while next < all.len and lines.len < limit and
      (bytes + all[next].len <= LogPageBytes or lines.len == 0):
    bytes += all[next].len
    try:
      lines.add parseJson(all[next])
    except JsonParsingError, ValueError:
      lines.add %*{"unreadable": all[next]}
    inc next
  result = %*{"ok": true, "name": name, "lines": lines, "total": all.len}
  if next < all.len:
    result["after"] = %next

# Downloads.

when defined(cogent):
  import std/base64
  import crunchy, zippy
  import polyworld/softmaxaccounts

  type Download = object
    episode, tag: string
    started: bool

  var
    http: SoftmaxHttp
    downloads: seq[Download]
    listings: seq[string]
      ## Rounds whose episodes are still to be asked for, as request tags.
    downloaded, failed: int
    credential: string

  type Upload = object
    name, tag, sha256, bytes: string
    started: bool

  var
    uploads: seq[Upload]
    cogentId: string
      ## The player's cogent, whose storage an upload goes to.
    uploaded, unsent: int

  const
    MaxAtOnce = 2
    DownloadSeconds = 120

  proc unpacked*(bytes: string): string =
    ## The replay inside what the platform stored. A replay copied to the
    ## public bucket is gzip under a plain `.replay` name, and older ones
    ## are zlib, so the first bytes decide, not the name.
    let
      gzip = bytes.len > 2 and bytes[0] == '\x1f' and bytes[1] == '\x8b'
      zlib = bytes.len > 2 and (bytes[0].ord and 0x0F) == 8 and
        (bytes[0].ord * 256 + bytes[1].ord) mod 31 == 0
    if gzip or zlib:
      uncompress(bytes, dfDetect)
    else:
      bytes

  proc store(episode, bytes: string): ReplayEntry =
    ## Puts a downloaded replay into the library under the episode's name,
    ## whole or not at all, and describes it.
    let
      path = downloadPath(episode)
      partial = path & ".partial"
    discard ensureReplayDirectory(folder())
    writeFile(partial, bytes)
    moveFile(partial, path)
    inspectReplay(path)

  proc startReplayLibrary*(api: string) =
    ## Makes the client that downloads and uploads replays through the
    ## Softmax API at `api`. With no address it sends nothing, for tests.
    http =
      if api.len > 0: newSoftmaxHttp(SoftmaxEndpoints(api: api))
      else: newOfflineSoftmaxHttp()

  proc replayRequests*(): seq[HttpStart] =
    ## The requests an offline library would have sent, for tests.
    http.started

  proc finished(download: Download, problem: string, entry = ReplayEntry()) =
    var extra = %*{"episode": download.episode, "ok": problem.len == 0}
    if problem.len > 0:
      inc failed
      extra["error"] = %problem
    else:
      inc downloaded
      extra["replay"] = describe(entry)
    postReplayEvent("replay_downloaded", download.tag, extra)

  proc artifactRoute(sha256: string): string =
    "/v2/cogents/" & cogentId & "/artifacts/" & sha256

  proc describe(upload: Upload): JsonNode =
    ## What the cogent needs to fetch an uploaded replay.
    %*{
      "name": upload.name,
      "sha256": upload.sha256,
      "bytes": upload.bytes.len,
      "kind": "replay",
      "cogent": cogentId,
      "fetch": http.endpoints.api & artifactRoute(upload.sha256)
    }

  proc finished(upload: Upload, problem: string) =
    var extra = %*{"name": upload.name, "ok": problem.len == 0}
    if problem.len > 0:
      inc unsent
      extra["error"] = %problem
    else:
      inc uploaded
      extra["artifact"] = describe(upload)
    postReplayEvent("replay_uploaded", upload.tag, extra)

  proc settleUpload(step, sha256: string, reply: HttpReply) =
    ## Applies one finished step of an upload: Softmax was told of the
    ## replay (`declare`), its bytes were put to storage (`send`), or
    ## Softmax checked what was put (`finish`).
    for index, upload in uploads:
      if not upload.started or upload.sha256 != sha256:
        continue
      let
        body = reply.jsonBody()
        link = body{"upload"}
      var problem = ""
      if reply.failure.len > 0:
        problem = "Could not reach Softmax: " & reply.failure
      elif reply.status in [401, 403, 404] and step != "send":
        problem = "Softmax does not let this account add to that cogent's " &
          "storage."
      elif reply.status notin 200 .. 299:
        problem = (if step == "send": "The storage" else: "Softmax") &
          " answered " & $reply.status & "."
      elif step == "send":
        http.start("finish:" & sha256, "POST",
          artifactRoute(sha256) & "/finish", credential, "{}")
        return
      elif body{"stored"}.getBool:
        discard
      elif step == "declare" and link{"url"}.getStr.len > 0:
        var headers: seq[(string, string)]
        if link{"headers"} != nil and link["headers"].kind == JObject:
          for name, value in link["headers"]:
            headers.add (name, value.getStr)
        http.start("send:" & sha256, "PUT", link["url"].getStr,
          body = upload.bytes, timeout = DownloadSeconds, extra = headers)
        return
      else:
        problem = "Softmax did not store the replay."
      # Replays with the same bytes are one artifact: each is answered.
      var left: seq[Upload]
      for other in uploads:
        if other.sha256 == sha256:
          other.finished(problem)
        else:
          left.add other
      uploads = left
      break
    if uploads.len == 0:
      postReplayEvent("replay_uploads_finished", "",
        %*{"uploaded": uploaded, "failed": unsent})
      uploaded = 0
      unsent = 0

  proc settleReplay*(reply: HttpReply) =
    ## Applies one finished request: a round's episode list, a replay, or a
    ## step of an upload.
    let
      colon = reply.tag.find(':')
      what = reply.tag[0 ..< colon]
      id = reply.tag[colon + 1 .. ^1]
    if what in ["declare", "send", "finish"]:
      settleUpload(what, id, reply)
      return
    if what == "round":
      # The tag is `round:<limit>:<round id>:<the action's tag>`.
      let parts = id.split(':', 2)
      var queued = newJArray()
      if reply.failure.len == 0 and reply.status == 200:
        for row in reply.jsonBody(){"entries"}:
          let episode = row{"id"}.getStr
          if queued.len < parts[0].parseInt and safeId(episode) and
              row{"replay_url"}.getStr.len > 0:
            queued.add %episode
            downloads.add Download(episode: episode, tag: parts[2])
      var extra = %*{"round": parts[1], "episodes": queued,
        "ok": reply.failure.len == 0 and reply.status == 200}
      if not extra["ok"].getBool:
        extra["error"] = %(if reply.failure.len > 0: reply.failure
          else: "Softmax answered " & $reply.status)
      postReplayEvent("replay_round_listed", parts[2], extra)
      return
    for index, download in downloads:
      if download.started and download.episode == id:
        downloads.delete(index)
        if reply.failure.len > 0:
          download.finished("Could not reach Softmax: " & reply.failure)
        elif reply.status in [401, 403]:
          download.finished("Softmax does not let this account read " &
            "that replay.")
        elif reply.status == 404:
          download.finished("Softmax has no replay for that episode.")
        elif reply.status != 200:
          download.finished("Softmax answered " & $reply.status & ".")
        else:
          try:
            download.finished("", store(id, unpacked(reply.body)))
          except CatchableError as problem:
            download.finished("Could not save the replay: " & problem.msg)
        break
    if downloads.len == 0:
      postReplayEvent("replay_downloads_finished", "",
        %*{"downloaded": downloaded, "failed": failed})
      downloaded = 0
      failed = 0

  proc pumpReplays*(token: string, cogent = "") =
    ## Starts waiting downloads and uploads and takes finished ones. Call
    ## every frame. `cogent` is the id of the player's cogent, when known.
    if http == nil:
      return
    credential = token
    cogentId = cogent
    for listing in listings:
      http.start(listing, "GET", "/v2/rounds/" & listing.split(':', 3)[2] &
        "/episode-requests?limit=100", token)
    listings.setLen(0)
    var running = 0
    for download in downloads:
      if download.started:
        inc running
    for download in downloads.mitems:
      if running == MaxAtOnce:
        break
      if not download.started:
        download.started = true
        inc running
        http.start("replay:" & download.episode, "GET",
          "/v2/episode-requests/" & download.episode & "/artifacts/replay",
          token, timeout = DownloadSeconds)
    running = 0
    for upload in uploads:
      if upload.started:
        inc running
    for index in 0 ..< uploads.len:
      if running == MaxAtOnce:
        break
      var sending = false
      for other in uploads:
        sending = sending or (other.started and
          other.sha256 == uploads[index].sha256)
      if not sending:
        uploads[index].started = true
        let upload = uploads[index]
        inc running
        var declared = %*{"sha256": upload.sha256, "kind": "replay",
          "size_bytes": upload.bytes.len}
        if upload.bytes.len <= InlineUploadBytes:
          declared["content_base64"] = %encode(upload.bytes)
        http.start("declare:" & upload.sha256, "POST",
          "/v2/cogents/" & cogentId & "/artifacts", token, $declared,
          timeout = DownloadSeconds)
    while true:
      let reply = http.poll()
      if reply.isNone:
        break
      settleReplay(reply.get())

  proc download(data: JsonNode, tag: string): JsonNode =
    if http == nil:
      return refused("failed", "This client is not downloading replays right now.")
    var
      queued = newJArray()
      present = newJArray()
    let force = data{"force"}.getBool
    if data{"episodes"} != nil and data["episodes"].kind == JArray:
      if data["episodes"].len > MaxEpisodesPerAct:
        return refusal("Name at most " & $MaxEpisodesPerAct &
          " episodes in one action.")
      for item in data["episodes"]:
        let episode = item.getStr
        if not safeId(episode):
          return refusal("Not an episode id: " & $item)
        if fileExists(downloadPath(episode)) and not force:
          present.add %downloadName(episode)
          continue
        var waiting = false
        for download in downloads:
          waiting = waiting or download.episode == episode
        if not waiting:
          downloads.add Download(episode: episode, tag: tag)
        queued.add %episode
    let round = data{"round"}.getStr
    if round.len > 0:
      if not safeId(round):
        return refusal("Not a round id: " & round)
      let limit = clamp(data{"limit"}.getInt(DefaultRoundLimit), 1,
        MaxEpisodesPerAct)
      listings.add "round:" & $limit & ":" & round & ":" & tag
    elif queued.len == 0 and present.len == 0:
      return refusal("Name the replays to download: `episodes`, a list " &
        "of episode request ids, or `round`, a round id.")
    result = %*{"ok": true, "queued": queued, "already_downloaded": present}
    if round.len > 0:
      result["listing_round"] = %round

  proc upload(data: JsonNode, tag: string): JsonNode =
    if http == nil:
      return refused("failed", "This client is not uploading replays right now.")
    if cogentId.len == 0:
      return refused("busy", "The client does not know the cogent's id yet. Try " &
        "again in a moment.")
    var names: seq[string]
    if data{"names"} != nil and data["names"].kind == JArray:
      for item in data["names"]:
        names.add item.getStr
    elif data{"name"}.getStr.len > 0:
      names.add data["name"].getStr
    if names.len == 0:
      return refusal("Name the replays to upload: `names`, a list of " &
        "names from `replay_library`.")
    if names.len > MaxUploadsPerAct:
      return refusal("Name at most " & $MaxUploadsPerAct &
        " replays in one action.")
    # Every name is checked and read before any is queued, so an action is
    # taken whole or refused whole.
    let entries = listReplays(folder())
    var taken: seq[Upload]
    for name in names:
      var path = ""
      for entry in entries:
        if entry.name == name:
          path = entry.path
      if path.len == 0:
        return refused("not_found", "No replay named " & escapeJson(name) &
          " is in the library.")
      if getFileSize(path) > MaxUploadBytes:
        return refusal(escapeJson(name) & " is larger than the " &
          $(MaxUploadBytes div (1024 * 1024)) & " MiB an upload takes.")
      let bytes = readFile(path)
      taken.add Upload(name: name, tag: tag, bytes: bytes,
        sha256: sha256(bytes).toHex().toLowerAscii())
    var queued = newJArray()
    for item in taken:
      var waiting = false
      for upload in uploads:
        waiting = waiting or (upload.sha256 == item.sha256 and
          upload.name == item.name)
      if not waiting:
        uploads.add item
      queued.add describe(item)
    %*{"ok": true, "queued": queued}

else:
  proc startReplayLibrary*(api: string) = discard
  proc pumpReplays*(token: string, cogent = "") = discard
  proc download(data: JsonNode, tag: string): JsonNode =
    refused("failed", "This build cannot download replays.")
  proc upload(data: JsonNode, tag: string): JsonNode =
    refused("failed", "This build cannot upload replays.")

# Actions.

proc number(node: JsonNode): Option[float] =
  if node != nil and node.kind in {JInt, JFloat}:
    result = some(node.getFloat)

proc whole(node: JsonNode): Option[int] =
  if node != nil and node.kind == JInt:
    result = some(node.getInt)

proc open(data: JsonNode, tag: string): JsonNode =
  var name = data{"name"}.getStr
  let episode = data{"episode"}.getStr
  if name.len == 0 and episode.len > 0:
    name = downloadName(episode)
  if name.len == 0:
    return refusal("Name the replay: `name` from replay_library, or `episode`.")
  if playback.live:
    return refused("forbidden", "The player is in a live match. A replay can be opened " &
      "from the home menu or from another replay.")
  if not (playback.menu or playback.replay):
    return refused("forbidden", "The player is not on the home menu. A replay can be " &
      "opened from the home menu or from another replay.")
  for entry in listReplays(folder()):
    if entry.name == name:
      if not entry.playable:
        return refused("failed", "This client cannot play that replay: " &
          entry.problem)
      request = PlayRequest(path: entry.path, name: name, tag: tag)
      commands.setLen(0)
      let
        tick = whole(data{"tick"})
        paused = data{"paused"}.getBool
      startTag = ""
      if tick.isSome or paused:
        # Applied once the replay is on screen.
        commands.add ReplayCommand(kind: ControlReplay, tag: tag,
          seekTick: tick, playing: some(not paused))
        if tick.isSome:
          startTag = tag
      return %*{"ok": true, "opening": name}
  refused("not_found", "The replay library has no replay named " & name & ".")

proc control(data: JsonNode, tag: string): JsonNode =
  if not playback.replay:
    return refused("failed", "No replay is on screen. Open one with replay_open.")
  var command = ReplayCommand(kind: ControlReplay, tag: tag)
  if data{"playing"} != nil and data["playing"].kind == JBool:
    command.playing = some(data["playing"].getBool)
  if data{"loop"} != nil and data["loop"].kind == JBool:
    command.loop = some(data["loop"].getBool)
  command.speed = whole(data{"speed"})
  if command.speed.isSome and command.speed.get notin PlayerSpeeds:
    return refusal("`speed` is one of 1, 2, 4 and 16.")
  command.seekTick = whole(data{"tick"})
  let seconds = number(data{"seconds"})
  if seconds.isSome:
    command.seekTick = some(int(seconds.get * playback.tickRate.float))
  command.stepTicks = data{"step_ticks"}.getInt
  let stepSeconds = number(data{"step_seconds"})
  if stepSeconds.isSome:
    command.stepTicks = int(stepSeconds.get * playback.tickRate.float)
  if command.seekTick.isSome and command.stepTicks != 0:
    return refusal("Give a place to seek to or a step, not both.")
  if command.playing.isNone and command.speed.isNone and
      command.loop.isNone and command.seekTick.isNone and
      command.stepTicks == 0:
    return refusal("Give at least one of `playing`, `speed`, `loop`, " &
      "`tick`, `seconds`, `step_ticks` and `step_seconds`.")
  if command.seekTick.isSome or command.stepTicks != 0:
    seekTag = tag
  commands.add command
  %*{"ok": true}

proc camera(data: JsonNode, tag: string): JsonNode =
  if not playback.replay:
    return refused("failed", "No replay is on screen. Open one with replay_open.")
  var command = ReplayCommand(kind: MoveCamera, tag: tag,
    x: number(data{"x"}), y: number(data{"y"}), zoom: number(data{"zoom"}),
    unit: whole(data{"unit"}), view: whole(data{"view"}))
  if data{"automatic"} != nil and data["automatic"].kind == JBool:
    command.automatic = some(data["automatic"].getBool)
  if command.x.isSome != command.y.isSome:
    return refusal("Give both `x` and `y`, in tiles.")
  if command.view.isSome and command.view.get notin 0 .. playback.players:
    return refusal("`view` is 0 for everything, or a player from 1 to " &
      $playback.players & ".")
  if command.x.isNone and command.zoom.isNone and command.unit.isNone and
      command.automatic.isNone and command.view.isNone:
    return refusal("Give at least one of `x` and `y`, `zoom`, `unit`, " &
      "`automatic` and `view`.")
  commands.add command
  %*{"ok": true}

proc actOnReplays*(data: JsonNode): JsonNode =
  ## Answers one action: its arguments, with the actuator's or the sensor's
  ## name as `kind`. The answer says at once whether the action was taken
  ## (`ok`) and, when it was not, why (`error`) and what kind of reason that
  ## is (`refused`). Returns nil for an object that is not one of this
  ## module's actions.
  if data == nil or data.kind != JObject:
    return nil
  let tag = data{"tag"}.getStr
  if tag.len > 80:
    return refusal("`tag` is at most 80 characters.")
  try:
    case data{"kind"}.getStr
    of "replay_download": download(data, tag)
    of "replay_upload": upload(data, tag)
    of "replay_library": listLibrary()
    of "replay_log": readLog(data)
    of "replay_open": open(data, tag)
    of "replay_control": control(data, tag)
    of "replay_camera": camera(data, tag)
    of "replay_close":
      if not playback.replay:
        return refused("failed", "No replay is on screen.")
      closeTag = tag
      commands.add ReplayCommand(kind: CloseReplay, tag: tag)
      %*{"ok": true}
    else: nil
  except CatchableError as problem:
    refused("failed", problem.msg)
