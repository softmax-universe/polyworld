## The player's Softmax account in a native client: browser sign-in, the
## stored credential, and who is signed in. Nothing here blocks: requests are
## started and then polled, so call `pump` once per frame.
##
## The credential is, in order: `SOFTMAX_TOKEN`, the one this client's own
## sign-in stored, and the one the `softmax login` command saved. An account
## with no cogent is given one here. Finding and waking a workspace that
## exists, and the AIDE connection, are the SDK's (`softmax_aide`).
##
## Built only with `-d:cogent`, like `cogents`.

import
  std/[base64, json, nativesockets, net, options, os, strutils, sysrand,
    times, uri],
  curly, webby/httpheaders, windy,
  softmax_aide

const
  DefaultSite = "https://softmax.com"
  StoreFile = "softmax.json"
  MaxCallbackBytes = 8192
  SignInSeconds = 600.0

type
  SoftmaxEndpoints* = object
    site*: string
      ## The website that hosts the sign-in page.
    api*: string
      ## The API root, without a trailing slash.

  SoftmaxStore* = object
    ## What the client keeps between launches. It lives in its own file so
    ## the credential never enters the ordinary settings file.
    token*: string
    signedOut*: bool
      ## The player signed out here, so the `softmax login` credential is
      ## not used until they sign in again.
    panelOpen*: bool
    conversation*: string
      ## The open id of the chat session. Opening with it again returns the
      ## same session, so the conversation is there after a restart.
    session*: string
      ## The session of an earlier conversation the player went back to, as
      ## the cogent names it. While set, it is used in place of
      ## `conversation`.

  HttpReply* = object
    tag*: string
    status*: int
    body*: string
    failure*: string
      ## Set when the request did not reach the server.

  HttpStart* = object
    tag*, verb*, route*, body*: string

  SoftmaxHttp* = ref object
    endpoints*: SoftmaxEndpoints
    transport: Curly
    started*: seq[HttpStart]
      ## Requests an offline client would have started, for tests.

  SignIn* = ref object
    ## A pending browser sign-in. The listener exists only while this does.
    url*: string
    state: string
    server, client: Socket
    request: string

  AccountPhase* = enum
    AccountSignedOut
    AccountSigningIn
    AccountSignedIn

  SoftmaxAccount* = ref object
    ## One player's sign-in state. The game reads `token` to connect and
    ## `takeChange` to learn that it must connect again.
    app: string
    phase*: AccountPhase
    status*: string
      ## One plain line that says where the sign-in is.
    name*: string
      ## Who is signed in, once Softmax has said.
    store*: SoftmaxStore
    http*: SoftmaxHttp
    openBrowser*: proc(url: string)
    signIn: SignIn
    signInDeadline: float
    exchanging, changed: bool
    hasCogent*: bool
      ## There is a workspace to connect to, as far as the account can tell.
    player*: string
      ## The player that is the cogent, or is being made one. "" until
      ## Softmax has said.
    live: bool
      ## False for an account that must never touch disk or network (tests).

proc softmaxEndpoints*(): SoftmaxEndpoints =
  ## Reads the endpoints. `SOFTMAX_SITE` overrides the website, and
  ## `SOFTMAX_API_URL` the server, as it does for the `softmax` command.
  result.site = getEnv("SOFTMAX_SITE", DefaultSite)
    .strip(chars = {'/'}, leading = false)
  result.api = softmaxServer() & "/observatory"

# Stored credential.

proc readSoftmaxStore*(app: string): SoftmaxStore =
  ## Loads what this client stored.
  let text = getConfig(app, StoreFile)
  if text.len > 0:
    try:
      let node = parseJson(text)
      result.token = node{"token"}.getStr()
      result.signedOut = node{"signedOut"}.getBool()
      result.panelOpen = node{"panelOpen"}.getBool()
      result.conversation = node{"conversation"}.getStr()
      result.session = node{"session"}.getStr()
    except JsonParsingError:
      discard

proc saveSoftmaxStore*(store: SoftmaxStore, app: string) =
  ## Saves the stored account, readable only by its owner.
  setConfig(app, StoreFile, $(%*{
    "token": store.token,
    "signedOut": store.signedOut,
    "panelOpen": store.panelOpen,
    "conversation": store.conversation,
    "session": store.session
  }))
  when not defined(windows) and not defined(emscripten):
    setFilePermissions(
      getConfigHome(app) / StoreFile, {fpUserRead, fpUserWrite}
    )

# Record parsing.

func isA*(node: JsonNode, kind: JsonNodeKind): bool =
  ## True when the node exists and has this kind. Absent fields are nil.
  node != nil and node.kind == kind

proc signedInAs*(status: int, body: JsonNode): string =
  ## Returns who a `whoami` answer names, or "" when it is signed out.
  if status in [401, 403] or not body.isA(JObject):
    return
  if body{"subject_type"}.getStr() == "anonymous":
    return
  for key in ["user_email", "email", "user_id", "id", "subject_id"]:
    let value = body{key}.getStr()
    if value.len > 0:
      return value

proc defaultPlayer*(players: JsonNode): string =
  ## The player that is given the cogent: the account's default one, or its
  ## first that is not disabled. Returns "" when the account has none.
  for player in players.getElems:
    let id = player{"id"}.getStr()
    if player{"disabled_at"}.isA(JString) or id.len == 0 or
        not id.allCharsInSet(Letters + Digits + {'-', '_'}):
      continue
    if player{"is_default"}.getBool():
      return id
    if result.len == 0:
      result = id

# HTTPS.

proc newSoftmaxHttp*(endpoints: SoftmaxEndpoints): SoftmaxHttp =
  ## Makes the HTTPS client. Each client owns its transport, so its replies
  ## are never taken by another part of the program.
  SoftmaxHttp(endpoints: endpoints, transport: newCurly(4))

proc newOfflineSoftmaxHttp*(): SoftmaxHttp =
  ## Makes a client that records requests and sends nothing, for tests.
  SoftmaxHttp()

proc start*(
  http: SoftmaxHttp, tag, verb, route: string, token = "", body = "",
  timeout = 35, elevated = false, extra: seq[(string, string)] = @[]
) =
  ## Starts a request to an API route. `poll` returns its reply later.
  ## A `route` that is a whole address is asked as it is, which is how a
  ## download link Softmax handed out is fetched: give it no `token`.
  ## `elevated` asks with a Softmax team member's privileges, which Softmax
  ## grants only to an account that has them. `extra` is headers a storage
  ## link must be sent with; a body sent to a whole address is not JSON.
  if http.transport == nil:
    http.started.add HttpStart(tag: tag, verb: verb, route: route, body: body)
    return
  var headers: HttpHeaders
  if token.len > 0:
    headers["Authorization"] = "Bearer " & token
  let whole = route.startsWith("http://") or route.startsWith("https://")
  if body.len > 0 and not whole:
    headers["Content-Type"] = "application/json"
  if elevated:
    headers["X-Use-Elevated-Privileges"] = "true"
  for (name, value) in extra:
    headers[name] = value
  let url = if whole: route else: http.endpoints.api & route
  http.transport.startRequest(
    verb, url, headers, body, timeout = timeout, tag = tag
  )

proc poll*(http: SoftmaxHttp): Option[HttpReply] =
  ## Returns one finished request, if any has finished.
  if http.transport == nil:
    return
  let finished = http.transport.pollForResponse()
  if finished.isSome:
    let done = finished.get()
    result = some(HttpReply(
      tag: done.response.request.tag,
      status: done.response.code,
      body: done.response.body,
      failure: done.error
    ))

proc jsonBody*(reply: HttpReply): JsonNode =
  ## Parses a reply body, or returns null for anything that is not JSON.
  try:
    parseJson(reply.body)
  except JsonParsingError:
    newJNull()

# Browser sign-in.

proc randomToken(bytes: int): string =
  ## Returns a URL-safe random secret.
  var raw = newSeq[byte](bytes)
  if not urandom(raw):
    raise newException(OSError, "No random bytes for the sign-in secret")
  encode(raw, safe = true).strip(chars = {'='})

proc signInUrl*(endpoints: SoftmaxEndpoints, port: int, state: string): string =
  ## Returns the page the browser opens to sign in.
  # `delivery=redirect` makes the page send the browser to the loopback
  # address. Browsers block a background fetch from a website to it.
  let callback = "http://127.0.0.1:" & $port & "/callback?state=" & state &
    "&delivery=redirect"
  endpoints.site & "/cli-auth?callback=" & encodeUrl(callback, usePlus = false)

proc callbackCode*(request, state: string): string =
  ## Returns the one-time code from a callback request, or "" for any request
  ## that is not the sign-in page's redirect with the right secret.
  let lines = request.splitLines()
  if lines.len == 0:
    return
  let words = strutils.splitWhitespace(lines[0])
  if words.len < 2 or words[0] != "GET":
    return
  let target = parseUri("http://127.0.0.1" & words[1])
  if target.path != "/callback":
    return
  var code, seenState = ""
  for (key, value) in decodeQuery(target.query):
    case key
    of "state": seenState = value
    of "code": code = value
    else: discard
  if seenState == state:
    result = code.strip()

proc startSignIn*(endpoints: SoftmaxEndpoints): SignIn =
  ## Opens the loopback listener and returns the sign-in to poll.
  result = SignIn(state: randomToken(24))
  # Softmax sends codes only to the loopback address, so IPv4 alone.
  result.server = newSocket()
  result.server.setSockOpt(OptReuseAddr, true)
  result.server.bindAddr(Port(0), "127.0.0.1")
  result.server.listen()
  result.server.getFd().setBlocking(false)
  let port = result.server.getLocalAddr()[1].int
  result.url = signInUrl(endpoints, port, result.state)

proc answer(signIn: SignIn, head, body: string) =
  ## Answers the browser and drops its connection.
  if signIn.client == nil:
    return
  # The cross-origin headers let a sign-in page that fetches this address,
  # instead of navigating to it, see that it worked.
  let response = "HTTP/1.1 " & head & "\r\n" &
    "Content-Type: text/html; charset=utf-8\r\n" &
    "Content-Length: " & $body.len & "\r\n" &
    "Access-Control-Allow-Origin: *\r\n" &
    "Access-Control-Allow-Private-Network: true\r\n" &
    "Connection: close\r\n\r\n" & body
  try:
    signIn.client.getFd().setBlocking(true)
    signIn.client.send(response)
  except OSError:
    discard
  signIn.client.close()
  signIn.client = nil
  signIn.request = ""

proc poll*(signIn: SignIn): string =
  ## Returns the one-time code once the browser has delivered it, else "".
  ## The browser's connection stays open until `finish` answers it.
  if signIn.server == nil:
    return
  if signIn.client == nil:
    let (handle, _) = signIn.server.getFd().accept()
    if handle == osInvalidSocket:
      return
    signIn.client = newSocket(handle)
    signIn.client.getFd().setBlocking(false)
    signIn.request = ""
  var chunk = newString(2048)
  let got = signIn.client.getFd().recv(chunk[0].addr, chunk.len.cint, 0)
  if got > 0:
    signIn.request.add chunk[0 ..< got]
  elif got == 0:
    # A spare connection the browser opened and never used.
    signIn.client.close()
    signIn.client = nil
    return
  if "\r\n\r\n" notin signIn.request:
    if signIn.request.len > MaxCallbackBytes:
      signIn.answer("400 Bad Request", "")
    return
  result = callbackCode(signIn.request, signIn.state)
  if result.len == 0:
    if signIn.request.startsWith("OPTIONS "):
      signIn.answer("204 No Content", "")
    else:
      signIn.answer("404 Not Found", "")

proc finish*(signIn: SignIn, title, message: string) =
  ## Shows the browser the outcome and closes the listener.
  signIn.answer(
    "200 OK",
    "<!doctype html><meta charset=\"utf-8\"><title>" & title & "</title>" &
    "<body style=\"font-family:sans-serif;margin:3em\"><h1>" & title &
    "</h1><p>" & message & "</p></body>"
  )
  if signIn.server != nil:
    signIn.server.close()
    signIn.server = nil

# The account.

proc token*(account: SoftmaxAccount): string =
  ## The credential to act as the player, or "" when there is none.
  if account.live and getEnv("SOFTMAX_TOKEN").len > 0:
    # For development. It is used as it is and never stored.
    return getEnv("SOFTMAX_TOKEN")
  if account.store.token.len > 0:
    return account.store.token
  if account.live and not account.store.signedOut:
    # What `softmax login` saved.
    result = softmaxCredential()

proc signedIn*(account: SoftmaxAccount): bool =
  ## True when there is a credential to connect with.
  account.token.len > 0

proc save(account: SoftmaxAccount) =
  if account.live:
    account.store.saveSoftmaxStore(account.app)

proc rememberPanel*(account: SoftmaxAccount, open: bool) =
  ## Stores whether the chat panel is open, for the next launch.
  if account.store.panelOpen != open:
    account.store.panelOpen = open
    account.save()

proc check(account: SoftmaxAccount) =
  ## Asks Softmax who the credential belongs to and whether they have a
  ## cogent. The game connects once the second is answered.
  account.hasCogent = false
  account.status = "Finding your cogent"
  account.http.start("whoami", "GET", "/whoami", account.token)
  account.http.start("find", "GET", "/v2/hermes", account.token)

proc conversation*(account: SoftmaxAccount): string =
  ## The open id of the player's conversation, made on first use.
  if account.store.conversation.len == 0:
    account.store.conversation = newRequestId()
    account.save()
  account.store.conversation

proc session*(account: SoftmaxAccount): string =
  ## The session of the earlier conversation the player went back to, or "".
  account.store.session

proc continueConversation*(account: SoftmaxAccount, session: string) =
  ## Goes back to an earlier conversation, by the session the cogent keeps
  ## it in. It is the one after a restart too.
  account.store.session = session
  account.save()

proc newConversation*(account: SoftmaxAccount) =
  ## Leaves the conversation for a fresh one.
  account.store.conversation = ""
  account.store.session = ""

proc newSoftmaxAccount*(app: string, live = true): SoftmaxAccount =
  ## Loads the stored account. `live = false` makes one for tests that
  ## reads no file, opens no listener and sends nothing.
  result = SoftmaxAccount(app: app, live: live)
  if live:
    result.store = readSoftmaxStore(app)
    result.http = newSoftmaxHttp(softmaxEndpoints())
  else:
    result.http = newOfflineSoftmaxHttp()
  if result.signedIn:
    result.phase = AccountSignedIn
    result.check()
  else:
    result.status = "Not signed in"

proc takeChange*(account: SoftmaxAccount): bool =
  ## True once after the credential changed: connect again, or disconnect.
  result = account.changed
  account.changed = false

proc signInUrl*(account: SoftmaxAccount): string =
  ## The sign-in page, for a player whose browser did not open.
  if account.signIn != nil: account.signIn.url else: ""

proc startSignIn*(account: SoftmaxAccount) =
  ## Opens the browser to sign in and waits for it to come back.
  if account.phase == AccountSigningIn:
    return
  try:
    account.signIn = startSignIn(account.http.endpoints)
  except OSError as e:
    account.status = "Could not start the sign-in: " & e.msg
    return
  account.phase = AccountSigningIn
  account.status = "Finish signing in in your browser"
  account.signInDeadline = epochTime() + SignInSeconds
  if account.openBrowser != nil:
    account.openBrowser(account.signIn.url)

proc cancelSignIn*(account: SoftmaxAccount) =
  ## Stops waiting for the browser.
  if account.phase != AccountSigningIn:
    return
  account.signIn.finish("Sign-in cancelled", "You can close this tab.")
  account.signIn = nil
  account.phase = AccountSignedOut
  account.status = "Not signed in"

proc signOut*(account: SoftmaxAccount, status = "Signed out") =
  ## Forgets the credential on this computer. The `softmax login` credential
  ## stays in its own file and is not used again until the player signs in.
  account.store.token = ""
  account.store.signedOut = true
  account.store.conversation = ""
  account.store.session = ""
  account.save()
  account.name = ""
  account.hasCogent = false
  account.phase = AccountSignedOut
  account.status = status
  account.changed = true

proc accept*(account: SoftmaxAccount, token: string) =
  ## Takes the credential a finished sign-in returned.
  account.store.token = token
  account.store.signedOut = false
  # Another account's conversation is not this one's.
  account.store.conversation = ""
  account.store.session = ""
  account.save()
  account.phase = AccountSignedIn
  account.changed = true
  account.check()

proc foundCogent(account: SoftmaxAccount) =
  account.hasCogent = true
  account.status = "Signed in"
  account.changed = true

proc makeCogent(account: SoftmaxAccount, reply: HttpReply, body: JsonNode) =
  ## One step of giving an account its cogent: find out whether it has a
  ## workspace, pick a player, make the player a cogent, start its workspace.
  if account.phase != AccountSignedIn or account.hasCogent:
    return
  let answered = reply.failure.len == 0 and reply.status in 200 .. 299
  case reply.tag
  of "find":
    if body.isA(JObject):
      account.player = body{"player_id"}.getStr()
      account.foundCogent()
    elif answered or reply.status == 404:
      account.status = "Making your cogent"
      account.http.start("players", "GET", "/players", account.token)
    else:
      # Softmax did not say. The connection finds out and says why.
      account.foundCogent()
  of "players":
    account.player = defaultPlayer(body)
    if not answered:
      account.status = "Softmax could not list your players to make a cogent."
    elif account.player.len == 0:
      account.status = "This Softmax account has no player to give a cogent."
    else:
      account.http.start("create", "POST", "/v2/cogents", account.token,
        $(%*{"player_id": account.player}))
  of "create":
    if not answered:
      account.status = "Softmax could not make your cogent."
    else:
      account.status = "Starting your cogent's workspace"
      account.http.start("workspace", "PUT",
        "/v2/cogents/" & account.player & "/hermes", account.token, "{}")
  else:
    if answered and body.isA(JObject):
      account.foundCogent()
    else:
      account.status = "Softmax could not start your cogent's workspace."

proc handle*(account: SoftmaxAccount, reply: HttpReply) =
  ## Applies one finished request. `pump` calls it; tests call it directly.
  let body = reply.jsonBody()
  case reply.tag
  of "exchange":
    account.exchanging = false
    if account.phase != AccountSigningIn or account.signIn == nil:
      return
    let token = body{"token"}.getStr()
    if reply.failure.len > 0 or token.len == 0:
      let why =
        if reply.status == 410:
          "This sign-in code was already used or has expired. Sign in again."
        elif reply.failure.len > 0:
          "Could not reach Softmax: " & reply.failure
        else:
          "Softmax returned no credential."
      account.signIn.finish("Sign-in failed", why)
      account.signIn = nil
      account.phase = AccountSignedOut
      account.status = why
      return
    account.signIn.finish(
      "Signed in to Softmax", "You can close this tab and go back to the game."
    )
    account.signIn = nil
    account.accept(token)
  of "whoami":
    if account.phase != AccountSignedIn or reply.failure.len > 0:
      return
    account.name = signedInAs(reply.status, body)
    if account.name.len == 0 and (reply.status in [401, 403] or
        body{"subject_type"}.getStr() == "anonymous"):
      account.signOut("Your sign-in has expired. Sign in again.")
  of "find", "players", "create", "workspace":
    account.makeCogent(reply, body)
  else:
    discard

proc pump*(account: SoftmaxAccount, now = epochTime()) =
  ## Advances a pending sign-in and reads finished requests.
  if account.phase == AccountSigningIn and account.signIn != nil:
    if now > account.signInDeadline:
      account.signIn.finish("Sign-in timed out", "Start again from the game.")
      account.signIn = nil
      account.phase = AccountSignedOut
      account.status = "The sign-in timed out. Try again."
    elif not account.exchanging:
      let code = account.signIn.poll()
      if code.len > 0:
        account.exchanging = true
        account.status = "Finishing the sign-in"
        account.http.start(
          "exchange", "POST", "/credentials/auth-codes/exchange", "",
          $(%*{"code": code})
        )
  while true:
    let reply = account.http.poll()
    if reply.isNone:
      break
    account.handle(reply.get())
