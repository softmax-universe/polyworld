## Blocking transport for the recording worker. Never follow a redirect with a tape.
import std/[strutils, uri]

const ContentType = "application/octet-stream"

type
  # Only locally constructed diagnostics may be included in the game log.
  RecordingUploadError* = object of CatchableError
  RejectedRecording* = object of RecordingUploadError

proc timeoutMs(verb: string): int32 =
  # A PUT waits for the tape, its chunks and the trace commit.
  if verb == "PUT": 60_000 else: 15_000

proc validReceiver*(endpoint: string): bool =
  let url = parseUri(endpoint)
  if url.port.len > 0 and (not url.port.allCharsInSet(Digits) or
      url.port.len > 5 or parseInt(url.port) notin 1..65535): return false
  url.hostname.len > 0 and url.username == "" and url.password == "" and
    url.query == "" and url.anchor == "" and url.path.len > 0 and
    endpoint.find({'\0'..' ', '\\', '@', '#', '?'}) < 0 and
    (url.scheme == "https" or
      (url.scheme == "http" and url.hostname == "127.0.0.1" and
       endpoint.startsWith("http://127.0.0.1" & (if url.port.len > 0: ":" & url.port else: "") & "/")))

proc checkStatus(verb: string, status: int) =
  if status == 200: return
  let message = verb & " HTTP " & $status
  if status in [413, 422]:
    raise newException(RejectedRecording, message)
  raise newException(RecordingUploadError, message)

when defined(windows):
  import windy/platforms/win32/windefs

  proc failed() {.noreturn.} =
    raise newException(RecordingUploadError, "WinHTTP error " & $GetLastError())

  proc send(conn: HINTERNET, url: Uri, verb, body, ticket: string): string =
    let
      methodName = newWideCString(verb)
      path = newWideCString(url.path)
      req = WinHttpOpenRequest(conn, cast[LPCWSTR](addr methodName[0]), cast[LPCWSTR](addr path[0]),
        nil, nil, nil, if url.scheme == "https": WINHTTP_FLAG_SECURE else: 0)
    if req == 0: failed()
    defer: discard WinHttpCloseHandle(req)
    let timeout = timeoutMs(verb)
    if WinHttpSetTimeouts(req, 5000, 5000, timeout, timeout) == 0: failed()
    const RedirectPolicy = 88
    var never: DWORD = 0
    if WinHttpSetOption(req, RedirectPolicy, addr never, sizeof(DWORD).DWORD) == 0: failed()
    var headers = "Content-Type: " & ContentType & "\r\nAccept-Encoding: identity\r\n"
    if ticket != "": headers.add "Authorization: Bearer " & ticket & "\r\n"
    let wideHeaders = newWideCString(headers)
    if WinHttpSendRequest(req, cast[LPCWSTR](addr wideHeaders[0]), headers.len.DWORD,
        unsafeAddr body[0], body.len.DWORD, body.len.DWORD, 0) == 0 or
        WinHttpReceiveResponse(req, nil) == 0: failed()
    var
      status, received: DWORD
      size = sizeof(status).DWORD
    if WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE or WINHTTP_QUERY_FLAG_NUMBER,
        nil, addr status, addr size, nil) == 0: failed()
    checkStatus(verb, status.int)
    var buffer: array[128, char]
    while WinHttpReadData(req, addr buffer[0], 128, addr received) != 0:
      if received == 0: return
      if result.len + received.int > 64: return ""
      for i in 0..<received.int: result.add buffer[i]
    failed()
else:
  import std/[httpclient, net]

  proc send(client: HttpClient, url: Uri, verb, body, ticket: string): string =
    let
      headers = newHttpHeaders({"Content-Type": ContentType, "Accept-Encoding": "identity"})
      httpMethod = if verb == "POST": HttpPost else: HttpPut
    if ticket != "": headers["Authorization"] = "Bearer " & ticket
    client.timeout = timeoutMs(verb)
    try:
      let response = client.request(url, httpMethod = httpMethod, body = body, headers = headers)
      if response.version == "1.0" or "close" in response.headers.getOrDefault("Connection"):
        client.close()
      checkStatus(verb, response.code.int)
      result = response.body
    except IndexDefect, RangeDefect:
      # httpclient indexes three status bytes and casts to 0..599 before
      # returning a response. A malformed proxy reply must not stop a game.
      raise newException(RecordingUploadError, verb & " invalid HTTP status")
    except TimeoutError:
      raise newException(RecordingUploadError, verb & " timeout")
    except SslError:
      raise newException(RecordingUploadError, verb & " TLS error")

proc uploadRecording*(endpoint, digest, bytes: string,
    enabled: proc(endpoint: string): bool {.nimcall, gcsafe.}): bool =
  ## Only send the replay to a receiver that has issued a one-use grant
  ## for this exact payload. A success page from a proxy is not a receipt.
  let url = parseUri(endpoint)
  when defined(windows):
    let
      port = if url.port.len > 0: parseInt(url.port) elif url.scheme == "https": 443 else: 80
      agent = newWideCString("Polyworld")
      host = newWideCString(url.hostname)
      session = WinHttpOpen(cast[LPCWSTR](addr agent[0]), WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, nil, nil, 0)
    if session == 0: failed()
    defer: discard WinHttpCloseHandle(session)
    let conn = WinHttpConnect(session, cast[LPCWSTR](addr host[0]), INTERNET_PORT(port), 0)
    if conn == 0: failed()
    defer: discard WinHttpCloseHandle(conn)
  else:
    let conn = newHttpClient(maxRedirects = 0)
    defer: conn.close()

  if not enabled(endpoint): return false
  let ticket = conn.send(url, "POST", digest & " " & $bytes.len, "")
  if ticket.len != 64 or not ticket.allCharsInSet({'a'..'f', '0'..'9'}):
    raise newException(RecordingUploadError, "invalid grant")
  if not enabled(endpoint): return false
  if conn.send(url, "PUT", bytes, ticket) != digest:
    raise newException(RecordingUploadError, "invalid receipt")
  true
