## The player's cogent in Light vs Dark: the Softmax account, the connection,
## the conversation the side panel shows, and what the cogent may do here.
## It is a side channel: what is typed to the cogent and what it answers
## never enters the simulation, the room or the replay, and no other player
## sees it.
##
## The cogent can play: it submits a policy, a BASIC program like the game's
## own bots, and `cogentpilot` runs it on the player's seat. It steers that
## policy as it runs, with text for its inbox or a new version that keeps
## its state. It can also
## fetch and show replays (`cogentreplays`), fetch league policies to fight
## (`cogentopponents`), keep a to-do list the panel shows (`cogenttodos`)
## and show a view it writes from this client's components (`cogentviews`).
## This file registers each of those with the cogent as an AIDE 2 actuator
## or sensor.
##
## The connection exists only in builds made with `-d:cogent`. In any other
## build these procs do nothing, so their callers need no conditions.

import std/[json, options, strutils]
import jsony
import sim, cogentpilot, cogenttodos, cogentviews

const
  CogentClientId* = "polyworld-lvd"
  MaxLines = 400
  Help = "/policy on and /policy off switch your cogent's policy. " &
    "/stop stops the cogent. /opponents lists the league's policies and " &
    "/download with a number fetches one to play against."

type
  ChatLineKind* = enum
    LineYou
    LineCogent
    LineNotice

  ChatLine* = object
    kind*: ChatLineKind
    text*: string

var
  transcript: seq[ChatLine]
  revision: int
  unread: bool
  viewing: bool
  view: JsonNode ## The view the cogent last showed in this run, or nil.
  viewNews: bool
  viewRevision: int
  scriptedView, scriptedPlan: JsonNode
    ## For tests that draw the panel with no connection.
  scriptedBoard: int
  scriptedNews: bool

proc addLine(kind: ChatLineKind, text: string, old = false) =
  ## Appends a line to the conversation and keeps it bounded. An `old` line
  ## is from an earlier run, so it is not news to the player.
  let clean = text.strip()
  if clean.len == 0:
    return
  transcript.add ChatLine(kind: kind, text: clean)
  if transcript.len > MaxLines:
    transcript = transcript[transcript.len - MaxLines .. ^1]
  if kind == LineCogent and not viewing and not old:
    unread = true
  inc revision

proc cogentTranscript*(): lent seq[ChatLine] =
  ## The conversation, oldest first.
  transcript

proc cogentRevision*(): int =
  ## Grows when the conversation changes, so a panel knows to re-measure.
  revision

proc cogentUnread*(): bool =
  ## The cogent said something the player has not seen.
  unread

proc viewCogentChat*(visible: bool) =
  ## The panel says whether the player can see the conversation.
  viewing = visible
  if visible:
    unread = false

type
  # What the game answers the cogent with. Each is written to the wire by
  # `wire`: its fields in snake case, and a field that is none left out.
  Submitted = object
    name: string
    version: int
  Steered = object
    name: string
    version: int
    unread: int ## Messages waiting in the policy's inbox.
  PolicyEntry = object
    name: string
    version: int
    active: bool ## This is the policy that runs.
    source: Option[string]
  PolicyList = object
    policies: seq[PolicyEntry]
  MatchReading = object
    inMatch: bool
    tick: Option[int]
    players: Option[seq[string]] ## Every player's name, by player index.
    networked: Option[bool]
    policiesAllowed: Option[bool]
    seat: Option[int] ## None when the player watches.
    player: Option[string]
  Reading = Submitted | Steered | PolicyEntry | PolicyList | MatchReading |
    PilotStatus | PilotPrint

proc dumpHook(bytes: var string, value: Reading) =
  ## Writes a reading with snake case field names, and without the fields
  ## that are none.
  bytes.add '{'
  var first = true
  for name, field in value.fieldPairs:
    when field is Option:
      let skip = field.isNone
    else:
      const skip = false
    if not skip:
      if not first:
        bytes.add ','
      first = false
      var wireName: string
      for character in name:
        if character in {'A' .. 'Z'}:
          wireName.add '_'
        wireName.add character.toLowerAscii
      bytes.add wireName.toJson()
      bytes.add ':'
      when field is Option:
        bytes.add field.get.toJson()
      else:
        bytes.add field.toJson()
  bytes.add '}'

proc wire(value: Reading): JsonNode =
  ## A reading as the SDK takes it.
  value.toJson().fromJson()

when defined(cogent):
  import windy
  import polyworld/[cogents, configs, mailboxes, softmaxaccounts]
  import cogentopponents, cogentreplays

  const
    AppName = "Polyworld LvD"
    PoliciesFile = "cogent_policies.json"
    TodosFile = "cogent_todos.json"
    App = AideApp(id: CogentClientId, name: "Light vs Dark", kind: "game")
    # The Light vs Dark coworld on Softmax, by one upload of it, and its
    # league. The cogent knows the game behind the upload, so a later upload
    # continues what it learned; name a newer one here when there is reason.
    Coworld = AideCoworld(id: "cow_df328753-1c28-4c60-a0ce-de4f490f0dd0",
      league: "league_c2fa3bf9-72bd-4b46-89a5-f88261136449")
    Guide = staticRead("cogentguide.md")
    Components = staticRead("cogentcomponents.md")
    Recent = 50 ## The thread's newest messages the panel opens with.
    # The fastest the match and the policy's status are pushed. A match
    # ticks 24 times a second.
    PushMs = 250
    # A replay's tick changes on every frame it plays.
    PlaybackPushMs = 1000
    # As much of what the cogent told its policy as the player's feed shows.
    ToldLength = 80
    # The most elements of one array a reading of the policy's state shows.
    StateItems = 64
    MaxStateItems = 1024

  type
    HeldPolicy = object
      ## A policy the cogent submitted: code for the game to run on the
      ## cogent's behalf, under a name the cogent chose.
      name, text: string
      version: int ## 1 when created, one more with each replacement.
    Saved = object
      off: bool
      policies: seq[HeldPolicy]

  var
    account: SoftmaxAccount
    cogent: Cogent
    held: seq[HeldPolicy] ## Oldest submission first. The last one runs.
    match: Game ## The match on screen, or nil.
    seat: int
    matchSensor, statusSensor, printsSensor, playbackSensor, todosSensor,
      eventsSensor: AideSensor
    todosSeen: int ## The revision of the to-do list the sensor last heard of.
    offline: bool
      ## The account and the conversation are scripted: connect to nothing.

  proc save() =
    ## Keeps what the cogent submitted, and the player's switch, for the
    ## next run of the game.
    try:
      setConfig(AppName, PoliciesFile,
        Saved(off: pilotOff(), policies: held).toJson())
    except CatchableError:
      discard

  proc submitPolicy*(args: JsonNode): JsonNode =
    ## The actuator: checks a policy, holds it and puts it to work. A
    ## refusal leaves what was held in force, and tells the cogent why.
    let name = args{"name"}.getStr
    if name.len notin 1 .. 64:
      raise newAideError("invalid", "name must be 1 to 64 characters.")
    var before = -1
    for index, policy in held:
      if policy.name == name:
        before = index
    var source = args{"source"}.getStr
    if args{"edits"} != nil:
      # A patch is a submission: the edited source is checked, held and run
      # as a whole file is.
      if args{"source"} != nil:
        raise newAideError("invalid", "Send source or edits, not both.")
      if before < 0:
        raise newAideError("not_found", "The game holds no policy named " &
          name & " to edit. Submit its source.")
      try:
        source = patched(held[before].text, args["edits"])
      except ValueError as error:
        raise newAideError("invalid", error.msg)
    var
      kind = "invalid"
      problem = compileProblem(source)
    if problem.len == 0:
      kind = "failed"
      problem = trialProblem(source)
    if problem.len > 0:
      addLine(LineNotice, "Your cogent sent a policy this game cannot " &
        "run. It has been told why: " & problem)
      raise newAideError(kind, problem)
    var policy = HeldPolicy(name: name, text: source, version: 1)
    if before >= 0:
      policy.version = held[before].version + 1
      held.delete(before)
    held.add policy
    setPilot(name, source, policy.version)
    save()
    addLine(LineNotice, "Your cogent's policy " & name & " is now version " &
      $policy.version & ".")
    wire Submitted(name: name, version: policy.version)

  proc steerPolicy*(args: JsonNode): JsonNode =
    ## The actuator: puts text in the inbox of the policy that runs. What
    ## it says is between the cogent and the policy it wrote: the game
    ## checks its size and no more.
    let text = args{"text"}
    if text == nil or text.kind != JString or
        text.getStr.len notin 1 .. MaxChatBytes:
      raise newAideError("invalid",
        "text must be a string of 1 to " & $MaxChatBytes & " bytes.")
    if held.len == 0:
      raise newAideError("not_found",
        "The game holds no policy to steer. Submit one first.")
    let problem = tellPilot(text.getStr)
    if problem.len > 0:
      raise newAideError("failed", problem)
    var told = strutils.splitWhitespace(text.getStr).join(" ")
    if told.len > ToldLength:
      told = told[0 ..< ToldLength] & " ..."
    addLine(LineNotice, "Your cogent told its policy " & held[^1].name &
      ": " & told)
    wire Steered(name: held[^1].name, version: held[^1].version,
      unread: pilotUnread())

  proc readPolicies*(args: JsonNode): JsonNode =
    ## The policies sensor: what is held, or one policy with its source.
    proc entry(index: int): PolicyEntry =
      PolicyEntry(name: held[index].name, version: held[index].version,
        active: index == held.high)
    if args{"name"} != nil:
      for index, policy in held:
        if policy.name == args{"name"}.getStr:
          var found = entry(index)
          found.source = some(policy.text)
          return wire found
      raise newAideError("not_found",
        "The game holds no policy named " & $args{"name"} & ".")
    var list: PolicyList
    for index in 0 .. held.high:
      list.policies.add entry(index)
    wire list

  proc readState*(args: JsonNode): JsonNode =
    ## The policy_state sensor: what the loaded policy holds in its globals.
    var names: seq[string]
    let asked = args{"names"}
    if asked != nil:
      if asked.kind != JArray:
        raise newAideError("invalid", "names must be a list of names.")
      for name in asked:
        if name.kind != JString or name.getStr.len == 0:
          raise newAideError("invalid", "names must be a list of names.")
        names.add name.getStr
    var most = StateItems
    if args{"limit"} != nil:
      if args["limit"].kind != JInt or
          args["limit"].getInt notin 0 .. MaxStateItems:
        raise newAideError("invalid",
          "limit must be a whole number up to " & $MaxStateItems & ".")
      most = args["limit"].getInt
    result = pilotState(names, most)
    if result == nil:
      raise newAideError("not_found", "No policy is loaded in a match. " &
        "policy_status says what state yours is in.")

  proc readMatch*(): JsonNode =
    ## The match sensor: what is on screen, as far as a policy's author
    ## needs it. A replay is not a match that is on.
    var reading: MatchReading
    if match != nil and match.world != nil and not match.replayMode:
      var players: seq[string]
      for index, player in match.config.players:
        players.add player.displayName(index)
      reading = MatchReading(inMatch: true, tick: some(int(match.world.tick)),
        players: some(players), networked: some(match.networked),
        policiesAllowed: some(not match.networked or match.cogentPolicies))
      if seat in 0 ..< players.len:
        reading.seat = some(seat)
        reading.player = some(players[seat])
    wire reading

  proc readStatus*(): JsonNode =
    ## The policy_status sensor: how the policy that runs is doing.
    wire pilotStatus()

  proc clientAct(kind: string): AideRun =
    ## An actuator or a pulled sensor that `cogentreplays` or
    ## `cogentopponents` answers. Their answer says whether the action was
    ## taken, which AIDE says with an error instead.
    result = proc(args: JsonNode): JsonNode =
      let data =
        if args != nil and args.kind == JObject: args.copy()
        else: newJObject()
      data["kind"] = %kind
      result = actOnReplays(data)
      if result == nil:
        result = actOnOpponents(data)
      if not result{"ok"}.getBool:
        raise newAideError(result{"refused"}.getStr("failed"),
          result{"error"}.getStr)
      result.delete("ok")

  proc todoAct(change: proc(args: JsonNode): JsonNode {.nimcall.}): AideRun =
    ## An actuator that changes the to-do list, and keeps it for the next
    ## run of the game.
    result = proc(args: JsonNode): JsonNode =
      try:
        result = change(args)
      except TodoError as problem:
        raise newAideError(problem.kind, problem.msg)
      try:
        setConfig(AppName, TodosFile, keptTodos())
      except CatchableError:
        discard

  proc displayView(args: JsonNode): JsonNode =
    ## The actuator the cogent's view writer sends a view to. One that breaks
    ## the component guide is refused with what is wrong, so the writer can
    ## write it again.
    let problem = checkView(args)
    if problem.len > 0:
      raise newAideError("invalid", problem)
    view = args
    viewNews = true
    inc viewRevision
    %*{"shown": true}

  proc registerPlay(link: AideLink) =
    ## The policy the cogent plays with, and how it and the match are doing.
    let
      text = %*{"type": "string"}
      whole = %*{"type": "integer", "minimum": 0}
      printed = %*{"type": "object", "properties": {
        "tick": {"type": "integer", "minimum": 0,
          "description": "The simulation tick it was written on."},
        "text": text}, "required": ["tick", "text"]}
      policy = %*{"type": "object", "properties": {"name": text,
        "version": {"type": "integer", "minimum": 1},
        "active": {"type": "boolean",
          "description": "This is the policy that runs."},
        "source": text}, "required": ["name", "version", "active"]}
    discard link.actuator("submit_policy",
      "Gives the game a policy to run on the user's seat: BASIC source " &
        "under a name, or edits to the source held under that name. A new " &
        "name creates it, a held name replaces it, and a replacement of " &
        "the running policy keeps its globals and arrays. Refused as " &
        "invalid when it does not compile and as failed when the game " &
        "stops it in a 48-tick trial.",
      submitPolicy,
      args = %*{"type": "object", "properties": {
        "name": {"type": "string", "minLength": 1, "maxLength": 64},
        "source": {"type": "string", "minLength": 1,
          "description": "One file of BASIC, like players/base.bas. " &
            "Send this or edits."},
        "edits": {"type": "array", "minItems": 1,
          "description": "Replacements applied in order to the source " &
            "held under this name, in place of source.",
          "items": {"type": "object", "properties": {
            "old": {"type": "string", "minLength": 1,
              "description": "Text that occurs exactly once."},
            "new": text}, "required": ["old", "new"]}}},
        "required": ["name"]},
      returns = %*{"type": "object", "properties": {"name": text,
        "version": {"type": "integer", "minimum": 1}},
        "required": ["name", "version"]})
    discard link.actuator("steer_policy",
      "Sends text to the policy that runs: a way to steer it without new " &
        "code. The game puts it in the policy's inbox as it is, and the " &
        "policy reads it with pullMailbox$() and makes of it what you " &
        "wrote it to. Refused as failed when no match a policy runs in is on.",
      steerPolicy,
      args = %*{"type": "object", "properties": {
        "text": {"type": "string", "minLength": 1,
          "maxLength": MaxChatBytes,
          "description": "Anything the policy you wrote can read."}},
        "required": ["text"]},
      returns = %*{"type": "object", "properties": {"name": text,
        "version": {"type": "integer", "minimum": 1},
        "unread": {"type": "integer", "minimum": 0,
          "description": "Messages waiting in the policy's inbox, this " &
            "one included."}},
        "required": ["name", "version", "unread"]})
    discard link.sensor("policies",
      "The policies the game holds. With a name, that one and its source.",
      pull = aidePull(readPolicies, args = %*{"type": "object", "properties": {
        "name": {"type": "string",
          "description": "Leave out to list every policy."}}}),
      value = %*{"oneOf": [policy, {"type": "object", "properties": {
        "policies": {"type": "array", "items": policy}},
        "required": ["policies"]}]})
    matchSensor = link.sensor("match",
      "Whether a match is on, and its tick, players and the user's seat.",
      subscribe = aideState(PushMs, readMatch),
      pull = aidePull(proc(args: JsonNode): JsonNode = readMatch()),
      value = %*{"type": "object", "properties": {
        "in_match": {"type": "boolean"},
        "tick": {"type": "integer", "minimum": 0,
          "description": "Simulation ticks so far, 24 a second."},
        "seat": {"type": "integer", "minimum": 0,
          "description": "The user's player index. Absent when they watch."},
        "player": text,
        "players": {"type": "array", "items": text,
          "description": "Every player's name, by player index."},
        "networked": {"type": "boolean",
          "description": "Other people play in this match over the network."},
        "policies_allowed": {"type": "boolean",
          "description": "A policy runs in this match. False in a " &
            "networked match whose room does not allow cogent policies."}},
        "required": ["in_match"]})
    statusSensor = link.sensor("policy_status",
      "How the policy that runs is doing: its state, why it stopped, what " &
        "it used of its budget, and what it printed.",
      subscribe = aideState(PushMs, readStatus),
      pull = aidePull(proc(args: JsonNode): JsonNode = readStatus()),
      value = %*{"type": "object", "properties": {
        "state": {"enum": ["none", "held", "running", "off", "stopped"]},
        "name": text,
        "version": {"type": "integer", "minimum": 1},
        "error": {"type": "string",
          "description": "Why it stopped, when the state is stopped."},
        "decisions": {"type": "integer", "minimum": 0,
          "description": "Ticks this version has run in this match."},
        "last_instructions": whole, "last_work": whole,
        "prints": {"type": "array", "items": printed,
          "description": "The last lines it wrote with PRINT."},
        "log_lines": whole, "annotations": whole},
        "required": ["state"]})
    discard link.sensor("policy_state",
      "What the loaded policy holds in its globals and arrays: what it " &
        "knows of the match. The policy sees the map and you do not, so " &
        "this is how you see it.",
      pull = aidePull(readState, args = %*{"type": "object", "properties": {
        "names": {"type": "array", "items": text,
          "description": "Globals and arrays to read. Leave out for " &
            "every one the policy has."},
        "limit": {"type": "integer", "minimum": 0, "maximum": MaxStateItems,
          "description": "The most elements of each array. 64 when left " &
            "out."}}}),
      value = %*{"type": "object", "properties": {
        "name": text,
        "version": {"type": "integer", "minimum": 1},
        "tick": {"type": "integer", "minimum": 0,
          "description": "The simulation tick this was read on."},
        "globals": {"type": "object",
          "description": "Each scalar by name: an integer, a number, or " &
            "a string under a name ending in $.",
          "additionalProperties": {"type": ["integer", "number", "string"]}},
        "arrays": {"type": "object",
          "description": "Each array's first elements, by name.",
          "additionalProperties": {"type": "array"}},
        "cut": {"type": "object",
          "description": "The full length of each array cut short.",
          "additionalProperties": whole},
        "omitted": {"type": "array", "items": text,
          "description": "Names left out of a reading that grew too " &
            "large. Ask for them by name."},
        "unknown": {"type": "array", "items": text,
          "description": "Names asked for that the policy does not have."}},
        "required": ["name", "version", "tick", "globals", "arrays"]})
    printsSensor = link.sensor("policy_prints",
      "Each line the policy writes with PRINT, as it writes it: how the " &
        "policy gets your attention.",
      subscribe = aideEvents(PushMs),
      value = printed)

  proc registerReplays(link: AideLink) =
    ## The replay library, the replay on screen, and league opponents. The
    ## guide has every field; a schema here names the ones with limits.
    let
      text = %*{"type": "string"}
      flag = %*{"type": "boolean"}
      number = %*{"type": "number"}
      tag = %*{"type": "string", "maxLength": 80, "description":
        "Yours to choose. The events this causes carry it."}
      names = %*{"type": "array", "items": text, "minItems": 1}
    proc action(name, description: string, properties: JsonNode) =
      properties["tag"] = tag
      discard link.actuator(name, description, clientAct(name),
        args = %*{"type": "object", "properties": properties})
    action("replay_download",
      "Fetches league replays from Softmax into the user's replay library: " &
        "by episode ids, or the first of a round. Ends with events.",
      %*{"episodes": {"type": "array", "items": text, "maxItems": 50},
        "round": text,
        "limit": {"type": "integer", "minimum": 1, "maximum": 50},
        "force": flag})
    action("replay_upload",
      "Puts replays from the user's library into your artifact storage on " &
        "Softmax, where you can read them. The result names each one's " &
        "sha256 and the address to fetch it from. Ends with events.",
      %*{"names": {"type": "array", "items": text, "minItems": 1,
        "maxItems": 10}, "name": text})
    action("replay_open",
      "Opens a replay from the library on the user's screen, from the home " &
        "menu or from another replay. Never interrupts a live match.",
      %*{"name": text, "episode": text,
        "tick": {"type": "integer", "minimum": 0}, "paused": flag})
    action("replay_control",
      "Plays, pauses, changes speed, loops, seeks or steps the replay on " &
        "screen.",
      %*{"playing": flag, "speed": {"enum": [1, 2, 4, 16]}, "loop": flag,
        "tick": {"type": "integer", "minimum": 0},
        "seconds": {"type": "number", "minimum": 0},
        "step_ticks": {"type": "integer"}, "step_seconds": number})
    action("replay_camera",
      "Moves the camera of the replay on screen: to a tile, to a unit, to " &
        "a zoom, to automatic, or to one player's view.",
      %*{"x": number, "y": number, "unit": {"type": "integer"},
        "zoom": {"type": "number", "minimum": MinZoom, "maximum": MaxZoom},
        "automatic": flag, "view": {"type": "integer", "minimum": 0}})
    action("replay_close", "Closes the replay on screen.", newJObject())
    action("opponent_find",
      "Asks Softmax who is entered in this coworld's league. The entrants " &
        "arrive in an opponent_found event, and the sensor league_entrants " &
        "reads them back a moment later.", newJObject())
    action("opponent_download",
      "Fetches league policies by policy version id, for the user to " &
        "fight in a single-player match. Ends with events.",
      %*{"policy_versions": {"type": "array", "items": text, "minItems": 1,
        "maxItems": 50}, "force": flag})
    discard link.sensor("replay_library",
      "The replays in the user's library, newest first, at most 200.",
      pull = aidePull(clientAct("replay_library")))
    discard link.sensor("replay_log",
      "What your policy printed and annotated in the match a replay was " &
        "recorded from, a page at a time.",
      pull = aidePull(clientAct("replay_log"), args = %*{"type": "object",
        "properties": {"name": text,
          "after": {"type": "integer", "minimum": 0,
            "description": "Lines to skip."},
          "limit": {"type": "integer", "minimum": 1, "maximum": 500}},
        "required": ["name"]}))
    discard link.sensor("opponents",
      "The league policies already downloaded, at most 200.",
      pull = aidePull(clientAct("opponents")))
    discard link.sensor("league_entrants",
      "How the last opponent_find ended: `found` has its `tag`, `ok`, and " &
        "the `entrants` or the `error`. No `found` until one has ended.",
      pull = aidePull(clientAct("league_entrants")))
    playbackSensor = link.sensor("playback",
      "What is on the user's screen: `screen` is replay, match, menu or " &
        "other, and with a replay its name, tick, speed and camera.",
      subscribe = aideState(PlaybackPushMs, currentPlayback),
      pull = aidePull(proc(args: JsonNode): JsonNode = currentPlayback()),
      value = %*{"type": "object", "properties": {
        "screen": {"enum": ["replay", "match", "menu", "other"]}},
        "required": ["screen"]})
    eventsSensor = link.sensor("client_events",
      "Each thing that ends after an action answered: a download, an " &
        "upload, a replay opening, a seek arriving, a league listing. Each " &
        "event has a `kind`, the `tag` of the action that caused it, and " &
        "`playback`. The user's own use of the game's controls sends them " &
        "too, without a tag.",
      subscribe = aideEvents(PushMs),
      value = %*{"type": "object", "properties": {"kind": text, "tag": text},
        "required": ["kind"]})

  proc registerPanel(link: AideLink) =
    ## What the panel's Plan and View tabs show.
    let
      id = %*{"type": "integer", "minimum": 1}
      text = %*{"type": "string", "minLength": 1, "maxLength": 500}
      note = %*{"type": "string", "maxLength": 500, "description":
        "What it waits for, or how it went. Shown under the text."}
      state = %*{"enum": TodoStates}
      todo = %*{"type": "object", "properties": {"id": id, "text": text,
        "state": state, "note": note}, "required": ["id", "text", "state"]}
      one = %*{"type": "object", "properties": {"id": id}, "required": ["id"]}
    discard link.actuator("todo_create",
      "Adds a to-do to the list the user sees under the Plan tab. Returns " &
        "it with its id.",
      todoAct(createTodo),
      args = %*{"type": "object", "properties": {"text": text,
        "state": state, "note": note}, "required": ["text"]},
      returns = todo)
    discard link.actuator("todo_update",
      "Changes the text, the state or the note of one to-do. What you " &
        "leave out stays as it is.",
      todoAct(updateTodo),
      args = %*{"type": "object", "properties": {"id": id, "text": text,
        "state": state, "note": note}, "required": ["id"]},
      returns = todo)
    discard link.actuator("todo_done", "Marks one to-do done.",
      todoAct(finishTodo), args = one, returns = todo)
    discard link.actuator("todo_remove", "Takes one to-do off the list.",
      todoAct(removeTodo), args = one)
    todosSensor = link.sensor("todos",
      "The to-do list the user sees under the Plan tab, oldest first.",
      subscribe = aideState(PushMs, todosJson),
      pull = aidePull(proc(args: JsonNode): JsonNode = todosJson()),
      value = %*{"type": "object", "properties": {
        "todos": {"type": "array", "items": todo}}, "required": ["todos"]})
    # The cogent's view writer finds this actuator by its name. Its guide to
    # the components is the description, and the view is the arguments.
    discard link.actuator("display_view", Components, displayView,
      args = %*{"type": "object", "properties": {
        "version": {"const": 1},
        "title": {"type": "string"},
        "body": {"type": "array", "minItems": 1, "maxItems": MaxNodes,
          "items": {"type": "object", "properties": {"type": {"enum": [
            "heading", "text", "list", "checklist", "stats", "table",
            "progress", "code", "divider", "button"]}},
            "required": ["type"]}}},
        "required": ["version", "body"]},
      returns = %*{"type": "object",
        "properties": {"shown": {"type": "boolean"}}})

  proc disconnect() =
    cogent.close()
    cogent = nil

  proc connect() =
    ## Opens the connection for the signed-in account, in place of any other.
    disconnect()
    if offline or not account.signedIn or not account.hasCogent:
      return
    cogent = connectCogent(App, Guide, Coworld,
      credential = proc(): string = account.token, recent = Recent)
    cogent.link.registerPlay()
    cogent.link.registerReplays()
    cogent.link.registerPanel()
    todosSeen = todosRevision()

proc cogentAvailable*(): bool =
  ## True in a build that can connect to a cogent.
  defined(cogent)

proc startCogent*(live = true) =
  ## Loads the account, the kept policies and the to-do list, and connects
  ## when a credential is there. `live = false` (capture runs) loads nothing
  ## and never connects.
  when defined(cogent):
    if account != nil:
      return
    account = newSoftmaxAccount(AppName, live)
    account.openBrowser = proc(url: string) = openUrl(url)
    offline = not live
    if not live:
      return
    var saved: Saved
    try:
      saved = getConfig(AppName, PoliciesFile).fromJson(Saved)
    except CatchableError:
      saved = Saved()
    # A policy from an earlier version of the game may no longer compile.
    held.setLen(0)
    for policy in saved.policies:
      if checkPolicy(policy.text).len == 0:
        held.add policy
    if held.len > 0:
      setPilot(held[^1].name, held[^1].text, held[^1].version)
    if saved.off:
      discard switchPilot(false)
    loadTodos(getConfig(AppName, TodosFile))
    startReplayLibrary(softmaxEndpoints().api)
    startOpponentLibrary(softmaxEndpoints().api, Coworld.league)

proc scriptCogentChat*(lines: seq[ChatLine]) =
  ## For tests that draw the panel: a signed-in account that touches no disk
  ## and no network, with `lines` as its conversation.
  when defined(cogent):
    startCogent(live = false)
    account.accept("scripted-credential")
    discard account.takeChange()
    transcript = lines
    inc revision

proc pumpCogent*(game: Game = nil, playerSeat = -1) =
  ## Moves the sign-in, the connection and replay downloads along, and keeps
  ## the cogent's policy running on the player's seat. Called every frame:
  ## with the match in one, and with none in the menus.
  when defined(cogent):
    if account == nil:
      return
    account.pump()
    if account.takeChange():
      transcript.setLen(0)
      inc revision
      unread = false
      connect()
    match = game
    seat = playerSeat
    for told in steer(game, playerSeat):
      addLine(LineNotice, told)
    pumpReplays(account.token, account.player)
    pumpOpponents(account.token)
    for notice in takeOpponentNotices():
      addLine(LineNotice, notice)
    # An event that happens while the cogent is not following them is
    # dropped: each action's answer already says what the cogent needs.
    let events = takeReplayEvents()
    if cogent == nil:
      return
    # Hints: each is read again only while the cogent is subscribed, and no
    # more often than it asked.
    matchSensor.changed()
    for line in takePilotPrints():
      printsSensor.emit(wire line)
    statusSensor.changed()
    playbackSensor.changed()
    if todosSeen != todosRevision():
      todosSeen = todosRevision()
      todosSensor.changed()
    for event in events:
      eventsSensor.emit(event)
    cogent.pump()
    for line in cogent.takeLines():
      addLine(
        case line.kind
        of CogentSays: LineCogent
        of PlayerSaid: LineYou
        of CogentNotice: LineNotice,
        line.text, old = line.old)

proc closeCogent*() =
  ## Ends the connection and lets go of the account, so `startCogent` loads
  ## everything anew.
  when defined(cogent):
    disconnect()
    if account != nil:
      account.cancelSignIn()
    account = nil
    match = nil

# The account, for the Softmax screen.

proc cogentSignedIn*(): bool =
  ## True when there is a credential to connect with.
  when defined(cogent):
    account != nil and account.signedIn

proc cogentSigningIn*(): bool =
  ## True while the browser sign-in is under way.
  when defined(cogent):
    account != nil and account.phase == AccountSigningIn

proc cogentAccountName*(): string =
  ## Who is signed in, once Softmax has said.
  when defined(cogent):
    if account != nil:
      result = account.name

proc startCogentSignIn*() =
  when defined(cogent):
    account.startSignIn()

proc cancelCogentSignIn*() =
  when defined(cogent):
    account.cancelSignIn()

proc cogentSignInUrl*(): string =
  ## The sign-in page, for a player whose browser did not open.
  when defined(cogent):
    result = account.signInUrl

proc signOutOfCogent*() =
  when defined(cogent):
    account.signOut()

proc cogentPanelRemembered*(): bool =
  ## True when the panel was open at the end of the last run.
  when defined(cogent):
    account != nil and account.store.panelOpen

proc rememberCogentPanel*(open: bool) =
  when defined(cogent):
    account.rememberPanel(open)

# The connection, for the panel.

proc cogentBoardRevision*(): int =
  ## Grows when the cogent's to-do list or its view changes.
  scriptedBoard + viewRevision + todosRevision()

proc cogentView*(): JsonNode =
  ## The view the cogent last showed in this run of the game, or nil. The
  ## cogent keeps no view, so a game that starts anew shows none.
  if view != nil: view else: scriptedView

proc takeCogentViewNews*(): bool =
  ## True once after the cogent shows a new view, so the panel can bring it
  ## to the front.
  result = scriptedNews or viewNews
  scriptedNews = false
  viewNews = false

proc scriptCogentBoard*(view, plan: JsonNode) =
  ## For tests that draw the panel: the view and the plan to show.
  scriptedView = view
  scriptedPlan = plan
  scriptedNews = view != nil
  inc scriptedBoard

proc cogentConnected*(): bool =
  ## A message typed now can be sent now.
  when defined(cogent):
    cogent.connected

proc cogentStatus*(): string =
  ## Where the sign-in and the connection are, in words for the player.
  when defined(cogent):
    if account == nil:
      "No cogent."
    elif cogent == nil:
      account.status
    else:
      cogent.status
  else:
    "This build has no cogent. Build with -d:cogent."

proc cogentActivity*(): string =
  ## What the cogent is doing, in its own words, or "" when it is idle.
  when defined(cogent):
    if cogent.working:
      result = cogent.activity
      if result.len == 0:
        result = "Cogent is working"

proc switchCogentPolicy*(on: bool): string =
  ## The player's `/policy on` and `/policy off`. Returns what to tell them.
  when defined(cogent):
    result = switchPilot(on)
    save()

proc sayToCogent*(text: string, context: JsonNode) =
  ## Sends what the player typed in the panel, or runs it as a command.
  when defined(cogent):
    let typed = text.strip()
    if typed.len == 0:
      return
    let words = strutils.splitWhitespace(typed.toLowerAscii())
    if words[0] == "/opponents" and account.signedIn:
      findOpponents()
      addLine(LineNotice, "Asking Softmax who is in the league.")
      return
    if words[0] == "/download" and account.signedIn:
      var number = 0
      try:
        number = words[^1].parseInt
      except ValueError:
        discard
      addLine(LineNotice, downloadListed(number))
      return
    if cogent == nil:
      # Signed out, or the account's cogent is still being found or made.
      addLine(LineNotice, account.status)
      return
    if typed.startsWith("/"):
      case typed.toLowerAscii()
      of "/help":
        addLine(LineNotice, Help)
      of "/policy on", "/policy off":
        addLine(LineNotice, switchCogentPolicy(typed.endsWith("on")))
      of "/stop":
        addLine(LineNotice,
          if cogent.stop(): "Asked your cogent to stop."
          else: "Your cogent is not working on anything.")
      else:
        addLine(LineNotice, "Unknown command. " & Help)
      return
    addLine(LineYou, typed)
    cogent.say(typed, context)
    if not cogent.connected:
      addLine(LineNotice,
        cogent.status & " Your message will be sent when it connects.")

proc cogentPolicyStatus*(): JsonNode =
  ## How the cogent's policy is doing, for the context of a message to it.
  wire pilotStatus()

proc cogentPlan*(): JsonNode =
  ## The cogent's to-do list for this game, and what it is doing now, as a
  ## view the panel draws.
  if scriptedPlan != nil:
    return scriptedPlan
  planView(todosJson(), cogentActivity())
