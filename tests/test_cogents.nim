## The cogent connection against the scripted AIDE relay the Softmax SDK's own
## tests use, which validates every frame against the published contract.
##
## Run with `-d:cogent`, with AIDE_SDK naming an aide-sdk checkout that has
## had `npm ci`, Node 24 on the PATH, and the network. It is not part of a
## suite: without that checkout it says so and stops.
import std/[json, monotimes, os, osproc, streams, times]
import polyworld/cogents

let sdk = getEnv("AIDE_SDK")
if not fileExists(sdk / "tests/system/relay-peer.mjs") or
    not dirExists(sdk / "node_modules/ws"):
  quit("Set AIDE_SDK to an aide-sdk checkout that has had `npm ci`.", 0)

proc line(peer: Process): JsonNode =
  let text = peer.outputStream.readLine()
  try:
    parseJson(text)
  except CatchableError:
    quit("The scripted relay exited:\n" & text & "\n" &
      peer.outputStream.readAll())

let peer = startProcess("node", args = [sdk / "tests/system/relay-peer.mjs"],
  options = {poUsePath, poStdErrToStdOut})
let cogent = connectCogent("polyworld-test", "What this client is.",
  token = "test-credential",
  server = "http://127.0.0.1:" & $peer.line()["port"].getInt & "/api",
  workspaceId = "58bda2da-38b3-4d5e-9f3a-0c1d2e3f4a5b")
var shown: seq[CogentLine]

proc until(what: string, done: proc(): bool) =
  let deadline = getMonoTime() + initDuration(seconds = 15)
  while not done():
    doAssert getMonoTime() < deadline,
      "never happened: " & what & "; the cogent says: " & cogent.status
    cogent.pump()
    shown.add cogent.takeLines()
    sleep(1)

proc showed(kind: CogentLineKind, text: string): bool =
  CogentLine(kind: kind, text: text) in shown

# The relay refuses the first handshake; the connection comes up on its own.
until("the first connection", proc(): bool = cogent.connected)
doAssert showed(CogentNotice, "Connected to your cogent.")

# The relay takes the message and drops the connection before answering.
# It is sent again under the same id, once, and the reply is shown.
cogent.say("Hello", %*{"client": "polyworld-test"})
doAssert cogent.working
until("the reply", proc(): bool = showed(CogentSays, "Hello back."))
until("the request finishing", proc(): bool = not cogent.working)

# The question the cogent asked on the new connection is shown, and the
# player's next message answers it instead of starting a new request.
doAssert showed(CogentSays, "Which league?")
cogent.say("The autumn league.")
until("the answer being taken", proc(): bool = not cogent.working)
for _ in 0 ..< 200:
  cogent.pump()
  sleep(1)
doAssert cogent.connected
cogent.close()

peer.inputStream.close()
let report = peer.line()
doAssert peer.waitForExit() == 0
doAssert report["effects"].getInt == 1, "one message, taken once"
doAssert report["requests"].len == 2 and
  report["requests"][0] == report["requests"][1]
doAssert report["answered"] ==
  %*{"snapshot": true, "question": true, "policy": true}
doAssert report["policyRefusal"]{"data", "code"}.getStr == "unsupported"
# Nothing is shown twice, however many times the relay was read.
for index, line in shown:
  doAssert line notin shown[0 ..< index], "shown twice: " & line.text
echo "PASS cogent: connect, resend after a lost answer, reply, question and answer"
