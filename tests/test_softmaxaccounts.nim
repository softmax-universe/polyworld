## The Softmax account: RFC 8628 Device Code sign-in, token refresh & rotation,
## atomic 0600 storage, error handling, legacy credential compatibility, and
## cogent provisioning — tested both offline and against a local mock HTTP server.
##
## Run with `-d:cogent`, which puts the Softmax SDK's Nim client on the path.
import
  std/[json, monotimes, net, os, strutils, tables, tempfiles, times, uri]
when defined(windows):
  {.define: useCpu.} # The hidden test window needs no OpenGL context.
  from windy import newWindow, ivec2, close, pollEvents
import polyworld/softmaxaccounts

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

  # A credential Softmax no longer knows (with no refresh token) is dropped.
  account.handle(HttpReply(tag: "whoami", status: 401, body: "{}"))
  doAssert not account.signedIn and account.phase == AccountSignedOut
  doAssert "expired" in account.status
  doAssert account.store.signedOut and account.takeChange()

  # Signing in again clears that, and signing out sets it.
  account.accept("credential-2")
  doAssert account.signedIn and not account.store.signedOut
  account.signOut()
  doAssert not account.signedIn and account.name.len == 0
  doAssert account.store.accessToken.len == 0 and account.store.signedOut

  # Stray device/refresh replies with no sign-in or refresh under way are ignored.
  account.handle(HttpReply(tag: "device_token", status: 200,
    body: """{"access_token":"stray"}"""))
  account.handle(HttpReply(tag: "refresh_token", status: 200,
    body: """{"access_token":"stray"}"""))
  doAssert not account.signedIn

block offlineDeviceValidationSecurityAndBackoff:
  # HTTPS-only enforcement with explicit loopback HTTP exception.
  doAssert isAllowedOAuthUrl("https://identity.softmax.com")
  doAssert isAllowedOAuthUrl("http://127.0.0.1:8080/device")
  doAssert isAllowedOAuthUrl("http://localhost:8080/device")
  doAssert isAllowedOAuthUrl("http://[::1]:8080/device")
  doAssert not isAllowedOAuthUrl("http://identity.softmax.com")
  doAssert not isAllowedOAuthUrl("http://127.0.0.1.evil.example/device")
  doAssert not isAllowedOAuthUrl("javascript:alert(1)")

  # RFC 8707 resource indicator preserves exact trailing slash; blank overrides fall back to defaults.
  let exactEndpoints = SoftmaxEndpoints(
    issuer: "https://identity.softmax.com/",
    resource: "https://example.com/api/",
    clientId: "  custom-client  ",
    scopes: "  openid profile  "
  )
  doAssert exactEndpoints.resolvedIssuer() == "https://identity.softmax.com"
  doAssert exactEndpoints.resolvedResource() == "https://example.com/api/"
  doAssert exactEndpoints.resolvedClientId() == "custom-client"
  doAssert exactEndpoints.resolvedScopes() == "openid profile"

  let blankEndpoints = SoftmaxEndpoints(
    issuer: "   ",
    resource: "   ",
    clientId: "   ",
    scopes: "   "
  )
  doAssert blankEndpoints.resolvedIssuer() == DefaultIdentityIssuer
  doAssert blankEndpoints.resolvedResource() == DefaultResource
  doAssert blankEndpoints.resolvedClientId() == DefaultClientId
  doAssert blankEndpoints.resolvedScopes() == DefaultScope

  block envOverrides:
    var saved: seq[(string, bool, string)]
    for key in [
      "SOFTMAX_IDENTITY_ISSUER", "SOFTMAX_IDENTITY_RESOURCE",
      "SOFTMAX_IDENTITY_CLIENT_ID", "SOFTMAX_IDENTITY_SCOPES"
    ]:
      saved.add (key, existsEnv(key), getEnv(key))
    defer:
      for (key, existed, val) in saved:
        if existed: putEnv(key, val)
        else: delEnv(key)

    delEnv("SOFTMAX_IDENTITY_ISSUER")
    delEnv("SOFTMAX_IDENTITY_RESOURCE")
    delEnv("SOFTMAX_IDENTITY_CLIENT_ID")
    delEnv("SOFTMAX_IDENTITY_SCOPES")
    let defaults = softmaxEndpoints()
    doAssert defaults.clientId == DefaultClientId
    doAssert defaults.scopes == DefaultScope
    doAssert defaults.resource == DefaultResource

    putEnv("SOFTMAX_IDENTITY_CLIENT_ID", "  polyworld-custom-cli  ")
    putEnv("SOFTMAX_IDENTITY_SCOPES", "  openid offline_access custom:scope  ")
    putEnv("SOFTMAX_IDENTITY_RESOURCE", "  https://staging.softmax.com/api/  ")
    let overridden = softmaxEndpoints()
    doAssert overridden.clientId == "polyworld-custom-cli"
    doAssert overridden.scopes == "openid offline_access custom:scope"
    doAssert overridden.resource == "https://staging.softmax.com/api/"

    let customAccount = newSoftmaxAccount("Polyworld env test", live = false)
    customAccount.startSignIn(mono = 500.0)
    doAssert customAccount.http.started.len == 1
    let customReq = customAccount.http.started[0]
    var customForm: Table[string, string]
    for (k, v) in decodeQuery(customReq.body):
      customForm[k] = v
    doAssert customForm["client_id"] == "polyworld-custom-cli"
    doAssert customForm["scope"] == "openid offline_access custom:scope"
    doAssert customForm["resource"] == "https://staging.softmax.com/api/"

    putEnv("SOFTMAX_IDENTITY_CLIENT_ID", "   ")
    putEnv("SOFTMAX_IDENTITY_SCOPES", "   ")
    let whitespaceFallback = softmaxEndpoints()
    doAssert whitespaceFallback.clientId == DefaultClientId
    doAssert whitespaceFallback.scopes == DefaultScope

  let account = newSoftmaxAccount("Polyworld test", live = false)
  let t0 = 1_700_000_000.0
  var m0 = 1000.0
  account.startSignIn(mono = m0)
  doAssert account.phase == AccountSigningIn
  doAssert account.http.started.len == 1
  let authReq = account.http.started[^1]
  doAssert authReq.verb == "POST"
  doAssert authReq.route.endsWith("/device/authorize")
  # Reject non-http(s) verification_uri (prevents javascript:/file: browser open).
  account.handle(HttpReply(tag: authReq.tag, status: 200, body: $(%*{
    "device_code": "dc_secret_never_show",
    "user_code": "ABCD-1234",
    "verification_uri": "javascript:alert(1)",
    "expires_in": 600,
    "interval": 5
  })), now = t0, mono = m0)
  doAssert account.phase == AccountSignedOut
  doAssert "dc_secret_never_show" notin account.status

  # Unknown OAuth error values are never reflected into status text.
  account.startSignIn(mono = m0)
  let errTag = account.http.started[^1].tag
  account.handle(HttpReply(tag: errTag, status: 400, body: $(%*{
    "error": "leaked_secret_token_xyz"
  })), now = t0, mono = m0)
  doAssert account.phase == AccountSignedOut
  doAssert "leaked_secret_token_xyz" notin account.status

  # Off-origin redirected OAuth response is rejected.
  account.startSignIn(mono = m0)
  let redirTag = account.http.started[^1].tag
  account.handle(HttpReply(
    tag: redirTag,
    status: 200,
    finalUrl: "https://evil.example/device/authorize",
    body: $(%*{
      "device_code": "dc_redir",
      "user_code": "ABCD-1234",
      "verification_uri": "https://identity.softmax.com/device",
      "expires_in": 600,
      "interval": 5
    })
  ), now = t0, mono = m0)
  doAssert account.phase == AccountSignedOut

  # Cancel and restart: stale reply from first attempt is ignored.
  account.startSignIn(mono = m0)
  let staleTag = account.http.started[^1].tag
  account.cancelSignIn()
  doAssert account.phase == AccountSignedOut
  account.startSignIn(mono = m0 + 1.0)
  let freshTag = account.http.started[^1].tag
  doAssert staleTag != freshTag
  account.handle(HttpReply(tag: staleTag, status: 200, body: $(%*{
    "device_code": "dc_stale",
    "user_code": "STAL-1111",
    "verification_uri": "https://identity.softmax.com/device",
    "expires_in": 600,
    "interval": 5
  })), now = t0, mono = m0 + 1.0)
  doAssert account.userCode == ""

  # Wall-clock jump forward does NOT trigger early poll; timeout backs off +5s.
  account.handle(HttpReply(tag: freshTag, status: 200, body: $(%*{
    "device_code": "dc_mono",
    "user_code": "MONO-1234",
    "verification_uri": "https://identity.softmax.com/device",
    "expires_in": 600,
    "interval": 5
  })), now = t0, mono = m0 + 1.0)
  let beforeWallJump = account.http.started.len
  account.pump(now = t0 + 3600.0, mono = m0 + 5.9)
  doAssert account.http.started.len == beforeWallJump,
    "wall-clock jump must not violate monotonic polling interval"
  account.pump(now = t0 + 3600.0, mono = m0 + 6.0)
  doAssert account.http.started.len == beforeWallJump + 1
  let pollTag = account.http.started[^1].tag
  account.handle(HttpReply(tag: pollTag, failure: "Connection timed out"),
    now = t0 + 3600.0, mono = m0 + 6.0)
  doAssert account.phase == AccountSigningIn
  doAssert account.signIn.interval == 10.0,
    "connection timeout must reduce polling frequency"
  account.cancelSignIn()

  # Short-lived access token (30s) must not spin continuous refreshes; HTTP 429 preserves session.
  let shortAcc = newSoftmaxAccount("Polyworld test", live = false)
  shortAcc.acceptSession(
    "tok_short_1", "rt_short_1", int64(t0 + 30.0),
    "https://identity.softmax.com", DefaultClientId,
    expiresIn = 30.0, mono = m0
  )
  let countAfterAccept = shortAcc.http.started.len
  shortAcc.pump(now = t0 + 1.0, mono = m0 + 1.0)
  doAssert shortAcc.http.started.len == countAfterAccept,
    "short-lived token must wait half lifetime before proactive refresh"
  shortAcc.pump(now = t0 + 15.0, mono = m0 + 15.0)
  doAssert shortAcc.http.started.len == countAfterAccept + 1
  let r429Tag = shortAcc.http.started[^1].tag
  shortAcc.handle(HttpReply(tag: r429Tag, status: 429, retryAfter: 12, body: "{}"),
    now = t0 + 15.0, mono = m0 + 15.0)
  doAssert shortAcc.phase == AccountSignedIn and shortAcc.token == "tok_short_1",
    "HTTP 429 must preserve credentials instead of signing out"
  shortAcc.pump(now = t0 + 26.0, mono = m0 + 26.0)
  doAssert shortAcc.http.started.len == countAfterAccept + 1,
    "Retry-After delay must be respected"
  shortAcc.pump(now = t0 + 27.0, mono = m0 + 27.0)
  doAssert shortAcc.http.started.len == countAfterAccept + 2

  # Legacy store parser accepts both {"token": ...} and OAuth JSON.
  let legacy = parseSoftmaxStore(
    """{"token":"usr_legacy_abc","signedOut":false,"panelOpen":true}"""
  )
  doAssert legacy.accessToken == "usr_legacy_abc"
  doAssert legacy.refreshToken == ""
  doAssert legacy.expiresAt == 0
  doAssert legacy.panelOpen and not legacy.signedOut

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

# --- Live local mock HTTP server tests for RFC 8628 + refresh + 0600 storage ---

type
  MockRequest = object
    verb: string
    path: string
    contentType: string
    authorization: string
    body: string

var
  mockPortChan: Channel[int]
  mockReqChan: Channel[MockRequest]
  mockModeChan: Channel[string]

proc sendJson(socket: Socket, status: string, body: JsonNode) =
  let payload = $body
  socket.send(
    "HTTP/1.1 " & status & "\r\n" &
    "Content-Type: application/json\r\n" &
    "Content-Length: " & $payload.len & "\r\n" &
    "Connection: close\r\n\r\n" &
    payload
  )

proc parseForm(body: string): Table[string, string] =
  for (k, v) in decodeQuery(body):
    result[k] = v

proc serveMockIdentity() {.thread.} =
  let server = newSocket()
  server.setSockOpt(OptReuseAddr, true)
  server.bindAddr(Port(0), "127.0.0.1")
  server.listen()
  let port = int(server.getLocalAddr()[1])
  mockPortChan.send(port)
  var
    scenario = "happy"
    devicePollCount = 0
  while true:
    while true:
      let (ok, mode) = mockModeChan.tryRecv()
      if not ok:
        break
      scenario = mode
      devicePollCount = 0
    var socket: Socket
    server.accept(socket)
    try:
      let first = socket.recvLine(timeout = 3000)
      if first.len == 0:
        socket.close()
        continue
      let parts = first.splitWhitespace()
      if parts.len < 2:
        socket.close()
        continue
      let
        verb = parts[0]
        path = parts[1]
      if path == "/__stop":
        sendJson(socket, "200 OK", %*{"ok": true})
        socket.close()
        break
      var
        length = 0
        contentType = ""
        authorization = ""
      while true:
        let line = socket.recvLine(timeout = 3000)
        if line.len == 0 or line == "\r\n":
          break
        let colon = line.find(':')
        if colon > 0:
          let
            hName = line[0 ..< colon].strip().toLowerAscii()
            hVal = line[colon + 1 .. ^1].strip()
          if hName == "content-length":
            length = parseInt(hVal)
          elif hName == "content-type":
            contentType = hVal
          elif hName == "authorization":
            authorization = hVal
      var
        body = ""
        truncated = false
      while body.len < length:
        let chunk = socket.recv(length - body.len, timeout = 3000)
        if chunk.len == 0:
          truncated = true
          break
        body.add chunk
      if truncated:
        socket.close()
        continue
      mockReqChan.send(MockRequest(
        verb: verb,
        path: path,
        contentType: contentType,
        authorization: authorization,
        body: body
      ))
      if verb == "POST" and path == "/device/authorize":
        let base = "http://127.0.0.1:" & $port
        sendJson(socket, "200 OK", %*{
          "device_code": "dc_secret_42",
          "user_code": "WXYZ-1234",
          "verification_uri": base & "/device",
          "verification_uri_complete": base & "/device?user_code=WXYZ-1234",
          "expires_in": 600,
          "interval": 5
        })
      elif verb == "POST" and path == "/token":
        let form = parseForm(body)
        let grantType = form.getOrDefault("grant_type")
        if grantType == DeviceGrantType:
          inc devicePollCount
          if scenario == "access_denied":
            sendJson(socket, "400 Bad Request", %*{
              "error": "access_denied",
              "error_description": "User denied authorization"
            })
          elif scenario == "expired_token":
            sendJson(socket, "400 Bad Request", %*{
              "error": "expired_token",
              "error_description": "Device code expired"
            })
          else:
            case devicePollCount
            of 1:
              sendJson(socket, "400 Bad Request", %*{
                "error": "authorization_pending"
              })
            of 2:
              sendJson(socket, "400 Bad Request", %*{
                "error": "slow_down"
              })
            else:
              sendJson(socket, "200 OK", %*{
                "access_token": "tok_access_1",
                "refresh_token": "tok_refresh_1",
                "token_type": "Bearer",
                "expires_in": 300
              })
        elif grantType == "refresh_token":
          let rt = form.getOrDefault("refresh_token")
          if rt == "tok_refresh_1":
            sendJson(socket, "200 OK", %*{
              "access_token": "tok_access_2",
              "refresh_token": "tok_refresh_2",
              "token_type": "Bearer",
              "expires_in": 600
            })
          elif rt == "tok_refresh_2":
            sendJson(socket, "200 OK", %*{
              "access_token": "tok_access_3",
              "refresh_token": "tok_refresh_3",
              "token_type": "Bearer",
              "expires_in": 600
            })
          else:
            sendJson(socket, "400 Bad Request", %*{
              "error": "invalid_grant"
            })
        else:
          sendJson(socket, "400 Bad Request", %*{
            "error": "unsupported_grant_type"
          })
      elif verb == "GET" and path == "/api/observatory/whoami":
        if authorization in [
          "Bearer tok_access_1", "Bearer tok_access_2",
          "Bearer tok_access_3", "Bearer tok_access_peer",
          "Bearer usr_legacy_cached_123"
        ]:
          sendJson(socket, "200 OK", %*{
            "user_email": "player@softmax.com",
            "subject_type": "user"
          })
        else:
          sendJson(socket, "401 Unauthorized", %*{"error": "unauthorized"})
      elif verb == "GET" and path == "/api/observatory/v2/hermes":
        sendJson(socket, "200 OK", %*{
          "provisioning_id": "ws_1",
          "player_id": "ply_1",
          "status": "ready"
        })
      else:
        sendJson(socket, "404 Not Found", %*{"error": "not_found"})
    except CatchableError:
      discard
    socket.close()
  server.close()

proc pumpFrame(account: SoftmaxAccount, now, mono: float) =
  when defined(windows):
    pollEvents()
  account.pump(now = now, mono = mono)

proc waitUntil(account: SoftmaxAccount, now, mono: float, cond: proc(): bool) =
  let deadline = getMonoTime() + initDuration(seconds = 5)
  while not cond():
    doAssert getMonoTime() < deadline, "timed out waiting for mock HTTP response"
    account.pumpFrame(now, mono)
    sleep(2)

proc drainRequests(): seq[MockRequest] =
  while true:
    let (ok, req) = mockReqChan.tryRecv()
    if not ok:
      break
    result.add req

proc waitForRequest(account: SoftmaxAccount, now, mono: float): MockRequest =
  let deadline = getMonoTime() + initDuration(seconds = 5)
  while true:
    account.pumpFrame(now, mono)
    let (ok, req) = mockReqChan.tryRecv()
    if ok:
      return req
    doAssert getMonoTime() < deadline, "timed out waiting for mock HTTP request"
    sleep(2)

block liveMockServerSuite:
  mockPortChan.open()
  mockReqChan.open()
  mockModeChan.open()
  var serverThread: Thread[void]
  createThread(serverThread, serveMockIdentity)
  let port = mockPortChan.recv()
  let baseUrl = "http://127.0.0.1:" & $port

  let tempHome = createTempDir("polyworld-softmax-auth-", "")
  let appName = "PolyworldAuthTest"
  var savedEnv: seq[(string, bool, string)]
  for key in [
    "HOME", "XDG_CONFIG_HOME", "APPDATA",
    "SOFTMAX_IDENTITY_ISSUER", "SOFTMAX_IDENTITY_RESOURCE",
    "SOFTMAX_IDENTITY_CLIENT_ID", "SOFTMAX_IDENTITY_SCOPES",
    "SOFTMAX_API_URL", "SOFTMAX_TOKEN", "SOFTMAX_CONFIG_DIR"
  ]:
    savedEnv.add (key, existsEnv(key), getEnv(key))

  defer:
    # Stop mock server cleanly.
    try:
      let stopSock = newSocket()
      stopSock.connect("127.0.0.1", Port(port))
      stopSock.send("GET /__stop HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
      discard stopSock.recvLine(timeout = 1000)
      stopSock.close()
    except CatchableError:
      discard
    joinThread(serverThread)
    mockPortChan.close()
    mockReqChan.close()
    mockModeChan.close()
    for (key, existed, val) in savedEnv:
      if existed:
        putEnv(key, val)
      else:
        delEnv(key)
    removeDir(tempHome)

  putEnv("HOME", tempHome)
  putEnv("XDG_CONFIG_HOME", tempHome / "xdg")
  putEnv("APPDATA", tempHome / "appdata")
  putEnv("SOFTMAX_CONFIG_DIR", tempHome / "softmax_cli")
  putEnv("SOFTMAX_IDENTITY_ISSUER", baseUrl)
  delEnv("SOFTMAX_IDENTITY_RESOURCE")
  delEnv("SOFTMAX_IDENTITY_CLIENT_ID")
  delEnv("SOFTMAX_IDENTITY_SCOPES")
  putEnv("SOFTMAX_API_URL", baseUrl & "/api")
  delEnv("SOFTMAX_TOKEN")

  # 1. Full RFC 8628 flow: authorize -> pending -> slow_down (+5s) -> token -> 0600 atomic save.
  let account = newSoftmaxAccount(appName, live = true)
  defer: account.close()
  doAssert not account.signedIn and account.phase == AccountSignedOut

  var openedUrl = ""
  account.openBrowser = proc(url: string) =
    openedUrl = url

  var
    fakeNow = 1_750_000_000.0
    fakeMono = 10_000.0
  when defined(windows):
    block liveMatchFrame:
      let window = newWindow("Account polling", ivec2(64, 64), visible = false)
      defer: window.close()
      var frames = 0
      window.onFrame = proc() =
        inc frames
        doAssert frames == 1, "account polling re-entered the match frame"
        account.pump(now = fakeNow, mono = fakeMono)
      pollEvents()
      doAssert frames == 1

  account.startSignIn(mono = fakeMono)
  doAssert account.phase == AccountSigningIn

  let authReq = waitForRequest(account, fakeNow, fakeMono)
  doAssert authReq.verb == "POST" and authReq.path == "/device/authorize"
  doAssert "application/x-www-form-urlencoded" in authReq.contentType
  doAssert authReq.authorization == ""
  let authForm = parseForm(authReq.body)
  doAssert authForm["client_id"] == DefaultClientId
  doAssert authForm["resource"] == DefaultResource
  doAssert authForm["scope"] == DefaultScope

  waitUntil(account, fakeNow, fakeMono, proc(): bool = account.userCode.len > 0)
  doAssert account.userCode == "WXYZ-1234"
  doAssert account.verificationUri == baseUrl & "/device"
  doAssert account.signInUrl == baseUrl & "/device?user_code=WXYZ-1234"
  doAssert openedUrl == baseUrl & "/device?user_code=WXYZ-1234"
  doAssert "WXYZ-1234" in account.status and (baseUrl & "/device") in account.status
  doAssert "dc_secret_42" notin account.status

  # Must NOT poll before interval (5s).
  account.pump(now = fakeNow + 4.9, mono = fakeMono + 4.9)
  sleep(15)
  doAssert drainRequests().len == 0

  # Poll 1 at +5s -> authorization_pending.
  fakeNow += 5.0
  fakeMono += 5.0
  let poll1 = waitForRequest(account, fakeNow, fakeMono)
  doAssert poll1.verb == "POST" and poll1.path == "/token"
  doAssert "application/x-www-form-urlencoded" in poll1.contentType
  let poll1Form = parseForm(poll1.body)
  doAssert poll1Form["grant_type"] == DeviceGrantType
  doAssert poll1Form["client_id"] == DefaultClientId
  doAssert poll1Form["device_code"] == "dc_secret_42"
  waitUntil(account, fakeNow, fakeMono, proc(): bool = not account.signIn.polling)
  doAssert account.phase == AccountSigningIn
  doAssert account.signIn.interval == 5.0

  # Poll 2 at +5s -> slow_down (must add +5s => 10s interval!).
  fakeNow += 5.0
  fakeMono += 5.0
  let poll2 = waitForRequest(account, fakeNow, fakeMono)
  doAssert poll2.path == "/token"
  waitUntil(account, fakeNow, fakeMono, proc(): bool = not account.signIn.polling)
  doAssert account.phase == AccountSigningIn
  doAssert account.signIn.interval == 10.0

  # Must NOT poll at +9.9s after slow_down!
  account.pump(now = fakeNow + 9.9, mono = fakeMono + 9.9)
  sleep(15)
  doAssert drainRequests().len == 0

  # Poll 3 at +10s -> token issued!
  fakeNow += 10.0
  fakeMono += 10.0
  let poll3 = waitForRequest(account, fakeNow, fakeMono)
  doAssert poll3.path == "/token"
  waitUntil(account, fakeNow, fakeMono, proc(): bool =
    account.phase == AccountSignedIn and account.hasCogent and
    account.name == "player@softmax.com"
  )
  doAssert account.token == "tok_access_1"
  doAssert account.store.refreshToken == "tok_refresh_1"
  doAssert account.store.expiresAt == int64(fakeNow + 300.0)
  doAssert account.store.issuer == baseUrl
  doAssert account.store.clientId == DefaultClientId
  doAssert account.takeChange()

  # Verify atomic 0600 credential file and no leftover .tmp files.
  let storePath = softmaxStorePath(appName)
  doAssert fileExists(storePath)
  when not defined(windows):
    doAssert getFilePermissions(storePath) == {fpUserRead, fpUserWrite},
      "expected 0600 permissions on softmax.json"
  for kind, path in walkDir(storePath.parentDir()):
    doAssert ".tmp." notin path.extractFilename(), "leftover tmp file: " & path
  let persisted1 = readSoftmaxStore(appName)
  doAssert persisted1.accessToken == "tok_access_1"
  doAssert persisted1.refreshToken == "tok_refresh_1"
  doAssert persisted1.issuer == baseUrl
  doAssert persisted1.clientId == DefaultClientId
  discard drainRequests()

  # 2. Proactive refresh_token rotation when near expiry (within 60s margin).
  fakeNow += 270.0
  fakeMono += 270.0
  let refreshReq = waitForRequest(account, fakeNow, fakeMono)
  doAssert refreshReq.verb == "POST" and refreshReq.path == "/token"
  let refreshForm = parseForm(refreshReq.body)
  doAssert refreshForm["grant_type"] == "refresh_token"
  doAssert refreshForm["client_id"] == DefaultClientId
  doAssert refreshForm["refresh_token"] == "tok_refresh_1"
  waitUntil(account, fakeNow, fakeMono, proc(): bool = account.token == "tok_access_2")
  doAssert account.store.refreshToken == "tok_refresh_2"
  doAssert account.hasCogent
  doAssert not account.takeChange(), "background refresh should not reset active chat"
  let persisted2 = readSoftmaxStore(appName)
  doAssert persisted2.accessToken == "tok_access_2"
  doAssert persisted2.refreshToken == "tok_refresh_2"
  when not defined(windows):
    doAssert getFilePermissions(storePath) == {fpUserRead, fpUserWrite}

  # 2b. Concurrent instance already rotated on disk: second instance adopts
  # newer disk session instead of sending the stale token or signing out.
  var peerStore = persisted2
  peerStore.accessToken = "tok_access_peer"
  peerStore.refreshToken = "tok_refresh_peer"
  peerStore.expiresAt = int64(fakeNow + 1200.0)
  saveSoftmaxStore(peerStore, appName)
  discard drainRequests()
  fakeNow += 570.0
  fakeMono += 570.0
  account.pump(now = fakeNow, mono = fakeMono)
  doAssert account.phase == AccountSignedIn
  doAssert account.token == "tok_access_peer"
  doAssert account.store.refreshToken == "tok_refresh_peer"
  doAssert drainRequests().len == 0

  # 3. Startup with expired cached access token + valid refresh token refreshes first!
  var expiredStore = persisted2
  expiredStore.expiresAt = int64(fakeNow - 120.0)
  saveSoftmaxStore(expiredStore, appName)
  discard drainRequests()
  let restarted = newSoftmaxAccount(appName, live = true, now = fakeNow, mono = fakeMono)
  defer: restarted.close()
  doAssert restarted.phase == AccountSignedIn
  let startupRefresh = waitForRequest(restarted, fakeNow, fakeMono)
  doAssert startupRefresh.path == "/token"
  doAssert parseForm(startupRefresh.body)["refresh_token"] == "tok_refresh_2"
  waitUntil(restarted, fakeNow, fakeMono, proc(): bool =
    restarted.token == "tok_access_3" and restarted.hasCogent and
    restarted.name == "player@softmax.com"
  )
  doAssert readSoftmaxStore(appName).refreshToken == "tok_refresh_3"
  discard drainRequests()

  # 4. access_denied stops polling cleanly.
  restarted.signOut(mono = fakeMono)
  mockModeChan.send("access_denied")
  fakeNow += 100.0
  fakeMono += 100.0
  restarted.startSignIn(mono = fakeMono)
  waitUntil(restarted, fakeNow, fakeMono, proc(): bool = restarted.userCode == "WXYZ-1234")
  discard drainRequests()
  fakeNow += 5.0
  fakeMono += 5.0
  discard waitForRequest(restarted, fakeNow, fakeMono)
  waitUntil(restarted, fakeNow, fakeMono, proc(): bool = restarted.phase == AccountSignedOut)
  doAssert restarted.signIn == nil
  doAssert "denied" in restarted.status.toLowerAscii()
  restarted.pump(now = fakeNow + 60.0, mono = fakeMono + 60.0)
  sleep(15)
  doAssert drainRequests().len == 0

  # 5. expired_token stops polling cleanly.
  mockModeChan.send("expired_token")
  fakeNow += 100.0
  fakeMono += 100.0
  restarted.startSignIn(mono = fakeMono)
  waitUntil(restarted, fakeNow, fakeMono, proc(): bool = restarted.userCode == "WXYZ-1234")
  discard drainRequests()
  fakeNow += 5.0
  fakeMono += 5.0
  discard waitForRequest(restarted, fakeNow, fakeMono)
  waitUntil(restarted, fakeNow, fakeMono, proc(): bool = restarted.phase == AccountSignedOut)
  doAssert restarted.signIn == nil
  doAssert "expired" in restarted.status.toLowerAscii()

  # 6. Legacy cached {"token": ...} backwards compatibility on disk.
  writeFile(
    storePath,
    """{"token":"usr_legacy_cached_123","signedOut":false,"panelOpen":true}"""
  )
  discard drainRequests()
  let legacyAccount = newSoftmaxAccount(appName, live = true, now = fakeNow, mono = fakeMono)
  defer: legacyAccount.close()
  doAssert legacyAccount.signedIn
  doAssert legacyAccount.token == "usr_legacy_cached_123"
  doAssert legacyAccount.store.panelOpen
  doAssert not legacyAccount.needsRefresh(fakeNow)
  waitUntil(legacyAccount, fakeNow, fakeMono, proc(): bool =
    legacyAccount.name == "player@softmax.com" and legacyAccount.hasCogent
  )
  for req in drainRequests():
    doAssert req.path != "/token", "legacy token must not trigger OAuth refresh"

  # 7. SOFTMAX_TOKEN env override takes precedence without overwriting disk or refreshing.
  putEnv("SOFTMAX_TOKEN", "env_override_secret")
  doAssert legacyAccount.token == "env_override_secret"
  doAssert not legacyAccount.needsRefresh(fakeNow)
  doAssert readSoftmaxStore(appName).accessToken == "usr_legacy_cached_123"
  delEnv("SOFTMAX_TOKEN")

echo "PASS softmax account: RFC 8628 device code, refresh rotation, 0600 storage, and legacy compatibility"
