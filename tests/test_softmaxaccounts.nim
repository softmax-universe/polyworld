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
  doAssert account.http.started[^1].route == "/whoami"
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
  account.signOut()
  doAssert not account.signedIn and account.name.len == 0
  doAssert account.store.token.len == 0 and account.store.signedOut

  # An exchange answer that arrives with no sign-in under way is ignored.
  account.handle(HttpReply(tag: "exchange", status: 200,
    body: """{"token":"stray"}"""))
  doAssert not account.signedIn
echo "PASS softmax account: sign-in address, callback and states"
