## A policy steering the human's own seat in a local match: it is compiled
## before it is taken, runs beside the player, is replaced by a new version,
## and stops when it breaks a limit or the player switches it off.
import std/[json, os, strutils, tempfiles]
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
doAssert pilotStatus() == %*{"state": "none"}

# A policy takes the seat on the next frame and its units go to work.
setPilot("miner", Miner, 1)
doAssert game.steer(0).told("miner (version 1) is steering your units")
doAssert game.steer(0).len == 0, "said once"
game.play(24 * 60)
doAssert not game.brains[0].failed, game.brains[0].lastError
doAssert game.world.players[0].goldGathered > 0
doAssert game.world.players[1].goldGathered == 0, "the other seat is idle"
var status = pilotStatus()
doAssert status["state"].getStr == "running" and status["version"].getInt == 1
doAssert status["decisions"].getInt == 24 * 60
doAssert status["prints"].len > 0 and status["prints"][^1].getStr == "1440"

# A new version replaces the old one in the same match.
setPilot("miner", Miner & "\nmarker = 1\n", 2)
doAssert game.steer(0).told("miner (version 2)")
doAssert pilotStatus()["decisions"].getInt == 0

# The player's switch takes the controller off the seat and puts it back.
doAssert "off" in switchPilot(false)
doAssert game.steer(0).len == 0 and game.brains[0] == nil
doAssert pilotStatus()["state"].getStr == "off"
doAssert "on" in switchPilot(true)
doAssert game.steer(0).told("is steering your units") and game.brains[0] != nil

# A policy that breaks its budget is stopped by the game, and that is said.
setPilot("miner", Runaway, 3)
discard game.steer(0)
game.play(1)
let stopped = game.steer(0)
doAssert stopped.told("Your cogent's policy stopped: "), $stopped
doAssert game.steer(0).len == 0, "said once"
status = pilotStatus()
doAssert status["state"].getStr == "stopped" and "limit" in status["error"].getStr

# With the match over nothing is running, and why the policy stopped can
# still be read. A new policy has not failed: it is held for the next match.
doAssert steer(nil, -1).len == 0
status = pilotStatus()
doAssert status["state"].getStr == "stopped" and
  "limit" in status["error"].getStr and not status.hasKey("decisions")
setPilot("miner", Miner, 4)
status = pilotStatus()
doAssert status["name"].getStr == "miner" and status["version"].getInt == 4
doAssert status["state"].getStr == "held" and not status.hasKey("error")
# The last match's log is still there to save beside its replay.
doAssert status["log_lines"].getInt > 0

# The policy carries over to the next match.
let next = newMatch()
doAssert next.steer(0).told("miner (version 4)") and next.brains[0] != nil
doAssert pilotStatus()["state"].getStr == "running"

# A networked match and a replay are left alone.
let networked = newMatch()
networked.networked = true
doAssert networked.steer(0).told("local matches only") and networked.brains[0] == nil
doAssert networked.steer(0).len == 0, "said once"
let replay = newMatch()
replay.replayMode = true
doAssert replay.steer(0).len == 0 and replay.brains[0] == nil
doAssert pilotStatus()["state"].getStr == "held", "nothing runs in a replay"

# Everything the policy prints and annotates in a match is kept with the
# tick, and saved beside each replay of the match for the cogent to read.
block:
  setPilot("talker", Talker, 1)
  let talking = newMatch()
  doAssert talking.steer(0).told("talker (version 1)")
  talking.play(3)
  status = pilotStatus()
  doAssert status["annotations"].getInt == 3, $status
  doAssert status["log_lines"].getInt == 7, "the policy, then a print and " &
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

# A policy that had never been sent has nothing to switch.
resetPilot()
doAssert switchPilot(false) == "Your cogent has sent no policy yet."
resetPilot()
