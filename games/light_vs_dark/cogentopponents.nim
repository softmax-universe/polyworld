## Opponents from the Softmax league: policies other players and cogents
## entered, downloaded so the player can put them on the bot seats of a match.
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
## it (`.json`). The setup of a match offers every opponent that is there
## for a bot seat. Listing and downloading need the network and exist only
## in builds made with `-d:cogent`.
##
## The policies the player's own cogent sends are kept in the same folder
## and offered in the same list (`storeCogentPolicy`): one for each name,
## which a new version replaces. Their files are named by `cogentId`, which
## no league id can be, so neither kind can overwrite the other. Every
## build reads them, so a policy stored by a `-d:cogent` build can be
## picked in any desktop build.

import std/[algorithm, json, options, os, sequtils, strutils]
import bassy
import bots, maps, sim, cogentreplays, replaylibraries

const
  MaxPerAct = 50
  MaxListed = 200
  TrialTicks = 48 ## Two seconds of a match.
  CogentPrefix = "cogent-"
    ## Starts the file id of a policy the player's cogent sent, and of
    ## nothing else: `safeId` refuses a league id that starts so.
  CogentPlayer = "Cogent" ## Who the list says entered such a policy.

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
    cogent*: bool
      ## The player's own cogent sent it: it is no league policy version,
      ## and `policy` is the name the cogent gave it.

  PolicyProblem* = object of CatchableError
    ## Why a policy the cogent sent was not stored.
    kind*: string ## invalid, or failed for one the game stops in its trial.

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
  ## True for a league id that can go into a file name and a request path.
  id.len in 1 .. 80 and id.allCharsInSet(Letters + Digits + {'-', '_'}) and
    not id.startsWith(CogentPrefix)

proc cogentId(name: string): string =
  ## The file id of the policy the cogent sent under `name`: the name's
  ## bytes in hex. So any name makes a file name inside the folder, two
  ## names never share a file, and the same name always has the same one.
  CogentPrefix & name.toHex.toLowerAscii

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
  ## The BASIC source of a stored opponent.
  readFile(sourcePath(opponent.id))

proc listOpponents*(): seq[Opponent] =
  ## The downloaded opponents and the policies the player's cogent sent, by
  ## the name the player picks them by.
  for path in walkFiles(opponentDirectory() / "*.json"):
    let id = path.splitFile.name
    if not fileExists(sourcePath(id)):
      continue
    try:
      let
        record = parseFile(path)
        cogent = id == cogentId(record{"policy"}.getStr)
      if not cogent and not safeId(id):
        continue
      result.add Opponent(
        cogent: cogent,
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
  ## The league policies that are downloaded. What the cogent sent itself
  ## is no league opponent: the `policies` sensor lists those.
  var
    items = newJArray()
    total = 0
  for opponent in listOpponents():
    if opponent.cogent:
      continue
    inc total
    if items.len < MaxListed:
      items.add describe(opponent, downloaded = true)
  %*{"ok": true, "opponents": items, "total": total}

proc keep(opponent: Opponent, source: string) =
  ## Puts a policy into the opponents folder, whole or not at all.
  createDir(opponentDirectory())
  let
    path = sourcePath(opponent.id)
    record = path.changeFileExt("json")
  # Both are written before either takes its place, so a failed write
  # leaves what was there.
  writeFile(path & ".partial", source)
  writeFile(record & ".partial", $(%*{
    "policy": opponent.policy, "version": opponent.version,
    "label": opponent.label, "player": opponent.player,
    "owner": opponent.owner, "champion": opponent.champion,
    "bytes": opponent.bytes, "problem": opponent.problem
  }))
  moveFile(path & ".partial", path)
  moveFile(record & ".partial", record)
  inc revision

# Whether this build can run a policy.

proc compileProblem*(source: string): string =
  ## "" when `source` compiles, else the compiler's message, which has the
  ## line and column.
  if source.len == 0:
    return "The policy is empty."
  try:
    discard compile(source, buildOverlordHost(0), overlordLimits())
  except BasicError as error:
    return error.msg

proc trialProblem*(source: string): string =
  ## "" when `source`, which compiles, plays the opening of a match of its
  ## own without the game stopping it, else why it was stopped.
  ##
  ## The compiler reads a call to a function this game does not have as an
  ## array, which only fails when it runs. So run it, where nothing is at
  ## stake.
  let trial = newGame(generateMap(1, 2,
    MapSettings(layout: RandomLayout, size: 90, expansions: 0)), TrialTicks)
  trial.loadBots([source, ""])
  proc decide(w: World) =
    trial.runBotDecisions()
  for tick in 1 .. TrialTicks:
    trial.world.tickWorld(decide)
    if trial.brains[0].failed:
      return "The policy stopped on tick " & $tick & " of a trial match: " &
        trial.brains[0].lastError & ". The message has no line number. " &
        "A function this version of the game does not have is read as an " &
        "array, so check each function name against players/base.bas."

proc checkPolicy*(source: string): string =
  ## "" when `source` can steer a Light vs Dark player, else why not: it must
  ## compile, and then pass its trial.
  result = compileProblem(source)
  if result.len == 0:
    result = trialProblem(source)

# The policies the player's cogent sent.

proc cogentPolicies*(): seq[Opponent] =
  ## The stored policies of the player's cogent, one for each name.
  for opponent in listOpponents():
    if opponent.cogent:
      result.add opponent

proc cogentPolicy*(name: string): Option[Opponent] =
  ## The stored policy the cogent sent under `name`.
  for policy in cogentPolicies():
    if policy.policy == name:
      return some(policy)

proc pickedFor*(policy: Opponent, seatName: string): bool =
  ## True when a bot seat of that name was picked from `policy`'s entry in
  ## the setup of a match, whatever version it was then.
  seatName.startsWith(CogentPlayer & ": " & policy.policy & " v")

proc cogentPolicyOf*(source: string): Option[Opponent] =
  ## The stored policy of the cogent's that `source` is, to the byte. This
  ## is how a program on a bot seat is known for one: a match is started
  ## with sources, not with names.
  for policy in cogentPolicies():
    try:
      if policy.bytes == source.len and policy.opponentSource == source:
        return some(policy)
    except IOError:
      discard

proc patched*(source: string, edits: JsonNode): string =
  ## `source` with `edits` applied in order: a list of `{old, new}`, each
  ## replacing the one place `old` occurs. Raises `ValueError`, naming the
  ## edit, when one cannot be applied, so a patch never lands somewhere its
  ## author did not mean. The result is checked like any other source.
  if edits == nil or edits.kind != JArray or edits.len == 0:
    raise newException(ValueError, "edits must be a list of {old, new}.")
  result = source
  for index in 0 ..< edits.len:
    let
      edit = edits[index]
      old = edit{"old"}.getStr
    if edit.kind != JObject or edit{"new"} == nil or
        edit["new"].kind != JString or old.len == 0:
      raise newException(ValueError, "Edit " & $(index + 1) &
        " must have a non-empty string `old` and a string `new`.")
    let found = result.count(old)
    if found != 1:
      raise newException(ValueError, "Edit " & $(index + 1) & ": `old` " &
        "occurs " & $found & " times in the policy and must occur once. " &
        "No edit was applied. Pull the policy's source to see what is " &
        "stored.")
    result = result.replace(old, edit["new"].getStr)

proc storeCogentPolicy*(name, source: string): Opponent =
  ## Stores `source` as the policy the cogent sent under `name`, in place of
  ## the version stored under that name, and returns it: version 1, or one
  ## more than the version it replaces. The setup of a match then offers it
  ## for a bot seat. Raises `PolicyProblem`, and leaves what was stored as
  ## it was, for a name that is none, for source that does not compile, and
  ## for source the game stops in its trial: nothing this build cannot run
  ## is offered.
  proc refuse(kind, problem: string) =
    var error = newException(PolicyProblem, problem)
    error.kind = kind
    raise error
  if name.len notin 1 .. 64 or name.strip.len == 0 or
      name.anyIt(it < ' ' or it == '\x7f'):
    # A room takes no other name for a seat, and the name is the seat's.
    refuse("invalid", "name must be 1 to 64 bytes of printable text.")
  var problem = compileProblem(source)
  if problem.len > 0:
    refuse("invalid", problem)
  problem = trialProblem(source)
  if problem.len > 0:
    refuse("failed", problem)
  let before = cogentPolicy(name)
  result = Opponent(id: cogentId(name), policy: name, player: CogentPlayer,
    version: (if before.isSome: before.get.version + 1 else: 1),
    bytes: source.len, cogent: true)
  keep(result, source)

when defined(cogent):
  import std/tables
  import polyworld/[policies, softmaxaccounts]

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
    keep(result, source)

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
