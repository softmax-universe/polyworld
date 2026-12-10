## Light vs Dark's cogent integration against the AIDE 2 test peer of the
## Softmax SDK: the game's registration, a chat with a question and its
## answer, policies submitted through the actuator, the sensors read and
## followed during a short headless match, the to-do list, a view, and the
## replay and opponent actuators with their events.
##
## `cogent_peer_script.mjs` plays the relay and the cogent. This file plays
## the person and the game: it runs a local match without a window, pumps
## the cogent every frame as the game does, and does what the chat cues. It
## reads what the panel would show from the conversation `cogentchat` keeps.
##
## Run with `-d:cogent`, with AIDE_SDK naming an aide-sdk checkout that has
## had `npm ci`, and Node 24 on the PATH. It needs no network. It is not
## part of a suite: without that checkout it says so and stops.
import std/[json, monotimes, os, osproc, posix, sequtils, streams, strutils,
  tempfiles, times]
from windy import pollHttp
import ../games/light_vs_dark/[bots, cogentchat, cogentpilot, multiplayer,
  presets, sim]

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

# The game keeps the cogent's policies in the player's settings folder:
# this run has a folder of its own.
let home = createTempDir("polyworld-cogent-", "")
putEnv("HOME", home)
putEnv("XDG_CONFIG_HOME", home / "config")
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
  game = newLocalMatch(config, ["", ""])
  shown: seq[string]
  read, typed: int
  nextTick = getMonoTime()
let deadline = getMonoTime() + initDuration(seconds = 120)

resetPilot()
startCogent()
while not peer.wrote:
  doAssert getMonoTime() < deadline, "the script did not end; shown: " & $shown
  # Windowed LvD drives Windy through pollEvents(). This loop has no window.
  pollHttp()
  if game != nil and getMonoTime() >= nextTick:
    # A match at four times its speed, so the test is short.
    nextTick = getMonoTime() + initDuration(milliseconds = 10)
    proc decide(w: World) =
      game.runBotDecisions()
    game.world.tickWorld(decide)
  if game != nil: pumpCogent(game, 0) else: pumpCogent()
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
    of "Switch it off.":
      # The player's own switch, which the game answers in its feed.
      doAssert switchCogentPolicy(false) ==
        "Your cogent's policy scout is off. /cogent on starts it."
    of "Switch it on.":
      doAssert switchCogentPolicy(true) == "Your cogent's policy scout is on."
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
doAssert report["steps"].len == 14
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
doAssert at("Good luck.") < at("Your cogent's policy miner is now version 1.")
for told in ["Your cogent's policy miner is now version 2.",
    "Your cogent's policy scout is now version 1.",
    "Your cogent's policy late is now version 1."]:
  discard at(told)
let joined = shown.join(" ")
for told in ["Your cogent sent a policy this game cannot run.",
    "miner (version 1) is steering your units",
    "scout (version 1) is steering your units",
    "Your cogent's policy stopped: "]:
  doAssert told in joined, "never shown: " & told & "; shown: " & $shown
for said in ["Earlier.", "Which league?", "Good luck.",
    "Connected to your cogent."]:
  doAssert shown.count(said) == 1, "shown more than once: " & said

# The game kept what the cogent submitted, and holds it after a restart.
closeCogent()
resetPilot()
var kept: JsonNode
for path in walkDirRec(home):
  if path.endsWith("cogent_policies.json"):
    kept = parseJson(readFile(path))
doAssert kept != nil, "the game kept no cogent_policies.json under " & home
var todos: JsonNode
for path in walkDirRec(home):
  if path.endsWith("cogent_todos.json"):
    todos = parseJson(readFile(path))
doAssert todos != nil, "the game kept no cogent_todos.json under " & home
doAssert todos["todos"].len == 1 and
  todos["todos"][0]["text"].getStr == "Scout earlier"
doAssert kept["off"].getBool == false and kept["policies"].len == 4
doAssert kept["policies"][3]["name"].getStr == "late" and
  kept["policies"][0] == %*{"name": "miner",
    "text": kept["policies"][0]["text"].getStr, "version": 2}
startCogent()
doAssert pilotName() == "late"
closeCogent()
removeDir(home)
echo "PASS cogent: the game's hello, a question and its answer, policies taken and refused, the sensors pulled and followed through a match, the to-do list, a view, and replay and opponent actions with their events"
