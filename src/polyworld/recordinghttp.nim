## Blocking transport for the recording worker. Never follow a redirect with a tape.
import std/[strutils, uri]

const
  TimeoutMs = 15_000
  ContentType = "application/octet-stream"

type RejectedRecording* = object of CatchableError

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

when defined(windows):
  import windy/platforms/win32/windefs

  proc send(endpoint, verb, body, ticket: string): string =
    let
      url = parseUri(endpoint)
      secure = url.scheme == "https"
      port = if url.port.len > 0: parseInt(url.port) elif secure: 443 else: 80
      agent = newWideCString("Polyworld")
      host = newWideCString(url.hostname)
      methodName = newWideCString(verb)
      path = newWideCString(url.path)
      session = WinHttpOpen(cast[LPCWSTR](addr agent[0]), WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, nil, nil, 0)
    if session == 0: return
    defer: discard WinHttpCloseHandle(session)
    if WinHttpSetTimeouts(session, 5000, 5000, TimeoutMs, TimeoutMs) == 0: return
    let conn = WinHttpConnect(session, cast[LPCWSTR](addr host[0]), INTERNET_PORT(port), 0)
    if conn == 0: return
    defer: discard WinHttpCloseHandle(conn)
    let req = WinHttpOpenRequest(conn, cast[LPCWSTR](addr methodName[0]), cast[LPCWSTR](addr path[0]),
      nil, nil, nil, if secure: WINHTTP_FLAG_SECURE else: 0)
    if req == 0: return
    defer: discard WinHttpCloseHandle(req)
    const RedirectPolicy = 88
    var never: DWORD = 0
    if WinHttpSetOption(req, RedirectPolicy, addr never, sizeof(DWORD).DWORD) == 0: return
    var headers = "Content-Type: " & ContentType & "\r\n"
    if ticket != "": headers.add "Authorization: Bearer " & ticket & "\r\n"
    let wideHeaders = newWideCString(headers)
    if WinHttpSendRequest(req, cast[LPCWSTR](addr wideHeaders[0]), headers.len.DWORD,
        unsafeAddr body[0], body.len.DWORD, body.len.DWORD, 0) == 0 or
        WinHttpReceiveResponse(req, nil) == 0: return
    var
      status, received: DWORD
      size = sizeof(status).DWORD
    if WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE or WINHTTP_QUERY_FLAG_NUMBER,
        nil, addr status, addr size, nil) == 0: return
    if status == 413 or status == 422: raise newException(RejectedRecording, "Invalid recording")
    if status != 200: return
    var buffer: array[128, char]
    while WinHttpReadData(req, addr buffer[0], 128, addr received) != 0:
      if received == 0: return
      if result.len + received.int > 128: return ""
      for i in 0..<received.int: result.add buffer[i]
    return ""
else:
  import std/httpclient

  proc send(endpoint, verb, body, ticket: string): string =
    let client = newHttpClient(maxRedirects = 0, timeout = TimeoutMs)
    defer: client.close()
    client.headers = newHttpHeaders({"Content-Type": ContentType})
    if ticket != "": client.headers["Authorization"] = "Bearer " & ticket
    let httpMethod = if verb == "POST": HttpPost else: HttpPut
    let response = client.request(endpoint, httpMethod = httpMethod, body = body)
    if response.code in [Http413, Http422]: raise newException(RejectedRecording, "Invalid recording")
    if response.code == Http200:
      return response.body

proc uploadRecording*(endpoint, digest, bytes: string): bool =
  ## Only send the replay to a receiver that has issued a one-use grant
  ## for this exact payload. A success page from a proxy is not a receipt.
  let ticket = send(endpoint, "POST", digest & " " & $bytes.len, "")
  if ticket.len != 64 or not ticket.allCharsInSet({'a'..'f', '0'..'9'}):
    return false
  send(endpoint, "PUT", bytes, ticket) == digest
