## The bot seats this client runs, as the player's cogent reaches them: they
## are listed, their programs' globals and prints are read, text reaches
## their inboxes, and a program is replaced mid-match, in a local match and
## on a bot seat this participant owns in a networked one. A seat this
## client runs no bot on is refused.
##
## A policy the cogent sends is stored where the player picks bot policies.
## A seat that starts a match with one is known for it, and a new version
## takes over there with what the running one knew.
import std/[json, options, os, strutils, tempfiles, unittest]
import bassy
import networkfixtures
import ../[bots, cogentopponents, cogentseats, replays, sim]

const
  # Sends idle workers to mine, counts its ticks and is told its stance.
  Worker = """
if stance$ = "" then stance$ = "attack"
message$ = pullMailbox$()
while message$ <> ""
  if mailboxId() = mailboxSelf() then stance$ = message$
  message$ = pullMailbox$()
wend
ticks = ticks + 1
if ticks = 2 then print "seat "; selfPlayer
index = 0
while index < obsCount
  if obsKind(index) = 2 and obsOwner(index) = selfPlayer then
    if obsSub(index) = 0 and obsIdle(index) = 1 then
      mine = nearestMine(obsX(index), obsY(index))
      if mine <> 0 then
        taken = harvest(obsId(index), mine, 0)
      end if
    end if
  end if
  index = index + 1
wend
"""
  Newer = Worker.replace("ticks = ticks + 1\n",
    "ticks = ticks + 1\nfresh = fresh + 1\n")
  Runaway = "while 1 = 1\nwend\n"
  Owned = Worker & "owned = 1\n" ## For the bot of the networked match.

proc refused(kind: string, action: proc()): bool =
  ## True when `action` is refused as `kind`.
  try:
    action()
  except SeatError as problem:
    result = problem.kind == kind
    if not result:
      echo "refused as ", problem.kind, ": ", problem.msg

proc refused(kind: string, name, source: string, seat = -1): bool =
  ## True when the policy is refused as `kind`, for what it is.
  try:
    discard placePolicy(name, source, seat)
  except PolicyProblem as problem:
    result = problem.kind == kind

proc play(game: Game, ticks: int) =
  proc decide(w: World) =
    game.runBotDecisions()
  for _ in 0 ..< ticks:
    game.world.tickWorld(decide)

proc play(f: NetworkFixture, ticks: int) =
  ## Runs both machines through `ticks` relay ticks, orders included.
  for _ in 0 ..< ticks:
    f.now += 0.05
    f.relay.advance(f.now)
    f.exchange()
    for session in f.sessions:
      doAssert session.advance()
    f.exchange()

suite "LvD bot seats for the cogent":
  opponentFolder = createTempDir("lvd-seats-", "")
  defer:
    removeDir(opponentFolder)
    opponentFolder = ""

  test "a local match: every bot seat is seen, told and replaced":
    resetSeats()
    check botSeats().len == 0
    check refused("not_found", proc() = discard tellSeat(1, "hold"))
    var config = defaultConfig(3)
    config.maxTicks = 4000
    config.mapSettings = MapSettings(layout: RandomLayout, size: 90,
      expansions: 0)
    config.players.setLen(3)
    config.players[1].name = "Miner bot"
    let game = newLocalMatch(config, ["", Worker,
      "dim big(2999)\nbeat = beat + 1\nodd$ = chr$(255)\n"])
    template brain(): untyped = game.brains[1]
    watchSeats(game)

    # The bots are listed, and the person's seat is not.
    var seats = botSeats()
    check seats.len == 2
    check seats[0] == SeatStatus(seat: 1, player: "Miner bot", state: "running")
    check seats[1].seat == 2 and seats[1].name.isNone

    # What a program holds and prints is read back, by seat.
    game.play(3)
    let state = seatState(1, @["ticks", "stance$", "nope"])
    check state["seat"].getInt == 1 and state["tick"].getInt == 3
    check state["globals"] == %*{"ticks": 3, "stance$": "attack"}
    check state["unknown"] == %*["nope"] and state["decisions"].getInt == 3
    check not state.hasKey("name")
    # A string that is not UTF-8 is read as text all the same.
    check seatState(2)["globals"] == %*{"beat": 3, "odd$": "?"}
    let all = seatStates()
    check all["seats"].len == 2 and all["seats"][1]["seat"].getInt == 2
    # The seats share one reading's room: what does not fit is named.
    check not all["seats"][1].hasKey("omitted")
    check seatStates(3000)["seats"][1]["omitted"] == %*["big"]
    # Looking back winds the world back and leaves the programs where they are.
    game.historyPlayback = true
    check refused("failed", proc() = discard seatState(1))
    check seatStates()["seats"].len == 0
    game.historyPlayback = false
    check takeSeatPrints() == @[SeatPrint(seat: 1, tick: 2, text: "seat 1")]
    check takeSeatPrints().len == 0

    # Text goes into the seat's inbox, and the program reads it.
    check tellSeat(1, "hold") == 1
    check botSeats()[0].unread == 1
    game.play(1)
    check brain.runtime.getStringGlobal("stance$") == "hold"
    check botSeats()[0].unread == 0
    check refused("invalid", proc() = discard tellSeat(1, ""))

    # A policy put on the seat starts clean: it is not the program that ran.
    # It is stored as well, for the player to pick in a later match.
    check placePolicy("mine", Worker, 1) ==
      Submission(name: "mine", version: 1, seats: @[1])
    check cogentPolicy("mine").get.title == "Cogent: mine v1"
    check brain.runtime.getGlobal("ticks") == 0
    game.play(2)
    watchSeats(game)
    check botSeats()[0].name.get == "mine" and botSeats()[0].version.get == 1
    check takeSeatPrints() == @[SeatPrint(seat: 1, tick: 6, text: "seat 1")]
    # A new version goes on from what the running one knew, on every seat
    # that runs the policy, with no seat named. The other seat is not one.
    check tellSeat(1, "raid") == 1
    check placePolicy("mine", Newer).seats == @[1]
    check cogentPolicy("mine").get.opponentSource == Newer
    game.play(3)
    check not brain.failed
    check brain.runtime.getGlobal("ticks") == 5
    check brain.runtime.getGlobal("fresh") == 3
    check brain.runtime.getStringGlobal("stance$") == "raid"
    check seatState(1, @["ticks"])["version"].getInt == 2
    check seatState(2, @["beat"])["globals"] == %*{"beat": 9}
    # Another name is another policy, and starts clean. A seat no longer
    # runs the first one, so a new version of that is stored and no more.
    check placePolicy("other", Worker, 1).version == 1
    game.play(1)
    check brain.runtime.getGlobal("ticks") == 1
    check placePolicy("mine", Worker) ==
      Submission(name: "mine", version: 3)
    check botSeats()[0].name.get == "other"
    check seatState(2, @["beat"])["globals"] == %*{"beat": 10}

    # One the game stops is seen stopped, and hands nothing on. It has to
    # outlast its trial to be taken at all.
    check placePolicy("other", "ticks = ticks + 1\nif ticks > 60 then\n" &
      "  while 1 = 1\n  wend\nend if\n").seats == @[1]
    check botSeats()[0].version.get == 2
    game.play(61)
    seats = botSeats()
    check seats[0].state == "stopped" and "limit" in seats[0].error.get
    check seatState(1, @["ticks"])["globals"] == %*{"ticks": 61}
    check placePolicy("other", Worker).version == 3
    game.play(1)
    check botSeats()[0].state == "running"
    check brain.runtime.getGlobal("ticks") == 1

    # A policy this build cannot run is not stored and reaches no seat.
    check refused("invalid", "other", "index = \nwhile wend (", 1)
    check refused("failed", "other", Runaway)
    check cogentPolicy("other").get.version == 3
    game.play(1)
    check brain.runtime.getGlobal("ticks") == 2 and not brain.failed

    # A person's seat is not a bot seat, and a seat the match does not have
    # is not there. Nothing is stored for a seat that is refused.
    for action in [proc() = discard placePolicy("nowhere", Worker, 0),
        proc() = discard tellSeat(0, "hold"), proc() = discard seatState(0)]:
      check refused("forbidden", action)
    check refused("not_found", proc() = discard seatState(3))
    check refused("not_found",
      proc() = discard placePolicy("nowhere", Worker, 3))
    check cogentPolicy("nowhere").isNone
    check game.inboxes[0] == nil or game.inboxes[0].count == 0

    # The match recorded the orders of every program that held the seat, so
    # a replay of it needs none of their sources.
    let replayed = newLocalMatch(config, ["", "", ""])
    let actions = game.recorder.data.actions
    var next = 0
    proc recorded(w: World) =
      while next < actions.len and actions[next].tick <= uint32(w.tick):
        check w.applyReplayAction(actions[next])
        inc next
    for _ in 0 ..< game.world.tick:
      replayed.world.tickWorld(recorded)
    check next == actions.len and next > 0
    check replayed.stateHash() == game.stateHash()

    # A replay on screen has no seats to reach.
    game.replayMode = true
    watchSeats(game)
    check botSeats().len == 0
    resetSeats()

  test "a seat that starts a match with a stored policy is known for it":
    resetSeats()
    # The cogent sent these in the menus: no match is on, so they are
    # stored and no more. The player then picked them for two bot seats.
    check placePolicy("picked", Worker) ==
      Submission(name: "picked", version: 1)
    check placePolicy("picked", Newer).version == 2
    var config = defaultConfig(4)
    config.maxTicks = 4000
    config.mapSettings = MapSettings(layout: RandomLayout, size: 90,
      expansions: 0)
    # The setup names a seat by the entry picked for it. The last seat has
    # a bot of the player's own that happens to be the same program.
    config.players.setLen(4)
    config.players[1].name = cogentPolicy("picked").get.title
    let
      stored = cogentPolicy("picked").get.opponentSource
      game = newLocalMatch(config, ["", stored, "beat = beat + 1\n", stored])
    watchSeats(game)
    var seats = botSeats()
    check seats.len == 3
    check seats[0].name.get == "picked" and seats[0].version.get == 2
    # Another program is no policy of the cogent's, and neither is the same
    # program on a seat that was not picked for it.
    check seats[1].name.isNone
    check seats[2].name.isNone
    game.play(4)
    check tellSeat(1, "hold") == 1
    game.play(1)
    # An edit to the stored source is a new version, and it takes over on
    # the seat picked for it with what that one knew.
    let sent = placePolicy("picked", patched(stored,
      %*[{"old": "fresh = fresh + 1", "new": "fresh = fresh + 10"}]))
    check sent == Submission(name: "picked", version: 3, seats: @[1])
    game.play(2)
    check not game.brains[1].failed
    check game.brains[1].runtime.getGlobal("ticks") == 7
    check game.brains[1].runtime.getGlobal("fresh") == 25
    check seatState(1, @["ticks"])["version"].getInt == 3
    check game.brains[1].runtime.getStringGlobal("stance$") == "hold"
    # The player's own bot plays on as it was.
    check game.brains[3].runtime.getGlobal("fresh") == 7
    check not seatState(3, @["ticks"]).hasKey("version")
    check seatState(2)["globals"] == %*{"beat": 7}
    check cogentPolicy("picked").get.title == "Cogent: picked v3"
    # An array carries into one of another length, up to the shorter.
    check placePolicy("grow", "dim memo(4)\nmemo(2) = memo(2) + 1\n",
      2).seats == @[2]
    game.play(2)
    check placePolicy("grow", "dim memo(8)\nmemo(2) = memo(2) + 1\n").seats ==
      @[2]
    game.play(1)
    check game.brains[2].runtime.getArray("memo", 2) == 3
    check game.brains[2].runtime.arrayLength("memo") == 9
    resetSeats()

  test "a networked match: only the bot seats this participant owns":
    resetSeats()
    # The player picked a policy their cogent stored for the bot they own.
    check placePolicy("net", Owned).version == 1
    let f = newFixture()
    f.clients[0].send(RoomMessage(kind: ClaimSeat, seat: 2,
      seatKind: BotSeat, name: "Cogent: net v1"))
    f.exchange()
    f.sessions[0] = f.clients[0].requestStart(["", "", Owned])
    f.exchange()
    f.sessions[1] = prepareNetworkMatch(f.clients[1], [])
    for i in 0 ..< 2:
      f.sessions[i].start(f.clients[i].events[0])
      f.clients[i].events.setLen(0)
    f.exchange()
    let
      own = f.sessions[0]
      peer = f.sessions[1]
    template brain(): untyped = own.game.brains[2]

    # The other machine runs no bot here: another participant's is not its
    # to see or to touch, and neither is a person's seat.
    watchSeats(peer.game, peer)
    check botSeats().len == 0 and seatStates()["seats"].len == 0
    for seat in 0 .. 2:
      check refused("forbidden", proc() = discard tellSeat(seat, "hold"))
      check refused("forbidden",
        proc() = discard placePolicy("theirs", Worker, seat))
      check refused("forbidden", proc() = discard seatState(seat))
    check cogentPolicy("theirs").isNone
    check peer.game.brains[2] == nil and peer.game.inboxes[2].count == 0

    # The owner's machine lists the bot it runs, and not the people. The
    # bot started the match with the stored policy, and is known for it.
    watchSeats(own.game, own)
    check botSeats() == @[SeatStatus(seat: 2, player: "Cogent: net v1",
      state: "running", name: some("net"), version: some(1))]
    check refused("forbidden", proc() = discard tellSeat(0, "hold"))
    check refused("forbidden",
      proc() = discard placePolicy("theirs", Worker, 1))
    f.play(4)
    check seatState(2, @["ticks"])["globals"] == %*{"ticks": 5}
    check takeSeatPrints() == @[SeatPrint(seat: 2, tick: 1, text: "seat 2")]

    # Text for it stays on this machine: it is no chat, and no room message.
    check tellSeat(2, "hold") == 1
    f.play(1)
    check brain.runtime.getStringGlobal("stance$") == "hold"
    check peer.game.inboxes[2].count == 0

    # A new version of the stored policy, sent with no seat, is put on the
    # seat through the session and goes on from what the running one knew.
    # Only its orders reach the room.
    let first = brain
    check placePolicy("net", patched(Owned, %*[{"old": "ticks = ticks + 1\n",
      "new": "ticks = ticks + 1\nfresh = fresh + 1\n"}])) ==
      Submission(name: "net", version: 2, seats: @[2])
    check brain != first
    f.play(3)
    watchSeats(own.game, own)
    check not brain.failed
    check brain.runtime.getGlobal("ticks") == 9
    check brain.runtime.getGlobal("fresh") == 3
    check brain.runtime.getStringGlobal("stance$") == "hold"
    check botSeats()[0].name.get == "net" and botSeats()[0].version.get == 2
    # Another policy put on the seat by name starts clean.
    check placePolicy("spare", Worker, 2).seats == @[2]
    check brain.runtime.getGlobal("ticks") == 0
    f.play(2)
    check placePolicy("spare", Newer).version == 2
    f.play(3)
    watchSeats(own.game, own)
    check not brain.failed
    check brain.runtime.getGlobal("ticks") == 5
    check brain.runtime.getGlobal("fresh") == 3
    check botSeats()[0].name.get == "spare" and botSeats()[0].version.get == 2
    check peer.game.brains[2] == nil
    check own.game.stateHash() == peer.game.stateHash()
    var orders = 0
    for action in peer.game.recorder.data.actions:
      check action.playerId == 2 and action.kind == ActionHarvest
      inc orders
    check orders > 0
    check own.game.recorder.data.actions.len == orders

    # The roster decides. When the host hands the seat to the other machine,
    # this one no longer runs it, and that one does.
    f.clients[0].send(RoomMessage(kind: ClaimSeat, seat: 2,
      participant: f.clients[1].participant, seatKind: BotSeat,
      name: "Cogent: net v1"))
    f.exchange()
    f.play(1)
    watchSeats(own.game, own)
    check botSeats().len == 0 and brain == nil
    check refused("forbidden",
      proc() = discard placePolicy("spare", Newer, 2))
    check placePolicy("spare", Newer) == Submission(name: "spare", version: 3)
    watchSeats(peer.game, peer)
    check botSeats() ==
      @[SeatStatus(seat: 2, player: "Cogent: net v1", state: "idle")]
    check refused("not_found", proc() = discard seatState(2))
    check placePolicy("theirs", Worker, 2).seats == @[2]
    f.play(2)
    check botSeats()[0].state == "running"
    check peer.game.brains[2].runtime.getGlobal("ticks") == 2
    check own.game.brains[2] == nil
    check own.game.stateHash() == peer.game.stateHash()
    resetSeats()
