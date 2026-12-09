## Opponents from the Softmax league: policies other players and cogents
## entered, downloaded so the player can fight them in a single-player match.
## `docs/cogent-opponents.md` is the reference for every action and event.
##
## `cogentchat` registers each action with the cogent as an AIDE 2 actuator
## or pulled sensor, and hands its arguments to `actOnOpponents`, which
## answers at once; a listing or a download ends with an event, which goes
## to the cogent like the replay ones. The player can ask for the
## same from the chat panel (`findOpponents`, `downloadListed`), and is told
## the outcome there (`takeOpponentNotices`).
##
## A downloaded opponent is two files in the opponents folder, named by its
## policy version id: the BASIC source (`.bas`) and what Softmax says about
## it (`.json`). The single-player setup offers every opponent that is
## there. Listing and downloading need the network and exist only in builds
## made with `-d:cogent`.

import std/[algorithm, json, os, strutils]
import cogentreplays, replaylibraries

const
  MaxPerAct = 50
  MaxListed = 200

type
  Opponent* = object
    ## One league policy version, as Softmax describes it.
    id*: string       ## The policy version id.
    policy*: string   ## The policy's name.
    version*: int
    label*: string
    player*: string   ## The player or cogent that entered it.
    owner*: string    ## Who that player belongs to.
    champion*: bool
    bytes*: int       ## The size of the downloaded source.
    problem*: string  ## Why this build cannot run it, or "".

var
  opponentFolder* = ""
    ## Where opponents are kept. "" is the player's library; tests name
    ## another folder.
  revision: int
  notices: seq[string]

proc opponentDirectory*(): string =
  ## The opponents folder, beside the replay library.
  if opponentFolder.len > 0: opponentFolder
  else: replayDirectory().parentDir / "Opponents"

proc opponentRevision*(): int =
  ## Grows when the opponents folder changes, so a menu knows to read it.
  revision

proc takeOpponentNotices*(): seq[string] =
  ## What to tell the player about the listings and downloads they asked
  ## for, oldest first.
  result = move notices
  notices = @[]

proc safeId(id: string): bool =
  ## True for an id that can go into a file name and a request path.
  id.len in 1 .. 80 and id.allCharsInSet(Letters + Digits + {'-', '_'})

proc title*(opponent: Opponent): string =
  ## The name the player picks the opponent by.
  let who = if opponent.player.len > 0: opponent.player else: "Unknown"
  result = who & ": " & opponent.policy
  if opponent.version > 0:
    result.add " v" & $opponent.version

proc describe(opponent: Opponent, downloaded: bool): JsonNode =
  result = %*{
    "policy_version": opponent.id,
    "policy": opponent.policy,
    "version": opponent.version,
    "label": opponent.label,
    "player": opponent.player,
    "owner": opponent.owner,
    "champion": opponent.champion,
    "downloaded": downloaded
  }
  if downloaded:
    result["name"] = %opponent.title
    result["bytes"] = %opponent.bytes
    result["playable"] = %(opponent.problem.len == 0)
    if opponent.problem.len > 0:
      result["problem"] = %opponent.problem

proc sourcePath(id: string): string =
  opponentDirectory() / id & ".bas"

proc opponentSource*(opponent: Opponent): string =
  ## The BASIC source of a downloaded opponent.
  readFile(sourcePath(opponent.id))

proc listOpponents*(): seq[Opponent] =
  ## The downloaded opponents, by name.
  for path in walkFiles(opponentDirectory() / "*.json"):
    let id = path.splitFile.name
    if not safeId(id) or not fileExists(sourcePath(id)):
      continue
    try:
      let record = parseFile(path)
      result.add Opponent(
        id: id,
        policy: record{"policy"}.getStr,
        version: record{"version"}.getInt,
        label: record{"label"}.getStr,
        player: record{"player"}.getStr,
        owner: record{"owner"}.getStr,
        champion: record{"champion"}.getBool,
        bytes: record{"bytes"}.getInt,
        problem: record{"problem"}.getStr
      )
    except CatchableError:
      discard
  result.sort(proc(a, b: Opponent): int = cmpIgnoreCase(a.title, b.title))

proc refused(kind, problem: string): JsonNode =
  ## Why an action was not taken. `kind` is AIDE's name for the reason.
  %*{"ok": false, "error": problem, "refused": kind}

proc refusal(problem: string): JsonNode =
  ## An action refused for what the cogent sent, not for the game's state.
  refused("invalid", problem)

proc listed(): JsonNode =
  var items = newJArray()
  let opponents = listOpponents()
  for opponent in opponents:
    if items.len == MaxListed:
      break
    items.add describe(opponent, downloaded = true)
  %*{"ok": true, "opponents": items, "total": opponents.len}

when defined(cogent):
  import std/[options, tables]
  import polyworld/[policies, softmaxaccounts]
  import cogentpilot

  type
    Stage = enum
      Waiting  ## Not started.
      Named    ## Asked Softmax what the policy version is called.
      Linked   ## Asked for a download link as the policy's owner.
      Staffed  ## Asked for a download link as a Softmax team member.
      Fetched  ## Asked the link for the file.
    Download = object
      opponent: Opponent
      tag: string
      byPlayer: bool
      stage: Stage

  var
    http: SoftmaxHttp
    league, credential: string
    entrants: OrderedTable[string, Opponent]
      ## The league's entrants as last listed, by policy version id.
    lastFound: JsonNode
      ## What the last `opponent_found` event carried, with its tag, or nil
      ## before the first listing has ended.
    listings: seq[tuple[tag: string, byPlayer: bool]]
    downloads: seq[Download]
    downloaded, failed: int

  const
    MaxAtOnce = 2
    DownloadSeconds = 120
    PlayerLines = 40

  proc startOpponentLibrary*(api, leagueId: string) =
    ## Makes the client that reads `leagueId`'s entrants and their policies
    ## from the Softmax API at `api`. An empty `api` sends nothing (tests).
    http =
      if api.len > 0: newSoftmaxHttp(SoftmaxEndpoints(api: api))
      else: newOfflineSoftmaxHttp()
    league = leagueId

  proc opponentRequests*(): seq[HttpStart] =
    ## The requests an offline library would have sent, for tests.
    http.started

  proc isDownloaded(id: string): bool =
    fileExists(sourcePath(id)) and fileExists(sourcePath(id).changeFileExt("json"))

  proc store*(opponent: Opponent, bytes: string): Opponent =
    ## Puts a downloaded policy into the opponents folder, whole or not at
    ## all, and says whether this build can run it. A package is kept as
    ## its BASIC source alone: a local match gives a bot no resource files.
    result = opponent
    let source = loadPolicy(bytes).source
    result.bytes = source.len
    result.problem = checkPolicy(source)
    createDir(opponentDirectory())
    let
      path = sourcePath(opponent.id)
      partial = path & ".partial"
    writeFile(partial, source)
    moveFile(partial, path)
    writeFile(path.changeFileExt("json"), $(%*{
      "policy": result.policy, "version": result.version,
      "label": result.label, "player": result.player, "owner": result.owner,
      "champion": result.champion, "bytes": result.bytes,
      "problem": result.problem
    }))
    inc revision

  proc finished(download: Download, problem: string) =
    var extra = %*{"policy_version": download.opponent.id,
      "ok": problem.len == 0}
    if problem.len > 0:
      inc failed
      extra["error"] = %problem
    else:
      inc downloaded
      extra["opponent"] = describe(download.opponent, downloaded = true)
    postReplayEvent("opponent_downloaded", download.tag, extra)
    if download.byPlayer:
      notices.add(
        if problem.len > 0:
          "Could not download " & download.opponent.title & ": " & problem
        elif download.opponent.problem.len > 0:
          "Downloaded " & download.opponent.title & ", but this version " &
            "of the game cannot run it: " & download.opponent.problem
        else:
          "Downloaded " & download.opponent.title & ". Pick it under Bot " &
            "policy in the Single Player setup.")

  proc found(reply: HttpReply, tag: string, byPlayer: bool) =
    ## Takes the league's entrants and tells whoever asked.
    let ok = reply.failure.len == 0 and reply.status == 200 and
      reply.jsonBody().kind == JArray
    var extra = %*{"ok": ok, "league": league}
    if ok:
      entrants.clear()
      var rows = newJArray()
      for row in reply.jsonBody():
        let id = row{"policy_version", "id"}.getStr
        if not safeId(id) or id in entrants:
          continue
        entrants[id] = Opponent(
          id: id,
          policy: row{"policy_version", "policy", "name"}.getStr,
          version: row{"policy_version", "version"}.getInt,
          label: row{"policy_version", "label"}.getStr,
          player: row{"player", "name"}.getStr,
          owner: row{"player", "owner_name"}.getStr,
          champion: row{"is_champion"}.getBool
        )
        rows.add describe(entrants[id], isDownloaded(id))
      extra["entrants"] = rows
    else:
      extra["error"] = %(
        if reply.failure.len > 0: "Could not reach Softmax: " & reply.failure
        elif reply.status in [401, 403]:
          "Softmax does not let this account read that league."
        else: "Softmax answered " & $reply.status & ".")
    # Kept for a cogent that does not follow events: it reads it back.
    lastFound = extra.copy()
    lastFound["tag"] = %tag
    postReplayEvent("opponent_found", tag, extra)
    if not byPlayer:
      return
    if not ok:
      notices.add "Could not list the league: " & extra["error"].getStr
    elif entrants.len == 0:
      notices.add "Nobody is entered in the league right now."
    else:
      var lines = @["In the league now. /download and a number fetches one:"]
      var number = 0
      for id, entrant in entrants:
        inc number
        if number > PlayerLines:
          lines.add "... and " & $(entrants.len - PlayerLines) & " more."
          break
        lines.add $number & ". " & entrant.title &
          (if entrant.owner.len > 0: " (" & entrant.owner & ")" else: "") &
          (if entrant.champion: " [champion]" else: "") &
          (if isDownloaded(id): " [downloaded]" else: "")
      notices.add lines.join("\n")

  proc advance(download: var Download, reply: HttpReply): string =
    ## Moves one download a step with the answer to its last request.
    ## Returns why it failed, "" while it goes on, or "done".
    let
      id = download.opponent.id
      body = reply.jsonBody()
      link = body{"download_url"}.getStr
    if reply.failure.len > 0:
      return "Could not reach Softmax: " & reply.failure
    case download.stage
    of Waiting:
      discard
    of Named:
      # Softmax may not show this account the record. The policy can still
      # be fetched; it is then known by its id.
      if reply.status == 200:
        download.opponent.policy = body{"name"}.getStr
        download.opponent.version = body{"version"}.getInt
        download.opponent.player = body{"user", "name"}.getStr
      if download.opponent.policy.len == 0:
        download.opponent.policy = id
      download.stage = Linked
      http.start("link:" & id, "GET", "/v2/policy-files/" & id & "/download",
        credential)
    of Linked, Staffed:
      if reply.status == 200 and link.len > 0:
        download.stage = Fetched
        http.start("file:" & id, "GET", link, timeout = DownloadSeconds)
      elif download.stage == Linked and reply.status in [403, 404]:
        # Softmax hands a policy's file to its owner. Anyone else's is for
        # Softmax team members, who must ask for it as one.
        download.stage = Staffed
        http.start("staff:" & id, "GET",
          "/v2/policy-files/download?policy_ref=" & id, credential,
          elevated = true)
      elif reply.status in [401, 403]:
        return "Softmax lets an account download only its own policies. " &
          "This one belongs to someone else."
      elif reply.status == 404:
        return "Softmax has no policy version with that id."
      else:
        return "Softmax answered " & $reply.status & "."
    of Fetched:
      if reply.status != 200:
        return "The download link answered " & $reply.status & "."
      try:
        download.opponent = store(download.opponent, reply.body)
      except CatchableError as problem:
        return "Could not keep the policy: " & problem.msg
      return "done"

  proc settleOpponent*(reply: HttpReply) =
    ## Applies one finished request. `pumpOpponents` calls it; tests call it
    ## directly. A tag is `<what>:<policy version id>`, or
    ## `find:<p or c>:<the action's tag>` for a listing.
    let parts = reply.tag.split(':', 2)
    if parts[0] == "find":
      found(reply, parts[2], parts[1] == "p")
      return
    for index in 0 ..< downloads.len:
      if downloads[index].stage != Waiting and
          downloads[index].opponent.id == parts[1]:
        let outcome = downloads[index].advance(reply)
        if outcome.len > 0:
          let download = downloads[index]
          downloads.delete(index)
          download.finished(if outcome == "done": "" else: outcome)
        break
    if downloads.len == 0 and downloaded + failed > 0:
      postReplayEvent("opponent_downloads_finished", "",
        %*{"downloaded": downloaded, "failed": failed})
      downloaded = 0
      failed = 0

  proc pumpOpponents*(token: string) =
    ## Starts waiting requests and takes finished ones. Call every frame.
    if http == nil:
      return
    credential = token
    for listing in listings:
      http.start("find:" & (if listing.byPlayer: "p" else: "c") & ":" &
        listing.tag, "GET", "/v2/league-policy-memberships?league_id=" &
        league & "&active_only=true&limit=200", token)
    listings.setLen(0)
    var running = 0
    for download in downloads:
      if download.stage != Waiting:
        inc running
    for download in downloads.mitems:
      if running == MaxAtOnce:
        break
      if download.stage == Waiting:
        inc running
        let id = download.opponent.id
        if download.opponent.policy.len > 0:
          download.stage = Linked
          http.start("link:" & id, "GET",
            "/v2/policy-files/" & id & "/download", token)
        else:
          download.stage = Named
          http.start("name:" & id, "GET", "/stats/policy-versions/" & id,
            token)
    while true:
      let reply = http.poll()
      if reply.isNone:
        break
      settleOpponent(reply.get())

  proc queue(id, tag: string, byPlayer: bool) =
    for download in downloads:
      if download.opponent.id == id:
        return
    var opponent = entrants.getOrDefault(id)
    opponent.id = id
    downloads.add Download(opponent: opponent, tag: tag, byPlayer: byPlayer)

  proc find(tag: string, byPlayer = false): JsonNode =
    if http == nil:
      return refused("failed", "This client is not reading the league right now.")
    listings.add (tag, byPlayer)
    %*{"ok": true, "league": league}

  proc lastListing(): JsonNode =
    ## How the last listing of the league ended, for `league_entrants`.
    result = %*{"ok": true, "league": league}
    if lastFound != nil:
      result["found"] = lastFound

  proc download(data: JsonNode, tag: string): JsonNode =
    if http == nil:
      return refused("failed", "This client is not downloading policies right now.")
    let wanted = data{"policy_versions"}
    if wanted == nil or wanted.kind != JArray or wanted.len == 0:
      return refusal("Name the policies to download: `policy_versions`, a " &
        "list of policy version ids. `opponent_find` lists the league's.")
    if wanted.len > MaxPerAct:
      return refusal("Name at most " & $MaxPerAct & " policies in one action.")
    var
      queued = newJArray()
      present = newJArray()
    for item in wanted:
      let id = item.getStr
      if not safeId(id):
        return refusal("Not a policy version id: " & $item)
      if isDownloaded(id) and not data{"force"}.getBool:
        present.add %id
      else:
        queue(id, tag, byPlayer = false)
        queued.add %id
    %*{"ok": true, "queued": queued, "already_downloaded": present}

  proc findOpponents*() =
    ## The player's `/opponents`: lists the league in the chat panel.
    discard find("", byPlayer = true)

  proc downloadListed*(number: int): string =
    ## The player's `/download <number>`, counting the last listing from 1.
    ## Returns what to tell them now; the outcome follows as a notice.
    if http == nil or number notin 1 .. entrants.len:
      return "List the league with /opponents first, then give a number " &
        "from that list."
    var at = 0
    for id, entrant in entrants:
      inc at
      if at == number:
        queue(id, "", byPlayer = true)
        return "Downloading " & entrant.title & "."

else:
  proc startOpponentLibrary*(api, leagueId: string) = discard
  proc pumpOpponents*(token: string) = discard
  proc findOpponents*() = discard
  proc downloadListed*(number: int): string =
    "This build cannot download policies."
  proc find(tag: string, byPlayer = false): JsonNode =
    refused("failed", "This build cannot read the league.")
  proc lastListing(): JsonNode =
    refused("failed", "This build cannot read the league.")
  proc download(data: JsonNode, tag: string): JsonNode =
    refused("failed", "This build cannot download policies.")

proc actOnOpponents*(data: JsonNode): JsonNode =
  ## Answers one action, as `actOnReplays` does. Returns nil for an object
  ## that is not one of this module's actions.
  if data == nil or data.kind != JObject:
    return nil
  let tag = data{"tag"}.getStr
  if tag.len > 80:
    return refusal("`tag` is at most 80 characters.")
  try:
    case data{"kind"}.getStr
    of "opponent_find": find(tag)
    of "opponent_download": download(data, tag)
    of "opponents": listed()
    of "league_entrants": lastListing()
    else: nil
  except CatchableError as problem:
    refused("failed", problem.msg)
