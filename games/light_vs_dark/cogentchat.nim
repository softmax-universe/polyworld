## The player's cogent beside a Light vs Dark match. It is a side channel:
## what is typed to the cogent and what it answers never enters the
## simulation, the room or the replay, and no other player sees it.
##
## The cogent can also play. This file registers what the game offers it: an
## actuator to submit a policy, a BASIC program like the game's own bots,
## which `cogentpilot` runs on the player's seat, and sensors for the match,
## for how the policy is doing and for the policies the game holds.
##
## The connection exists only in builds made with `-d:cogent`. In any other
## build these procs do nothing, so their callers need no conditions.

import std/strutils
import sim

when defined(cogent):
  import std/json
  import windy, jsony
  import polyworld/[cogents, configs]
  import cogentpilot

  const
    AppName = "Polyworld LvD"
    PoliciesFile = "cogent_policies.json"
    App = AideApp(id: "polyworld-lvd", name: "Light vs Dark", kind: "game")
    # The Light vs Dark coworld on Softmax, by one upload of it, and its
    # league. The cogent knows the game behind the upload, so a later upload
    # continues what it learned; name a newer one here when there is reason.
    Coworld = AideCoworld(id: "cow_df328753-1c28-4c60-a0ce-de4f490f0dd0",
      league: "league_c2fa3bf9-72bd-4b46-89a5-f88261136449")
    # The fastest the match and the policy's status are pushed. A match
    # ticks 24 times a second.
    PushMs = 250
    Guide = """
Light vs Dark is a real-time strategy game on the Polyworld engine. Your user is playing it on their own machine, signed in to their Softmax account. It is the game of this coworld.

## Chat
During a match the user opens the game chat with Enter and types `/cogent <message>`. Other players and the game's bots never see it, and it is not in the replay.
- What you say appears in the user's own chat feed, tagged `Cogent`. The feed is narrow and shows five lines, so answer in one or two short sentences of plain text. Markdown, links and images are not rendered.
- A message of yours that asks is shown the same way, and the user's next `/cogent` message is its answer.
- No context comes with a message: read the sensors below to see what the user sees. The game never writes a message for the user.

## Playing: submit a policy
You cannot move a unit with a message. You play by giving the game a policy with the actuator `submit_policy`, which takes a `name` and a `source`: one file of BASIC, the same language and host functions as this coworld's players. Start from the coworld's `players/base.bas`, whose first comment block lists every value, query and command, and read the coworld's guide and `docs/scripting.md`.
- A new name creates a policy. A name the game holds replaces that policy. The result gives the `name` and its `version`: 1, then one more with each replacement.
- The game compiles the source, then plays it for 48 ticks in a scratch match, before it takes it. Source that does not compile is refused as `invalid` with the compiler's message, which has the line and column. Source the game stops during the trial is refused as `failed`, with why. Either way what the game held before stays in force.
- The policy you submitted last is the one that runs. It runs on the user's own seat, from its first line, on every simulation tick, 24 a second, in local matches only: in a networked match the game holds it and does not run it. It takes the seat in the match under way from the next frame, and in each later match, and the game keeps it across restarts.
- Each tick has a budget of 300,000 instructions and 400,000 work units. Globals and arrays persist between ticks. Exceeding the budget, or any runtime error, stops the policy for the rest of the match, until you submit again.
- You share the seat with the user, who is playing with the mouse at the same time. An order from the policy replaces a unit's current orders, the user's included. So command idle units (`obsIdle(i) = 1`) unless the user asks for more, and do what the user asked for rather than playing the whole game for them.
- The user can switch your policy off and on with `/cogent off` and `/cogent on`. That switch is theirs: you have no actuator for it.

## Seeing what happens
- `match`, to subscribe to or pull: whether a match is on (`in_match`) and, in one, its `tick`, the user's `seat` (their player index) and `player` name, every player's name by index in `players`, and whether it is `networked`.
- `policy_status`, to subscribe to or pull: the `state` of the policy that runs, with its `name` and `version`. The states are `none` (you have submitted nothing), `held` (no local match is on for it to run in), `running`, `off` (the user switched it off) and `stopped`. When it is `stopped`, `error` says why. `decisions` counts the ticks it has run in this match, `last_instructions` and `last_work` say how much of the budget the last tick used, and `prints` holds the last lines it wrote with `PRINT`. This is where to look when a policy stops or seems to do nothing: subscribe to it, or pull it a moment after you submit.
- `policies`, to pull: every policy the game holds, each with its `version` and whether it is the `active` one. With a `name`, that policy and its `source`.
"""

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
    cogent: Cogent
    held: seq[HeldPolicy] ## Oldest submission first. The last one runs.
    match: Game ## The match on screen, or nil.
    seat: int
    matchSensor, statusSensor: AideSensor

  proc save() =
    ## Keeps what the cogent submitted, and the player's switch, for the
    ## next run of the game.
    try:
      setConfig(AppName, PoliciesFile,
        Saved(off: pilotOff(), policies: held).toJson())
    except CatchableError:
      discard

  proc submitPolicy(args: JsonNode): JsonNode =
    ## The actuator: checks a policy, holds it and puts it to work. A
    ## refusal leaves what was held in force, and tells the cogent why.
    let
      name = args{"name"}.getStr
      source = args{"source"}.getStr
    if name.len notin 1 .. 64:
      raise newAideError("invalid", "name must be 1 to 64 characters.")
    var
      kind = "invalid"
      problem = compileProblem(source)
    if problem.len == 0:
      kind = "failed"
      problem = trialProblem(source)
    if problem.len > 0:
      cogent.notice("Your cogent sent a policy this game cannot run. It " &
        "has been told why: " & problem)
      raise newAideError(kind, problem)
    var policy = HeldPolicy(name: name, text: source, version: 1)
    for index, before in held:
      if before.name == name:
        policy.version = before.version + 1
        held.delete(index)
        break
    held.add policy
    setPilot(name, source, policy.version)
    save()
    cogent.notice("Your cogent's policy " & name & " is now version " &
      $policy.version & ".")
    %*{"name": name, "version": policy.version}

  proc readPolicies(args: JsonNode): JsonNode =
    ## The policies sensor: what is held, or one policy with its source.
    proc entry(index: int): JsonNode =
      %*{"name": held[index].name, "version": held[index].version,
        "active": index == held.high}
    if args{"name"} != nil:
      for index, policy in held:
        if policy.name == args{"name"}.getStr:
          result = entry(index)
          result["source"] = %policy.text
          return
      raise newAideError("not_found",
        "The game holds no policy named " & $args{"name"} & ".")
    let listed = newJArray()
    for index in 0 .. held.high:
      listed.add entry(index)
    %*{"policies": listed}

  proc readMatch(): JsonNode =
    ## The match sensor: what is on screen, as far as a policy's author
    ## needs it. A replay is not a match that is on.
    result = %*{"in_match": false}
    if match == nil or match.world == nil or match.replayMode:
      return
    let players = newJArray()
    for index, player in match.config.players:
      players.add %player.displayName(index)
    result = %*{"in_match": true, "tick": match.world.tick,
      "players": players, "networked": match.networked}
    if seat in 0 ..< players.len:
      result["seat"] = %seat
      result["player"] = players[seat]

  proc register() =
    ## What the game offers the cogent. The schemas are the cogent's guide
    ## to each reading and each argument.
    let
      text = %*{"type": "string"}
      whole = %*{"type": "integer", "minimum": 0}
      policy = %*{"type": "object", "properties": {"name": text,
        "version": {"type": "integer", "minimum": 1},
        "active": {"type": "boolean",
          "description": "This is the policy that runs."},
        "source": text}, "required": ["name", "version", "active"]}
      link = cogent.link
    discard link.actuator("submit_policy",
      "Gives the game a policy to run on the user's seat: BASIC source " &
        "under a name. A new name creates it, a held name replaces it. " &
        "Refused as invalid when it does not compile and as failed when " &
        "the game stops it in a 48-tick trial.",
      submitPolicy,
      args = %*{"type": "object", "properties": {
        "name": {"type": "string", "minLength": 1, "maxLength": 64},
        "source": {"type": "string", "minLength": 1,
          "description": "One file of BASIC, like players/base.bas."}},
        "required": ["name", "source"]},
      returns = %*{"type": "object", "properties": {"name": text,
        "version": {"type": "integer", "minimum": 1}},
        "required": ["name", "version"]})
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
          "description": "A policy does not run in a networked match."}},
        "required": ["in_match"]})
    statusSensor = link.sensor("policy_status",
      "How the policy that runs is doing: its state, why it stopped, what " &
        "it used of its budget, and what it printed.",
      subscribe = aideState(PushMs, pilotStatus),
      pull = aidePull(proc(args: JsonNode): JsonNode = pilotStatus()),
      value = %*{"type": "object", "properties": {
        "state": {"enum": ["none", "held", "running", "off", "stopped"]},
        "name": text,
        "version": {"type": "integer", "minimum": 1},
        "error": {"type": "string",
          "description": "Why it stopped, when the state is stopped."},
        "decisions": {"type": "integer", "minimum": 0,
          "description": "Ticks it has run in this match."},
        "last_instructions": whole, "last_work": whole,
        "prints": {"type": "array", "items": text,
          "description": "The last lines it wrote with PRINT."}},
        "required": ["state"]})

proc startCogent*() =
  ## Starts connecting with the credential `softmax login` saved.
  when defined(cogent):
    if cogent != nil:
      return
    cogent = connectCogent(App, Guide, Coworld)
    register()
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

proc pumpCogent*(game: Game = nil, playerSeat = -1) =
  ## Moves the connection along and keeps the cogent's policy running on
  ## the player's seat. Called every frame: with the match in one, and with
  ## none in the menus.
  when defined(cogent):
    if cogent == nil:
      return
    match = game
    seat = playerSeat
    for told in steer(game, playerSeat):
      cogent.notice(told)
    # Hints: each is read again only while the cogent is subscribed, and no
    # more often than it asked.
    matchSensor.changed()
    statusSensor.changed()
    cogent.pump()

proc closeCogent*() =
  when defined(cogent):
    cogent.close()
    cogent = nil
    match = nil

proc sayToCogent*(text: string): string =
  ## Sends the player's message. Returns what to tell them when it cannot be
  ## delivered right now, or "".
  when defined(cogent):
    if cogent == nil:
      return "Not connected to a cogent."
    cogent.say(text)
    if not cogent.connected:
      return cogent.status & " Your message will be sent when it connects."
  else:
    "This build has no cogent. Build with -d:cogent."

proc switchCogentPolicy*(on: bool): string =
  ## The player's `/cogent on` and `/cogent off`. Returns what to tell them.
  when defined(cogent):
    result = switchPilot(on)
    if cogent != nil:
      save()
  else:
    "This build has no cogent. Build with -d:cogent."

proc wrapped(text: string, width = 58, most = 8): seq[string] =
  ## Breaks a reply into feed lines: the feed shows one fitted line each.
  for paragraph in text.splitLines():
    var line = ""
    for word in strutils.splitWhitespace(paragraph):
      if line.len > 0 and line.len + 1 + word.len > width:
        result.add line
        line = ""
      if line.len > 0:
        line.add ' '
      line.add word
    if line.len > 0:
      result.add line
  if result.len > most:
    result.setLen(most)
    result[^1].add " ..."

proc takeCogentLines*(): seq[tuple[mine: bool, text: string]] =
  ## What the cogent said, and what there is to say about the connection and
  ## its policy, since the last call, already broken into feed lines. A line
  ## that is `mine` is the player's own, said before the game started or
  ## somewhere else: what they type here is in the feed already.
  when defined(cogent):
    for line in cogent.takeLines():
      for text in wrapped(line.text):
        result.add (line.kind == PlayerSaid, text)
