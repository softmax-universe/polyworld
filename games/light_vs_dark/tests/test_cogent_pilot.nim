## A policy steering the human's own seat in a local match: it is compiled
## before it is taken, runs beside the player, is replaced by a new version,
## and stops when it breaks a limit or the player switches it off. While it
## runs it is steered by text in its inbox, and a new version goes on from
## its state.
import std/[json, options, os, strutils, tempfiles]
import bassy
import ../[bots, cogentpilot, cogentreplays, multiplayer, presets,
  replaylibraries, sim]

const
  Miner = """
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
print worldTick
"""
  Runaway = "while 1 = 1\nwend\n"
  # A policy that is told its stance, and what a policy remembers: a
  # counter, an array, a string.
  Knobs = """
dim memo(4)
if stance$ = "" then stance$ = "attack"
message$ = pullMailbox$()
while message$ <> ""
  if mailboxId() = mailboxSelf() then
    stance$ = message$
  else
    chatter = chatter + 1
  end if
  message$ = pullMailbox$()
wend
ticks = ticks + 1
memo(2) = memo(2) + 1
if note$ = "" then note$ = "first"
ratio = 0.5
"""
  Talker = """
print "tick "; worldTick
status = ANNOTATE(worldTick, "intent", "hold", "{""workers"":3}")
if status <> 0 then print ANNOTATE_ERROR$()
"""

proc newMatch(): Game =
  var config = defaultConfig(2)
  config.maxTicks = 4000
  config.mapSettings = MapSettings(layout: RandomLayout, size: 90, expansions: 0)
  newLocalMatch(config, ["", ""])

proc play(game: Game, ticks: int) =
  proc decide(w: World) =
    game.runBotDecisions()
  for _ in 0 ..< ticks:
    game.world.tickWorld(decide)

proc told(notices: seq[string], part: string): bool =
  for notice in notices:
    if part in notice:
      return true

resetPilot()
let game = newMatch()

# Source that does not compile is refused with where it went wrong.
let problem = checkPolicy("index = \nwhile wend (")
doAssert "line 1" in problem, problem
doAssert checkPolicy("") == "The policy is empty."
doAssert checkPolicy(Miner) == ""
# A function the game does not have compiles, as an array read, and fails
# only when it runs: the trial match finds it before the policy is taken.
let unknown = checkPolicy("mine = nearestGoldVein(12)\n")
doAssert "stopped on tick 1 of a trial match" in unknown and
  "returned array" in unknown, unknown
doAssert "trial match" in checkPolicy(Runaway)
# The two checks are apart, because the cogent is told which one failed.
doAssert compileProblem("index = \nwhile wend (") == problem and
  compileProblem("") == "The policy is empty."
doAssert compileProblem(Runaway) == "" and compileProblem(Miner) == ""
doAssert trialProblem(Runaway) == checkPolicy(Runaway) and
  trialProblem(Miner) == ""

# With no policy the player's seat has no controller but the player.
doAssert game.steer(0).len == 0 and game.brains[0] == nil
doAssert pilotStatus() == PilotStatus(state: "none")

# A policy takes the seat on the next frame and its units go to work.
setPilot("miner", Miner, 1)
doAssert game.steer(0).told("miner (version 1) is steering your units")
doAssert game.steer(0).len == 0, "said once"
game.play(24 * 60)
doAssert not game.brains[0].failed, game.brains[0].lastError
doAssert game.world.players[0].goldGathered > 0
doAssert game.world.players[1].goldGathered == 0, "the other seat is idle"
var status = pilotStatus()
doAssert status.state == "running" and status.version.get == 1
doAssert status.decisions.get == 24 * 60
doAssert status.prints.get[^1] == PilotPrint(tick: 1440, text: "1440")

# A new version replaces the old one in the same match.
setPilot("miner", Miner & "\nmarker = 1\n", 2)
doAssert game.steer(0).told("miner (version 2)")
doAssert pilotStatus().decisions.get == 0

# The player's switch takes the controller off the seat and puts the same
# one back: the policy does not run while it is off, and loses nothing.
game.play(3)
let switched = game.brains[0]
doAssert "off" in switchPilot(false)
doAssert game.steer(0).len == 0 and game.brains[0] == nil
doAssert pilotStatus().state == "off"
game.play(5)
doAssert game.steer(0).len == 0 and switched.decisions == 3
doAssert "on" in switchPilot(true)
doAssert game.steer(0) == @["Your cogent's policy miner (version 2) is " &
  "steering your units again. /cogent off stops it."]
doAssert game.brains[0] == switched and game.steer(0).len == 0
game.play(1)
doAssert pilotStatus().decisions.get == 4

# A policy that breaks its budget is stopped by the game, and that is said.
setPilot("miner", Runaway, 3)
discard game.steer(0)
game.play(1)
let stopped = game.steer(0)
doAssert stopped.told("Your cogent's policy stopped: "), $stopped
doAssert game.steer(0).len == 0, "said once"
status = pilotStatus()
doAssert status.state == "stopped" and "limit" in status.error.get

# With the match over nothing is running, and why the policy stopped can
# still be read. A new policy has not failed: it is held for the next match.
doAssert steer(nil, -1).len == 0
status = pilotStatus()
doAssert status.state == "stopped" and
  "limit" in status.error.get and status.decisions.isNone
setPilot("miner", Miner, 4)
status = pilotStatus()
doAssert status.name.get == "miner" and status.version.get == 4
doAssert status.state == "held" and status.error.isNone
# The last match's log is still there to save beside its replay.
doAssert status.logLines.get > 0

# The policy carries over to the next match.
let next = newMatch()
doAssert next.steer(0).told("miner (version 4)") and next.brains[0] != nil
doAssert pilotStatus().state == "running"

# A networked match whose room does not allow policies, and a replay, are
# left alone. `test_cogent_policy_network` plays a room that allows them.
let networked = newMatch()
networked.networked = true
doAssert networked.steer(0).told("does not allow cogent policies") and
  networked.brains[0] == nil
doAssert networked.steer(0).len == 0, "said once"
let replay = newMatch()
replay.replayMode = true
doAssert replay.steer(0).len == 0 and replay.brains[0] == nil
doAssert pilotStatus().state == "held", "nothing runs in a replay"

# A patch is edits to the held source, each in the one place it names.
doAssert patched(Knobs, %*[{"old": "ticks + 1", "new": "ticks + 2"},
  {"old": "memo(4)", "new": "memo(8)"}]) ==
  Knobs.replace("ticks + 1", "ticks + 2").replace("memo(4)", "memo(8)")
for (edits, why) in [(%*[{"old": "ticks + 7", "new": ""}], "occurs 0 times"),
    (%*[{"old": "ticks + 1", "new": "ticks + 2"},
      {"old": "stance$", "new": "s$"}], "Edit 2: `old` occurs 3 times"),
    (%*[{"old": "", "new": "x"}], "Edit 1 must have"),
    (%*[{"old": "quota"}], "Edit 1 must have"),
    (%*[], "edits must be a list"), (%*{"old": "a"}, "edits must be a list")]:
  try:
    discard patched(Knobs, edits)
    doAssert false, "applied " & $edits
  except ValueError as error:
    doAssert why in error.msg, error.msg

# Text for the policy goes into the inbox of the player's seat as it is,
# from the seat itself, and the policy reads it on its next tick. Chat from
# another player is in the same inbox, under that player's id. With no
# local match on there is no inbox.
doAssert "No match a policy runs in is on" in tellPilot("hold")
let steered = newMatch()
setPilot("knobs", Knobs, 1)
doAssert steered.steer(0).told("knobs (version 1) is steering your units")
template brain(): untyped = steered.brains[0]
steered.play(2)
doAssert brain.runtime.getStringGlobal("stance$") == "attack"
doAssert tellPilot("hold") == "" and pilotUnread() == 1
doAssert "1 to 1024 bytes" in tellPilot("")
doAssert steered.sendChat(1, 0, "hello") == 1
steered.play(3)
doAssert not brain.failed, brain.lastError
doAssert brain.runtime.getStringGlobal("stance$") == "hold" and
  brain.runtime.getGlobal("chatter") == 1 and pilotUnread() == 0 and
  brain.runtime.getGlobal("ticks") == 5

# What the policy holds is read back by name: integers, a fixed-point
# number, strings, an array. That is how its author sees the match.
let state = pilotState()
doAssert state["name"].getStr == "knobs" and state["version"].getInt == 1 and
  state["tick"].getInt == steered.world.tick, $state
doAssert state["globals"] == %*{"stance$": "hold", "message$": "",
  "chatter": 1, "ticks": 5, "note$": "first", "ratio": 0.5}, $state["globals"]
doAssert state["arrays"] == %*{"memo": [0, 0, 5, 0, 0]}, $state["arrays"]
doAssert not state.hasKey("cut") and not state.hasKey("unknown")
# Asked for by name, in any case: only those, cut to a limit, and what the
# policy does not have is named.
let some = pilotState(@["Ticks", "memo", "enemies", "note$"], most = 3)
doAssert some["globals"] == %*{"ticks": 5, "note$": "first"} and
  some["arrays"] == %*{"memo": [0, 0, 5]} and some["cut"] == %*{"memo": 5} and
  some["unknown"] == %*["enemies"], $some

# A new version of the running policy goes on from what it knew: the
# counter, the array into a longer one, the string. Text sent before the
# swap and not yet read is the new version's to read.
doAssert tellPilot("raid") == ""
let second = patched(Knobs, %*[{"old": "memo(4)", "new": "memo(8)"},
  {"old": "ticks = ticks + 1", "new": "ticks = ticks + 1\nfresh = fresh + 1"}])
setPilot("knobs", second, 2)
doAssert steered.steer(0) ==
  @["Your cogent's policy knobs (version 2) took over where version 1 left off."]
doAssert steered.steer(0).len == 0, "said once"
doAssert brain.runtime.getGlobal("ticks") == 5 and
  brain.runtime.getArray("memo", 2) == 5 and
  brain.runtime.getStringGlobal("note$") == "first"
steered.play(1)
doAssert not brain.failed, brain.lastError
doAssert brain.runtime.getGlobal("ticks") == 6 and
  brain.runtime.getGlobal("fresh") == 1 and
  brain.runtime.getArray("memo", 2) == 6 and
  brain.runtime.arrayLength("memo") == 9
doAssert brain.runtime.getStringGlobal("stance$") == "raid"
doAssert pilotStatus().decisions.get == 1

# A policy under another name is another policy: it starts clean, with
# nothing of the one before.
setPilot("other", Knobs, 1)
doAssert steered.steer(0).told("other (version 1) is steering your units")
steered.play(1)
doAssert brain.runtime.getGlobal("ticks") == 1 and
  brain.runtime.getStringGlobal("stance$") == "attack"

# A policy the game stopped hands nothing on to the version that mends it.
setPilot("other", "ticks = ticks + 1\nif ticks > 1 then\n  while 1 = 1\n  " &
  "wend\nend if\n", 2)
doAssert steered.steer(0).told("took over")
steered.play(1)
doAssert brain.failed and brain.runtime.getGlobal("ticks") == 2
discard steered.steer(0)
setPilot("other", Knobs, 3)
doAssert steered.steer(0).told("other (version 3) is steering your units")
steered.play(1)
doAssert brain.runtime.getGlobal("ticks") == 1

# The next match starts clean: what the policy was told is told again.
setPilot("knobs", second, 3)
let later = newMatch()
discard later.steer(0)
later.play(4)
doAssert later.brains[0].runtime.getStringGlobal("stance$") == "attack" and
  later.brains[0].runtime.getGlobal("ticks") == 4

# Switched off, the policy keeps what it knows. A version sent while it is
# off waits, and goes on from there when it is switched back on.
discard switchPilot(false)
doAssert later.steer(0).len == 0 and later.brains[0] == nil
later.play(4)
setPilot("knobs", second & "\nlate = 1\n", 4)
doAssert later.steer(0).len == 0 and later.brains[0] == nil, "still off"
doAssert pilotStatus().state == "off"
discard switchPilot(true)
doAssert later.steer(0).told("knobs (version 4) took over where version 3")
later.play(1)
doAssert later.brains[0].runtime.getGlobal("ticks") == 5 and
  later.brains[0].runtime.getGlobal("late") == 1

# A policy the game stopped is started again by switching it off and on.
setPilot("knobs", "ticks = ticks + 1\nif ticks > 6 then\n  while 1 = 1\n  " &
  "wend\nend if\n", 5)
discard later.steer(0)
later.play(2)
doAssert later.steer(0).told("policy stopped") and
  pilotStatus().state == "stopped"
discard switchPilot(false)
discard later.steer(0)
discard switchPilot(true)
doAssert later.steer(0).told("knobs (version 5) is steering your units.")
doAssert pilotStatus().state == "running"
later.play(1)
doAssert later.brains[0].runtime.getGlobal("ticks") == 1

# Everything the policy prints and annotates in a match is kept with the
# tick, and saved beside each replay of the match for the cogent to read.
block:
  setPilot("talker", Talker, 1)
  let talking = newMatch()
  doAssert talking.steer(0).told("talker (version 1)")
  talking.play(3)
  status = pilotStatus()
  doAssert status.annotations.get == 3, $status
  doAssert status.logLines.get == 7, "the policy, then a print and " &
    "an annotation a tick: " & $status
  replayFolder = createTempDir("lvd-cogent-pilot-", "")
  let
    saved = saveLibraryReplay(talking.recorder.data, replayFolder)
    name = saved.splitFile().name
    log = saved.changeFileExt(PolicyLogExt)
  doAssert fileExists(log), "the log is saved beside the replay"
  let lines = readFile(log).strip().splitLines()
  doAssert lines.len == 7
  doAssert parseJson(lines[0]) == %*{
    "time": 0, "policy": "talker", "version": 1, "seat": 0}
  doAssert parseJson(lines[1])["print"].getStr.startsWith("tick ")
  doAssert parseJson(lines[2]){"args", "workers"}.getInt == 3 and
    parseJson(lines[2])["kind"].getStr == "intent" and
    parseJson(lines[2])["function"].getStr == "hold"
  # The cogent sees which replays have a log, and reads one in pages.
  let listed = actOnReplays(%*{"kind": "replay_library"})
  doAssert listed["replays"][0]["policy_log"].getBool
  let page = actOnReplays(%*{"kind": "replay_log", "name": name, "limit": 4})
  doAssert page["ok"].getBool and page["lines"].len == 4 and
    page["total"].getInt == 7 and page["after"].getInt == 4, $page
  let rest = actOnReplays(%*{"kind": "replay_log", "name": name, "after": 4})
  doAssert rest["lines"].len == 3 and not rest.hasKey("after")
  doAssert not actOnReplays(
    %*{"kind": "replay_log", "name": "nothing"})["ok"].getBool
  # Another match's replay gets no log from this one.
  var config = defaultConfig(2)
  config.maxTicks = 4000
  config.seed = 77
  config.mapSettings = MapSettings(layout: RandomLayout, size: 90, expansions: 0)
  let other = newLocalMatch(config, ["", ""])
  other.play(1)
  let unlogged = saveLibraryReplay(other.recorder.data, replayFolder)
  doAssert not fileExists(unlogged.changeFileExt(PolicyLogExt))
  removeDir(replayFolder)
  replayFolder = ""

# A stopped policy still holds what it held when it stopped, and a line it
# printed is kept with its tick and handed on once.
setPilot("knobs", "seen = seen + 1\nif seen = 2 then print \"two\"\n" &
  "if seen > 3 then\n  while 1 = 1\n  wend\nend if\n", 6)
discard later.steer(0)
discard takePilotPrints()
later.play(5)
discard later.steer(0)
doAssert pilotStatus().state == "stopped"
doAssert pilotState(@["seen"])["globals"] == %*{"seen": 4}
let printedLines = takePilotPrints()
doAssert printedLines.len == 1 and printedLines[0].text == "two" and
  printedLines[0].tick == later.world.tick - 3, $printedLines
doAssert takePilotPrints().len == 0
doAssert pilotStatus().prints.get ==
  @[PilotPrint(tick: printedLines[0].tick, text: "two")]

# A policy that had never been sent has nothing to switch, or to show.
resetPilot()
doAssert pilotState() == nil
doAssert switchPilot(false) == "Your cogent has sent no policy yet."
resetPilot()
