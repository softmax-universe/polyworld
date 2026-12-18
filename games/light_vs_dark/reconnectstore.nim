## Private, local credentials for returning to a relay room after restart.
import std/[json, strutils]
import crunchy
import polyworld/[connections, recordingevidence, rooms]

when not defined(emscripten):
  import std/[os, tempfiles]
  import windy

const
  ReconnectApp = "Polyworld LvD"
  MaxRecordBytes = 16 * 1024

type
  SavedRecording = object
    scope, optOutId, nonce: string
    started: int64
  SavedLvdRoom* = object
    server*, room*, token*: string
    recording: SavedRecording

when defined(emscripten):
  {.emit: """
  #include <emscripten.h>
  EM_JS(int, lvdReconnectRead, (const char* keyText, char* buffer, int capacity), {
    const key = UTF8ToString(keyText);
    let value = null;
    try { value = sessionStorage.getItem(key); } catch (_) {}
    if (value === null) {
      try { value = localStorage.getItem(key); } catch (_) {}
    }
    if (!value || lengthBytesUTF8(value) >= capacity) return 0;
    stringToUTF8(value, buffer, capacity);
    return lengthBytesUTF8(value);
  });
  EM_JS(int, lvdReconnectWrite, (const char* keyText, const char* data, int clear), {
    const key = UTF8ToString(keyText);
    const value = UTF8ToString(data);
    let success = false;
    try {
      if (!clear || sessionStorage.getItem(key) === value) {
        sessionStorage.setItem(key, clear ? "" : value);
      }
      success = true;
    } catch (_) {}
    try {
      if (!clear) localStorage.setItem(key, value);
      else if (localStorage.getItem(key) === value) localStorage.removeItem(key);
      success = true;
    } catch (_) {}
    return success;
  });
  """.}
  proc lvdReconnectRead(key, buffer: cstring, capacity: cint): cint {.importc, nodecl.}
  proc lvdReconnectWrite(key, data: cstring, clear: cint): cint {.importc, nodecl.}

proc recordName(server: string, identity: GameIdentity): string =
  ## Partitions credentials by relay and all protocol compatibility labels.
  let scope = server & "\x00" & identity.game & "\x00" &
    $identity.gameplay & ":" & $identity.protocol & ":" & $RoomProtocolVersion
  "reconnect-" & sha256(scope).toHex() & ".json"

proc encoded(saved: SavedLvdRoom): string =
  let node = %*{"server": saved.server, "room": saved.room, "token": saved.token}
  if saved.recording.started > 0:
    node["recording"] = %saved.recording
  $node

proc valid(saved: SavedLvdRoom): bool =
  saved.room.len in 1 .. 64 and saved.token.len in 1 .. 64

proc membership*(connection: Connection): SavedLvdRoom =
  SavedLvdRoom(server: connection.address, room: connection.client.snapshot.room,
    token: connection.client.token)

proc sameMembership*(a, b: SavedLvdRoom): bool =
  a.server == b.server and a.room == b.room and a.token == b.token

proc roomRecording*(connection: Connection, rejoining: SavedLvdRoom,
    session: var Recording, optOutId: string): SavedLvdRoom =
  ## Only the original host can resume. The relay validates BeginMatch before
  ## the frontend launches. The scope and opt-out revision never leave this file.
  result = connection.membership()
  if session.started == 0: return
  let
    client = connection.client
    setup = client.initialSnapshot
    scope = $setup.match & ":" & $setup.participant & ":" & $setup.hash
    host = client.began and client.participant != 0 and
      client.participant == setup.participant and setup.match == client.match and
      setup.room == result.room and result.valid and optOutId != "-"
  if rejoining.room.len > 0:
    let saved = rejoining.recording
    if not host or not client.welcomed or client.restartToken.len > 0 or
        not result.sameMembership(rejoining) or client.snapshot.match != setup.match or
        saved.scope != scope or saved.optOutId != optOutId or saved.started <= 0:
      session = Recording()
      return
    session.started = saved.started
    session.nonce = saved.nonce
  if host:
    result.recording = SavedRecording(scope: scope, optOutId: optOutId,
      nonce: session.nonce, started: session.started)

proc readRecord(app, name: string): string =
  when defined(emscripten):
    result = newString(MaxRecordBytes + 1)
    let length = lvdReconnectRead((app & ":" & name).cstring, result.cstring,
      result.len.cint)
    result.setLen(length)
  else:
    result = getConfig(app, name)

proc loadLvdRoom*(server: string, identity: GameIdentity,
    app = ReconnectApp): SavedLvdRoom =
  ## Loads matching credentials. Missing or unusable storage leaves Rejoin hidden.
  try:
    let address = serverUrl(server)
    let text = readRecord(app, recordName(address, identity))
    if text.len in 1 .. MaxRecordBytes:
      let node = parseJson(text)
      var saved = SavedLvdRoom(server: node{"server"}.getStr(),
        room: node{"room"}.getStr(), token: node{"token"}.getStr())
      if saved.server == address and saved.valid:
        let recording = node{"recording"}
        if recording != nil and recording.kind == JObject:
          let nonce = recording{"nonce"}.getStr()
          if nonce.len == 32 and nonce.allCharsInSet({'0'..'9', 'a'..'f'}):
            saved.recording = SavedRecording(scope: recording{"scope"}.getStr(),
              optOutId: recording{"optOutId"}.getStr("-"), nonce: nonce,
              started: recording{"started"}.getBiggestInt())
        return saved
  except CatchableError:
    discard

proc saveLvdRoom*(room: SavedLvdRoom, identity: GameIdentity,
    app = ReconnectApp): bool {.discardable.} =
  ## Remembers an accepted membership independently of ordinary preferences.
  try:
    var saved = room
    saved.server = serverUrl(saved.server)
    let bytes = saved.encoded
    if not saved.valid or bytes.len > MaxRecordBytes:
      return false
    let name = recordName(saved.server, identity)
    when defined(emscripten):
      result = lvdReconnectWrite((app & ":" & name).cstring, bytes.cstring, 0) != 0
    else:
      let directory = getConfigHome(app)
      createDir(directory)
      let (file, path) = createTempFile(".reconnect-", ".tmp", directory)
      defer: discard tryRemoveFile(path)
      try:
        file.write(bytes)
        file.flushFile()
      finally:
        file.close()
      moveFile(path, directory / name)
      result = true
  except CatchableError:
    discard

proc clearLvdRoom*(room: SavedLvdRoom, identity: GameIdentity,
    app = ReconnectApp): bool {.discardable.} =
  ## Removes credentials on leave only when they still describe this membership.
  if not room.valid:
    return true
  try:
    var saved = room
    saved.server = serverUrl(saved.server)
    let name = recordName(saved.server, identity)
    when defined(emscripten):
      result = lvdReconnectWrite((app & ":" & name).cstring, saved.encoded.cstring, 1) != 0
    else:
      if readRecord(app, name) == saved.encoded:
        removeFile(getConfigHome(app) / name)
      result = true
  except CatchableError:
    discard
