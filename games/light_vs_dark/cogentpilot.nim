## A policy steering the local player's own units: a BASIC program, the same
## kind the game's bots are, running on the human's seat beside the human.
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

import std/[json, os, strutils]
import bassy
import polyworld/annotations
import bots, maps, sim, replays, replaylibraries

const
  MaxPrintLines = 12
  MaxPrintLength = 200
  TrialTicks = 48 ## Two seconds of a match.
  MaxLogBytes = 4 * 1024 * 1024
    ## The most one match's log holds. Annotations have their own limit, the
    ## hosted game's: 1000 records or 2 MiB a match.
  MaxLogLine = 2000 ## The most of one PRINT line that is kept.

type Pilot = object
  name, source: string
  version: int
  off: bool       ## The player's switch.
  game: Game      ## The match the pilot was last put into.
  seat: int
  loaded: string  ## The name and version running in `game`, or "".
  fault: string   ## Why it stopped, once it has.
  networkTold: bool
  prints: seq[string]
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
    pilot.prints.add pilot.line[0 ..< min(pilot.line.len, MaxPrintLength)]
    record($(%*{"time": tick(),
      "print": pilot.line[0 ..< min(pilot.line.len, MaxLogLine)]}))
    pilot.line = ""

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
  if game == nil or game.world == nil or game.replayMode or game.networked or
      seat notin 0 ..< game.brains.len:
    # Nothing here for the policy to steer: it is held, not running. Why it
    # stopped, and what it printed, stay readable until the next match.
    pilot.game = nil
    pilot.loaded = ""
    # A networked match keeps a seat's controller in step with the room's
    # roster, where this seat is a human's.
    if game != nil and game.world != nil and game.networked and
        not game.replayMode and seat in 0 ..< game.brains.len and
        pilot.name.len > 0 and not pilot.networkTold:
      pilot.networkTold = true
      result.add "Your cogent's policy runs in local matches only for now."
    return
  if pilot.game != game:
    # A new match starts with no controller on this seat.
    pilot.game = game
    pilot.loaded = ""
    pilot.fault = ""
    pilot.prints.setLen(0)
    pilot.line = ""
    pilot.log.setLen(0)
    pilot.logBytes = 0
    pilot.logFull = false
    pilot.annotated = 0
    pilot.sink = newAnnotationSink(annotated)
  let wanted =
    if pilot.off or pilot.name.len == 0: ""
    else: pilot.name & ":" & $pilot.version
  if wanted != pilot.loaded:
    if pilot.loaded.len > 0:
      game.brains[pilot.seat] = nil
    pilot.loaded = wanted
    pilot.seat = seat
    pilot.fault = ""
    if wanted.len > 0:
      try:
        game.loadBot(seat, pilot.source, pilot.sink)
        game.brains[seat].output = printed
        record($(%*{"time": tick(), "policy": pilot.name,
          "version": pilot.version, "seat": seat}))
        result.add "Your cogent's policy " & pilot.name & " (version " &
          $pilot.version & ") is steering your units. /cogent off stops it."
      except BasicError as error:
        pilot.fault = error.msg
        result.add "Your cogent's policy could not start: " & error.msg
  elif wanted.len > 0 and pilot.fault.len == 0 and
      game.brains[seat] != nil and game.brains[seat].failed:
    # A policy that breaks a limit or errs is stopped for good by the game.
    pilot.fault = game.brains[seat].lastError
    result.add "Your cogent's policy stopped: " & pilot.fault

proc pilotStatus*(): JsonNode =
  ## What the policy's author needs to know about how it is doing.
  if pilot.name.len == 0:
    return %*{"state": "none"}
  result = %*{"name": pilot.name, "version": pilot.version}
  result["state"] = %(
    if pilot.off: "off"
    elif pilot.fault.len > 0: "stopped"
    elif pilot.loaded.len > 0: "running"
    else: "held")
  if pilot.fault.len > 0:
    result["error"] = %pilot.fault
  if pilot.loaded.len > 0 and pilot.game != nil and
      pilot.game.brains[pilot.seat] != nil:
    let brain = pilot.game.brains[pilot.seat]
    result["decisions"] = %brain.decisions
    result["last_instructions"] = %brain.lastInstructions
    result["last_work"] = %brain.lastWork
  if pilot.prints.len > 0:
    result["prints"] = %pilot.prints
  if pilot.log.len > 0:
    result["log_lines"] = %pilot.log.len
    result["annotations"] = %pilot.annotated
