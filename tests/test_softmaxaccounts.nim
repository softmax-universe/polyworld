## The Softmax account without a browser, a disk or a network: the sign-in
## address and callback, who an answer names, and the account's states.
##
## Run with `-d:cogent`, which puts the Softmax SDK's Nim client on the path.
import std/[json, strutils]
import polyworld/softmaxaccounts

block signInAddress:
  let endpoints = SoftmaxEndpoints(
    site: "https://softmax.com", api: "https://softmax.com/api/observatory"
  )
  let url = signInUrl(endpoints, 5123, "secret")
  doAssert url.startsWith(
    "https://softmax.com/cli-auth?callback=http%3A%2F%2F127.0.0.1%3A5123%2Fcallback")
  doAssert "delivery%3Dredirect" in url and "state%3Dsecret" in url
  # Only the sign-in page's redirect, with the right secret, yields a code.
  let good = "GET /callback?state=secret&code=abc123 HTTP/1.1\r\nHost: x\r\n\r\n"
  doAssert callbackCode(good, "secret") == "abc123"
  doAssert callbackCode(good, "other") == ""
  doAssert callbackCode("GET /callback?state=secret HTTP/1.1\r\n\r\n", "secret") == ""
  doAssert callbackCode("POST /callback?state=secret&code=a HTTP/1.1\r\n\r\n", "secret") == ""
  doAssert callbackCode("GET /other?state=secret&code=a HTTP/1.1\r\n\r\n", "secret") == ""
  doAssert callbackCode("", "secret") == ""

block whoIsSignedIn:
  doAssert signedInAs(200, %*{"user_email": "a@b.c", "subject_type": "user"}) == "a@b.c"
  doAssert signedInAs(200, %*{"subject_type": "anonymous", "id": "x"}) == ""
  doAssert signedInAs(403, %*{"user_email": "a@b.c"}) == ""

block accountStates:
  let account = newSoftmaxAccount("Polyworld test", live = false)
  doAssert not account.signedIn and account.phase == AccountSignedOut
  doAssert not account.takeChange()
  doAssert account.http.started.len == 0

  # A finished sign-in is a change the game connects on, told once.
  account.accept("credential-1")
  doAssert account.signedIn and account.token == "credential-1"
  doAssert account.takeChange() and not account.takeChange()
  doAssert account.http.started[^2].route == "/whoami"
  doAssert account.http.started[^1].route == "/v2/hermes"
  # The game connects only once Softmax has said there is a cogent.
  doAssert not account.hasCogent
  account.handle(HttpReply(tag: "find", status: 200,
    body: """{"provisioning_id":"w1","player_id":"ply_1","status":"ready"}"""))
  doAssert account.hasCogent and account.takeChange()
  account.handle(HttpReply(tag: "whoami", status: 200,
    body: """{"user_email":"player@example.com","subject_type":"user"}"""))
  doAssert account.name == "player@example.com"

  # A request that did not reach Softmax signs nobody out.
  account.handle(HttpReply(tag: "whoami", failure: "timed out"))
  doAssert account.signedIn

  # A credential Softmax no longer knows is dropped, and says why.
  account.handle(HttpReply(tag: "whoami", status: 401, body: "{}"))
  doAssert not account.signedIn and account.phase == AccountSignedOut
  doAssert "expired" in account.status
  doAssert account.store.signedOut and account.takeChange()

  # Signing in again clears that, and signing out sets it.
  account.accept("credential-2")
  doAssert account.signedIn and not account.store.signedOut
  let conversation = account.conversation
  doAssert conversation.len > 0 and account.conversation == conversation
  account.newConversation()
  doAssert account.conversation != conversation
  account.signOut()
  doAssert account.store.conversation.len == 0
  doAssert not account.signedIn and account.name.len == 0
  doAssert account.store.token.len == 0 and account.store.signedOut

  # An exchange answer that arrives with no sign-in under way is ignored.
  account.handle(HttpReply(tag: "exchange", status: 200,
    body: """{"token":"stray"}"""))
  doAssert not account.signedIn
block makingACogent:
  doAssert defaultPlayer(%*[
    {"id": "ply_off", "is_default": true, "disabled_at": "2026-01-01"},
    {"id": "ply_a"}, {"id": "ply_b", "is_default": true}]) == "ply_b"
  doAssert defaultPlayer(%*[{"id": "ply_a", "disabled_at": nil}]) == "ply_a"
  doAssert defaultPlayer(%*[{"id": "../x"}]) == ""
  doAssert defaultPlayer(newJNull()) == ""

  let account = newSoftmaxAccount("Polyworld test", live = false)
  account.accept("credential")
  discard account.takeChange()
  proc last(): HttpStart = account.http.started[^1]

  # No workspace: the account's default player is made a cogent, then its
  # workspace is started, and only then does the game connect.
  account.handle(HttpReply(tag: "find", status: 200, body: "null"))
  doAssert last().route == "/players" and not account.hasCogent
  doAssert account.status == "Making your cogent"
  account.handle(HttpReply(tag: "players", status: 200,
    body: """[{"id":"ply_1","is_default":true}]"""))
  doAssert last().verb == "POST" and last().route == "/v2/cogents"
  doAssert parseJson(last().body) == %*{"player_id": "ply_1"}
  account.handle(HttpReply(tag: "create", status: 201, body: "{}"))
  doAssert last().verb == "PUT" and last().route == "/v2/cogents/ply_1/hermes"
  doAssert not account.hasCogent and not account.takeChange()
  account.handle(HttpReply(tag: "workspace", status: 200,
    body: """{"provisioning_id":"w1","player_id":"ply_1","status":"provisioning"}"""))
  doAssert account.hasCogent and account.takeChange()

  # An account with no player is told so and connects to nothing.
  account.accept("credential")
  discard account.takeChange()
  account.handle(HttpReply(tag: "find", status: 200, body: "null"))
  account.handle(HttpReply(tag: "players", status: 200, body: "[]"))
  doAssert "no player" in account.status and not account.hasCogent

  # When Softmax does not answer the lookup, the connection is left to say why.
  account.accept("credential")
  discard account.takeChange()
  account.handle(HttpReply(tag: "find", failure: "timed out"))
  doAssert account.hasCogent and account.takeChange()
echo "PASS softmax account: sign-in address, callback and states"
