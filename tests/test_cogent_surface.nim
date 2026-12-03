## The parts of the cogent connection the scripted relay does not exercise:
## an action the cogent asks of the client, and what a session record says
## the cogent is working on and waiting for. No network: events are handed
## to `handle` directly and nothing is pumped.
##
## Run with `-d:cogent`, which puts the Softmax SDK's Nim client on the path.
import std/json
import softmax_aide
import polyworld/cogents

let cogent = connectCogent("polyworld-test", "What this client is.",
  token = "test-credential", server = "http://127.0.0.1:9/api",
  workspaceId = "58bda2da-38b3-4d5e-9f3a-0c1d2e3f4a5b",
  openId = "11111111-1111-4111-8111-111111111111")

proc request(name: string, params: JsonNode) =
  cogent.handle(AideEvent(kind: AideRequest,
    id: "22222222-2222-4222-8222-222222222222", name: name, data: params))

# With no game to act, an action is refused like any other unknown request.
request("surface.act", %*{"data": {"kind": "replay.list"}})

# The game is handed the object the cogent sent, not the envelope around it.
var asked: seq[JsonNode]
cogent.act = proc(data: JsonNode): JsonNode =
  asked.add data
  if data{"kind"}.getStr == "replay.list": %*{"ok": true} else: nil
request("surface.act", %*{"scope": {"scope": "workspace", "coworld": nil,
  "league": nil}, "data": {"kind": "replay.list", "tag": "t"}})
request("surface.act", %*{"data": {"kind": "something.else"}})
doAssert asked.len == 2
doAssert asked[0] == %*{"kind": "replay.list", "tag": "t"}

# The same open id is asked for on every connection, so the session is kept.
cogent.handle(AideEvent(kind: AideBound))
cogent.handle(AideEvent(kind: AideResult,
  id: "11111111-1111-4111-8111-111111111111", name: "session.open",
  data: %*{"session": {"id": "sess-1"}}))

# A second session, of source `surface`, is what a hosted workspace sends
# actions to and takes events in. Its record is not the conversation's.
cogent.handle(AideEvent(kind: AideNotification, name: "state.changed",
  data: %*{"resource": "sessions", "change": "upsert", "item": {
    "id": "surf-1", "source": "surface", "active_request_ids": ["r7"],
    "pending": []}}))
doAssert not cogent.stop(), "the surface session's work is not the chat's"

# Nothing is waited for, and nothing is running, until the record says so.
doAssert cogent.approval.len == 0
doAssert not cogent.answerApproval(true) and not cogent.stop()

proc sessionRecord(id: string, active, pending: JsonNode): JsonNode =
  %*{"resource": "sessions", "change": "upsert", "item": {
    "id": id, "active_request_ids": active, "pending": pending}}

cogent.handle(AideEvent(kind: AideNotification, name: "state.changed",
  data: sessionRecord("another-session", %*["r9"], %*[
    {"kind": "approval", "request_id": "p9", "prompt": "Not ours"}])))
doAssert cogent.approval.len == 0, "another session's record is not ours"

cogent.handle(AideEvent(kind: AideNotification, name: "state.changed",
  data: sessionRecord("sess-1", %*["r1"], %*[
    {"kind": "approval", "request_id": "p1", "prompt": "Run the tests?",
      "command": "nim r tests.nim"}])))
doAssert cogent.approval == "Run the tests? [nim r tests.nim]"

cogent.handle(AideEvent(kind: AideNotification, name: "state.changed",
  data: sessionRecord("sess-1", %*[], %*[])))
doAssert cogent.approval.len == 0

# What the cogent is using is shown while it works, and cleared after.
cogent.handle(AideEvent(kind: AideNotification, name: "chat.event",
  data: %*{"session_id": "sess-1", "event": {"kind": "tool.started",
    "name": "softmax_episodes"}}))
doAssert cogent.activity == "using softmax_episodes"
cogent.handle(AideEvent(kind: AideNotification, name: "chat.finished",
  data: %*{"session_id": "sess-1", "status": "completed"}))
doAssert cogent.activity.len == 0
cogent.close()
echo "PASS cogent surface: actions, approvals and activity"
