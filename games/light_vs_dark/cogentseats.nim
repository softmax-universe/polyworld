## The bot seats this client runs in the match on screen, for their programs
## to be seen, told things and replaced while they play.
##
## In a local match that is every seat with a bot program on it. A
## person's seat has none. In a networked match it is every bot seat the
## room's roster has this participant running: those are compiled and run
## on this machine, and the room gets only their orders. Another player's
## bot is not here to see or to touch.
##
## The player's cogent plays through these seats. A policy it sends is
## stored where the setup of a match offers it for a bot seat
## (`storeCogentPolicy` in `cogentopponents`), and a seat whose program is
## one of those is known for it here, by name and version, so a new version
## takes over on the seat with what the running one knew.
##
## Nothing here changes a simulation. A program gives orders through the
## path every bot's do, so a match records the orders of one put on a seat
## mid-match like any others, and a replay needs no source. Text for a
## program goes into its seat's inbox on this machine, which is no
## simulation state.
##
## A seat is named by its player index, as a program reads it in
## `selfPlayer`.

import std/[json, options, strutils]
import bassy
import polyworld/[configs, mailboxes, policyhosts]
import bots, cogentopponents, content, mappings, multiplayer, replays, sim

const
  MaxPrintLength = 200
  MaxFreshPrints = 256
  MaxValues = 4096 ## The most values one reading holds, as `readGlobals`.
  MaxStatesBytes = 512 * 1024
    ## The most `seatStates` holds, well inside an AIDE frame.
  MaxViewBytes* = 512 * 1024
    ## The most a seat's view holds, well inside an AIDE frame.
  ViewFields = ["id", "kind", "owner", "sub", "x", "y", "hp", "max_hp",
    "state", "flags", "resource", "mine_assignment"]
    ## The columns of a view's `entities`, in the order of a row.

type
  SeatError* = object of CatchableError
    ## Why a seat's program was not reached.
    kind*: string ## invalid, not_found, forbidden or failed.

  SeatPrint* = object
    ## A line a seat's program wrote with PRINT, and the tick it wrote it on.
    seat*, tick*: int
    text*: string

  SeatStatus* = object
    ## One bot seat this client runs, and how its program is doing.
    seat*: int
    player*: string ## The seat's name in the match.
    state*: string  ## running, stopped, or idle with no program.
    error*: Option[string] ## Why the game stopped it.
    name*: Option[string]
      ## The name of the cogent's policy the seat runs, when it runs one.
    version*: Option[int]
    unread*: int ## Messages waiting in the seat's inbox.

  Submission* = object
    ## A policy of the cogent's as it was stored, and where it now runs.
    name*: string
    version*: int
    seats*: seq[int] ## The bot seats this version was put on.

  Program = object
    brain: OverlordVm ## The one whose prints are taken.
    name: string ## The cogent's policy this is, or "" for any other program.
    version: int
    line: string

var
  match: Game
  room: NetworkMatch
  programs: seq[Program] ## By seat.
  watched = -1 ## The seat whose view is pushed, or -1.
  fresh: seq[SeatPrint] ## Printed since `takeSeatPrints`.

proc refuse(kind, problem: string) {.noreturn.} =
  var error = newException(SeatError, problem)
  error.kind = kind
  raise error

proc runs(seat: int): bool =
  ## True when this client runs a bot on `seat`.
  if match == nil or seat notin 0 ..< match.brains.len:
    false
  elif match.networked:
    # A seat here is a player index. The room's roster goes by its own slots.
    room != nil and room.runsBot(room.playerSeats[seat])
  else:
    match.brains[seat] != nil

proc check(seat: int) =
  if match == nil:
    refuse("not_found", "No match is on, so this client runs no bot seat.")
  if seat notin 0 ..< match.brains.len:
    refuse("not_found", "The match has no seat " & $seat &
      ". bot_seats lists the bot seats this client runs.")
  if not runs(seat):
    refuse("forbidden", "This client runs no bot on seat " & $seat &
      ": it is a person's seat, an empty one, or a bot another player's " &
      "machine runs. bot_seats lists the bot seats this client runs.")

proc listen(seat: int) =
  ## Takes what the program now on `seat` prints.
  let brain = match.brains[seat]
  programs[seat].brain = brain
  programs[seat].line = ""
  if brain == nil:
    return
  brain.output = proc(event: PrintEvent) =
    template line(): untyped = programs[seat].line
    # A program can print without ever ending the line.
    if line.len > MaxPrintLength:
      line.setLen(MaxPrintLength)
    case event.kind
    of TextPrint: line.add event.text
    of ValuePrint: line.add $event.value
    of FixedPrint: line.add $event.fixedValue
    of NewlinePrint:
      # Nobody may be taking these: keep no more than a reader could want.
      if fresh.len >= MaxFreshPrints:
        fresh.delete(0)
      fresh.add SeatPrint(seat: seat, tick: int(match.world.tick),
        text: line[0 ..< min(line.len, MaxPrintLength)])
      line = ""

proc recognise(seat: int) =
  ## Says whether the program now on `seat`, which nothing here put there,
  ## is one of the cogent's stored policies. A match is started with
  ## sources and not with policies, so the program's source is looked up
  ## among the stored ones, and the seat runs a stored policy when the two
  ## are the same to the byte and the seat is that policy's: the player
  ## picked its entry for the seat, which names the seat, or it was put
  ## there in this match and a room now puts it back. Another bot whose
  ## source happens to be the same is not the cogent's to replace.
  let
    brain = match.brains[seat]
    stored =
      if brain == nil: none(Opponent) else: cogentPolicyOf(brain.source)
    known = stored.isSome and (programs[seat].name == stored.get.policy or
      stored.get.pickedFor(match.config.players[seat].name))
  programs[seat].name = if known: stored.get.policy else: ""
  programs[seat].version = if known: stored.get.version else: 0

proc watchSeats*(game: Game, session: NetworkMatch = nil) =
  ## Follows the bot seats this client runs in `game`. Call it every frame of
  ## a match, with its session in a networked match. A replay has no seats
  ## to follow.
  if game == nil or game.world == nil or game.replayMode:
    match = nil
    room = nil
    programs.setLen(0)
    watched = -1
    return
  if match != game:
    match = game
    # A watch is of one match's seat: the next match starts with none.
    watched = -1
    programs = newSeq[Program](game.brains.len)
    fresh.setLen(0)
  room = session
  for seat in 0 ..< programs.len:
    # A match starts with programs this has not seen, and a room puts a
    # seat's program back when its roster hands the seat to this machine.
    if not runs(seat):
      # The roster gave the seat to another machine: its program is gone.
      programs[seat].brain = nil
      programs[seat].line = ""
      if watched == seat:
        watched = -1
    elif match.brains[seat] != programs[seat].brain:
      recognise(seat)
      listen(seat)

proc resetSeats*() =
  ## Forgets the match.
  watchSeats(nil)
  fresh.setLen(0)

proc botSeats*(): seq[SeatStatus] =
  ## The bot seats this client runs in the match, by seat.
  for seat in 0 ..< programs.len:
    if not runs(seat):
      continue
    let brain = match.brains[seat]
    var status = SeatStatus(seat: seat,
      player: match.config.players[seat].displayName(seat),
      state:
        if brain == nil: "idle"
        elif brain.failed: "stopped"
        else: "running")
    if brain != nil and brain.failed:
      status.error = some(brain.lastError)
    if programs[seat].name.len > 0:
      status.name = some(programs[seat].name)
      status.version = some(programs[seat].version)
    if match.inboxes[seat] != nil:
      status.unread = match.inboxes[seat].count
    result.add status

proc tellSeat*(seat: int, text: string): int =
  ## Puts `text` in the inbox of a bot seat this client runs, for the program
  ## there to pull and read as it likes, and returns how many messages wait
  ## there. It arrives as a direct message from the seat itself. Raises
  ## `SeatError` when it is not in the inbox.
  ##
  ## This is not chat: nothing is recorded or relayed, in a networked match
  ## either.
  if text.len == 0 or text.len > MaxChatBytes:
    refuse("invalid", "text must be 1 to " & $MaxChatBytes & " bytes.")
  check(seat)
  template inbox(): untyped = match.inboxes[seat]
  if inbox == nil:
    inbox = newMailbox()
  if not inbox.push(int32(seat), text):
    refuse("failed", "The inbox of seat " & $seat & " is full: " &
      $MaxMailboxMessages & " messages wait unread. A program reads them " &
      "with pullMailbox$().")
  inbox.count

proc swap(seat: int, name, source: string, version: int) =
  ## Puts `source`, which the caller has checked, on a bot seat this client
  ## runs, in place of the program there. A new version of the policy that
  ## is running goes on with its globals and arrays. One under another name
  ## starts clean, and so does one that replaces a program the game stopped.
  ## Raises `SeatError` when the new version cannot take over what the old
  ## one knew: then the old one plays on.
  let
    before = match.brains[seat]
    carries = programs[seat].name == name and before != nil and
      not before.failed

  proc load(source: string) =
    if match.networked:
      # The session's own way to change a bot this machine runs: it keeps
      # the source for when the roster hands the seat back.
      room.setBotSource(room.playerSeats[seat], source)
    else:
      match.loadBot(seat, source)

  load(source)
  if carries:
    try:
      discard match.brains[seat].runtime.carryState(before.runtime)
    except BasicError as error:
      if match.networked:
        # The session goes back to the source of the program that plays.
        room.setBotSource(room.playerSeats[seat], before.source)
      match.brains[seat] = before
      listen(seat)
      refuse("failed", "Version " & $version & " is stored, but on seat " &
        $seat & " it could not take over what version " &
        $programs[seat].version & " knew, which plays on there: " & error.msg)
  programs[seat].name = name
  programs[seat].version = version
  listen(seat)

proc placePolicy*(name, source: string, seat = -1): Submission =
  ## Stores `source` as the cogent's policy `name` and puts the new version
  ## where that policy plays: on every bot seat this client runs that has
  ## it, and on `seat` when one is given, whatever that seat ran.
  ##
  ## Raises `SeatError` for a `seat` this client runs no bot on, and
  ## `PolicyProblem` for a policy this build cannot run: then nothing is
  ## stored and every seat plays on as it was. It also raises `SeatError`
  ## when a running version's state cannot be handed to the new one on some
  ## seat: the new version is stored by then, that seat plays on with the
  ## old one, and every other seat has the new one.
  if seat >= 0:
    check(seat)
  let stored = storeCogentPolicy(name, source)
  result = Submission(name: name, version: stored.version)
  var problems: seq[string]
  for index in 0 ..< programs.len:
    if index == seat or (runs(index) and programs[index].name == name):
      try:
        swap(index, name, source, stored.version)
        result.seats.add index
      except SeatError as problem:
        problems.add problem.msg
  if problems.len > 0:
    refuse("failed", problems.join(" ") & " It was put on " &
      $result.seats.len & " other seats.")

proc reading(seat: int, names: seq[string], most: int,
    mostInAll = MaxValues): JsonNode =
  let brain = match.brains[seat]
  result = readGlobals(brain.runtime, names, most, mostInAll)
  result["seat"] = %seat
  if programs[seat].name.len > 0:
    result["name"] = %programs[seat].name
    result["version"] = %programs[seat].version
  result["tick"] = %int(match.world.tick)
  result["decisions"] = %int(brain.decisions)
  result["last_instructions"] = %int(brain.lastInstructions)
  result["last_work"] = %int(brain.lastWork)

proc seatState*(seat: int, names: seq[string] = @[], most = 64): JsonNode =
  ## What the program on a bot seat this client runs holds in its globals
  ## and arrays, as `readGlobals` reports it, with the tick it was read on
  ## and what its last decision used of its budget. One the game stopped
  ## still holds what it held. Raises `SeatError` when there is none to read.
  check(seat)
  if match.brains[seat] == nil:
    refuse("not_found", "Seat " & $seat & " has no program.")
  if match.historyPlayback:
    # The programs stay at the newest tick while the world is wound back.
    refuse("failed", "The user is looking back in the match, where the " &
      "programs do not run. Read again when the match plays on.")
  reading(seat, names, most)

proc seatStates*(most = 64): JsonNode =
  ## `seatState` of every bot seat this client runs that has a program.
  ## Together they hold no more values than one `seatState` does, with each
  ## seat's left out names in its `omitted`, and no more than
  ## `MaxStatesBytes`: a seat that does not fit is `too_large` and empty.
  result = %*{"seats": []}
  if match == nil or match.historyPlayback:
    return
  var seats: seq[int]
  for seat in 0 ..< programs.len:
    if runs(seat) and match.brains[seat] != nil:
      seats.add seat
  var left = MaxStatesBytes
  for seat in seats:
    var state = reading(seat, @[], most, MaxValues div seats.len)
    let size = len($state)
    if size > left:
      state = %*{"seat": seat, "tick": state["tick"], "globals": {},
        "arrays": {}, "too_large": true}
    else:
      left -= size
    result["seats"].add state

proc takeSeatPrints*(): seq[SeatPrint] =
  ## The lines the seats' programs printed since the last call, oldest first.
  result = move fresh
  fresh = @[]

# The view: what a seat's policy observes.

proc watchSeat*(seat: int) =
  ## Makes `seat` the one whose view `watchedView` gives, or none with -1.
  ## Raises `SeatError` for a seat this client runs no bot on.
  if seat >= 0:
    check(seat)
  watched = seat

proc watchedSeat*(): int =
  ## The seat whose view is pushed, or -1.
  watched

proc viewLegend*(): string =
  ## What the numbers in a view's `entities` mean, read from the game's own
  ## enums so it cannot drift from them.
  proc names[T: enum](): string =
    for value in T:
      if result.len > 0:
        result.add ", "
      result.add $ord(value) & " " & $value
  "kind: 1 structure, 2 unit, 3 gold mine, 4 tree (its id is its tile " &
    "index), 5 corpse. sub of a unit or corpse: " & names[UnitKind]() &
    ". sub of a structure: " & names[BuildingKind]() &
    ". state of a unit: " & names[UnitState]() &
    ". state of a structure: " & names[BuildingState]() &
    ". flags, added together: 1 idle or finished, 2 under construction, " &
    "4 last order failed, 8 drop-off, 16 carrying, 32 needs a builder, " &
    "64 corpse can be raised. resource: gold in a mine, what a unit " &
    "carries, wood on a tree, or a corpse's ticks left. ping kind: " &
    names[MapPingKind]() & ". research: " & names[ResearchKind]() & "."

proc row(entity: Observed): JsonNode =
  %[entity.id, entity.kind, entity.owner, entity.sub, entity.x, entity.y,
    entity.hp, entity.maxHp, entity.state, entity.flags, entity.resource,
    entity.mineAssignment]

proc viewOf(seat: int, mostBytes: int): JsonNode =
  ## The view of a seat `check` has passed.
  let
    view = match.observe(int32(seat))
    w = match.world
  var data = newJObject()
  for entry in view.data:
    data[entry.name] = %entry.value
  var pings, clouds, shots, messages = newJArray()
  for ping in view.pings:
    pings.add %*{"player": ping.player, "x": ping.x, "y": ping.y,
      "tick": ping.tick, "kind": ord(ping.kind)}
  for cloud in view.poisonClouds:
    clouds.add %*{"owner": cloud.owner, "x": cloud.x, "y": cloud.y,
      "radius": cloud.radius, "ticks_left": cloud.ticksLeft,
      "next_tick": cloud.nextTick}
  for shot in view.projectiles:
    shots.add %*{"kind": shot.kind, "owner": shot.owner, "x": shot.x,
      "y": shot.y, "target_x": shot.targetX, "target_y": shot.targetY,
      "ticks_left": shot.ticksLeft, "target_id": shot.targetId}
  let inbox = match.inboxes[seat]
  if inbox != nil:
    for offset in 0 ..< inbox.count:
      let index = (inbox.first + offset) mod MaxMailboxMessages
      messages.add %*{"from": inbox.ids[index],
        "text": asText(inbox.messages[index])}
  var research = newJObject()
  for kind in ResearchKind:
    research[$kind] = %w.researchLevel(int32(seat), kind)
  # Only the seat's own casters: a policy cannot ask for another's.
  var mana = newJObject()
  for unit in w.units:
    if unit.owner == seat and unit.state != UnitDying and
        maxMana(unit.kind) > 0:
      mana[$unit.id] = %[unit.mana, maxMana(unit.kind)]
  result = %*{"seat": seat, "tick": view.tick, "data": data,
    "fields": ViewFields, "entities": [], "neighbors": view.neighbors,
    "pings": pings, "poison_clouds": clouds, "projectiles": shots,
    "mailbox": {"unread": messages.len, "messages": messages},
    "research": research, "mana": mana, "unit_limit": UnitsPerPlayer}
  # The snapshot lists the seat's own things first, so what is cut from the
  # end is what matters least: corpses, then trees, then mines.
  var left = mostBytes - len($result) - 32
  for index, entity in view.entities:
    let entry = row(entity)
    left -= len($entry) + 1
    if left < 0:
      result["cut"] = %(view.entities.len - index)
      break
    result["entities"].add entry

proc seatView*(seat = -1, mostBytes = MaxViewBytes): JsonNode =
  ## Everything the policy on a bot seat this client runs observes now: the
  ## host data by its BASIC name, every entity of its snapshot as a row of
  ## `fields`, and what it may ask the host to list. With no `seat` it is
  ## the watched one. It holds at most `mostBytes`: entities that do not fit
  ## are left off the end and counted in `cut`. Raises `SeatError` when
  ## there is no such seat to view.
  let seat = if seat >= 0: seat else: watched
  if seat < 0:
    refuse("invalid", "Give a seat, or watch one with watch_seat first.")
  check(seat)
  if match.historyPlayback:
    refuse("failed", "The user is looking back in the match, where the " &
      "programs do not run. Read again when the match plays on.")
  viewOf(seat, mostBytes)

proc watchedView*(): JsonNode =
  ## The watched seat's view, for pushing: `{"seat": null}` with none.
  if watched < 0 or match == nil or not runs(watched):
    return %*{"seat": nil}
  if match.historyPlayback:
    return %*{"seat": watched, "paused": "history"}
  viewOf(watched, MaxViewBytes)

proc seatMap*(seat: int): JsonNode =
  ## The map as the policy on a bot seat this client runs can ask about it,
  ## tile by tile: which tiles are passable, which the seat has explored and
  ## which it sees now. Each grid is one string of `size` * `size`
  ## characters, `1` or `0`, row by row from y = 0, so tile (x, y) is at
  ## `y * size + x`.
  check(seat)
  if match.historyPlayback:
    refuse("failed", "The user is looking back in the match, where the " &
      "programs do not run. Read again when the match plays on.")
  let
    w = match.world
    side = w.map.side
    player = int32(seat)
  if int(side) * int(side) * 3 > MaxViewBytes:
    # Three grids of one character a tile would not fit an AIDE frame.
    refuse("failed", "This map, " & $side & " tiles a side, is too large " &
      "to send whole. Read it from bot_view's entities instead.")
  var passable, explored, visible = newString(int(side * side))
  for y in 0'i32 ..< side:
    for x in 0'i32 ..< side:
      let index = int(y * side + x)
      passable[index] = if w.tileOpen(x, y): '1' else: '0'
      explored[index] = if w.explored(player, x, y): '1' else: '0'
      visible[index] = if w.visible(player, x, y): '1' else: '0'
  %*{"seat": seat, "tick": w.tick, "size": side, "passable": passable,
    "explored": explored, "visible": visible}
