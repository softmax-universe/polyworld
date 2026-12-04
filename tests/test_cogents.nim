## The cogent connection against the scripted AIDE relay the Softmax SDK's own
## tests use, which validates every frame against the published contract.
##
## Run with `-d:cogent`, with AIDE_SDK naming an aide-sdk checkout that has
## had `npm ci`, Node 24 on the PATH, and the network. It is not part of a
## suite: without that checkout it says so and stops.
import std/[json, monotimes, os, osproc, streams, strutils, times]
import polyworld/cogents

# The list of conversations needs no relay: it is read from records.
block:
  let unbound = connectCogent("polyworld-test", "What this client is.",
    token = "test-credential", server = "http://127.0.0.1:9/api",
    workspaceId = "58bda2da-38b3-4d5e-9f3a-0c1d2e3f4a5b")
  let listed = %*[
    {"id": "old", "source": "user", "parent_session_id": nil,
      "started_at": "2026-12-01T10:00:00.000Z"},
    {"id": "surface", "source": "surface", "parent_session_id": nil,
      "started_at": "2026-12-03T10:00:00.000Z"},
    {"id": "child", "source": "user", "parent_session_id": "old",
      "started_at": "2026-12-03T11:00:00.000Z"},
    {"id": "new", "parent_session_id": nil,
      "started_at": "2026-12-02T10:00:00.000Z"}]
  unbound.listSessions(listed)
  doAssert unbound.sessions.len == 2, "surface and delegated sessions are left out"
  doAssert unbound.sessions[0].id == "new" and unbound.sessions[1].id == "old"
  unbound.showOpening("old", %*[
    {"sequence": 1, "kind": "message",
      "message": {"role": "assistant", "content": "Hello."}},
    {"sequence": 2, "kind": "message",
      "message": {"role": "user", "content": "How are we doing?"}},
    {"sequence": 3, "kind": "message",
      "message": {"role": "user", "content": "And the league?"}}])
  doAssert unbound.sessions[1].opening == "How are we doing?"
  unbound.listSessions(listed)
  doAssert unbound.sessions[1].opening == "How are we doing?",
    "a list read again keeps what is known"
  unbound.close()
  echo "PASS cogent: the list of conversations"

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

# The game's socket is a plain one, so the relay takes the credential from
# its first frame, as the platform does.
putEnv("RELAY_PEER_REQUIRES_AUTH", "1")
let peer = startProcess("node", args = [sdk / "tests/system/relay-peer.mjs"],
  options = {poUsePath, poStdErrToStdOut})
let cogent = connectCogent("polyworld-test", "What this client is.",
  token = "test-credential",
  server = "http://127.0.0.1:" & $peer.line()["port"].getInt & "/api",
  workspaceId = "58bda2da-38b3-4d5e-9f3a-0c1d2e3f4a5b")
var
  shown: seq[CogentLine]
  deployed: seq[CogentPolicy]

# The game's part: this one can use any policy but one that says "again".
cogent.deploy = proc(policy: CogentPolicy): string =
  if "again" in policy.text:
    return "line 1: AGAIN is not a statement"
  deployed.add policy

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
for connection in report["connections"]:
  doAssert connection["credential"].getStr == "message" and
    connection["authorization"].getStr == "Bearer test-credential"
doAssert report["requests"].len == 2 and
  report["requests"][0] == report["requests"][1]
doAssert report["answered"] == %*{"snapshot": true, "question": true,
  "policy": true, "policyUpdate": true, "policyList": true}
# The relay submitted a policy, then an update the game could not use, then
# asked what is held: the first version, which is also all that was deployed.
doAssert report["policyAnswers"] == %*{
  "policy.create": {"result": {"name": "collector", "version": 1}},
  "policy.update": {"error": {"code": -32602,
    "message": "line 1: AGAIN is not a statement"}},
  "policy.list": {"result": {"items": [{"name": "collector", "version": 1}]}}}
doAssert deployed == @[CogentPolicy(name: "collector", text: "pass",
  version: 1)]
doAssert cogent.policies == deployed
doAssert showed(CogentNotice, "Your cogent's policy collector is now version 1.")
# Nothing is shown twice, however many times the relay was read.
for index, line in shown:
  doAssert line notin shown[0 ..< index], "shown twice: " & line.text
echo "PASS cogent: connect, resend after a lost answer, reply, question and answer"
