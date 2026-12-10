## A policy steering the local player's own units: a BASIC program, the same
## kind the game's bots are, running on the human's seat beside the human.
##
## It runs in a local match, and in a networked one whose room allows cogent
## policies. There it runs on its player's machine only and its orders go to
## the relay as the player's own do. Either way the match's tape says while
## a policy steers the seat (`announcePolicy`), for the other players to see.
##
## The player's cogent writes it and submits it (see `cogentchat`). Nothing
## here knows about the cogent: a pilot is a name, a version and a source.
## Its commands go through the path every bot's do, so a match records them
## like any others and a replay needs no source.
##
## What the policy says is kept too: every PRINT line and every ANNOTATE
## record of a match, with the tick, as JSON lines. A replay holds orders
## only, so the log is saved beside each replay of the match, as
## `<replay name>.policy.jsonl` (`PolicyLogExt`).
##
## A pilot is steered while it runs in two ways (docs/cogents.md).
## Text its author sends goes into its seat's inbox, for the policy to pull
## and read as it likes. And a new version of the policy that is running
## takes over with the old one's globals and arrays.
##
## Those globals are what its author sees of the match: `pilotState` reads
## them back, and each line it prints is handed on with its tick.

import std/[json, options, os, strutils]
import bassy
import polyworld/[annotations, mailboxes, policyhosts]
import bots, content, maps, mappings, sim, replays, replaylibraries

const
  MaxPrintLines = 12
  MaxPrintLength = 200
  MaxFreshPrints = 256
  TrialTicks = 48 ## Two seconds of a match.
  MaxLogBytes = 4 * 1024 * 1024
    ## The most one match's log holds. Annotations have their own limit, the
    ## hosted game's: 1000 records or 2 MiB a match.
  MaxLogLine = 2000 ## The most of one PRINT line that is kept.

type PilotPrint* = object
  ## A line the policy wrote with PRINT, and the tick it wrote it on.
  tick*: int
  text*: string

type PilotStatus* = object
  ## How the policy is doing. What does not apply is none: a policy that is
  ## not loaded in a match has run no decisions.
  state*: string ## none, held, running, off or stopped.
  name*: Option[string]
  version*: Option[int]
  error*: Option[string] ## Why it stopped.
  decisions*, lastInstructions*, lastWork*: Option[int]
  prints*: Option[seq[PilotPrint]]
  logLines*: Option[int] ## Lines in the match's log, when it has any.
  annotations*: Option[int] ## ANNOTATE records among them.

type Pilot = object
  name, source: string
  version: int
  off: bool       ## The player's switch.
  game: Game      ## The match the pilot was last put into.
  playerSeat: int ## The player's seat in `game`.
  seat: int       ## The seat the policy was loaded on.
  loaded: string  ## The name and version loaded for `game`, or "".
  loadedName: string
  loadedVersion: int
  brain: OverlordVm ## What is loaded: on the seat, or kept beside it while
                    ## the player has it switched off.
  fault: string   ## Why it stopped, once it has.
  networkTold: bool
  said: bool      ## What the other players were last told: a policy steers.
  saidTick: int32
  heard: bool     ## The match's tape agrees with `said`.
  prints: seq[PilotPrint]
  fresh: seq[PilotPrint] ## Printed since `takePilotPrints`.
  line: string
  log: seq[string]
    ## The match's log, oldest first: one JSON object a line.
  logBytes: int
  logFull: bool
  annotated: int ## The ANNOTATE records the match's log holds.
  sink: AnnotationSink
    ## Takes what the policy annotates in this match.

var pilot: Pilot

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
        "No edit was applied. Pull the policy's source to see what is held.")
    result = result.replace(old, edit["new"].getStr)

proc setPilot*(name, source: string, version: int) =
  ## Makes this policy the one that steers, from the next frame on.
  pilot.name = name
  pilot.source = source
  pilot.version = version
  # What stopped the one before, and what it printed, say nothing of this
  # one.
  pilot.fault = ""
  pilot.prints.setLen(0)
  pilot.line = ""

proc resetPilot*() =
  ## Forgets the policy and the switch.
  pilot = Pilot()

proc pilotName*(): string = pilot.name

proc tellPilot*(text: string): string =
  ## Puts `text` in the inbox of the player's seat, for the policy there to
  ## pull and read as it likes. It arrives as a direct message from the seat
  ## itself, which no other player can send. Returns "" when it is in the
  ## inbox, else why it is not.
  ##
  ## This is not chat: nothing is recorded or relayed. And the inbox is the
  ## seat's, so text sent while the policy is off or stopped waits there.
  if text.len == 0 or text.len > MaxChatBytes:
    return "text must be 1 to " & $MaxChatBytes & " bytes."
  if pilot.game == nil:
    return "No match a policy runs in is on, so there is none to tell. The " &
      "match sensor says when one is."
  template inbox(): untyped = pilot.game.inboxes[pilot.playerSeat]
  if inbox == nil:
    inbox = newMailbox()
  if not inbox.push(int32(pilot.playerSeat), text):
    return "The policy's inbox is full: " & $MaxMailboxMessages &
      " messages wait unread. A policy reads them with pullMailbox$()."

proc pilotUnread*(): int =
  ## How many messages wait in the inbox of the player's seat.
  if pilot.game != nil and pilot.game.inboxes[pilot.playerSeat] != nil:
    result = pilot.game.inboxes[pilot.playerSeat].count

proc pilotOff*(): bool = pilot.off

proc switchPilot*(on: bool): string =
  ## The player's switch. Returns what to tell them.
  pilot.off = not on
  if pilot.name.len == 0:
    "Your cogent has sent no policy yet."
  elif on:
    "Your cogent's policy " & pilot.name & " is on."
  else:
    "Your cogent's policy " & pilot.name & " is off. /cogent on starts it."

proc tick(): int =
  if pilot.game != nil and pilot.game.world != nil: pilot.game.world.tick.int
  else: 0

proc record(line: string) =
  ## Adds one JSON line to the match's log, until the log is full.
  if pilot.logFull:
    return
  if pilot.logBytes + line.len > MaxLogBytes:
    pilot.logFull = true
    pilot.log.add $(%*{"time": tick(), "full": "The log is full. Nothing " &
      "after this tick was kept."})
    return
  pilot.log.add line
  pilot.logBytes += line.len + 1

proc annotated(line: string) =
  ## Keeps one accepted ANNOTATE record, as the hosted game writes it.
  if not pilot.logFull:
    inc pilot.annotated
  record(line.strip())

proc printed(event: PrintEvent) =
  ## Keeps every PRINT line in the match's log, and the last few for the
  ## policy's author to read with a message.
  case event.kind
  of TextPrint: pilot.line.add event.text
  of ValuePrint: pilot.line.add $event.value
  of FixedPrint: pilot.line.add $event.fixedValue
  of NewlinePrint:
    if pilot.prints.len >= MaxPrintLines:
      pilot.prints.delete(0)
    let line = PilotPrint(tick: tick(),
      text: pilot.line[0 ..< min(pilot.line.len, MaxPrintLength)])
    pilot.prints.add line
    # Nobody may be taking these: keep no more than a reader could want.
    if pilot.fresh.len >= MaxFreshPrints:
      pilot.fresh.delete(0)
    pilot.fresh.add line
    record($(%*{"time": tick(),
      "print": pilot.line[0 ..< min(pilot.line.len, MaxLogLine)]}))
    pilot.line = ""

proc takePilotPrints*(): seq[PilotPrint] =
  ## The lines the policy printed since the last call, oldest first.
  result = move pilot.fresh
  pilot.fresh = @[]

proc recorded(data: ReplayData): bool =
  ## True for a replay of the match the log is of: the same map, and the
  ## same state at the replay's last tick.
  if pilot.game == nil or pilot.game.recorder == nil:
    return
  let match = pilot.game.recorder.data
  data.header.setup.mapSeed == match.header.setup.mapSeed and
    data.hashes.len <= match.hashes.len and
    (data.hashes.len == 0 or data.hashes[^1] == match.hashes[data.hashes.len - 1])

proc savePolicyLog*(replayPath: string, data: ReplayData): string =
  ## Saves the log of the match a replay was recorded from beside the
  ## replay, and returns the log's path, or "" when there is none to save.
  if pilot.log.len == 0 or not data.recorded:
    return
  result = replayPath.changeFileExt(PolicyLogExt)
  writeFile(result, pilot.log.join("\n") & "\n")

replaySaved = proc(path: string, data: ReplayData) =
  # The replay is saved either way: a log that cannot be is only missing.
  try:
    discard savePolicyLog(path, data)
  except IOError, OSError:
    discard

proc steer*(game: Game, seat: int): seq[string] =
  ## Keeps the right policy running for `seat` in `game`. Call it every frame
  ## of a match. Returns what there is to tell the player.
  if game == nil or game.world == nil or game.replayMode or
      (game.networked and not game.cogentPolicies) or
      seat notin 0 ..< game.brains.len:
    # Nothing here for the policy to steer: it is held, not running. Why it
    # stopped, and what it printed, stay readable until the next match.
    if pilot.game != nil and pilot.game == game and pilot.brain != nil and
        pilot.seat in 0 ..< game.brains.len and
        game.brains[pilot.seat] == pilot.brain:
      # The player left the seat with the match still on.
      game.brains[pilot.seat] = nil
    pilot.game = nil
    pilot.playerSeat = -1
    pilot.loaded = ""
    pilot.brain = nil
    # A networked match runs a policy only where its room allows them.
    if game != nil and game.world != nil and game.networked and
        not game.replayMode and seat in 0 ..< game.brains.len and
        pilot.name.len > 0 and not pilot.networkTold:
      pilot.networkTold = true
      result.add "This room does not allow cogent policies, so yours is " &
        "held and not running."
    return
  if pilot.game != game:
    # A new match starts with no controller on this seat.
    pilot.game = game
    pilot.networkTold = false
    pilot.said = false
    pilot.heard = true
    pilot.loaded = ""
    pilot.brain = nil
    pilot.fault = ""
    pilot.prints.setLen(0)
    pilot.line = ""
    pilot.log.setLen(0)
    pilot.logBytes = 0
    pilot.logFull = false
    pilot.annotated = 0
    pilot.sink = newAnnotationSink(annotated)
  pilot.playerSeat = seat
  let
    wanted =
      if pilot.name.len == 0: "" else: pilot.name & ":" & $pilot.version
    seated = pilot.brain != nil and game.brains[pilot.seat] == pilot.brain
  if pilot.off or wanted.len == 0:
    # The player's switch takes the policy off the seat and no more: what
    # is loaded keeps its state for when it is switched back on.
    if seated:
      game.brains[pilot.seat] = nil
  elif wanted != pilot.loaded or pilot.seat != seat or
      (not seated and pilot.brain != nil and pilot.brain.failed):
    # A new version of the policy that is loaded here goes on from what that
    # one knew. One the game stopped does not hand its state on: what
    # stopped it may be in there, and switching it off and on starts it
    # again.
    let
      before = pilot.brain
      carries = before != nil and pilot.seat == seat and
        pilot.loadedName == pilot.name and not before.failed
      earlier = pilot.loadedVersion
    if seated:
      game.brains[pilot.seat] = nil
    pilot.loaded = wanted
    pilot.loadedName = pilot.name
    pilot.loadedVersion = pilot.version
    pilot.seat = seat
    pilot.brain = nil
    pilot.fault = ""
    try:
      game.loadBot(seat, pilot.source, pilot.sink)
      let brain = game.brains[seat]
      pilot.brain = brain
      brain.output = printed
      record($(%*{"time": tick(), "policy": pilot.name,
        "version": pilot.version, "seat": seat}))
      if carries:
        discard brain.runtime.carryState(before.runtime)
        result.add "Your cogent's policy " & pilot.name & " (version " &
          $pilot.version & ") took over where version " & $earlier &
          " left off."
      else:
        result.add "Your cogent's policy " & pilot.name & " (version " &
          $pilot.version & ") is steering your units. /cogent off stops it."
    except BasicError as error:
      pilot.fault = error.msg
      result.add "Your cogent's policy could not start: " & error.msg
  elif not seated and pilot.brain != nil:
    # Switched back on: the same program, where it was.
    game.brains[seat] = pilot.brain
    result.add "Your cogent's policy " & pilot.name & " (version " &
      $pilot.version & ") is steering your units again. /cogent off stops it."
  elif pilot.fault.len == 0 and pilot.brain != nil and pilot.brain.failed:
    # A policy that breaks a limit or errs is stopped for good by the game.
    pilot.fault = pilot.brain.lastError
    result.add "Your cogent's policy stopped: " & pilot.fault
  # The other players are told while a policy steers this seat, and again
  # when it stops. In a networked match the telling travels as an order
  # does, and one that was lost is sent again.
  let
    steers = pilot.brain != nil and not pilot.brain.failed and
      game.brains[seat] == pilot.brain
    now = game.world.tick
  if steers != pilot.said:
    if game.announcePolicy(int32(seat), steers):
      pilot.said = steers
      pilot.saidTick = now
      pilot.heard = not game.networked
  elif not pilot.heard and now - pilot.saidTick >= TickRate * 3:
    if game.policySteers(int32(seat)) == steers:
      pilot.heard = true
    elif game.announcePolicy(int32(seat), steers):
      pilot.saidTick = now

proc pilotStatus*(): PilotStatus =
  ## What the policy's author needs to know about how it is doing.
  if pilot.name.len == 0:
    return PilotStatus(state: "none")
  result = PilotStatus(name: some(pilot.name), version: some(pilot.version))
  result.state =
    if pilot.off: "off"
    elif pilot.fault.len > 0: "stopped"
    elif pilot.loaded.len > 0: "running"
    else: "held"
  if pilot.fault.len > 0:
    result.error = some(pilot.fault)
  if pilot.brain != nil:
    let brain = pilot.brain
    result.decisions = some(int(brain.decisions))
    result.lastInstructions = some(int(brain.lastInstructions))
    result.lastWork = some(int(brain.lastWork))
  if pilot.prints.len > 0:
    result.prints = some(pilot.prints)
  if pilot.log.len > 0:
    result.logLines = some(pilot.log.len)
    result.annotations = some(pilot.annotated)

proc pilotState*(names: seq[string] = @[], most = 64): JsonNode =
  ## What the policy that is loaded holds in its globals and arrays, as
  ## `readGlobals` reports it, with the tick it was read on: what the policy
  ## knows of the match, for its author to see. nil when none is loaded.
  ## A policy that is switched off, or that the game stopped, still holds
  ## what it held.
  if pilot.brain == nil or pilot.game == nil or pilot.game.world == nil:
    return nil
  result = readGlobals(pilot.brain.runtime, names, most)
  result["name"] = %pilot.loadedName
  result["version"] = %pilot.loadedVersion
  result["tick"] = %tick()
