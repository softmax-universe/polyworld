## A policy steering the local player's own units: a BASIC program, the same
## kind the game's bots are, running on the human's seat beside the human.
##
## The player's cogent writes it and submits it (see `cogentchat`). Nothing
## here knows about the cogent: a pilot is a name, a version and a source.
## Its commands go through the path every bot's do, so a match records them
## like any others and a replay needs no source.

import std/json
import bassy
import bots, sim

const
  MaxPrintLines = 12
  MaxPrintLength = 200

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

var pilot: Pilot

proc checkPolicy*(source: string): string =
  ## "" when `source` compiles as a Light vs Dark policy, else why not, with
  ## the line and column where the compiler has them.
  if source.len == 0:
    return "The policy is empty."
  try:
    discard compile(source, buildOverlordHost(0), overlordLimits())
  except BasicError as error:
    return error.msg

proc setPilot*(name, source: string, version: int) =
  ## Makes this policy the one that steers, from the next frame on.
  pilot.name = name
  pilot.source = source
  pilot.version = version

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

proc printed(event: PrintEvent) =
  ## Keeps the policy's last PRINT lines, for its author to read.
  case event.kind
  of TextPrint: pilot.line.add event.text
  of ValuePrint: pilot.line.add $event.value
  of FixedPrint: pilot.line.add $event.fixedValue
  of NewlinePrint:
    if pilot.prints.len >= MaxPrintLines:
      pilot.prints.delete(0)
    pilot.prints.add pilot.line[0 ..< min(pilot.line.len, MaxPrintLength)]
    pilot.line = ""

proc steer*(game: Game, seat: int): seq[string] =
  ## Keeps the right policy running for `seat` in `game`. Call it every frame
  ## of a match. Returns what there is to tell the player.
  if game == nil or game.world == nil or game.replayMode or
      seat notin 0 ..< game.brains.len:
    return
  if game.networked:
    # A networked match keeps a seat's controller in step with the room's
    # roster, where this seat is a human's.
    if pilot.name.len > 0 and not pilot.networkTold:
      pilot.networkTold = true
      result.add "Your cogent's policy runs in local matches only for now."
    return
  if pilot.game != game:
    # A new match starts with no controller on this seat.
    pilot.game = game
    pilot.loaded = ""
    pilot.fault = ""
    pilot.prints.setLen(0)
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
        game.loadBot(seat, pilot.source)
        game.brains[seat].output = printed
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
