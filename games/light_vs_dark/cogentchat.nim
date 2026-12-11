## The player's cogent in Light vs Dark: the Softmax account, the connection,
## the conversation the side panel shows, and what the cogent may do here.
## It is a side channel: what is typed to the cogent and what it answers
## never enters the simulation, the room or the replay, and no other player
## sees it.
##
## The cogent can play: it submits a policy, a BASIC program like the game's
## own bots, which is stored where the setup of a match offers it for a bot
## seat (`cogentopponents`). The player puts it on a seat, and the cogent
## reaches it there, as it reaches every bot seat this client runs
## (`cogentseats`): it reads what the program holds and prints, sends text
## to its inbox, and replaces it with a new version that keeps its state.
## It can also fetch and show replays (`cogentreplays`), fetch league
## policies to fight (`cogentopponents`), keep a to-do list the panel shows
## (`cogenttodos`) and show a view it writes from this client's components
## (`cogentviews`). This file registers each of those with the cogent as an
## AIDE 2 actuator or sensor.
##
## The connection exists only in builds made with `-d:cogent`. In any other
## build these procs do nothing, so their callers need no conditions.

import std/[json, options, strutils]
import jsony
import polyworld/uielements
import sim, multiplayer, cogentgifs, cogentseats, cogenttodos, cogentviews

const CogentScreens* = ["home", "name_prompt", "single_setup", "multiplayer",
  "lobby", "settings", "replays", "softmax", "rejoining", "match",
  "match_menu", "match_over", "replay"]
  ## Every screen the client can be on: one name for each state in which a
  ## different set of controls is drawn.

var cogentScreen* = "home"
  ## The screen the player is on, one of `CogentScreens`. The menu loop and
  ## the match loop set it every frame. It is sent with each message, read
  ## by the `screen` sensor, and a change of it is an event.

const
  CogentClientId* = "polyworld-lvd"
  MaxLines = 400
  Help = "/stop stops the cogent. /opponents lists the league's policies " &
    "and /download with a number fetches one to play against."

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
  PolicyEntry = object
    name: string
    version: int
    source: Option[string]
  PolicyList = object
    policies: seq[PolicyEntry]
  MatchReading = object
    inMatch: bool
    tick: Option[int]
    players: Option[seq[string]] ## Every player's name, by player index.
    networked: Option[bool]
    seat: Option[int] ## None when the player watches.
    player: Option[string]
  SeatSteered = object
    seat: int
    unread: int ## Messages waiting in the seat's inbox.
  SeatList = object
    seats: seq[SeatStatus]
  Reading = PolicyEntry | PolicyList | MatchReading | SeatSteered | SeatList |
    SeatStatus | SeatPrint | Submission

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
    # The fastest the match and the bot seats are pushed. A match ticks 24
    # times a second.
    PushMs = 250
    # A replay's tick changes on every frame it plays.
    PlaybackPushMs = 1000
    # Every seat's globals change on every tick, and are many.
    SeatStatesPushMs = 1000
    # As much of what the cogent told a program as the player's feed shows.
    ToldLength = 80
    # The most elements of one array a reading of a program's state shows.
    StateItems = 64
    MaxStateItems = 1024

  var
    account: SoftmaxAccount
    cogent: Cogent
    match: Game ## The match on screen, or nil.
    seat: int
    matchSensor, printsSensor, playbackSensor, todosSensor,
      eventsSensor, seatsSensor, seatStatesSensor, viewSensor,
      screenSensor, uiSensor: AideSensor
    screenSeen = "home" ## The screen the cogent was last told of.
    screenBefore = "" ## The one before it.
    uiTag: string ## The tag of the action a control last applied.
    uiTagFrames: int
      ## Frames left in which a change of screen is put down to that action.
    todosSeen: int ## The revision of the to-do list the sensor last heard of.
    offline: bool
      ## The account and the conversation are scripted: connect to nothing.

  proc seatOf(args: JsonNode, required = true): int =
    ## The bot seat an action or a reading is for, or -1 when it names none
    ## and need not.
    let seat = args{"seat"}
    if seat == nil and not required:
      return -1
    if seat == nil or seat.kind != JInt or seat.getInt < 0:
      raise newAideError("invalid",
        "seat must be a player index, as bot_seats lists them.")
    seat.getInt

  template onSeat(body: untyped): untyped =
    ## Answers the cogent with why a seat's program was not reached.
    try:
      body
    except SeatError as problem:
      raise newAideError(problem.kind, problem.msg)

  proc submitPolicy*(args: JsonNode): JsonNode =
    ## The actuator: checks a policy, stores it where the player picks bot
    ## policies, and puts it on the bot seats that run the version before,
    ## and on the seat it names. A refusal leaves what was stored, and what
    ## every seat ran, as it was, and tells the cogent why.
    let
      name = args{"name"}.getStr
      target = seatOf(args, required = false)
    var source = args{"source"}.getStr
    if args{"edits"} != nil:
      # A patch is a submission: the edited source is checked, stored and
      # run as a whole file is.
      if args{"source"} != nil:
        raise newAideError("invalid", "Send source or edits, not both.")
      let stored = cogentPolicy(name)
      if stored.isNone:
        raise newAideError("not_found", "No policy named " & name &
          " is stored to edit. Submit its source.")
      try:
        source = patched(stored.get.opponentSource, args["edits"])
      except ValueError as error:
        raise newAideError("invalid", error.msg)
    var sent: Submission
    try:
      onSeat: sent = placePolicy(name, source, target)
    except PolicyProblem as problem:
      addLine(LineNotice, "Your cogent sent a policy this game cannot " &
        "run. It has been told why: " & problem.msg)
      raise newAideError(problem.kind, problem.msg)
    var told = "Your cogent's policy " & name & " is now version " &
      $sent.version & ". Pick \"" & cogentPolicy(name).get.title &
      "\" under Bot policy to put it on a bot seat."
    for seat in sent.seats:
      told.add " It now plays on the bot of seat " & $seat & "."
    addLine(LineNotice, told)
    wire sent

  proc steerPolicy*(args: JsonNode): JsonNode =
    ## The actuator: puts text in the inbox of the program on a bot seat.
    ## What it says is between the cogent and the policy it wrote: the game
    ## checks its size and no more.
    let text = args{"text"}
    if text == nil or text.kind != JString or
        text.getStr.len notin 1 .. MaxChatBytes:
      raise newAideError("invalid",
        "text must be a string of 1 to " & $MaxChatBytes & " bytes.")
    var told = strutils.splitWhitespace(text.getStr).join(" ")
    if told.len > ToldLength:
      told = told[0 ..< ToldLength] & " ..."
    let target = seatOf(args)
    var waiting: int
    onSeat: waiting = tellSeat(target, text.getStr)
    addLine(LineNotice, "Your cogent told the bot of seat " & $target &
      ": " & told)
    wire SeatSteered(seat: target, unread: waiting)

  proc readPolicies*(args: JsonNode): JsonNode =
    ## The policies sensor: the cogent's stored policies, or one of them
    ## with its source.
    if args{"name"} != nil:
      let stored = cogentPolicy(args{"name"}.getStr)
      if stored.isNone:
        raise newAideError("not_found",
          "No policy named " & $args{"name"} & " is stored.")
      return wire PolicyEntry(name: stored.get.policy,
        version: stored.get.version, source: some(stored.get.opponentSource))
    var list: PolicyList
    for stored in cogentPolicies():
      list.policies.add PolicyEntry(name: stored.policy,
        version: stored.version)
    wire list

  proc readState*(args: JsonNode): JsonNode =
    ## The policy_state sensor: what the program on a bot seat holds in its
    ## globals and arrays.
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
    let target = seatOf(args)
    onSeat: result = seatState(target, names, most)

  proc readMatch*(): JsonNode =
    ## The match sensor: what is on screen, as far as a policy's author
    ## needs it. A replay is not a match that is on.
    var reading: MatchReading
    if match != nil and match.world != nil and not match.replayMode:
      var players: seq[string]
      for index, player in match.config.players:
        players.add player.displayName(index)
      reading = MatchReading(inMatch: true, tick: some(int(match.world.tick)),
        players: some(players), networked: some(match.networked))
      if seat in 0 ..< players.len:
        reading.seat = some(seat)
        reading.player = some(players[seat])
    wire reading

  proc readSeats*(): JsonNode =
    ## The bot_seats sensor: the bot seats this client runs.
    wire SeatList(seats: botSeats())

  proc watchSeatAct(args: JsonNode): JsonNode =
    ## The actuator: picks the bot seat whose view `bot_view` pushes.
    let asked = args{"seat"}
    if asked == nil or asked.kind == JNull:
      watchSeat(-1)
      return %*{"seat": nil}
    let target = seatOf(args)
    onSeat: watchSeat(target)
    %*{"seat": target}

  proc readView(args: JsonNode): JsonNode =
    ## The bot_view sensor, pulled: one seat's view now.
    let target = seatOf(args, required = false)
    onSeat: result = seatView(target)

  proc readMap(args: JsonNode): JsonNode =
    ## The bot_map sensor: the map as one seat's policy can ask about it.
    let target = seatOf(args)
    onSeat: result = seatMap(target)

  proc readScreen(): JsonNode =
    result = %*{"screen": cogentScreen}
    if screenBefore.len > 0:
      result["previous"] = %screenBefore

  proc readUi(): JsonNode =
    ## The ui sensor: the controls the last frame drew that the cogent may
    ## use.
    var elements = newJArray()
    for element in uiElements():
      var entry = %*{"id": element.id, "kind": $element.kind,
        "enabled": element.enabled}
      if element.label.len > 0:
        entry["label"] = %element.label
      case element.kind
      of UiButton: discard
      of UiText: entry["value"] = %element.value
      of UiSelect:
        entry["value"] = %element.value
        entry["options"] = %element.options
      of UiNumber:
        entry["value"] = %parseFloat(element.value)
        entry["minimum"] = %element.minimum
        entry["maximum"] = %element.maximum
        entry["step"] = %element.step
      of UiToggle: entry["value"] = %(element.value == "true")
      elements.add entry
    %*{"screen": cogentScreen, "elements": elements}

  proc useUi(args: JsonNode, setting: bool): JsonNode =
    ## The ui_press and ui_set actuators: queues the action for the control
    ## to apply when the next frame draws it.
    let
      id = args{"id"}
      tag = args{"tag"}.getStr
    if id == nil or id.kind != JString or id.getStr.len == 0:
      raise newAideError("invalid", "id must be the id of a control, as " &
        "the sensor ui lists them.")
    if tag.len > 80:
      raise newAideError("invalid", "tag must be at most 80 characters.")
    try:
      if setting:
        queueUiSet(id.getStr, args{"value"}, tag)
      else:
        queueUiPress(id.getStr, tag)
    except UiError as problem:
      raise newAideError(problem.kind, problem.msg & " The screen is " &
        cogentScreen & ".")
    %*{"id": id.getStr, "queued": true}

  proc followUi() =
    ## Once a frame: ends the frame for the controls' registry, and turns
    ## what happened to an action and a change of screen into events.
    uiElementsOn = true
    rollUiElements()
    if uiTagFrames > 0:
      dec uiTagFrames
      if uiTagFrames == 0:
        uiTag = ""
    for outcome in takeUiOutcomes():
      postReplayEvent(
        if outcome.applied: "ui_action_applied" else: "ui_action_missed",
        outcome.tag, %*{"id": outcome.id})
      if outcome.applied:
        # The screen it leads to is drawn a frame or two later.
        uiTag = outcome.tag
        uiTagFrames = 4
    if cogentScreen != screenSeen:
      postReplayEvent("screen_changed", uiTag,
        %*{"from": screenSeen, "to": cogentScreen})
      screenBefore = screenSeen
      screenSeen = cogentScreen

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
    var problem = checkView(args)
    if problem.len == 0:
      # A GIF given as data is decoded now, so one that cannot be shown is
      # refused here. One given by address is fetched after the answer.
      problem = showGifs(args)
    if problem.len > 0:
      raise newAideError("invalid", problem)
    view = args
    viewNews = true
    inc viewRevision
    %*{"shown": true}

  proc registerPlay(link: AideLink) =
    ## The policies the cogent plays with, the bot seats they play on, and
    ## the match.
    let
      text = %*{"type": "string"}
      whole = %*{"type": "integer", "minimum": 0}
      seatArg = %*{"type": "integer", "minimum": 0,
        "description": "A bot seat this client runs, by its player index, " &
          "as bot_seats lists them."}
      printed = %*{"type": "object", "properties": {
        "seat": {"type": "integer", "minimum": 0,
          "description": "The bot seat whose program wrote it."},
        "tick": {"type": "integer", "minimum": 0,
          "description": "The simulation tick it was written on."},
        "text": text},
        "required": ["seat", "tick", "text"]}
      globals = %*{"type": "object",
        "description": "Each scalar by name: an integer, a number, or " &
          "a string under a name ending in $.",
        "additionalProperties": {"type": ["integer", "number", "string"]}}
      arrays = %*{"type": "object",
        "description": "Each array's first elements, by name.",
        "additionalProperties": {"type": "array"}}
      botSeat = %*{"type": "object", "properties": {
        "seat": {"type": "integer", "minimum": 0,
          "description": "Its player index: what you give as seat."},
        "player": text,
        "state": {"enum": ["running", "stopped", "idle"],
          "description": "idle has no program."},
        "error": {"type": "string",
          "description": "Why the game stopped it."},
        "name": {"type": "string",
          "description": "The policy of yours it runs. Absent for any " &
            "other program."},
        "version": {"type": "integer", "minimum": 1},
        "unread": whole}, "required": ["seat", "player", "state", "unread"]}
      policy = %*{"type": "object", "properties": {"name": text,
        "version": {"type": "integer", "minimum": 1},
        "source": text}, "required": ["name", "version"]}
    discard link.actuator("submit_policy",
      "Stores a policy for the user to put on a bot seat: BASIC source " &
        "under a name, or edits to the source stored under that name. A " &
        "new name adds it to the bot policies the user picks from when " &
        "setting up a match, a stored name replaces it there, and every " &
        "bot seat this client runs that plays the version before gets the " &
        "new one, with its globals and arrays. With a seat, that bot seat " &
        "gets it too, whatever it ran. Refused as invalid when it does not " &
        "compile and as failed when the game stops it in a 48-tick trial: " &
        "then nothing is stored and no seat changes.",
      submitPolicy,
      args = %*{"type": "object", "properties": {
        "name": {"type": "string", "minLength": 1, "maxLength": 64,
          "description": "Printable text of up to 64 bytes."},
        "seat": {"type": "integer", "minimum": 0,
          "description": "A bot seat this client runs, as bot_seats lists " &
            "them, to put the policy on now. Leave out to store it and " &
            "update only the seats that already run it."},
        "source": {"type": "string", "minLength": 1,
          "description": "One file of BASIC, like players/base.bas. " &
            "Send this or edits."},
        "edits": {"type": "array", "minItems": 1,
          "description": "Replacements applied in order to the source " &
            "stored under this name, in place of source.",
          "items": {"type": "object", "properties": {
            "old": {"type": "string", "minLength": 1,
              "description": "Text that occurs exactly once."},
            "new": text}, "required": ["old", "new"]}}},
        "required": ["name"]},
      returns = %*{"type": "object", "properties": {"name": text,
        "version": {"type": "integer", "minimum": 1},
        "seats": {"type": "array", "items": whole,
          "description": "The bot seats that now run this version. Empty " &
            "when no seat ran the policy and you gave none."}},
        "required": ["name", "version", "seats"]})
    discard link.actuator("steer_policy",
      "Sends text to the program on a bot seat this client runs: a way to " &
        "steer a policy of yours without new code. The game puts it in the " &
        "seat's inbox as it is, and the program reads it with " &
        "pullMailbox$() and makes of it what it was written to.",
      steerPolicy,
      args = %*{"type": "object", "properties": {
        "text": {"type": "string", "minLength": 1,
          "maxLength": MaxChatBytes,
          "description": "Anything the policy you wrote can read."},
        "seat": seatArg},
        "required": ["seat", "text"]},
      returns = %*{"type": "object", "properties": {
        "seat": {"type": "integer", "minimum": 0},
        "unread": {"type": "integer", "minimum": 0,
          "description": "Messages waiting in the seat's inbox, this " &
            "one included."}},
        "required": ["seat", "unread"]})
    discard link.sensor("policies",
      "The policies you stored with submit_policy, which the user picks " &
        "from for a bot seat. With a name, that one and its source.",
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
          "description": "In a networked match this client runs only the " &
            "bots the user owns in the room."}},
        "required": ["in_match"]})
    discard link.sensor("policy_state",
      "What the program on a bot seat this client runs holds in its " &
        "globals and arrays: what it knows of the match. A program sees " &
        "the map and you do not, so this is how you see it.",
      pull = aidePull(readState, args = %*{"type": "object", "properties": {
        "seat": seatArg,
        "names": {"type": "array", "items": text,
          "description": "Globals and arrays to read. Leave out for " &
            "every one the program has."},
        "limit": {"type": "integer", "minimum": 0, "maximum": MaxStateItems,
          "description": "The most elements of each array. 64 when left " &
            "out."}}, "required": ["seat"]}),
      value = %*{"type": "object", "properties": {
        "seat": {"type": "integer", "minimum": 0},
        "name": {"type": "string",
          "description": "The policy of yours the seat runs, with its " &
            "version. Absent for any other program."},
        "version": {"type": "integer", "minimum": 1},
        "tick": {"type": "integer", "minimum": 0,
          "description": "The simulation tick this was read on."},
        "decisions": {"type": "integer", "minimum": 0,
          "description": "Ticks this program has run in this match."},
        "last_instructions": whole, "last_work": whole,
        "globals": globals,
        "arrays": arrays,
        "cut": {"type": "object",
          "description": "The full length of each array cut short.",
          "additionalProperties": whole},
        "omitted": {"type": "array", "items": text,
          "description": "Names left out of a reading that grew too " &
            "large. Ask for them by name."},
        "unknown": {"type": "array", "items": text,
          "description": "Names asked for that the program does not have."}},
        "required": ["seat", "tick", "globals", "arrays"]})
    printsSensor = link.sensor("policy_prints",
      "Each line the program of a bot seat this client runs writes with " &
        "PRINT, as it writes it, with its seat: how a policy gets your " &
        "attention.",
      subscribe = aideEvents(PushMs),
      value = printed)
    seatsSensor = link.sensor("bot_seats",
      "The bot seats this client runs in the match on screen, whose " &
        "programs you can read, tell and replace by seat: every bot of a " &
        "local match, and in a networked match the bots this user owns. A " &
        "seat that runs a policy of yours has its name and version.",
      subscribe = aideState(PushMs, readSeats),
      pull = aidePull(proc(args: JsonNode): JsonNode = readSeats()),
      value = %*{"type": "object", "properties": {
        "seats": {"type": "array", "items": botSeat}}, "required": ["seats"]})
    seatStatesSensor = link.sensor("bot_seat_states",
      "What the program of each bot seat this client runs holds in its " &
        "globals and arrays, pushed as the match goes on. To read one seat " &
        "now, or one name, pull policy_state with a seat.",
      subscribe = aideState(SeatStatesPushMs,
        proc(): JsonNode = seatStates(StateItems)),
      value = %*{"type": "object", "properties": {
        "seats": {"type": "array", "items": {"type": "object", "properties": {
          "seat": {"type": "integer", "minimum": 0},
          "tick": {"type": "integer", "minimum": 0},
          "globals": globals, "arrays": arrays,
          "omitted": {"type": "array", "items": text,
            "description": "Names left out because the seats together " &
              "hold too much. Pull policy_state with the seat and names."},
          "too_large": {"type": "boolean",
            "description": "This seat's state did not fit and is left " &
              "out whole. Pull policy_state with the seat and names."}},
          "required": ["seat", "tick", "globals", "arrays"]}}},
        "required": ["seats"]})
    discard link.actuator("watch_seat",
      "Picks the bot seat whose view the sensor bot_view pushes: one this " &
        "client runs, as bot_seats lists them. `seat: null` stops. A new " &
        "match starts with no seat watched.",
      watchSeatAct,
      args = %*{"type": "object", "properties": {
        "seat": {"type": ["integer", "null"], "minimum": 0}},
        "required": ["seat"]},
      returns = %*{"type": "object", "properties": {
        "seat": {"type": ["integer", "null"]}}})
    viewSensor = link.sensor("bot_view",
      "Everything the policy on one bot seat this client runs observes, " &
        "fog included: `data` is the host data by its BASIC name (gold, " &
        "wood, foodUsed, homeX, enemyPlayer and the rest), `entities` is " &
        "every entry of its snapshot as a row whose columns `fields` " &
        "names, and `neighbors`, `pings`, `poison_clouds`, `projectiles`, " &
        "`mailbox` (unread messages, left for the policy), `research` and " &
        "`mana` (own casters, by unit id, as [mana, maximum]) are what it " &
        "may ask the host for. Subscribed to, it is the seat watch_seat " &
        "picked, or `seat: null` with none. Pulled with a `seat`, it is " &
        "that seat now. Entities that do not fit are left off the end and " &
        "counted in `cut`. " & viewLegend(),
      subscribe = aideState(PushMs, watchedView),
      pull = aidePull(readView, args = %*{"type": "object", "properties": {
        "seat": seatArg}}),
      value = %*{"type": "object", "properties": {
        "seat": {"type": ["integer", "null"]},
        "tick": whole,
        "paused": {"const": "history",
          "description": "The user is looking back in the match."},
        "data": {"type": "object", "additionalProperties": {
          "type": "integer"}},
        "fields": {"type": "array", "items": text},
        "entities": {"type": "array", "items": {"type": "array",
          "items": {"type": "integer"}}},
        "cut": whole}, "required": ["seat"]})
    discard link.sensor("bot_map",
      "The map as the policy on one bot seat this client runs can ask " &
        "about it tile by tile: `size`, and the grids `passable`, " &
        "`explored` and `visible`, each one string of size * size " &
        "characters, 1 or 0, row by row from y = 0, so tile (x, y) is at " &
        "y * size + x.",
      pull = aidePull(readMap, args = %*{"type": "object", "properties": {
        "seat": seatArg}, "required": ["seat"]}),
      value = %*{"type": "object", "properties": {
        "seat": whole, "tick": whole, "size": whole, "passable": text,
        "explored": text, "visible": text},
        "required": ["seat", "tick", "size", "passable", "explored",
          "visible"]})

  proc registerUi(link: AideLink) =
    ## The screen the user is on and its controls, to see and to use.
    let
      text = %*{"type": "string"}
      tag = %*{"type": "string", "maxLength": 80}
      queued = %*{"type": "object", "properties": {"id": text,
        "queued": {"type": "boolean"}}, "required": ["id", "queued"]}
    screenSensor = link.sensor("screen",
      "The screen the user is on, and the one before it. A change is also " &
        "the event screen_changed on client_events.",
      subscribe = aideState(PushMs, readScreen),
      pull = aidePull(proc(args: JsonNode): JsonNode = readScreen()),
      value = %*{"type": "object", "properties": {
        "screen": {"enum": CogentScreens},
        "previous": {"enum": CogentScreens}}, "required": ["screen"]})
    uiSensor = link.sensor("ui",
      "The controls on the user's screen that you may use, in the order " &
        "they are drawn: each has an `id`, a `kind` (button, text, select, " &
        "slider or toggle), `enabled`, usually a `label`, and for a field " &
        "its `value`, with a select's `options` or a slider's `minimum`, " &
        "`maximum` and `step`. A control under an open dialog is not " &
        "enabled. The multiplayer screens, the user's own controls in a " &
        "match and this chat panel list nothing.",
      subscribe = aideState(PushMs, readUi),
      pull = aidePull(proc(args: JsonNode): JsonNode = readUi()),
      value = %*{"type": "object", "properties": {
        "screen": {"enum": CogentScreens},
        "elements": {"type": "array", "items": {"type": "object",
          "properties": {"id": text, "label": text,
            "kind": {"enum": ["button", "text", "select", "slider",
              "toggle"]},
            "enabled": {"type": "boolean"},
            "options": {"type": "array", "items": text}},
          "required": ["id", "kind", "enabled"]}}},
        "required": ["screen", "elements"]})
    discard link.actuator("ui_press",
      "Presses a button on the user's screen, by its id in the sensor ui, " &
        "as the user's click would. The answer means it is queued: the " &
        "event ui_action_applied follows when the button took it, or " &
        "ui_action_missed when the screen changed first. Refused as " &
        "not_found when no such control is on screen, forbidden when it " &
        "is disabled, busy while another action waits.",
      proc(args: JsonNode): JsonNode = useUi(args, setting = false),
      args = %*{"type": "object", "properties": {"id": text, "tag": tag},
        "required": ["id"]},
      returns = queued)
    discard link.actuator("ui_set",
      "Sets a field on the user's screen, by its id in the sensor ui: a " &
        "string for a text field, one of its options for a select, a " &
        "number in its range and a whole number of steps from its value " &
        "for a slider, true or false for a toggle. Queued and answered " &
        "as ui_press is.",
      proc(args: JsonNode): JsonNode = useUi(args, setting = true),
      args = %*{"type": "object", "properties": {"id": text, "tag": tag,
        "value": {"type": ["string", "number", "boolean"]}},
        "required": ["id", "value"]},
      returns = queued)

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
    discard link.sensor("opponents",
      "The league policies already downloaded, at most 200. Your own " &
        "policies are under the sensor policies.",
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
            "progress", "code", "divider", "button", "gif"]}},
            "required": ["type"]}}},
        "required": ["version", "body"]},
      returns = %*{"type": "object",
        "properties": {"shown": {"type": "boolean"}}})
    discard link.sensor("view_gifs",
      "How each GIF of the view on show is doing, in the view's order. A " &
        "GIF given by `url` is fetched after `display_view` answers, so " &
        "pull this to learn whether it arrived.",
      pull = aidePull(proc(args: JsonNode): JsonNode = gifsJson()),
      value = %*{"type": "object", "properties": {"gifs": {"type": "array",
        "items": {"type": "object", "properties": {
          "source": {"type": "string",
            "description": "The GIF's `url`, or `data`."},
          "state": {"enum": ["loading", "ready", "failed"]},
          "error": {"type": "string"},
          "width": {"type": "integer"}, "height": {"type": "integer"},
          "frames": {"type": "integer"},
          "seconds": {"type": "number",
            "description": "How long one run through the frames takes."}},
          "required": ["source", "state"]}}}, "required": ["gifs"]})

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
    cogent.link.registerUi()
    cogent.link.registerReplays()
    cogent.link.registerPanel()
    todosSeen = todosRevision()

proc cogentAvailable*(): bool =
  ## True in a build that can connect to a cogent.
  defined(cogent)

proc startCogent*(live = true) =
  ## Loads the account and the to-do list, and connects when a credential
  ## is there. `live = false` (capture runs) loads nothing and never
  ## connects.
  when defined(cogent):
    if account != nil:
      return
    account = newSoftmaxAccount(AppName, live)
    account.openBrowser = proc(url: string) = openUrl(url)
    offline = not live
    if not live:
      return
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

proc pumpCogent*(game: Game = nil, playerSeat = -1,
    session: NetworkMatch = nil) =
  ## Moves the sign-in, the connection and replay downloads along, and
  ## follows the bot seats this client runs. Called every frame: with the
  ## match in one, and its session when it is networked, and with none in
  ## the menus.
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
    watchSeats(game, session)
    pumpReplays(account.token, account.player)
    pumpOpponents(account.token)
    pumpGifs()
    followUi()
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
    for line in takeSeatPrints():
      printsSensor.emit(wire line)
    seatsSensor.changed()
    seatStatesSensor.changed()
    viewSensor.changed()
    screenSensor.changed()
    uiSensor.changed()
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
  if view != nil:
    discard showGifs(view)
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

proc cogentBotSeats*(): JsonNode =
  ## The bot seats this client runs, as the bot_seats sensor lists them,
  ## for the context of a message to the cogent.
  wire(SeatList(seats: botSeats()))["seats"]

proc cogentPlan*(): JsonNode =
  ## The cogent's to-do list for this game, and what it is doing now, as a
  ## view the panel draws.
  if scriptedPlan != nil:
    return scriptedPlan
  planView(todosJson(), cogentActivity())
