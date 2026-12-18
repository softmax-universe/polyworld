## Light vs Dark's cogent integration against the AIDE 2 test peer of the
## Softmax SDK: the game's registration, a chat with a question and its
## answer, policies submitted through the actuator and stored where the
## player picks bot policies, the sensors read and followed during a short
## headless match, the bot seat of that match seen, told and given a new
## program, a match started with a stored policy on its bot seat, the to-do
## list, a view, and the replay and opponent actuators with their events.
##
## `cogent_peer_script.mjs` plays the relay and the cogent. This file plays
## the person and the game: it runs a local match without a window, pumps
## the cogent every frame as the game does, and does what the chat cues. It
## reads what the panel would show from the conversation `cogentchat` keeps.
##
## Run with `-d:cogent`, with AIDE_SDK naming an aide-sdk checkout that has
## had `npm ci`, and Node 24 on the PATH. It needs no network. It is not
## part of a suite: without that checkout it says so and stops.
import std/[json, monotimes, options, os, osproc, posix, sequtils, streams,
  strutils, tempfiles, times]
from windy import pollHttp
import ../games/light_vs_dark/[bots, cogentchat, cogentopponents, multiplayer,
  localagents, presets, replays, sim]

when not defined(cogent):
  {.error: "The game has no cogent without -d:cogent: build this test with it.".}

let sdk = getEnv("AIDE_SDK")
if not fileExists(sdk / "tests/system/cogent-peer.mjs") or
    not dirExists(sdk / "node_modules/ws"):
  quit("Set AIDE_SDK to an aide-sdk checkout that has had `npm ci`.", 0)

proc line(peer: Process): JsonNode =
  let text = peer.outputStream.readLine()
  try:
    parseJson(text)
  except CatchableError:
    quit("The peer's script exited:\n" & text & "\n" &
      peer.outputStream.readAll())

proc wrote(peer: Process): bool =
  ## Whether the script has printed something, without waiting for it.
  var waiting = TPollfd(fd: cint(peer.outputHandle), events: POLLIN)
  poll(addr waiting, 1, 0) > 0

# The game keeps the cogent's policies and to-dos in the player's folders:
# this run has a folder of its own.
let home = createTempDir("polyworld-cogent-", "")
putEnv("HOME", home)
putEnv("XDG_CONFIG_HOME", home / "config")
doAssert opponentDirectory().startsWith(home),
  "the test would write to the player's own folder: " & opponentDirectory()
let peer = startProcess("node",
  args = [currentSourcePath().parentDir / "cogent_peer_script.mjs"],
  options = {poUsePath, poStdErrToStdOut})
# How a game is pointed at a stand-in relay: its address, a workspace id
# and any credential, with nothing looked up.
putEnv("SOFTMAX_API_URL", "ws://127.0.0.1:" & $peer.line()["port"].getInt)
putEnv("SOFTMAX_WORKSPACE_ID", "ws_test")
putEnv("SOFTMAX_TOKEN", "test-credential")

var config = defaultConfig(2)
config.maxTicks = 24 * 60 * 60
config.mapSettings = MapSettings(layout: RandomLayout, size: 90, expansions: 0)
var
  # The player's seat, and a bot that counts and says nothing.
  game = newLocalMatch(config, ["", "beat = beat + 1\n"])
  shown: seq[string]
  read, typed: int
  nextTick = getMonoTime()
let deadline = getMonoTime() + initDuration(seconds = 120)

startCogent()
while not peer.wrote:
  doAssert getMonoTime() < deadline, "the script did not end; shown: " & $shown
  # Windowed LvD drives Windy through pollEvents(). This loop has no window.
  pollHttp()
  if game != nil and getMonoTime() >= nextTick:
    # A match at four times its speed, so the test is short.
    nextTick = getMonoTime() + initDuration(milliseconds = 10)
    proc decide(w: World) =
      game.applyLocalOrders()
      game.runBotDecisions()
    game.world.tickWorld(decide)
  if game != nil:
    pumpLocalPlayers(game, true)
    pumpCogent(game, 0)
  else: pumpCogent()
  while read < cogentTranscript().len:
    let
      line = cogentTranscript()[read]
      text = line.text
    inc read
    if line.kind == LineYou:
      # What the player types is in the conversation once: the thread's own
      # copy of it is not shown again.
      inc typed
      continue
    shown.add text
    case text
    of "Connected to your cogent.":
      sayToCogent("Hello", %*{"screen": "match"})
    of "Which league?":
      sayToCogent("The autumn league.", nil)
    of "Play knobs.":
      # The player picks the stored policy for the bot seat of a new match.
      # The setup hands a match the source of what is picked, and names the
      # seat by the entry.
      config.players.setLen(2)
      config.players[1].name = cogentPolicy("knobs").get.title
      game = newLocalMatch(config,
        ["", cogentPolicy("knobs").get.opponentSource])
    of "Play directly.":
      game = newLocalMatch(config, ["", ""])
      setDirectSeat(localPlayer(game, 1, false))
    of "Leave the match.":
      game = nil
    else:
      discard
  sleep(1)

let report = peer.line()
discard peer.waitForExit()
for step in report["steps"]:
  if not step["ok"].getBool:
    echo "FAIL ", step["name"].getStr, ": ", step["error"].getStr
doAssert report["ok"].getBool, "the script did not pass; shown: " & $shown
doAssert report["steps"].len == 15
doAssert game.recorder.data.actions.countIt(it.kind == ActionHarvest and it.playerId == 1) == 1
setDirectSeat(nil)
closePlayers()
doAssert typed == 2, "the player's two messages, each shown once"
# Two messages from the person, each taken once, on one connection that
# carried the credential in its first frame and opened on the relay's path.
doAssert report["effects"].getInt == 2
doAssert cogentView()["title"].getStr == "Last match"
doAssert takeCogentViewNews() and not takeCogentViewNews()
doAssert report["tokens"] == %*["test-credential"]
doAssert report["paths"] == %*["/v2/workspaces/ws_test/aide/2/frontend"]

proc at(text: string): int =
  result = shown.find(text)
  doAssert result >= 0, "never shown: " & text & "; shown: " & $shown

# What the player saw, in order: the cogent's lines, and the game's own.
# The thread's past comes first.
doAssert at("Earlier.") < at("Which league?")
doAssert at("Connected to your cogent.") < at("Which league?") and
  at("Which league?") < at("Good luck.")
let joined = shown.join(" ")
proc told(text: string) =
  doAssert text in joined, "never shown: " & text & "; shown: " & $shown
told "Your cogent's policy miner is now version 1. Pick \"Cogent: miner v1\"" &
  " under Bot policy to put it on a bot seat."
told "Your cogent's policy miner is now version 2."
told "Your cogent sent a policy this game cannot run."
told "Your cogent's policy rival is now version 1. Pick \"Cogent: rival v1\"" &
  " under Bot policy to put it on a bot seat. It now plays on the bot of " &
  "seat 1."
told "Your cogent told the bot of seat 1: quota 7"
told "Your cogent's policy knobs is now version 2. Pick \"Cogent: knobs v2\"" &
  " under Bot policy to put it on a bot seat. It now plays on the bot of " &
  "seat 1."
for said in ["Earlier.", "Which league?", "Good luck.",
    "Connected to your cogent."]:
  doAssert shown.count(said) == 1, "shown more than once: " & said

# The game stored what the cogent submitted where the setup of a match
# reads its bot policies, one for each name, and has it after a restart.
closeCogent()
var todos: JsonNode
for path in walkDirRec(home):
  doAssert not path.endsWith("cogent_policies.json"), path
  if path.endsWith("cogent_todos.json"):
    todos = parseJson(readFile(path))
doAssert todos != nil, "the game kept no cogent_todos.json under " & home
doAssert todos["todos"].len == 1 and
  todos["todos"][0]["text"].getStr == "Scout earlier"
startCogent()
var picked: seq[string]
for policy in listOpponents():
  doAssert policy.cogent and policy.problem.len == 0
  picked.add policy.title
doAssert picked == @["Cogent: knobs v2", "Cogent: late v1", "Cogent: miner v3",
  "Cogent: rival v2"], $picked
closeCogent()
removeDir(home)
echo "PASS cogent: the game's hello, a question and its answer, policies stored and refused, the sensors pulled and followed through a match, a bot seat seen, told and replaced, a stored policy known on the seat it was picked for, the to-do list, a view, and replay and opponent actions with their events"
