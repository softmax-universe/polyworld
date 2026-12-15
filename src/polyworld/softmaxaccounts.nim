## The player's Softmax account in a native client: RFC 8628 Device Code
## sign-in, token refresh, the stored credential, and who is signed in.
## Nothing here blocks: requests are started and then polled, so call `pump`
## once per frame.
##
## The credential is, in order: `SOFTMAX_TOKEN`, the one this client's own
## sign-in stored, and the one the `softmax login` command saved. An account
## with no cogent is given one here. Finding and waking a workspace that
## exists, and the AIDE connection, are the SDK's (`softmax_aide`).
##
## Built only with `-d:cogent`, like `cogents`.

import
  std/[json, math, monotimes, options, os, strutils, sysrand, times, uri],
  windy,
  softmax_aide/workspaces

when not defined(windows) and not defined(emscripten):
  import std/posix

const
  DefaultIdentityIssuer* = "https://identity.softmax.com"
  DefaultClientId* = "polyworld-cli"
  DefaultResource* = "https://softmax.com/api"
  DefaultScope* =
    "openid profile email offline_access softmax:account cogents:converse"
  DeviceGrantType* = "urn:ietf:params:oauth:grant-type:device_code"
  StoreFile = "softmax.json"
  DefaultPollIntervalSeconds* = 5.0
  SlowDownStepSeconds* = 5.0
  MaxPollIntervalSeconds* = 60.0
  DefaultDeviceExpiresSeconds* = 600.0
  RefreshMarginSeconds* = 60.0
  RefreshRetryDelaySeconds* = 15.0
  SaveRetryDelaySeconds = 5.0
  MaxRetryAfterSeconds = 300
  MaxLifetimeSeconds = 365.0 * 86400.0 * 10.0

  FormHeaders = @[
    ("Content-Type", "application/x-www-form-urlencoded"),
    ("Accept", "application/json")
  ]

  AllowedOAuthErrorCodes = [
    "invalid_request",
    "invalid_client",
    "invalid_grant",
    "unauthorized_client",
    "unsupported_grant_type",
    "invalid_scope",
    "invalid_target",
    "access_denied",
    "expired_token",
    "authorization_pending",
    "slow_down",
    "server_error",
    "temporarily_unavailable"
  ]

type
  SoftmaxEndpoints* = object
    issuer*: string
      ## The identity issuer root for RFC 8628 and token refresh, without a
      ## trailing slash.
    api*: string
      ## The Observatory API root, without a trailing slash.
    resource*: string
      ## The OAuth resource indicator (RFC 8707), preserved verbatim.
    clientId*: string
      ## The OAuth public client identifier.
    scopes*: string
      ## Space-separated OAuth scopes requested during Device Code sign-in.

  SoftmaxStore* = object
    ## What the client keeps between launches. It lives in its own file so
    ## the credential never enters the ordinary settings file.
    accessToken*: string
    refreshToken*: string
    expiresAt*: int64
      ## Unix timestamp (seconds) when `accessToken` expires, or 0 when
      ## unknown (such as a legacy cached token).
    issuer*: string
    clientId*: string
    signedOut*: bool
      ## The player signed out here, so the `softmax login` credential is
      ## not used until they sign in again.
    panelOpen*: bool

  HttpReply* = object
    tag*: string
    status*: int
    body*: string
    failure*: string
      ## Set when the request did not reach the server.
    finalUrl*: string
      ## Effective URL after any HTTP redirects, when reported by transport.
    retryAfter*: int
      ## Parsed integer `Retry-After` header in seconds, or 0 if absent.

  HttpStart* = object
    tag*, verb*, route*, body*: string

  SoftmaxHttp* = ref object
    endpoints*: SoftmaxEndpoints
    online: bool
    pending: seq[HttpRequestHandle]
    completed: seq[HttpReply]
    started*: seq[HttpStart]
      ## Requests an offline client would have started, for tests.

  DeviceSignIn* = ref object
    ## A pending RFC 8628 Device Authorization sign-in.
    attemptId*: uint64
    issuer*: string
    clientId*: string
    deviceCode*: string
    userCode*: string
    verificationUri*: string
    verificationUriComplete*: string
    interval*: float
      ## Minimum seconds between `/token` polls; incremented by 5s on `slow_down`.
    expiresAtMono*: float
      ## Monotonic timestamp (seconds) when the pending device code expires.
    nextPollAtMono*: float
      ## Earliest monotonic timestamp (seconds) for the next `/token` poll.
    authorizing*: bool
    polling*: bool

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
    signIn*: DeviceSignIn
    nextAttemptId: uint64
    refreshAttemptId: uint64
    nextRefreshId: uint64
    refreshIssuer: string
    refreshSentToken: string
    refreshing: bool
    pendingCheckAfterRefresh: bool
    refreshAttemptedOnUnauthorized: bool
    nextRefreshMono: float
    storeDirty: bool
    nextSaveRetryMono: float
    changed: bool
    hasCogent*: bool
      ## There is a workspace to connect to, as far as the account can tell.
    player*: string
      ## The player that is the cogent, or is being made one. "" until
      ## Softmax has said.
    live: bool
      ## False for an account that must never touch disk or network (tests).

proc monoSeconds*(): float =
  ## Monotonic clock in seconds for polling intervals and retry deadlines.
  float(getMonoTime().ticks) / 1_000_000_000.0

func isA*(node: JsonNode, kind: JsonNodeKind): bool =
  ## True when the node exists and has this kind. Absent fields are nil.
  node != nil and node.kind == kind

proc trimTrailingSlash(url: string): string =
  url.strip().strip(chars = {'/'}, leading = false)

proc isLoopbackHttpUrl(url: string): bool =
  if not url.startsWith("http://"):
    return false
  let rest = url["http://".len .. ^1]
  for host in ["127.0.0.1", "localhost", "[::1]"]:
    if rest.startsWith(host):
      if rest.len == host.len or rest[host.len] in {':', '/'}:
        return true
  false

proc isAllowedOAuthUrl*(url: string): bool =
  ## True when `url` is a clean `https://` URL (or an explicit loopback
  ## `http://` URL for local testing) with no whitespace or control chars.
  if url.len == 0:
    return false
  for ch in url:
    if ord(ch) <= 0x20 or ord(ch) >= 0x7f:
      return false
  if url.startsWith("https://"):
    return url.len > "https://".len and url["https://".len] != '/'
  isLoopbackHttpUrl(url)

proc urlOrigin(url: string): string =
  ## Returns `scheme://authority` (lowercased) or "" if not a valid HTTP(S) URL.
  if not isAllowedOAuthUrl(url):
    return ""
  let sep = url.find("://")
  let hostStart = sep + 3
  let slash = url.find('/', start = hostStart)
  let authority =
    if slash >= 0: url[hostStart ..< slash]
    else: url[hostStart .. ^1]
  url[0 ..< sep].toLowerAscii() & "://" & authority.toLowerAscii()

proc sameOAuthOrigin(expectedUrl, finalUrl: string): bool =
  ## True when `finalUrl` is empty (synthetic tests) or has the exact same
  ## scheme and authority as `expectedUrl`.
  if finalUrl.len == 0:
    return true
  let
    expected = urlOrigin(expectedUrl)
    actual = urlOrigin(finalUrl)
  expected.len > 0 and expected == actual

proc resolvedIssuer*(endpoints: SoftmaxEndpoints): string =
  let cleaned = endpoints.issuer.trimTrailingSlash()
  if cleaned.len > 0:
    cleaned
  else:
    DefaultIdentityIssuer

proc resolvedResource*(endpoints: SoftmaxEndpoints): string =
  ## Preserves the configured RFC 8707 resource indicator verbatim.
  let cleaned = endpoints.resource.strip()
  if cleaned.len > 0:
    cleaned
  else:
    DefaultResource

proc resolvedClientId*(endpoints: SoftmaxEndpoints): string =
  let cleaned = endpoints.clientId.strip()
  if cleaned.len > 0:
    cleaned
  else:
    DefaultClientId

proc resolvedScopes*(endpoints: SoftmaxEndpoints): string =
  let cleaned = endpoints.scopes.strip()
  if cleaned.len > 0:
    cleaned
  else:
    DefaultScope

proc envOrDefault(key, fallback: string): string =
  let value = getEnv(key).strip()
  if value.len > 0:
    value
  else:
    fallback

proc softmaxEndpoints*(): SoftmaxEndpoints =
  ## Reads the endpoints. `SOFTMAX_IDENTITY_ISSUER`,
  ## `SOFTMAX_IDENTITY_RESOURCE`, `SOFTMAX_IDENTITY_CLIENT_ID`, and
  ## `SOFTMAX_IDENTITY_SCOPES` override the OAuth identity settings, and
  ## `SOFTMAX_API_URL` the server, as it does for the `softmax` command.
  result.issuer = envOrDefault("SOFTMAX_IDENTITY_ISSUER", DefaultIdentityIssuer)
    .trimTrailingSlash()
  result.api = softmaxServer() & "/observatory"
  result.resource = envOrDefault("SOFTMAX_IDENTITY_RESOURCE", DefaultResource)
  result.clientId = envOrDefault("SOFTMAX_IDENTITY_CLIENT_ID", DefaultClientId)
  result.scopes = envOrDefault("SOFTMAX_IDENTITY_SCOPES", DefaultScope)

proc encodeForm*(fields: openArray[(string, string)]): string =
  ## Encodes key-value pairs as `application/x-www-form-urlencoded`.
  encodeQuery(fields, usePlus = true, omitEq = false)

proc sanitizeText(text: string, maxLen = 120): string =
  ## Strips control characters and bounds length for safe UI status text.
  for ch in text:
    if ch in {'\r', '\n', '\t'}:
      if result.len > 0 and result[^1] != ' ':
        result.add ' '
    elif ord(ch) >= 0x20 and ord(ch) < 0x7f:
      result.add ch
    if result.len >= maxLen:
      break
  result = result.strip()

proc sanitizeFailure(failure: string): string =
  ## Removes any query string and control characters from a transport error.
  result = sanitizeText(failure, 120)
  let queryStart = result.find('?')
  if queryStart >= 0:
    result = result[0 ..< queryStart].strip()

proc formatOAuthError(prefix, code: string): string =
  ## Formats only allowlisted OAuth error identifiers so upstream secrets
  ## can never leak into UI status text.
  let lowered = code.strip().toLowerAscii()
  if lowered in AllowedOAuthErrorCodes:
    prefix & " (" & lowered & ")."
  else:
    prefix & "."

proc jsonSeconds(node: JsonNode): float =
  ## Reads a positive finite duration in seconds from a JSON number, else 0.
  if node.isA(JInt):
    let value = node.getBiggestInt()
    if value > 0:
      return min(float(value), MaxLifetimeSeconds)
  elif node.isA(JFloat):
    let value = node.getFloat()
    if classify(value) == fcNormal and value > 0.0:
      return min(value, MaxLifetimeSeconds)

proc refreshDelayForLifetime(expiresIn: float): float =
  ## Computes when to proactively refresh an access token of lifetime
  ## `expiresIn` seconds, preventing spin loops on short-lived tokens.
  if expiresIn <= 0.0:
    return 0.0
  let margin = min(RefreshMarginSeconds, expiresIn * 0.5)
  max(1.0, expiresIn - margin)

proc parseRetryAfter(headers: openArray[HttpHeader]): int =
  for header in headers:
    if cmpIgnoreCase(header.key, "retry-after") == 0:
      try:
        let parsed = parseInt(header.value.strip())
        if parsed > 0:
          return min(parsed, MaxRetryAfterSeconds)
      except ValueError:
        discard
  0

proc randomHex(bytes: int): string =
  var raw = newSeq[byte](bytes)
  if not urandom(raw):
    raise newException(OSError, "No random bytes for temporary credential file")
  result = newStringOfCap(bytes * 2)
  for b in raw:
    result.add toHex(b, 2).toLowerAscii()

# Stored credential.

proc parseSoftmaxStore*(text: string): SoftmaxStore =
  ## Parses a stored account file, accepting both OAuth sessions and legacy
  ## `{"token": ...}` files.
  if text.len == 0:
    return
  try:
    let node = parseJson(text)
    if not node.isA(JObject):
      return
    result.accessToken = node{"access_token"}.getStr()
    if result.accessToken.len == 0:
      result.accessToken = node{"token"}.getStr()
    result.refreshToken = node{"refresh_token"}.getStr()
    let expiresNode = node{"expires_at"}
    if expiresNode.isA(JInt):
      result.expiresAt = expiresNode.getBiggestInt()
    elif expiresNode.isA(JFloat):
      let value = expiresNode.getFloat()
      if classify(value) == fcNormal and value > 0.0 and value < 4e12:
        result.expiresAt = int64(value)
    result.issuer = node{"issuer"}.getStr().trimTrailingSlash()
    result.clientId = node{"client_id"}.getStr().strip()
    result.signedOut = node{"signedOut"}.getBool()
    result.panelOpen = node{"panelOpen"}.getBool()
  except JsonParsingError:
    discard

proc serializeSoftmaxStore*(store: SoftmaxStore): string =
  $(%*{
    "access_token": store.accessToken,
    "refresh_token": store.refreshToken,
    "expires_at": store.expiresAt,
    "issuer": store.issuer,
    "client_id": store.clientId,
    "signedOut": store.signedOut,
    "panelOpen": store.panelOpen
  })

proc softmaxStorePath*(app: string): string =
  ## Returns the path where this client stores `softmax.json`.
  when defined(emscripten):
    StoreFile
  else:
    getConfigHome(app) / StoreFile

proc readSoftmaxStore*(app: string): SoftmaxStore =
  ## Loads what this client stored.
  try:
    parseSoftmaxStore(getConfig(app, StoreFile))
  except CatchableError:
    SoftmaxStore()

proc writePrivateAtomic(targetPath, content: string) =
  ## Writes `content` to `targetPath` atomically, creating the temporary file
  ## with mode `0600` on POSIX before writing any credential bytes.
  let configDir = targetPath.parentDir()
  if configDir.len > 0 and not dirExists(configDir):
    createDir(configDir)
  let tmpPath =
    configDir / (targetPath.extractFilename() & ".tmp." &
      $getCurrentProcessId() & "." & randomHex(8))
  when not defined(windows) and not defined(emscripten):
    let fd = posix.open(
      tmpPath.cstring,
      O_WRONLY or O_CREAT or O_EXCL,
      Mode(0o600)
    )
    if fd < 0:
      raiseOSError(osLastError(), tmpPath)
    var closed = false
    try:
      discard posix.fchmod(fd, Mode(0o600))
      var written = 0
      while written < content.len:
        let chunk = posix.write(
          fd, unsafeAddr content[written], content.len - written
        )
        if chunk < 0:
          let err = osLastError()
          if err.cint == EINTR:
            continue
          raiseOSError(err, tmpPath)
        written += chunk
      if posix.fsync(fd) != 0:
        let err = osLastError()
        if err.cint != EINVAL and err.cint != EROFS:
          raiseOSError(err, tmpPath)
      let closeRc = posix.close(fd)
      closed = true
      if closeRc != 0:
        raiseOSError(osLastError(), tmpPath)
      moveFile(tmpPath, targetPath)
    except CatchableError:
      if not closed:
        discard posix.close(fd)
      discard tryRemoveFile(tmpPath)
      raise
  else:
    try:
      writeFile(tmpPath, content)
      moveFile(tmpPath, targetPath)
    except CatchableError:
      discard tryRemoveFile(tmpPath)
      raise

proc saveSoftmaxStore*(store: SoftmaxStore, app: string) =
  ## Saves the stored account atomically, readable only by its owner (`0600`).
  let content = serializeSoftmaxStore(store)
  when defined(emscripten):
    setConfig(app, StoreFile, content)
  else:
    writePrivateAtomic(softmaxStorePath(app), content)

# Record parsing.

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
  ## Makes the HTTPS client backed by Windy's native/platform HTTP transport.
  SoftmaxHttp(endpoints: endpoints, online: true)

proc newOfflineSoftmaxHttp*(endpoints = SoftmaxEndpoints()): SoftmaxHttp =
  ## Makes a client that records requests and sends nothing, for tests.
  SoftmaxHttp(endpoints: endpoints)

proc hasPending*(http: SoftmaxHttp): bool =
  ## True when the HTTP transport still has in-flight requests.
  http != nil and http.online and http.pending.len > 0

proc close*(http: SoftmaxHttp) =
  ## Cancels in-flight work and clears queued replies.
  if http != nil and http.online:
    let handles = http.pending
    http.pending.setLen(0)
    http.completed.setLen(0)
    http.online = false
    if handles.len > 0:
      when not defined(windows) and not defined(emscripten):
        pollHttp()
      for handle in handles:
        handle.cancel()

proc removePending(http: SoftmaxHttp, handle: HttpRequestHandle) =
  for i in 0 ..< http.pending.len:
    if http.pending[i] == handle:
      http.pending.delete(i)
      return

proc start*(
  http: SoftmaxHttp, tag, verb, route: string, token = "", body = "",
  timeout = 35, extra: seq[(string, string)] = @[]
) =
  ## Starts a request to an API route. `poll` returns its reply later.
  ## A `route` that is a whole address is asked as it is, which is how a
  ## download link Softmax handed out or an identity endpoint is fetched:
  ## give it no `token` when calling external or OAuth endpoints.
  ## `extra` is headers a storage link or form request must be sent with;
  ## a body sent to a whole address is not assumed to be JSON.
  if not http.online:
    http.started.add HttpStart(tag: tag, verb: verb, route: route, body: body)
    return
  var headers: seq[HttpHeader]
  if token.len > 0:
    headers.add HttpHeader(key: "Authorization", value: "Bearer " & token)
  let whole = route.startsWith("http://") or route.startsWith("https://")
  if body.len > 0 and not whole:
    headers.add HttpHeader(key: "Content-Type", value: "application/json")
  for (name, value) in extra:
    headers.add HttpHeader(key: name, value: value)
  let
    url = if whole: route else: http.endpoints.api & route
    deadline = epochTime() + float64(max(1, timeout))
    handle = startHttpRequest(
      url, verb = verb, headers = headers, body = body
    )
  handle.deadline = deadline
  http.pending.add handle
  handle.onResponse = proc(response: HttpResponse) =
    http.removePending(handle)
    if not http.online:
      return
    http.completed.add HttpReply(
      tag: tag,
      status: response.code,
      body: response.body,
      retryAfter: parseRetryAfter(response.headers)
    )
  handle.onError = proc(msg: string) =
    http.removePending(handle)
    if not http.online:
      return
    http.completed.add HttpReply(
      tag: tag,
      failure: if msg.len > 0: msg else: "HTTP request failed"
    )

proc poll*(http: SoftmaxHttp): Option[HttpReply] =
  ## Returns one finished request, if any has finished.
  if not http.online:
    return
  # Windy's Windows event loop delivers WinHTTP replies. Calling pollEvents
  # here would recursively dispatch onFrame when a match polls the account.
  when not defined(emscripten):
    pollHttp()
  if http.completed.len > 0:
    result = some(http.completed[0])
    http.completed.delete(0)

proc jsonBody*(reply: HttpReply): JsonNode =
  ## Parses a reply body, or returns null for anything that is not JSON.
  try:
    parseJson(reply.body)
  except JsonParsingError:
    newJNull()

# Tag helpers.

proc matchAttemptTag(tag, prefix: string, expectedId: uint64): bool =
  if tag == prefix:
    return true
  if expectedId > 0 and tag == prefix & ":" & $expectedId:
    return true
  false

# The account.

proc usingEnvToken(account: SoftmaxAccount): bool =
  account.live and getEnv("SOFTMAX_TOKEN").len > 0

proc token*(account: SoftmaxAccount): string =
  ## The credential to act as the player, or "" when there is none.
  if account.usingEnvToken():
    # For development. It is used as it is and never stored.
    return getEnv("SOFTMAX_TOKEN")
  if account.store.accessToken.len > 0:
    return account.store.accessToken
  if account.live and not account.store.signedOut:
    # What `softmax login` saved.
    result = softmaxCredential()

proc signedIn*(account: SoftmaxAccount): bool =
  ## True when there is a credential (or a refresh token to obtain one).
  account.token.len > 0 or
    (not account.store.signedOut and account.store.refreshToken.len > 0)

proc canRefresh(account: SoftmaxAccount): bool =
  not account.usingEnvToken() and account.store.refreshToken.len > 0

proc needsRefresh*(account: SoftmaxAccount, now = epochTime()): bool =
  ## True when the stored OAuth access token is missing, expired, or within
  ## the proactive refresh margin and a refresh token is available.
  if not account.canRefresh():
    return false
  if account.store.accessToken.len == 0:
    return true
  account.store.expiresAt > 0 and
    now >= float(account.store.expiresAt) - RefreshMarginSeconds

proc save(account: SoftmaxAccount, mono = monoSeconds()): bool =
  if not account.live:
    account.storeDirty = false
    return true
  try:
    account.store.saveSoftmaxStore(account.app)
    account.storeDirty = false
    account.nextSaveRetryMono = 0.0
    true
  except CatchableError:
    account.storeDirty = true
    account.nextSaveRetryMono = mono + SaveRetryDelaySeconds
    false

proc adoptDiskSession(
  account: SoftmaxAccount, disk: SoftmaxStore, now, mono: float
): bool =
  ## Adopts a fresher session written by another client instance to avoid
  ## revoking or overwriting rotated credentials.
  if disk.signedOut or disk.accessToken.len == 0:
    return false
  let
    rotated =
      disk.refreshToken.len > 0 and disk.refreshToken != account.store.refreshToken
    fresher =
      disk.accessToken != account.store.accessToken and
      (disk.expiresAt == 0 or float(disk.expiresAt) - RefreshMarginSeconds > now)
  if not rotated and not fresher:
    return false
  let panelOpen = account.store.panelOpen
  account.store = disk
  account.store.panelOpen = panelOpen
  if disk.expiresAt > 0:
    let remaining = float(disk.expiresAt) - now
    if remaining > 0.0:
      account.nextRefreshMono = mono + refreshDelayForLifetime(remaining)
    else:
      account.nextRefreshMono = 0.0
  else:
    account.nextRefreshMono = 0.0
  true

proc rememberPanel*(account: SoftmaxAccount, open: bool) =
  ## Stores whether the chat panel is open, for the next launch.
  if account.store.panelOpen != open:
    account.store.panelOpen = open
    discard account.save()

proc foundCogent(account: SoftmaxAccount) =
  account.hasCogent = true
  account.status = "Signed in"
  account.changed = true

proc check(account: SoftmaxAccount) =
  ## Asks Softmax who the credential belongs to and whether they have a
  ## cogent. The game connects once the second is answered.
  account.hasCogent = false
  if softmaxServer().isRelay:
    # A relay given by its own address, such as a local stand-in, has no
    # platform behind it to ask: the connection goes straight to it.
    account.foundCogent()
    return
  account.status = "Finding your cogent"
  account.http.start("whoami", "GET", "/whoami", account.token)
  account.http.start("find", "GET", "/v2/hermes", account.token)

proc startRefresh(
  account: SoftmaxAccount, now = epochTime(), mono = monoSeconds()
) =
  ## Starts a non-blocking OAuth `refresh_token` request.
  if account.refreshing or not account.canRefresh():
    return
  if account.live:
    let disk = readSoftmaxStore(account.app)
    if account.adoptDiskSession(disk, now, mono) and not account.needsRefresh(now):
      if account.pendingCheckAfterRefresh:
        account.pendingCheckAfterRefresh = false
        account.check()
      return
  let
    issuer =
      if account.store.issuer.len > 0:
        account.store.issuer.trimTrailingSlash()
      else:
        account.http.endpoints.resolvedIssuer()
    clientId =
      if account.store.clientId.len > 0:
        account.store.clientId
      else:
        account.http.endpoints.resolvedClientId()
  if not isAllowedOAuthUrl(issuer):
    account.nextRefreshMono = mono + RefreshRetryDelaySeconds
    return
  inc account.nextRefreshId
  account.refreshAttemptId = account.nextRefreshId
  account.refreshIssuer = issuer
  account.refreshSentToken = account.store.refreshToken
  account.refreshing = true
  let body = encodeForm([
    ("grant_type", "refresh_token"),
    ("client_id", clientId),
    ("refresh_token", account.store.refreshToken)
  ])
  account.http.start(
    "refresh_token:" & $account.refreshAttemptId,
    "POST",
    issuer & "/token",
    body = body,
    extra = FormHeaders
  )

proc newSoftmaxAccount*(
  app: string, live = true, now = epochTime(), mono = monoSeconds()
): SoftmaxAccount =
  ## Loads the stored account. `live = false` makes one for tests that
  ## reads no file and sends nothing.
  result = SoftmaxAccount(app: app, live: live)
  if live:
    result.store = readSoftmaxStore(app)
    result.http = newSoftmaxHttp(softmaxEndpoints())
  else:
    result.http = newOfflineSoftmaxHttp(softmaxEndpoints())
  if result.signedIn:
    result.phase = AccountSignedIn
    if result.needsRefresh(now):
      result.pendingCheckAfterRefresh = true
      result.status = "Refreshing your sign-in"
      result.startRefresh(now, mono)
    else:
      result.check()
  else:
    result.status = "Not signed in"

proc takeChange*(account: SoftmaxAccount): bool =
  ## True once after the credential changed: connect again, or disconnect.
  result = account.changed
  account.changed = false

proc userCode*(account: SoftmaxAccount): string =
  ## The short RFC 8628 user code to verify in the browser, or "".
  if account.signIn != nil: account.signIn.userCode else: ""

proc verificationUri*(account: SoftmaxAccount): string =
  ## The RFC 8628 verification URL, or "".
  if account.signIn != nil: account.signIn.verificationUri else: ""

proc signInUrl*(account: SoftmaxAccount): string =
  ## The sign-in page, preferring `verification_uri_complete` when supplied.
  if account.signIn == nil:
    return ""
  if account.signIn.verificationUriComplete.len > 0:
    account.signIn.verificationUriComplete
  else:
    account.signIn.verificationUri

proc failSignIn(account: SoftmaxAccount, status: string) =
  inc account.nextAttemptId
  account.signIn = nil
  account.phase = AccountSignedOut
  account.status = status

proc startSignIn*(account: SoftmaxAccount, mono = monoSeconds()) =
  ## Starts an RFC 8628 Device Authorization flow against the identity issuer.
  if account.phase == AccountSigningIn:
    return
  let
    issuer = account.http.endpoints.resolvedIssuer()
    clientId = account.http.endpoints.resolvedClientId()
    resource = account.http.endpoints.resolvedResource()
    scopes = account.http.endpoints.resolvedScopes()
  if not isAllowedOAuthUrl(issuer):
    account.status = "Invalid Softmax identity issuer address."
    return
  inc account.nextAttemptId
  inc account.nextRefreshId
  account.refreshing = false
  account.pendingCheckAfterRefresh = false
  account.signIn = DeviceSignIn(
    attemptId: account.nextAttemptId,
    issuer: issuer,
    clientId: clientId,
    interval: DefaultPollIntervalSeconds,
    expiresAtMono: mono + DefaultDeviceExpiresSeconds,
    authorizing: true
  )
  account.phase = AccountSigningIn
  account.status = "Starting sign-in..."
  let body = encodeForm([
    ("client_id", clientId),
    ("scope", scopes),
    ("resource", resource)
  ])
  account.http.start(
    "device_authorize:" & $account.signIn.attemptId,
    "POST",
    issuer & "/device/authorize",
    body = body,
    extra = FormHeaders
  )

proc cancelSignIn*(account: SoftmaxAccount) =
  ## Stops waiting for a pending Device Code sign-in.
  if account.phase != AccountSigningIn:
    return
  account.failSignIn("Not signed in")

proc signOut*(
  account: SoftmaxAccount, status = "Signed out", mono = monoSeconds()
) =
  ## Forgets the credential on this computer. The `softmax login` credential
  ## stays in its own file and is not used again until the player signs in.
  inc account.nextAttemptId
  inc account.nextRefreshId
  account.signIn = nil
  account.refreshing = false
  account.refreshIssuer = ""
  account.refreshSentToken = ""
  account.pendingCheckAfterRefresh = false
  account.refreshAttemptedOnUnauthorized = false
  account.nextRefreshMono = 0.0
  account.store.accessToken = ""
  account.store.refreshToken = ""
  account.store.expiresAt = 0
  account.store.issuer = ""
  account.store.clientId = ""
  account.store.signedOut = true
  let saved = account.save(mono)
  account.name = ""
  account.hasCogent = false
  account.player = ""
  account.phase = AccountSignedOut
  account.status =
    if saved: status
    else: "Signed out locally, but could not update saved credentials."
  account.changed = true

proc close*(account: SoftmaxAccount) =
  ## Cancels any pending sign-in and releases the HTTP transport.
  if account == nil:
    return
  account.cancelSignIn()
  account.http.close()

proc acceptSession*(
  account: SoftmaxAccount,
  accessToken, refreshToken: string,
  expiresAt: int64,
  issuer, clientId: string,
  expiresIn = 0.0,
  mono = monoSeconds()
) =
  ## Stores a completed OAuth token set and begins checking the account.
  inc account.nextAttemptId
  inc account.nextRefreshId
  account.signIn = nil
  account.refreshing = false
  account.refreshIssuer = ""
  account.refreshSentToken = ""
  account.pendingCheckAfterRefresh = false
  account.refreshAttemptedOnUnauthorized = false
  account.nextRefreshMono =
    if expiresIn > 0.0: mono + refreshDelayForLifetime(expiresIn)
    else: 0.0
  account.store.accessToken = accessToken
  account.store.refreshToken = refreshToken
  account.store.expiresAt = expiresAt
  account.store.issuer = issuer.trimTrailingSlash()
  account.store.clientId = clientId.strip()
  account.store.signedOut = false
  discard account.save(mono)
  account.phase = AccountSignedIn
  account.changed = true
  account.check()

proc accept*(account: SoftmaxAccount, token: string) =
  ## Takes a plain bearer credential (legacy or test) and checks the account.
  account.acceptSession(token, "", 0, "", "")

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

proc handleDeviceAuthorize(
  account: SoftmaxAccount, reply: HttpReply, body: JsonNode, mono: float
) =
  if account.phase != AccountSigningIn or account.signIn == nil:
    return
  if not matchAttemptTag(reply.tag, "device_authorize", account.signIn.attemptId):
    return
  let signIn = account.signIn
  signIn.authorizing = false
  if reply.failure.len > 0:
    account.failSignIn(
      "Could not reach Softmax identity server: " & sanitizeFailure(reply.failure)
    )
    return
  if not sameOAuthOrigin(signIn.issuer, reply.finalUrl):
    account.failSignIn("Softmax identity server redirected unexpectedly.")
    return
  if reply.status notin 200 .. 299 or not body.isA(JObject):
    let errCode = if body.isA(JObject): body{"error"}.getStr() else: ""
    account.failSignIn(formatOAuthError("Could not start sign-in", errCode))
    return
  let
    deviceCode = body{"device_code"}.getStr().strip()
    userCode = sanitizeText(body{"user_code"}.getStr(), 64)
    verificationUri = body{"verification_uri"}.getStr().strip()
    rawComplete = body{"verification_uri_complete"}.getStr().strip()
    verificationUriComplete =
      if isAllowedOAuthUrl(rawComplete): rawComplete else: ""
  if deviceCode.len == 0 or userCode.len == 0 or
      not isAllowedOAuthUrl(verificationUri):
    account.failSignIn("Softmax identity server returned an invalid sign-in response.")
    return
  let
    expiresIn = jsonSeconds(body{"expires_in"})
    interval = jsonSeconds(body{"interval"})
  signIn.deviceCode = deviceCode
  signIn.userCode = userCode
  signIn.verificationUri = verificationUri
  signIn.verificationUriComplete = verificationUriComplete
  signIn.interval =
    if interval > 0.0: interval else: DefaultPollIntervalSeconds
  signIn.expiresAtMono =
    mono + (if expiresIn > 0.0: expiresIn else: DefaultDeviceExpiresSeconds)
  signIn.nextPollAtMono = mono + signIn.interval
  account.status = "Enter code " & signIn.userCode & " at " & signIn.verificationUri
  if account.openBrowser != nil:
    account.openBrowser(account.signInUrl)

proc handleDeviceToken(
  account: SoftmaxAccount, reply: HttpReply, body: JsonNode, now, mono: float
) =
  if account.phase != AccountSigningIn or account.signIn == nil:
    return
  if not matchAttemptTag(reply.tag, "device_token", account.signIn.attemptId):
    return
  let signIn = account.signIn
  signIn.polling = false
  if reply.failure.len > 0:
    # RFC 8628 §3.5: reduce polling frequency after connection timeouts/errors.
    signIn.interval = min(signIn.interval + SlowDownStepSeconds, MaxPollIntervalSeconds)
    if mono >= signIn.expiresAtMono:
      account.failSignIn("The sign-in timed out. Try again.")
    else:
      signIn.nextPollAtMono = mono + signIn.interval
    return
  if not sameOAuthOrigin(signIn.issuer, reply.finalUrl):
    account.failSignIn("Softmax identity server redirected unexpectedly.")
    return
  if reply.status in 200 .. 299 and body.isA(JObject):
    let
      accessToken = body{"access_token"}.getStr().strip()
      refreshToken = body{"refresh_token"}.getStr().strip()
      expiresIn = jsonSeconds(body{"expires_in"})
      expiresAt = if expiresIn > 0.0: int64(now + expiresIn) else: 0'i64
    if accessToken.len == 0:
      account.failSignIn("Softmax returned no access token.")
      return
    account.acceptSession(
      accessToken, refreshToken, expiresAt, signIn.issuer, signIn.clientId,
      expiresIn = expiresIn, mono = mono
    )
    return
  let errCode = if body.isA(JObject): body{"error"}.getStr().strip().toLowerAscii() else: ""
  # Process explicit RFC 8628 / OAuth error codes before generic HTTP retry handling.
  case errCode
  of "authorization_pending":
    if mono >= signIn.expiresAtMono:
      account.failSignIn("The sign-in timed out. Try again.")
    else:
      signIn.nextPollAtMono = mono + signIn.interval
    return
  of "slow_down":
    signIn.interval += SlowDownStepSeconds
    if mono >= signIn.expiresAtMono:
      account.failSignIn("The sign-in timed out. Try again.")
    else:
      let delay = max(signIn.interval, float(reply.retryAfter))
      signIn.nextPollAtMono = mono + delay
    return
  of "access_denied":
    account.failSignIn("Sign-in was denied. Try again.")
    return
  of "expired_token":
    account.failSignIn("The sign-in code expired. Sign in again.")
    return
  of "invalid_client", "invalid_grant", "unauthorized_client",
      "unsupported_grant_type", "invalid_request", "invalid_scope", "invalid_target":
    account.failSignIn(formatOAuthError("Sign-in failed", errCode))
    return
  else:
    discard
  if reply.status in [408, 429] or reply.status >= 500 or
      errCode in ["server_error", "temporarily_unavailable"]:
    signIn.interval = min(signIn.interval + SlowDownStepSeconds, MaxPollIntervalSeconds)
    if mono >= signIn.expiresAtMono:
      account.failSignIn("The sign-in timed out. Try again.")
    else:
      let delay = max(signIn.interval, float(reply.retryAfter))
      signIn.nextPollAtMono = mono + delay
    return
  account.failSignIn(formatOAuthError("Sign-in failed", errCode))

proc handleRefreshToken(
  account: SoftmaxAccount, reply: HttpReply, body: JsonNode, now, mono: float
) =
  if account.phase != AccountSignedIn or not account.refreshing:
    return
  if not matchAttemptTag(reply.tag, "refresh_token", account.refreshAttemptId):
    return
  account.refreshing = false
  let
    expectedIssuer =
      if account.refreshIssuer.len > 0: account.refreshIssuer
      else: account.http.endpoints.resolvedIssuer()
    sentRefreshToken = account.refreshSentToken
  account.refreshIssuer = ""
  account.refreshSentToken = ""
  if reply.failure.len > 0:
    account.nextRefreshMono = mono + RefreshRetryDelaySeconds
    if account.pendingCheckAfterRefresh:
      account.status = "Could not reach Softmax to refresh sign-in. Retrying..."
    return
  if not sameOAuthOrigin(expectedIssuer, reply.finalUrl):
    account.nextRefreshMono = mono + RefreshRetryDelaySeconds
    if account.pendingCheckAfterRefresh:
      account.status = "Softmax identity server redirected unexpectedly."
    return
  if reply.status in [408, 429] or reply.status >= 500:
    let delay =
      if reply.retryAfter > 0: float(reply.retryAfter)
      else: RefreshRetryDelaySeconds
    account.nextRefreshMono = mono + delay
    if account.pendingCheckAfterRefresh:
      account.status = "Could not reach Softmax to refresh sign-in. Retrying..."
    return
  if reply.status in 200 .. 299 and body.isA(JObject):
    let
      accessToken = body{"access_token"}.getStr().strip()
      rotatedRefresh = body{"refresh_token"}.getStr().strip()
      expiresIn = jsonSeconds(body{"expires_in"})
      expiresAt = if expiresIn > 0.0: int64(now + expiresIn) else: 0'i64
    if accessToken.len == 0:
      if account.pendingCheckAfterRefresh or
          (account.store.expiresAt > 0 and now >= float(account.store.expiresAt)):
        account.signOut("Your sign-in has expired. Sign in again.", mono = mono)
      else:
        account.nextRefreshMono = mono + RefreshRetryDelaySeconds
      return
    account.store.accessToken = accessToken
    if rotatedRefresh.len > 0:
      account.store.refreshToken = rotatedRefresh
    account.store.expiresAt = expiresAt
    if account.store.issuer.len == 0:
      account.store.issuer = expectedIssuer
    if account.store.clientId.len == 0:
      account.store.clientId = account.http.endpoints.resolvedClientId()
    account.store.signedOut = false
    account.nextRefreshMono =
      if expiresIn > 0.0: mono + refreshDelayForLifetime(expiresIn)
      else: mono + RefreshRetryDelaySeconds
    discard account.save(mono)
    if account.pendingCheckAfterRefresh:
      account.pendingCheckAfterRefresh = false
      account.check()
    return
  # Before signing out on a terminal 4xx (e.g. invalid_grant), check if another
  # local client instance already rotated the refresh token on disk.
  if account.live and sentRefreshToken.len > 0:
    let disk = readSoftmaxStore(account.app)
    if not disk.signedOut and disk.refreshToken.len > 0 and
        disk.refreshToken != sentRefreshToken:
      discard account.adoptDiskSession(disk, now, mono)
      if account.pendingCheckAfterRefresh:
        account.pendingCheckAfterRefresh = false
        account.check()
      return
  account.signOut("Your sign-in has expired. Sign in again.", mono = mono)

proc handle*(
  account: SoftmaxAccount, reply: HttpReply,
  now = epochTime(), mono = monoSeconds()
) =
  ## Applies one finished request. `pump` calls it; tests call it directly.
  let body = reply.jsonBody()
  if reply.tag == "device_authorize" or reply.tag.startsWith("device_authorize:"):
    account.handleDeviceAuthorize(reply, body, mono)
  elif reply.tag == "device_token" or reply.tag.startsWith("device_token:"):
    account.handleDeviceToken(reply, body, now, mono)
  elif reply.tag == "refresh_token" or reply.tag.startsWith("refresh_token:"):
    account.handleRefreshToken(reply, body, now, mono)
  elif reply.tag == "whoami":
    if account.phase != AccountSignedIn or reply.failure.len > 0:
      return
    account.name = signedInAs(reply.status, body)
    if account.name.len > 0:
      account.refreshAttemptedOnUnauthorized = false
    elif reply.status in [401, 403] or
        body{"subject_type"}.getStr() == "anonymous":
      if account.canRefresh() and not account.refreshAttemptedOnUnauthorized:
        account.refreshAttemptedOnUnauthorized = true
        account.pendingCheckAfterRefresh = true
        account.status = "Refreshing your sign-in"
        account.startRefresh(now, mono)
      else:
        account.signOut("Your sign-in has expired. Sign in again.", mono = mono)
  elif reply.tag in ["find", "players", "create", "workspace"]:
    account.makeCogent(reply, body)

proc pump*(account: SoftmaxAccount, now = epochTime(), mono = monoSeconds()) =
  ## Advances a pending sign-in, refreshes expiring tokens, retries deferred
  ## credential writes, and reads finished requests.
  while true:
    let reply = account.http.poll()
    if reply.isNone:
      break
    account.handle(reply.get(), now, mono)

  if account.storeDirty and mono >= account.nextSaveRetryMono:
    discard account.save(mono)

  if account.phase == AccountSigningIn and account.signIn != nil:
    let signIn = account.signIn
    if mono >= signIn.expiresAtMono:
      account.failSignIn("The sign-in timed out. Try again.")
    elif not signIn.authorizing and not signIn.polling and
        signIn.deviceCode.len > 0 and mono >= signIn.nextPollAtMono:
      signIn.polling = true
      let body = encodeForm([
        ("grant_type", DeviceGrantType),
        ("client_id", signIn.clientId),
        ("device_code", signIn.deviceCode)
      ])
      account.http.start(
        "device_token:" & $signIn.attemptId,
        "POST",
        signIn.issuer & "/token",
        body = body,
        extra = FormHeaders
      )
  elif account.phase == AccountSignedIn and not account.refreshing and
      account.needsRefresh(now) and mono >= account.nextRefreshMono:
    account.startRefresh(now, mono)
